from __future__ import annotations

import fcntl
import os
import sys
import time
from pathlib import Path
from types import SimpleNamespace

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from scripts import bench_cache  # noqa: E402

DAY = bench_cache.DAY
# The present: files written by a test are new to it.
NOW = time.time()


def _entry(state: Path, name: str, size: int, age_days: float) -> Path:
    """A cache entry of `size` bytes last used `age_days` before NOW."""
    path = state / "data" / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"x" * size)
    _age(path, age_days)
    return path


def _age(path: Path, age_days: float) -> None:
    when = NOW - age_days * DAY
    os.utime(path, (when, when), follow_symlinks=False)


def _names(state: Path) -> set[str]:
    return {path.name for path in (state / "data").iterdir()}


def test_touch_records_uses_at_most_hourly(tmp_path: Path) -> None:
    entry = _entry(tmp_path, "a" * 64 + ".s", 1, 2.0)
    bench_cache.touch(entry, now=NOW)
    used = entry.stat().st_mtime
    assert used >= NOW - 1.0  # os.utime sets the present.
    when = used - 0.5 * bench_cache.TOUCH_INTERVAL
    os.utime(entry, (when, when))
    bench_cache.touch(entry)
    assert entry.stat().st_mtime == when  # Recent enough: no metadata write.
    bench_cache.touch(tmp_path / "missing")  # A use of nothing is no error.


def test_touch_of_a_link_leaves_its_target(tmp_path: Path) -> None:
    target = tmp_path / "store-path"
    target.write_text("toolchain")
    _age(target, 10.0)
    link = tmp_path / "toolchains" / "bench-llvm23-0123"
    link.parent.mkdir()
    link.symlink_to(target)
    _age(link, 10.0)
    bench_cache.touch(link, follow=False)
    assert link.lstat().st_mtime >= NOW - 1.0
    assert target.stat().st_mtime == NOW - 10.0 * DAY


def test_age_limit_evicts_old_entries(tmp_path: Path) -> None:
    old = _entry(tmp_path, "a" * 64 + ".s", 10, 40.0)
    kept = _entry(tmp_path, "b" * 64 + ".s", 10, 20.0)
    dry = bench_cache.collect_garbage(tmp_path, max_size=10**9, dry_run=True, now=NOW)
    assert [unit.paths for unit in dry.removed] == [[old]] and old.exists()
    result = bench_cache.collect_garbage(tmp_path, max_size=10**9, now=NOW)
    assert [unit.paths for unit in result.removed] == [[old]]
    assert _names(tmp_path) == {kept.name}
    assert result.after < result.before


def test_size_limit_evicts_least_recently_used_first(tmp_path: Path) -> None:
    sizes = dict.fromkeys("abcd", 4096)
    entries = {
        name: _entry(tmp_path, name * 64 + ".s", sizes[name], age)
        for name, age in zip("abcd", (5.0, 2.0, 9.0, 0.5), strict=True)
    }
    total = sum(bench_cache._size(path) for path in entries.values())
    one = bench_cache._size(entries["a"])
    # Room for two: the two least recently used go, c then a.
    result = bench_cache.collect_garbage(tmp_path, max_size=total - 2 * one, now=NOW)
    assert [unit.paths[0] for unit in result.removed] == [entries["c"], entries["a"]]
    # Room for none: b goes, but d, used within the last day, stays.
    result = bench_cache.collect_garbage(tmp_path, max_size=0, now=NOW)
    assert [unit.paths[0] for unit in result.removed] == [entries["b"]]
    assert _names(tmp_path) == {entries["d"].name}


def test_entries_used_within_a_day_always_stay(tmp_path: Path) -> None:
    recent = _entry(tmp_path, "a" * 64 + ".s", 10, 0.9)
    bench_cache.collect_garbage(tmp_path, max_age=0.0, max_size=0, now=NOW)
    assert recent.exists()


def test_stale_temporaries_and_work_directories(tmp_path: Path) -> None:
    stale = _entry(tmp_path, ".tmp-12-abcdef." + "a" * 64 + ".s", 10, 1.5)
    live = _entry(tmp_path, ".tmp-13-abcdef." + "b" * 64 + ".s", 10, 0.1)
    old_run = tmp_path / "work" / "run-old"
    (old_run / "llpc").mkdir(parents=True)
    (old_run / "llpc" / "program.s").write_text("asm")
    for path in (old_run / "llpc" / "program.s", old_run / "llpc", old_run):
        _age(path, 45.0)
    running = tmp_path / "work" / "run-running"
    running.mkdir()
    _age(running, 45.0)
    (running / "fresh.s").write_text("asm")  # Written now, by a running run.
    result = bench_cache.collect_garbage(tmp_path, max_size=10**9, now=NOW)
    removed = {unit.paths[0] for unit in result.removed}
    assert removed == {stale, old_run}
    assert live.exists() and running.exists() and not old_run.exists()


def test_suite_build_goes_only_while_nobody_configures_it(tmp_path: Path) -> None:
    digest = "c" * 64
    build = tmp_path / "data" / f"{digest}.suite_build"
    (build / "tools").mkdir(parents=True)
    (build / ".configured").write_text("")
    inventory = tmp_path / "data" / f"{digest}.suite_build.benchmarking"
    inventory.mkdir()
    lock = tmp_path / "data" / f"{digest}.suite_build.lock"
    lock.write_text("")
    for path in (build / "tools", build / ".configured", build, inventory):
        _age(path, 40.0)
    with lock.open("a") as held:
        fcntl.flock(held, fcntl.LOCK_EX)
        busy = bench_cache.collect_garbage(tmp_path, max_size=10**9, now=NOW)
        assert busy.busy and not busy.removed and build.exists()
    result = bench_cache.collect_garbage(tmp_path, max_size=10**9, now=NOW)
    assert [unit.kind for unit in result.removed] == ["suite_build"]
    assert not build.exists() and not inventory.exists()
    # A process may still wait on the lock file; it stays.
    assert lock.exists()


def test_pinned_content_survives_eviction(tmp_path: Path) -> None:
    entry = _entry(tmp_path, "a" * 64 + ".s", 10, 40.0)
    pinned = tmp_path / "work" / "run-1" / "program.s"
    assert bench_cache.pin(entry, pinned)
    _age(entry, 40.0)  # Its last use long ago; the run is recent.
    os.utime(pinned.parent, (NOW, NOW))
    bench_cache.collect_garbage(tmp_path, max_size=10**9, now=NOW)
    assert not entry.exists() and pinned.read_bytes() == b"x" * 10
    assert not bench_cache.pin(entry, tmp_path / "work" / "run-2" / "program.s")


def test_old_directory_entries_go_whole(tmp_path: Path) -> None:
    """Entries of older versions of bench.py were directories with a lock
    file each; eviction takes them as it takes others."""
    old = tmp_path / "data" / ("d" * 64 + ".s_files")
    old.mkdir(parents=True)
    (old / "output.s").write_text("asm")
    (old / "inputs.json").write_text("{}")
    lock = _entry(tmp_path, "d" * 64 + ".s_files.lock", 0, 40.0)
    for path in (old / "output.s", old / "inputs.json", old):
        _age(path, 40.0)
    bench_cache.collect_garbage(tmp_path, max_size=10**9, now=NOW)
    assert not old.exists() and not lock.exists()
    assert not list((tmp_path / "data").glob(".evict-*"))


def test_usage_report_by_kind(tmp_path: Path) -> None:
    _entry(tmp_path, "a" * 64 + ".s", 5000, 3.0)
    _entry(tmp_path, "b" * 64 + ".s", 5000, 1.0)
    _entry(tmp_path, "c" * 64 + ".dynamorio.tar", 20000, 2.0)
    report = bench_cache.usage_report(tmp_path, now=NOW)
    lines = {line.split()[0]: line.split() for line in report.splitlines()[1:]}
    assert lines["s"][1] == "2" and lines["dynamorio.tar"][1] == "1"
    assert lines["s"][-2:] == ["3.0d", "1.0d"]
    assert report.splitlines()[1].startswith("dynamorio.tar")  # Largest first.
    assert lines["total"][1] == "3"


@pytest.mark.parametrize(
    ("text", "size"), [("200G", 200 * 2**30), ("1.5T", int(1.5 * 2**40)), ("512", 512)]
)
def test_sizes(text: str, size: int) -> None:
    assert bench_cache.parse_size(text) == size


@pytest.mark.parametrize(
    ("text", "age"), [("30d", 30 * DAY), ("12h", 12 * 3600.0), ("7", 7 * DAY)]
)
def test_ages(text: str, age: float) -> None:
    assert bench_cache.parse_age(text) == age


def test_default_size_leaves_the_file_system_room(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    usage = SimpleNamespace(total=1000, used=950, free=50)
    monkeypatch.setattr(bench_cache.shutil, "disk_usage", lambda _path: usage)
    # 200 bytes used and 50 free, of which 100 (10%) stay free: 150.
    assert bench_cache.default_max_size(tmp_path, 200) == 150
