"""Publication, last-use records and eviction for scripts/bench.py's state.

A cache entry is one file, `data/<hash>.<kind>`, its name the hash of
everything that decides its content. It is written under a temporary name
(`temporary_name()`) next to its final path and moved there by
`os.replace()` once complete, so that no reader ever sees part of one, and
no lock is needed: two processes that make the same entry make the same
content, and the last rename wins. A reader that finds no file has a miss
and makes the entry. A run uses an entry through a hard link in its private
work directory (`pin()`), which keeps the content even if eviction removes
the entry's name. Every use sets the entry's modification time (`touch()`),
the last use eviction goes by; access times are not used, as relatime
updates them once a day and noatime never.

`collect_garbage()` removes what has not been used for `max_age`, then, the
least recently used first, what it takes to bring the state under
`max_size`; never anything used within MIN_AGE, and so neither what a
running process is making. It removes leftover temporaries and old work
directories the same way. The one directory entry is the CMake build of the
test suite, which records its own path and so cannot be made elsewhere and
renamed: it is made under its lock, which eviction takes too. The design and
the reasons are in doc/bench.md, "Cache keys" and "Eviction".
"""

from __future__ import annotations

import fcntl
import os
import re
import secrets
import shutil
import time
from dataclasses import dataclass, field
from pathlib import Path

DAY = 86400.0
# Defaults of the GC that ends every run.
DEFAULT_MAX_AGE = 30 * DAY
DEFAULT_MAX_SIZE = 200 * 2**30
# The share of the file system the GC leaves free if it can.
FREE_RESERVE = 0.10
# Nothing used more recently than this goes, whatever the limits.
MIN_AGE = DAY
# How old a last use must be before a use records itself again, so that a
# loop of hits writes no metadata; much less than MIN_AGE.
TOUCH_INTERVAL = 3600.0

ENTRY = re.compile(r"^(?P<hash>[0-9a-f]{64})\.(?P<kind>.+)$")
TEMPORARY = ".tmp-"
EVICTED = ".evict-"
# Where drrun registers the processes it runs (bench.py collect_dynamorio()).
DYNAMORIO_CONFIG = "dynamorio"
# Names in the state directory that are not groups of work directories.
RESERVED = frozenset(
    ("data", "toolchains", "ll_files", "perf.lock", "work.lock", DYNAMORIO_CONFIG)
)


def temporary_name(final: Path) -> Path:
    """Where to write the entry `final` before renaming it into place: in
    the same directory, so that the rename is atomic, and unique to this
    process and call."""
    return final.with_name(
        f"{TEMPORARY}{os.getpid()}-{secrets.token_hex(6)}.{final.name}"
    )


def touch(path: Path, *, follow: bool = True, now: float | None = None) -> None:
    """Record a use of the entry at `path` as its modification time, unless
    that is less than TOUCH_INTERVAL old. `follow=False` touches a link
    itself, such as one into the Nix store, which is not ours to change. A
    read-only state, or one of another owner, still serves its entries;
    their use is then not recorded."""
    now = time.time() if now is None else now
    try:
        if now - os.stat(path, follow_symlinks=follow).st_mtime < TOUCH_INTERVAL:
            return
        os.utime(path, follow_symlinks=follow)
    except OSError:
        pass


def pin(entry: Path, private: Path) -> bool:
    """Hard-link the entry file `entry` to `private`, a path in a run's own
    directory, and touch it: the run then reads its own name of the content,
    which eviction cannot take away. False if there is no such entry, a
    miss. Where the state cannot hard-link, a copy does the same."""
    private.parent.mkdir(parents=True, exist_ok=True)
    temporary = temporary_name(private)
    try:
        os.link(entry, temporary)
    except FileNotFoundError:
        return False
    except OSError:
        try:
            shutil.copyfile(entry, temporary)
        except FileNotFoundError:
            return False
    os.replace(temporary, private)
    touch(entry)
    return True


# ------------------------------------------------------------------- units


@dataclass(slots=True)
class Unit:
    """What eviction removes as a whole: an entry file, the suite build
    directories of one hash, a leftover temporary, a work directory, or a
    toolchain link."""

    kind: str
    paths: list[Path]
    last_use: float
    size: int
    lock: Path | None = None


def _size(path: Path) -> int:
    """Bytes `path` takes on disk, links not followed."""
    try:
        total = path.lstat().st_blocks * 512
    except FileNotFoundError:
        return 0
    if not path.is_symlink() and path.is_dir():
        for parent, directories, names in os.walk(path):
            for name in [*directories, *names]:
                try:
                    total += os.lstat(os.path.join(parent, name)).st_blocks * 512
                except FileNotFoundError:
                    pass
    return total


def _mtime(path: Path) -> float:
    try:
        return path.lstat().st_mtime
    except FileNotFoundError:
        return 0.0


def _latest(path: Path) -> float:
    """The newest modification time in the tree of `path`."""
    latest = _mtime(path)
    if path.is_dir() and not path.is_symlink():
        for parent, directories, names in os.walk(path):
            for name in [*directories, *names]:
                latest = max(latest, _mtime(Path(parent, name)))
    return latest


def _data_units(data: Path) -> list[Unit]:
    units = []
    suite: dict[str, list[Path]] = {}
    for path in sorted(data.iterdir()) if data.is_dir() else ():
        match = ENTRY.match(path.name)
        if match is not None and match["kind"].startswith("suite_build"):
            suite.setdefault(match["hash"], []).append(path)
            continue
        if path.name.startswith(TEMPORARY):
            kind = "temporary"
        elif path.name.startswith(EVICTED):
            kind = "evicted"
        elif match is not None:
            # Entries of older versions of bench.py were directories with a
            # .lock file each; they go as these do.
            kind = match["kind"]
        else:
            kind = "other"
        units.append(Unit(kind, [path], _latest(path), _size(path)))
    for digest, paths in suite.items():
        lock = data / f"{digest}.suite_build.lock"
        builds = [p for p in paths if p != lock]
        units.append(
            Unit(
                "suite_build",
                paths,
                max((_latest(p) for p in builds), default=0.0),
                sum(_size(p) for p in paths),
                lock,
            )
        )
    return units


def scan(state: Path) -> list[Unit]:
    """Every unit of `state` with its size and last use."""
    units = _data_units(state / "data")
    for group in sorted(state.iterdir()) if state.is_dir() else ():
        if group.name in RESERVED or group.is_symlink() or not group.is_dir():
            continue
        for run in sorted(group.glob("run-*")):
            units.append(Unit("work", [run], _latest(run), _size(run)))
    toolchains = state / "toolchains"
    for link in sorted(toolchains.iterdir()) if toolchains.is_dir() else ():
        units.append(Unit("toolchain", [link], _mtime(link), _size(link)))
    legacy = state / "ll_files"
    if legacy.exists() or legacy.is_symlink():
        # The shared IR set of older versions of bench.py.
        units.append(Unit("ll_files", [legacy], _latest(legacy), _size(legacy)))
    return units


# ------------------------------------------------------------------ report


def format_size(size: float) -> str:
    for unit in ("B", "KiB", "MiB", "GiB"):
        if abs(size) < 1024:
            return f"{size:.0f} {unit}" if unit == "B" else f"{size:.1f} {unit}"
        size /= 1024
    return f"{size:.1f} TiB"


def parse_size(text: str) -> int:
    """`200G`, `500M`, `1.5T` or a number of bytes."""
    match = re.fullmatch(r"\s*([0-9.]+)\s*([kKmMgGtT]?)(i?[bB])?\s*", text)
    if match is None:
        raise ValueError(f"not a size: {text!r}")
    scale = {"": 1, "k": 2**10, "m": 2**20, "g": 2**30, "t": 2**40}
    return int(float(match[1]) * scale[match[2].lower()])


def parse_age(text: str) -> float:
    """`30d`, `12h`, `90m`, `600s`, or a number of days, in seconds."""
    match = re.fullmatch(r"\s*([0-9.]+)\s*([dhms]?)\s*", text)
    if match is None:
        raise ValueError(f"not an age: {text!r}")
    scale = {"": DAY, "d": DAY, "h": 3600.0, "m": 60.0, "s": 1.0}
    return float(match[1]) * scale[match[2]]


def _age(seconds: float) -> str:
    if seconds >= DAY:
        return f"{seconds / DAY:.1f}d"
    return f"{seconds / 3600:.1f}h"


def usage_report(state: Path, now: float | None = None) -> str:
    """The units of `state` per kind: how many, their size, and how long
    ago the least and the most recently used of them were used."""
    now = time.time() if now is None else now
    kinds: dict[str, list[Unit]] = {}
    for unit in scan(state):
        kinds.setdefault(unit.kind, []).append(unit)
    lines = [
        f"{'kind':20} {'entries':>8} {'size':>11} {'oldest use':>11} {'newest use':>11}"
    ]
    total = count = 0
    for kind, members in sorted(
        kinds.items(), key=lambda item: -sum(u.size for u in item[1])
    ):
        size = sum(unit.size for unit in members)
        total += size
        count += len(members)
        lines.append(
            f"{kind:20} {len(members):>8} {format_size(size):>11} "
            f"{_age(now - min(u.last_use for u in members)):>11} "
            f"{_age(now - max(u.last_use for u in members)):>11}"
        )
    lines.append(f"{'total':20} {count:>8} {format_size(total):>11}")
    return "\n".join(lines)


# ------------------------------------------------------------------ eviction


@dataclass(slots=True)
class Collection:
    """What a GC removed (or, dry, would remove), and what it kept back."""

    removed: list[Unit] = field(default_factory=list)
    busy: list[Unit] = field(default_factory=list)
    before: int = 0
    after: int = 0
    max_size: int = 0

    def summary(self, *, dry_run: bool = False) -> str:
        verb = "would remove" if dry_run else "removed"
        return (
            f"gc: {verb} {len(self.removed)} entries, "
            f"{format_size(sum(u.size for u in self.removed))}; state "
            f"{format_size(self.before)} -> {format_size(self.after)} "
            f"(limit {format_size(self.max_size)})"
            + (f"; {len(self.busy)} in use kept" if self.busy else "")
        )


def default_max_size(state: Path, used: int) -> int:
    """DEFAULT_MAX_SIZE, or less where the file system has less room: the
    state may grow into the free space as far as it leaves FREE_RESERVE of
    the file system free."""
    disk = shutil.disk_usage(state)
    room = used + disk.free - int(FREE_RESERVE * disk.total)
    return max(0, min(DEFAULT_MAX_SIZE, room))


def _delete(path: Path) -> None:
    if path.is_dir() and not path.is_symlink():
        shutil.rmtree(path, ignore_errors=True)
    else:
        path.unlink(missing_ok=True)


def _remove(unit: Unit, newest: float) -> bool:
    """Remove `unit` unless it was used after `newest`, looked at again
    now, or, for the suite build, another process holds its lock. A file is
    unlinked, which a run's hard link keeps the content of; a directory is
    renamed away first, so that no reader sees it partly removed."""
    handle = None
    if unit.lock is not None:
        handle = os.open(unit.lock, os.O_RDWR | os.O_CREAT, 0o644)
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            os.close(handle)
            return False
    try:
        content = [p for p in unit.paths if p != unit.lock]
        if max((_latest(p) for p in content), default=0.0) > newest:
            return False
        for path in content:
            if path.is_dir() and not path.is_symlink():
                target = path.with_name(f"{EVICTED}{os.getpid()}-{path.name}")
                try:
                    path.rename(target)
                except FileNotFoundError:
                    continue
                _delete(target)
            else:
                path.unlink(missing_ok=True)
        # A lock file stays: a process may be waiting on it, and a new one
        # would not exclude that process.
    finally:
        if handle is not None:
            os.close(handle)
    return True


def collect_garbage(
    state: Path,
    *,
    max_age: float = DEFAULT_MAX_AGE,
    max_size: int | None = None,
    dry_run: bool = False,
    now: float | None = None,
) -> Collection:
    """Evict the units of `state` unused for `max_age` seconds, then the
    least recently used until the state fits in `max_size` bytes (by
    default `default_max_size()`), but none used within MIN_AGE. Several
    may run at once: what one removes, the others find gone."""
    now = time.time() if now is None else now
    result = Collection()
    units = scan(state)
    result.before = result.after = sum(unit.size for unit in units)
    if max_size is not None:
        result.max_size = max_size
    elif state.exists():
        result.max_size = default_max_size(state, result.before)
    newest = now - MIN_AGE
    candidates = sorted(
        (unit for unit in units if unit.last_use <= newest),
        key=lambda unit: unit.last_use,
    )
    remaining = result.before
    for unit in candidates:
        # Leftovers of a GC or of a process that ended go once MIN_AGE old.
        stale = unit.kind in ("temporary", "evicted")
        if not (stale or now - unit.last_use > max_age or remaining > result.max_size):
            continue
        if dry_run or _remove(unit, newest):
            result.removed.append(unit)
            result.after -= unit.size
            remaining -= unit.size
        else:
            result.busy.append(unit)
    return result
