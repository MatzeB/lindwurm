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

`survey()` sizes the state by what it takes on disk, each file once: a file
that an entry names counts for the entry, whatever runs link it.
`collect_garbage()` removes what has not been used for `max_age`, then what
it takes to bring the state under `max_size`: the work directories no
running bench.py holds (`hold()`), the oldest first, then the least
recently used of the rest; never a work directory used within
WORK_MIN_AGE or anything else used within MIN_AGE, and so neither what a
running process is making. A removal frees the bytes of the files whose
last names it takes. It removes leftover temporaries the same way. The
directory entries are the compiler trees, renamed into place whole, and
the CMake build of the test suite, which records its own path and so
cannot be made elsewhere and renamed: it is made under its lock, which
eviction takes too. The design and the reasons are in doc/bench.md, "Cache
keys" and "Eviction".
"""

from __future__ import annotations

import fcntl
import os
import re
import secrets
import shutil
import stat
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
# The same for a work directory that no running bench.py holds: what it has
# that entries do not, a run makes again.
WORK_MIN_AGE = 6 * 3600.0
# How old a last use must be before a use records itself again, so that a
# loop of hits writes no metadata; much less than MIN_AGE.
TOUCH_INTERVAL = 3600.0

ENTRY = re.compile(r"^(?P<hash>[0-9a-f]{64})\.(?P<kind>.+)$")
TEMPORARY = ".tmp-"
EVICTED = ".evict-"
# Where drrun registers the processes it runs (bench.py collect_dynamorio()).
DYNAMORIO_CONFIG = "dynamorio"
# The lock a running bench.py holds in its work directory (`hold()`).
RUN_LOCK = "bench.lock"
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


# A file by its device and inode number: one content, whatever its names.
FileKey = tuple[int, int]


@dataclass(slots=True)
class Unit:
    """What eviction removes as a whole: an entry file, the suite build
    directories of one hash, a directory entry, a leftover temporary, a
    work directory, or a toolchain link."""

    kind: str
    paths: list[Path]
    last_use: float
    # Bytes on disk counted for the unit: each file of the state counts
    # once, a file an entry names for the entry, otherwise for the first
    # work directory that names it (`survey()`).
    size: int = 0
    lock: Path | None = None
    # The unit's files with how many of their names it holds.
    names: dict[FileKey, int] = field(default_factory=dict, repr=False)
    # Bytes of the unit's directories and symbolic links, only its own.
    own: int = 0
    # Bytes its removal frees (or, dry, would), set by `collect_garbage()`.
    freed: int = 0


@dataclass(slots=True)
class Survey:
    """The units of a state, and every file they name with its bytes on
    disk and its number of names, those outside the state included."""

    units: list[Unit]
    files: dict[FileKey, tuple[int, int]]
    # The files that entries name, which a work directory has as pins.
    entry_files: set[FileKey]

    @property
    def used(self) -> int:
        """Bytes the state takes on disk: each file once."""
        return sum(unit.size for unit in self.units)


def _size(path: Path) -> int:
    """Bytes the file `path` takes on disk, links not followed."""
    try:
        return path.lstat().st_blocks * 512
    except FileNotFoundError:
        return 0


def _mtime(path: Path) -> float:
    try:
        return path.lstat().st_mtime
    except FileNotFoundError:
        return 0.0


def _add_file(
    status: os.stat_result,
    unit: Unit,
    files: dict[FileKey, tuple[int, int]],
    shared: set[FileKey] | None,
) -> float:
    """Count one name of the tree of `unit`; its modification time unless
    it is a file of `shared`, whose time other units' uses set."""
    if stat.S_ISREG(status.st_mode):
        key = (status.st_dev, status.st_ino)
        unit.names[key] = unit.names.get(key, 0) + 1
        files.setdefault(key, (status.st_blocks * 512, status.st_nlink))
        if shared is not None and key in shared:
            return 0.0
    else:
        unit.own += status.st_blocks * 512
    return status.st_mtime


def _add(
    path: Path,
    unit: Unit,
    files: dict[FileKey, tuple[int, int]],
    shared: set[FileKey] | None = None,
) -> float:
    """Count the tree of `path`, links not followed, into `unit` and
    `files`; the newest modification time in it, those of `shared` files
    left out."""
    try:
        status = path.lstat()
    except FileNotFoundError:
        return 0.0
    latest = _add_file(status, unit, files, shared)
    if stat.S_ISDIR(status.st_mode):
        for parent, directories, names in os.walk(path):
            for name in [*directories, *names]:
                try:
                    status = os.lstat(os.path.join(parent, name))
                except FileNotFoundError:
                    continue
                latest = max(latest, _add_file(status, unit, files, shared))
    return latest


def _latest(path: Path, shared: set[FileKey] | None = None) -> float:
    """The newest modification time in the tree of `path`, those of
    `shared` files left out."""
    return _add(path, Unit("", [], 0.0), {}, shared)


def _data_units(data: Path, files: dict[FileKey, tuple[int, int]]) -> list[Unit]:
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
        unit = Unit(kind, [path], 0.0)
        unit.last_use = _add(path, unit, files)
        units.append(unit)
    for digest, paths in suite.items():
        lock = data / f"{digest}.suite_build.lock"
        unit = Unit("suite_build", paths, 0.0, lock=lock)
        for path in paths:
            latest = _add(path, unit, files)
            if path != lock:
                unit.last_use = max(unit.last_use, latest)
        units.append(unit)
    return units


def survey(state: Path) -> Survey:
    """Every unit of `state` with its size and last use. A work
    directory's last use leaves out the pins of entries, whose times every
    use of the entry sets, from whatever run."""
    files: dict[FileKey, tuple[int, int]] = {}
    units = _data_units(state / "data", files)
    entry_files = {key for unit in units for key in unit.names}
    for group in sorted(state.iterdir()) if state.is_dir() else ():
        if group.name in RESERVED or group.is_symlink() or not group.is_dir():
            continue
        runs = [(path, "work") for path in sorted(group.glob("run-*"))]
        runs += [(path, "evicted") for path in sorted(group.glob(f"{EVICTED}*"))]
        for run, kind in runs:
            lock = run / RUN_LOCK
            unit = Unit(kind, [run], 0.0, lock=lock if lock.exists() else None)
            unit.last_use = _add(run, unit, files, entry_files)
            units.append(unit)
    toolchains = state / "toolchains"
    for link in sorted(toolchains.iterdir()) if toolchains.is_dir() else ():
        unit = Unit("toolchain", [link], 0.0)
        unit.last_use = _add(link, unit, files)
        units.append(unit)
    legacy = state / "ll_files"
    if legacy.exists() or legacy.is_symlink():
        # The shared IR set of older versions of bench.py.
        unit = Unit("ll_files", [legacy], 0.0)
        unit.last_use = _add(legacy, unit, files)
        units.append(unit)
    counted: set[FileKey] = set()
    for unit in units:
        fresh = unit.names.keys() - counted
        counted |= fresh
        unit.size = unit.own + sum(files[key][0] for key in fresh)
    return Survey(units, files, entry_files)


def scan(state: Path) -> list[Unit]:
    """Every unit of `state` with its size and last use (`survey()`)."""
    return survey(state).units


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
            f"{format_size(sum(u.freed for u in self.removed))} freed; state "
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


def hold(run: Path) -> int:
    """Lock the work directory `run` for as long as this process lives:
    the descriptor returned holds the lock, which the kernel releases when
    the process ends, however it ends. No GC removes a held directory."""
    handle = os.open(run / RUN_LOCK, os.O_RDWR | os.O_CREAT, 0o644)
    fcntl.flock(handle, fcntl.LOCK_EX)
    return handle


def _remove(unit: Unit, newest: float, shared: set[FileKey]) -> bool:
    """Remove `unit` unless it was used after `newest`, looked at again
    now, or another process holds its lock: the suite build while it is
    configured, a work directory while its bench.py runs. A file is
    unlinked, which a run's hard link keeps the content of; a directory is
    renamed away first, so that no reader sees it partly removed."""
    handle = None
    if unit.lock is not None:
        # A work directory of an older bench.py has none; its age decides.
        flags = os.O_RDWR | (0 if unit.kind == "work" else os.O_CREAT)
        try:
            handle = os.open(unit.lock, flags, 0o644)
        except FileNotFoundError:
            handle = None
        else:
            try:
                fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                os.close(handle)
                return False
    try:
        content = [p for p in unit.paths if p != unit.lock]
        pins = shared if unit.kind == "work" else None
        if max((_latest(p, pins) for p in content), default=0.0) > newest:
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
        # The lock file of a suite build stays: a process may be waiting on
        # it, and a new one would not exclude that process.
    finally:
        if handle is not None:
            os.close(handle)
    return True


def _newest(unit: Unit, now: float) -> float:
    """The latest use that leaves `unit` evictable."""
    return now - (WORK_MIN_AGE if unit.kind == "work" else MIN_AGE)


def _freed(
    unit: Unit, files: dict[FileKey, tuple[int, int]], left: dict[FileKey, int]
) -> int:
    """Bytes removing `unit` frees: its own, and those of the files whose
    last names it holds."""
    return unit.own + sum(
        files[key][0] for key, count in unit.names.items() if left[key] <= count
    )


def collect_garbage(
    state: Path,
    *,
    max_age: float = DEFAULT_MAX_AGE,
    max_size: int | None = None,
    dry_run: bool = False,
    now: float | None = None,
) -> Collection:
    """Evict the units of `state` unused for `max_age` seconds, then until
    the state fits in `max_size` bytes on disk (by default
    `default_max_size()`) the work directories no bench.py holds, the
    oldest first, then the least recently used of the rest; but no work
    directory used within WORK_MIN_AGE and nothing else used within
    MIN_AGE. Bytes count as freed once the last name of their file goes.
    Several may run at once: what one removes, the others find gone."""
    now = time.time() if now is None else now
    result = Collection()
    found = survey(state)
    result.before = result.after = found.used
    if max_size is not None:
        result.max_size = max_size
    elif state.exists():
        result.max_size = default_max_size(state, result.before)
    left = {key: links for key, (_size, links) in found.files.items()}
    candidates = sorted(
        (u for u in found.units if u.last_use <= _newest(u, now)),
        key=lambda unit: (unit.kind != "work", unit.last_use),
    )
    for unit in candidates:
        # Leftovers of a GC or of a process that ended go once MIN_AGE old.
        stale = unit.kind in ("temporary", "evicted")
        expired = stale or now - unit.last_use > max_age
        if not (expired or result.after > result.max_size):
            continue
        unit.freed = _freed(unit, found.files, left)
        if not expired and unit.freed == 0:
            # Runs that stay, held or recent, link all of it: removing its
            # names now would lose the entries and free nothing.
            continue
        if dry_run or _remove(unit, _newest(unit, now), found.entry_files):
            for key, count in unit.names.items():
                left[key] -= count
            result.removed.append(unit)
            result.after -= unit.freed
        else:
            unit.freed = 0
            result.busy.append(unit)
    return result
