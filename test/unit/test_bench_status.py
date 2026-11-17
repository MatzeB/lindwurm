from __future__ import annotations

import io
import json
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest

import cg_client
from scripts import bench_status
from scripts.bench_status import Tracker, format_duration, parse_duration


class Clock:
    """A clock the test moves."""

    def __init__(self) -> None:
        self.now = 1000.0

    def __call__(self) -> float:
        return self.now


def _tracker(tmp_path: Path | None = None) -> tuple[Tracker, Clock, io.StringIO]:
    clock = Clock()
    out = io.StringIO()
    events = tmp_path / "status.jsonl" if tmp_path is not None else None
    tracker = Tracker(interval=0, events_path=events, out=out, clock=clock)
    tracker.start()
    return tracker, clock, out


@pytest.mark.parametrize(
    ("text", "seconds"),
    [("300", 300), ("300s", 300), ("5m", 300), ("1h", 3600), ("0", 0), ("1.5m", 90)],
)
def test_durations_parse(text: str, seconds: float) -> None:
    assert parse_duration(text) == seconds


@pytest.mark.parametrize("text", ["", "5 minutes", "-1", "m5", "5d"])
def test_bad_durations_are_rejected(text: str) -> None:
    with pytest.raises(ValueError, match="not a duration"):
        parse_duration(text)


def test_durations_format() -> None:
    assert format_duration(42.4) == "42s"
    assert format_duration(303) == "5m03s"
    assert format_duration(3725) == "1h02m05s"


def test_status_block(tmp_path: Path) -> None:
    tracker, clock, out = _tracker(tmp_path)
    tracker.queue("asm-compile", [(f"p:{i}.ll", "llpc") for i in range(4)])
    tracker.queue("profiling", [("p", "llpc")])
    tracker.queue("timing", [("p", "llpc"), ("q", "llpc")])
    with tracker.job("asm-compile", "p:0.ll", config="llpc"):
        clock.now += 150  # long, finished since the last status
    with tracker.job("asm-compile", "p:1.ll", config="llpc") as job:
        clock.now += 10
        job.failed = True
    running = tracker.job("asm-compile", "p:2.ll", config="llpc", remote=True)
    running.__enter__()
    tracker.server_wait(True)
    clock.now += 200
    tracker.status()
    lines = out.getvalue().splitlines()
    assert lines[0].startswith("status events: ")
    assert lines[1:] == [
        "status elapsed=6m00s phases=asm-compile",
        "status phase=asm-compile done=2/4 failed=1 since_last=2 rate=0.3/min "
        "eta=6m00s",
        "status phase=timing done=0/2 failed=0 since_last=0",
        "status phase=profiling done=0/1 failed=0 since_last=0",
        "status remaining build=2 profile=1 timing=2 failures=1",
        "status job phase=asm-compile config=llpc state=finished elapsed=2m30s "
        "remote=no name=p:0.ll",
        "status job phase=asm-compile config=llpc state=waiting-for-server "
        "elapsed=3m20s remote=yes name=p:2.ll",
    ]
    # The next block: nothing finished since, the long job still runs.
    tracker.server_wait(False)
    clock.now += 60
    out.truncate(0)
    out.seek(0)
    tracker.status()
    assert out.getvalue().splitlines()[-1] == (
        "status job phase=asm-compile config=llpc state=running elapsed=4m20s "
        "remote=yes name=p:2.ll"
    )
    assert "phase=asm-compile done=2/4 failed=1 since_last=0" in out.getvalue()
    running.__exit__(None, None, None)
    tracker.close()
    events = [json.loads(line) for line in (tmp_path / "status.jsonl").open()]
    assert {tuple(sorted(event)) for event in events} == {
        (
            "cache_hit",
            "config",
            "elapsed",
            "event",
            "name",
            "phase",
            "remote",
            "remote_wait",
            "seconds",
            "slowest",
            "suite",
            "time",
        )
        if event["event"] == "summary"
        else (
            "cache_hit",
            "config",
            "elapsed",
            "event",
            "name",
            "phase",
            "remote",
            "remote_wait",
            "seconds",
            "suite",
            "time",
        )
        for event in events
    }
    waited = [e for e in events if e["name"] == "p:2.ll"]
    assert [e["event"] for e in waited] == ["queued", "started", "waiting", "finished"]
    assert waited[-1]["remote_wait"] == 200
    assert waited[-1]["seconds"] == 260
    assert [e["event"] for e in events if e["name"] == "p:1.ll"] == [
        "queued",
        "started",
        "failed",
    ]


def test_final_status_lists_the_slowest_fresh_actions(tmp_path: Path) -> None:
    tracker, clock, out = _tracker(tmp_path)
    for index in range(7):
        with tracker.job("ir-compile", f"ir{index}"):
            clock.now += index
    for name, fresh in (("reused", False), ("fresh", True)):
        with tracker.job("timing", name, config="llc"):
            tracker.note_cache("perf", not fresh)
            clock.now += 30
    with tracker.job("profiling", "counted", config="llpc"):
        tracker.note_cache("dynamorio.tar", False)
        clock.now += 5
    tracker.close()
    slowest = [line for line in out.getvalue().splitlines() if "slowest" in line]
    assert slowest == [
        f"slowest kind=compile rank={rank} phase=ir-compile config=- "
        f"seconds={seconds}.0 name=ir{seconds}"
        for rank, seconds in enumerate(range(6, 1, -1), start=1)
    ] + [
        "slowest kind=timing rank=1 phase=timing config=llc seconds=30.0 name=fresh",
        "slowest kind=profiling rank=1 phase=profiling config=llpc seconds=5.0 "
        "name=counted",
    ]
    assert "status final elapsed=" in out.getvalue()
    summary = json.loads((tmp_path / "status.jsonl").read_text().splitlines()[-1])
    assert summary["event"] == "summary"
    assert [(s["kind"], s["name"]) for s in summary["slowest"]][-2:] == [
        ("timing", "fresh"),
        ("profiling", "counted"),
    ]


def test_suite_line_when_its_workloads_are_done() -> None:
    tracker, clock, out = _tracker()
    tracker.add_workloads("zstd", ["zstd/a", "zstd/b"])
    tracker.add_units("zstd/a", 3)
    tracker.add_units("zstd/b", 3)
    with tracker.job("asm-compile", "zstd/a:x.ll", config="llpc", suite="zstd"):
        tracker.note_cache("s", False)
        tracker.note_cache("s", True)
        clock.now += 61
    tracker.workload_done("zstd/a", 0)
    assert "suite" not in out.getvalue()
    tracker.workload_done("zstd/b", 2)
    assert out.getvalue().splitlines()[-1] == (
        "suite name=zstd workloads=2 units=6 cache_hits=1 cache_misses=1 "
        "failures=2 wall=1m01s"
    )


def test_skipped_jobs_leave_the_remaining_counts() -> None:
    tracker, _clock, out = _tracker()
    tracker.queue("profiling", [("a", "llc"), ("b", "llc")])
    tracker.skip("profiling", "b", "llc")
    tracker.status()
    assert "status remaining build=0 profile=1 timing=0 failures=0" in out.getvalue()


def test_quiet_prints_nothing_but_writes_events(tmp_path: Path) -> None:
    out = io.StringIO()
    tracker = Tracker(interval=0, events_path=tmp_path / "e.jsonl", out=out, quiet=True)
    tracker.start()
    with tracker.job("timing", "a"):
        pass
    tracker.add_workloads("s", ["a"])
    tracker.workload_done("a", 0)
    tracker.close()
    assert out.getvalue() == ""
    events = (tmp_path / "e.jsonl").read_text().splitlines()
    assert [json.loads(e)["event"] for e in events] == [
        "started",
        "finished",
        "suite",
        "summary",
    ]


def test_jobs_from_many_threads(tmp_path: Path) -> None:
    tracker = Tracker(
        interval=0.001, events_path=tmp_path / "e.jsonl", out=io.StringIO()
    )
    tracker.start()
    tracker.queue("asm-compile", [(str(i), "") for i in range(800)])

    def work(first: int) -> None:
        for index in range(first, first + 100):
            with tracker.job("asm-compile", str(index)) as job:
                tracker.note_cache("s", index % 2 == 0)
                job.failed = index % 10 == 0

    threads = [threading.Thread(target=work, args=(i * 100,)) for i in range(8)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    tracker.close()
    phase = tracker.phases["asm-compile"]
    assert (phase.total, phase.done, phase.failed) == (800, 800, 80)
    assert not tracker.active
    assert sum(len(job.misses) for job in tracker.finished) == 400
    events = (tmp_path / "e.jsonl").read_text().splitlines()
    assert len(events) == 800 * 3 + 1
    assert all(json.loads(line) for line in events)


def test_the_timer_ticks_during_a_long_job() -> None:
    out = io.StringIO()
    tracker = Tracker(interval=0.01, out=out)
    tracker.start()
    with tracker.job("timing", "long"):
        deadline = time.monotonic() + 5
        while "phases=timing" not in out.getvalue():
            assert time.monotonic() < deadline
            time.sleep(0.01)
    tracker.close()


def test_busy_hook_marks_the_job_of_its_thread() -> None:
    tracker, clock, _out = _tracker()
    previous = cg_client.set_busy_hook(tracker.server_wait)
    try:
        assert cg_client._busy_hook is not None
        with tracker.job("asm-compile", "x", remote=True) as job:
            cg_client._busy_hook(True)
            assert job.waiting_since == clock.now
            clock.now += 5
            cg_client._busy_hook(False)
            assert job.waiting_since is None and job.waited == 5
        # Outside a job the hook does nothing.
        cg_client._busy_hook(True)
    finally:
        cg_client.set_busy_hook(previous)
    assert bench_status.LONG_JOB == 120


class Busy(BaseHTTPRequestHandler):
    """Answers 503 busy twice, then the compiled result."""

    answers = 0

    def do_POST(self) -> None:
        self.rfile.read(int(self.headers["Content-Length"]))
        Busy.answers += 1
        status, body = (
            (503, {"reason": "busy"}) if Busy.answers <= 2 else (200, {"ok": 1})
        )
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, format: str, *args: object) -> None:
        pass


def test_a_busy_server_makes_the_request_wait() -> None:
    server = ThreadingHTTPServer(("127.0.0.1", 0), Busy)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    calls: list[bool] = []
    previous = cg_client.set_busy_hook(calls.append)
    try:
        endpoint = f"http://127.0.0.1:{server.server_address[1]}"
        assert cg_client.request_json(endpoint, "/v1/compile", {}) == {"ok": 1}
    finally:
        cg_client.set_busy_hook(previous)
        server.shutdown()
    # One wait, however many retries, and its end.
    assert calls == [True, False]
