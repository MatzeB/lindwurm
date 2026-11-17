"""Progress of a bench.py run: its jobs by phase, a status block every
interval, a summary line per finished suite, the slowest actions at the
end, and the same as JSON lines for programs that follow a run.

A `Tracker` counts the jobs of each phase as they are queued, started and
finished; `job()` brackets one, in the thread that runs it:

    tracker = Tracker(300.0, work / "status.jsonl")
    tracker.start()
    tracker.queue("asm-compile", [("sqlite3/sqlite3.ll", "llpc")])
    with tracker.job("asm-compile", "sqlite3/sqlite3.ll", config="llpc") as job:
        if not compile_it():
            job.failed = True
    tracker.close()

The text goes to stderr, one item per line with a fixed field order and no
terminal codes, every line starting with its kind (`status`, `suite`,
`slowest`), so that grep finds it. The status block lists the phases with
work left or done since the last block, the jobs left by kind, the
failures, and every job longer than `LONG_JOB` seconds that is still
running or finished since the last block. A remote compile request that
waits for a busy server (HTTP 503, retried) says `waiting-for-server`
rather than `running`; cg_client reports the wait through its busy hook,
which `server_wait()` takes.

Events are JSON objects, one per line, flushed as they happen: `queued`,
`skipped` (a queued job that will not run, after a failure before it),
`started`, `waiting` (for the server), `finished`, `failed`, `suite` and,
last, `summary` with the slowest actions. Every event has the same keys.

With `quiet`, nothing is printed; the event file is still written.

The counts serve progress only: nothing here enters a cache key or a
result.
"""

from __future__ import annotations

import json
import re
import sys
import threading
import time
from collections.abc import Iterable, Iterator
from contextlib import contextmanager
from dataclasses import dataclass, field
from itertools import starmap
from pathlib import Path
from typing import IO

# Phases in pipeline order; the status block lists them in this order.
PHASES = (
    "pgo-train",
    "ir-compile",
    "asm-compile",
    "program-build",
    "link-check",
    "timing",
    "profiling",
)
# Which kind of job each phase's jobs are, for the remaining counts.
BUILD_PHASES = frozenset(PHASES[:5])
# The kinds of the slowest-action lists at the end, by phase: compilation
# (and linking), fresh timing, fresh profiling.
SLOWEST_KINDS = {
    "compile": ("ir-compile", "asm-compile", "program-build", "link-check"),
    "timing": ("timing",),
    "profiling": ("profiling",),
}
# The cache stage whose miss makes a timing or profiling job a fresh
# measurement rather than a reused one.
FRESH_STAGES = {
    "timing": ("perf",),
    "profiling": ("dynamorio.tar", "callgrind", "bolt.tar"),
}
SLOWEST_COUNT = 5
# A job taking longer is listed in the status block.
LONG_JOB = 120.0
DEFAULT_INTERVAL = 300.0


def parse_duration(text: str) -> float:
    """Seconds of `300`, `300s`, `5m` or `1h`; 0 is allowed."""
    match = re.fullmatch(r"\s*(\d+(?:\.\d+)?)\s*([smh]?)\s*", text)
    if match is None:
        raise ValueError(f"not a duration: {text!r} (300, 300s, 5m, 1h)")
    return float(match[1]) * {"": 1, "s": 1, "m": 60, "h": 3600}[match[2]]


def format_duration(seconds: float) -> str:
    """`42s`, `5m03s` or `1h02m05s`."""
    total = max(0, round(seconds))
    hours, rest = divmod(total, 3600)
    minutes, secs = divmod(rest, 60)
    if hours:
        return f"{hours}h{minutes:02d}m{secs:02d}s"
    if minutes:
        return f"{minutes}m{secs:02d}s"
    return f"{secs}s"


@dataclass(slots=True, eq=False)
class Job:
    """One job; compared by identity."""

    phase: str
    name: str
    config: str
    suite: str
    remote: bool
    start: float
    end: float | None = None
    failed: bool = False
    # When the current wait for a busy server began, and the waits before.
    waiting_since: float | None = None
    waited: float = 0.0
    hits: int = 0
    misses: list[str] = field(default_factory=list)

    def seconds(self, now: float) -> float:
        return (self.end if self.end is not None else now) - self.start

    def remote_wait(self, now: float) -> float:
        current = now - self.waiting_since if self.waiting_since is not None else 0
        return self.waited + current

    def cache_hit(self) -> bool | None:
        """Whether the cache had everything the job used; None if it used
        none."""
        if self.misses:
            return False
        return True if self.hits else None

    def fresh(self) -> bool:
        """Whether a timing or profiling job measured anew."""
        stages = FRESH_STAGES.get(self.phase)
        return stages is None or any(stage in self.misses for stage in stages)


@dataclass(slots=True)
class Phase:
    total: int = 0
    done: int = 0
    failed: int = 0
    since_last: int = 0
    first_start: float | None = None


@dataclass(slots=True)
class Suite:
    workloads: set[str] = field(default_factory=set)
    done: set[str] = field(default_factory=set)
    units: int = 0
    failures: int = 0
    reported: bool = False


@dataclass(slots=True)
class Tracker:
    """Thread-safe progress of one run; see the module docstring."""

    interval: float = DEFAULT_INTERVAL
    events_path: Path | None = None
    out: IO[str] = field(default_factory=lambda: sys.stderr)
    # No text at all (bench.py -q); the event file is still written.
    quiet: bool = False
    clock: object = time.monotonic
    started: float = 0.0
    last_status: float = 0.0
    phases: dict[str, Phase] = field(default_factory=dict)
    active: set[Job] = field(default_factory=set)
    finished: list[Job] = field(default_factory=list)
    long_since_last: list[Job] = field(default_factory=list)
    suites: dict[str, Suite] = field(default_factory=dict)
    workload_suite: dict[str, str] = field(default_factory=dict)
    lock: threading.Lock = field(default_factory=threading.Lock)
    current: threading.local = field(default_factory=threading.local)
    stop: threading.Event = field(default_factory=threading.Event)
    timer: threading.Thread | None = None
    events: IO[str] | None = None
    closed: bool = False

    def now(self) -> float:
        return self.clock()  # ty: ignore[call-non-callable]

    def start(self) -> None:
        """Open the event file, say where it is, and start the timer."""
        self.started = self.last_status = self.now()
        if self.events_path is not None:
            self.events_path.parent.mkdir(parents=True, exist_ok=True)
            self.events = self.events_path.open("w", encoding="utf-8")
            self.print([f"status events: {self.events_path}"])
        if self.interval > 0:
            self.timer = threading.Thread(
                target=_tick, args=(self,), name="bench-status", daemon=True
            )
            self.timer.start()

    def close(self) -> None:
        """Stop the timer, print the final status with the slowest actions
        and write the summary event."""
        if self.closed:
            return
        self.closed = True
        self.stop.set()
        if self.timer is not None:
            self.timer.join()
        with self.lock:
            lines = self._status_lines(final=True)
            slowest = self._slowest()
            lines += list(starmap(_slowest_line, slowest))
            self._event(
                "summary",
                slowest=[
                    {
                        "kind": kind,
                        "rank": rank,
                        "phase": job.phase,
                        "name": job.name,
                        "config": job.config,
                        "seconds": round(job.seconds(job.start), 3),
                    }
                    for kind, rank, job in slowest
                ],
            )
            if self.events is not None:
                self.events.close()
                self.events = None
        self.print(lines)

    def print(self, lines: list[str]) -> None:
        if lines and not self.quiet:
            self.out.write("".join(line + "\n" for line in lines))
            self.out.flush()

    def queue(self, phase: str, jobs: Iterable[tuple[str, str]]) -> None:
        """Expect the jobs `(name, config)` of `phase`."""
        with self.lock:
            state = self.phases.setdefault(phase, Phase())
            for name, config in jobs:
                state.total += 1
                self._event("queued", phase=phase, name=name, config=config)

    def skip(self, phase: str, name: str, config: str = "") -> None:
        """A queued job that will not run."""
        with self.lock:
            state = self.phases.setdefault(phase, Phase())
            state.total = max(state.done, state.total - 1)
            self._event("skipped", phase=phase, name=name, config=config)

    @contextmanager
    def job(
        self,
        phase: str,
        name: str,
        *,
        config: str = "",
        suite: str = "",
        remote: bool = False,
    ) -> Iterator[Job]:
        """Bracket one job in this thread; an exception or `job.failed`
        makes it a failure."""
        job = Job(phase, name, config, suite, remote, self.now())
        with self.lock:
            state = self.phases.setdefault(phase, Phase())
            if state.first_start is None:
                state.first_start = job.start
            self.active.add(job)
            self._event("started", job=job)
        outer = getattr(self.current, "job", None)
        self.current.job = job
        try:
            yield job
        except BaseException:
            job.failed = True
            raise
        finally:
            self.current.job = outer
            self._finish(job)

    def _finish(self, job: Job) -> None:
        with self.lock:
            job.end = self.now()
            if job.waiting_since is not None:
                job.waited += job.end - job.waiting_since
                job.waiting_since = None
            self.active.discard(job)
            self.finished.append(job)
            state = self.phases[job.phase]
            state.done += 1
            state.since_last += 1
            state.total = max(state.total, state.done)
            if job.failed:
                state.failed += 1
            if job.seconds(job.end) > LONG_JOB:
                self.long_since_last.append(job)
            self._event("failed" if job.failed else "finished", job=job)

    def note_cache(self, stage: str, hit: bool) -> None:
        """A cache use in this thread, by its job."""
        job = getattr(self.current, "job", None)
        if job is None:
            return
        with self.lock:
            if hit:
                job.hits += 1
            else:
                job.misses.append(stage)

    def server_wait(self, waiting: bool) -> None:
        """cg_client's busy hook: this thread's request waits for a busy
        server, or no longer does."""
        job = getattr(self.current, "job", None)
        if job is None:
            return
        with self.lock:
            now = self.now()
            if waiting and job.waiting_since is None:
                job.waiting_since = now
                self._event("waiting", job=job)
            elif not waiting and job.waiting_since is not None:
                job.waited += now - job.waiting_since
                job.waiting_since = None

    def add_workloads(self, suite: str, names: Iterable[str]) -> None:
        with self.lock:
            state = self.suites.setdefault(suite, Suite())
            for name in names:
                state.workloads.add(name)
                self.workload_suite[name] = suite

    def add_units(self, workload: str, units: int) -> None:
        with self.lock:
            suite = self.workload_suite.get(workload)
            if suite is not None:
                self.suites[suite].units += units

    def workload_done(self, workload: str, failures: int) -> None:
        """Nothing more runs for `workload`; the last of its suite prints
        the suite's summary line."""
        line = None
        with self.lock:
            name = self.workload_suite.get(workload)
            if name is None:
                return
            suite = self.suites[name]
            suite.done.add(workload)
            suite.failures += failures
            if suite.done >= suite.workloads and not suite.reported:
                suite.reported = True
                line = self._suite_line(name, suite)
        if line is not None:
            self.print([line])

    def _suite_line(self, name: str, suite: Suite) -> str:
        jobs = [job for job in self.finished if job.suite == name]
        hits = sum(job.hits for job in jobs)
        misses = sum(len(job.misses) for job in jobs)
        begin = min((job.start for job in jobs), default=self.started)
        wall = self.now() - begin
        self._event(
            "suite",
            name=name,
            seconds=round(wall, 3),
            workloads=len(suite.workloads),
            units=suite.units,
            cache_hits=hits,
            cache_misses=misses,
            failures=suite.failures,
        )
        return (
            f"suite name={name} workloads={len(suite.workloads)} "
            f"units={suite.units} cache_hits={hits} cache_misses={misses} "
            f"failures={suite.failures} wall={format_duration(wall)}"
        )

    def status(self) -> None:
        """Print a status block (the timer's tick)."""
        with self.lock:
            lines = self._status_lines(final=False)
        self.print(lines)

    def _status_lines(self, *, final: bool) -> list[str]:
        """The status block; it starts counting what finishes anew."""
        now = self.now()
        since = max(now - self.last_status, 1e-9)
        current = [p for p in PHASES if any(j.phase == p for j in self.active)]
        lines = [
            f"status{' final' if final else ''} "
            f"elapsed={format_duration(now - self.started)} "
            f"phases={','.join(current) or '-'}"
        ]
        remaining = {"build": 0, "profile": 0, "timing": 0}
        failures = 0
        for name in PHASES:
            state = self.phases.get(name)
            if state is None or state.total == 0:
                continue
            left = state.total - state.done
            failures += state.failed
            kind = (
                "build"
                if name in BUILD_PHASES
                else "profile"
                if name == "profiling"
                else "timing"
            )
            remaining[kind] += left
            if not final and left == 0 and state.since_last == 0:
                continue
            line = (
                f"status phase={name} done={state.done}/{state.total} "
                f"failed={state.failed} since_last={state.since_last}"
            )
            if not final and state.first_start is not None:
                line += f" rate={state.since_last * 60 / since:.1f}/min"
                if left and state.done and state.first_start is not None:
                    per_job = (now - state.first_start) / state.done
                    line += f" eta={format_duration(left * per_job)}"
            lines.append(line)
            state.since_last = 0
        lines.append(
            f"status remaining build={remaining['build']} "
            f"profile={remaining['profile']} timing={remaining['timing']} "
            f"failures={failures}"
        )
        long_jobs = [*self.long_since_last]
        long_jobs += sorted(
            (job for job in self.active if job.seconds(now) > LONG_JOB),
            key=lambda job: job.start,
        )
        lines += [_job_line(job, now) for job in long_jobs]
        self.long_since_last = []
        self.last_status = now
        return lines

    def _slowest(self) -> list[tuple[str, int, Job]]:
        """The `SLOWEST_COUNT` slowest finished actions of each kind; timing
        and profiling only where they measured anew."""
        result = []
        for kind, phases in SLOWEST_KINDS.items():
            jobs = [j for j in self.finished if j.phase in phases and j.fresh()]
            jobs.sort(key=lambda job: -job.seconds(job.start))
            result += [
                (kind, rank, job)
                for rank, job in enumerate(jobs[:SLOWEST_COUNT], start=1)
            ]
        return result

    def _event(self, event: str, *, job: Job | None = None, **fields: object) -> None:
        """One line of the event file; under the lock. A job that ends after
        `close()` writes none."""
        if self.events is None or self.events.closed:
            return
        now = self.now()
        record: dict[str, object] = {
            "time": round(time.time(), 3),
            "elapsed": round(now - self.started, 3),
            "event": event,
            "phase": None,
            "name": None,
            "config": None,
            "suite": None,
            "seconds": None,
            "cache_hit": None,
            "remote": None,
            "remote_wait": None,
        }
        if job is not None:
            record.update(
                phase=job.phase,
                name=job.name,
                config=job.config,
                suite=job.suite,
                remote=job.remote,
                remote_wait=round(job.remote_wait(now), 3),
            )
            if job.end is not None:
                record["seconds"] = round(job.seconds(now), 3)
                record["cache_hit"] = job.cache_hit()
        record.update(fields)
        self.events.write(json.dumps(record) + "\n")
        self.events.flush()


def _job_line(job: Job, now: float) -> str:
    if job.end is not None:
        state = "failed" if job.failed else "finished"
    elif job.waiting_since is not None:
        state = "waiting-for-server"
    else:
        state = "running"
    return (
        f"status job phase={job.phase} config={job.config or '-'} "
        f"state={state} elapsed={format_duration(job.seconds(now))} "
        f"remote={'yes' if job.remote else 'no'} name={job.name}"
    )


def _slowest_line(kind: str, rank: int, job: Job) -> str:
    return (
        f"slowest kind={kind} rank={rank} phase={job.phase} "
        f"config={job.config or '-'} seconds={job.seconds(job.start):.1f} "
        f"name={job.name}"
    )


def _tick(tracker: Tracker) -> None:
    """The timer thread: a status block every interval until closed."""
    while not tracker.stop.wait(tracker.interval):
        tracker.status()
