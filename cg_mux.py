#!/usr/bin/env python3
"""Multiplex compilation across pristine Git revisions and local Unix sockets.

At most --revisions child servers share --jobs compilation slots. Empty slots
fill immediately; replacement evicts an idle LRU revision at most once per
--replacement-interval seconds. No pinning or permanent retirement blacklist is
used. Admission rejections are explicit and may trigger client local fallback.
"""

from __future__ import annotations

import argparse
import math
import os
import signal
import subprocess
import sys
import tempfile
import threading
import time
from collections.abc import Iterator
from contextlib import contextmanager
from http import HTTPStatus
from http.server import ThreadingHTTPServer
from pathlib import Path
from typing import Any

from cg_client import ServerError, request_json
from cg_revision import ROOT, RevisionProcess, resolve_revision, start_revision
from cg_server import JSONHandler, interrupt_server, validate_args


class RejectionError(Exception):
    def __init__(self, reason: str, retry_after: int = 1) -> None:
        self.reason = reason
        self.retry_after = retry_after
        super().__init__(reason)


class RevisionPool:
    def __init__(
        self,
        repository: Path,
        directory: Path,
        *,
        jobs: int,
        capacity: int = 5,
        replacement_interval: float = 300,
        startup_timeout: float = 600,
        compile_timeout: float = 1800,
    ) -> None:
        self.repository = repository
        self.directory = directory
        self.jobs = jobs
        self.capacity = capacity
        self.replacement_interval = replacement_interval
        self.startup_timeout = startup_timeout
        self.compile_timeout = compile_timeout
        self.children: dict[str, RevisionProcess] = {}
        self.lock = threading.Lock()
        self.admission = threading.Lock()
        self.last_replacement = -math.inf
        self.sequence = 0
        self.running = 0
        self.starting: str | None = None

    def start(self, revision: str) -> RevisionProcess:
        self.sequence += 1
        return start_revision(
            self.repository,
            revision,
            self.directory / f"r{self.sequence}",
            jobs=self.jobs,
            startup_timeout=self.startup_timeout,
            compile_timeout=self.compile_timeout,
        )

    def acquire(self, revision: str) -> RevisionProcess:
        with self.lock:
            if child := self.children.get(revision):
                child.active += 1
                child.last_request = time.monotonic()
                return child
        if not self.admission.acquire(blocking=False):
            raise RejectionError("revision_starting")
        try:
            with self.lock:
                if child := self.children.get(revision):
                    child.active += 1
                    child.last_request = time.monotonic()
                    return child
                victim = None
                if len(self.children) >= self.capacity:
                    remaining = self.replacement_interval - (
                        time.monotonic() - self.last_replacement
                    )
                    if remaining > 0:
                        raise RejectionError("revision_cooldown", math.ceil(remaining))
                    idle = [
                        entry for entry in self.children.values() if entry.active == 0
                    ]
                    if not idle:
                        raise RejectionError("revision_all_busy")
                    victim = min(idle, key=lambda entry: entry.last_request)
                    del self.children[victim.revision]
                    self.last_replacement = time.monotonic()
            if victim is not None:
                victim.retire()
            with self.lock:
                self.starting = revision
            child = self.start(revision)
            with self.lock:
                child.active = 1
                child.last_request = time.monotonic()
                self.children[revision] = child
            return child
        finally:
            with self.lock:
                self.starting = None
            self.admission.release()

    @contextmanager
    def lease(
        self, revision: str, expected: str, *, job: bool = False
    ) -> Iterator[RevisionProcess]:
        child = self.acquire(revision)
        try:
            if child.info["identity"]["source_sha256"] != expected:
                raise ServerError(
                    409,
                    {
                        "error": "compiler revision mismatch",
                        "expected": expected,
                        "actual": child.info["identity"]["source_sha256"],
                    },
                )
            with self.lock:
                child.compiling += int(job)
            try:
                yield child
            finally:
                with self.lock:
                    child.compiling -= int(job)
        finally:
            with self.lock:
                child.active -= 1

    def status(self) -> list[str]:
        with self.lock:
            lines = [
                f"jobs {self.running}/{self.jobs} | "
                f"revisions {len(self.children)}/{self.capacity} | "
                "queued 0 (no server queue)"
            ]
            lines.extend(
                f"  {child.revision[:12]}  jobs {child.compiling}  ready"
                for child in self.children.values()
            )
            if self.starting is not None:
                lines.append(f"  {self.starting[:12]}  jobs 0  starting")
            return lines

    def close(self) -> None:
        # The HTTP server joins its request threads before the pool is closed.
        for child in self.children.values():
            child.retire()
        self.children.clear()


class MultiplexerServer(ThreadingHTTPServer):
    daemon_threads = False

    def __init__(self, address: tuple[str, int], pool: RevisionPool) -> None:
        self.pool = pool
        self.slots = threading.BoundedSemaphore(pool.jobs)
        super().__init__(address, MultiplexerHandler)


class MultiplexerHandler(JSONHandler):
    server: MultiplexerServer

    def log_message(self, format: str, *args: object) -> None:
        # The status display owns terminal output; request errors are HTTP responses.
        pass

    def do_GET(self) -> None:  # noqa: N802 -- HTTP handler API
        if self.path != "/v1/info":
            self.reply(HTTPStatus.NOT_FOUND, {"error": "unknown endpoint"})
            return
        pool = self.server.pool
        with pool.lock:
            resident = list(pool.children)
        self.reply(
            HTTPStatus.OK,
            {
                "multiplexer": True,
                "jobs": pool.jobs,
                "capacity": pool.capacity,
                "revisions": resident,
            },
        )

    def do_POST(self) -> None:  # noqa: N802 -- HTTP handler API
        if self.path not in ("/v1/ensure", "/v1/compile"):
            self.reply(HTTPStatus.NOT_FOUND, {"error": "unknown endpoint"})
            return
        try:
            request = self.read_request()
            revision, expected = request.get("revision"), request.get("source_sha256")
            if request.get("pristine") is not True:
                self.reply(
                    HTTPStatus.CONFLICT,
                    {"error": "multiplexer requires a pristine revision"},
                )
                return
            if not isinstance(revision, str) or not isinstance(expected, str):
                raise ValueError("revision and source_sha256 are required strings")
            if len(expected) != 64 or any(
                c not in "0123456789abcdef" for c in expected
            ):
                raise ValueError("source_sha256 must be a SHA-256 content hash")
            revision = resolve_revision(self.server.pool.repository, revision)
            if self.path == "/v1/compile":
                if not isinstance(request.get("llvm_ir"), str):
                    raise ValueError("llvm_ir must be a string")
                args = request.get("args", [])
                if not isinstance(args, list) or not all(
                    isinstance(arg, str) for arg in args
                ):
                    raise ValueError("args must be an array of strings")
                validate_args(args)
                if not self.server.slots.acquire(blocking=False):
                    self.reply(
                        HTTPStatus.SERVICE_UNAVAILABLE,
                        {
                            "error": "all compilation slots are busy",
                            "reason": "compile_busy",
                        },
                        1,
                    )
                    return
                with self.server.pool.lock:
                    self.server.pool.running += 1
                try:
                    result = self.forward_compile(request, revision, expected)
                finally:
                    with self.server.pool.lock:
                        self.server.pool.running -= 1
                    self.server.slots.release()
                # Reply once the slot and the lease are free: a client sends
                # its next job when the reply arrives and must not find them
                # still held (503 busy, or a revision that looks in use).
                self.reply(HTTPStatus.OK, result)
            else:
                with self.server.pool.lease(revision, expected) as child:
                    info = child.info
                self.reply(HTTPStatus.OK, info)
        except RejectionError as error:
            self.reply(
                HTTPStatus.SERVICE_UNAVAILABLE,
                {"error": "revision admission rejected", "reason": error.reason},
                error.retry_after,
            )
        except ServerError as error:
            self.reply(HTTPStatus(error.status), error.data)
        except (ValueError, subprocess.CalledProcessError) as error:
            self.reply(HTTPStatus.BAD_REQUEST, {"error": str(error)})
        except (RuntimeError, OSError) as error:
            self.reply(HTTPStatus.INTERNAL_SERVER_ERROR, {"error": str(error)})

    def forward_compile(
        self, request: dict[str, Any], revision: str, expected: str
    ) -> dict[str, Any]:
        with self.server.pool.lease(revision, expected, job=True) as child:
            return request_json(
                child.endpoint,
                "/v1/compile",
                request,
                timeout=self.server.pool.compile_timeout + 30,
            )


class StatusDisplay:
    """Refresh terminal rows; redirected output receives changes as plain text."""

    def __init__(self, pool: RevisionPool) -> None:
        self.pool = pool
        self.stop_event = threading.Event()
        self.thread = threading.Thread(target=self.run, name="revision-status")
        self.previous: list[str] = []
        self.terminal = sys.stdout.isatty()

    def render(self) -> None:
        lines = self.pool.status()
        if lines == self.previous:
            return
        if self.terminal and self.previous:
            sys.stdout.write(f"\x1b[{len(self.previous)}F\x1b[J")
        sys.stdout.write("\n".join(lines) + "\n")
        sys.stdout.flush()
        self.previous = lines

    def run(self) -> None:
        self.render()
        while not self.stop_event.wait(0.1):
            self.render()

    def start(self) -> None:
        self.thread.start()

    def close(self) -> None:
        self.stop_event.set()
        self.thread.join()
        self.render()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repository", type=Path, default=ROOT)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 1)
    parser.add_argument("--revisions", type=int, default=5)
    parser.add_argument("--replacement-interval", type=float, default=300)
    parser.add_argument("--startup-timeout", type=float, default=600)
    parser.add_argument("--timeout", type=float, default=1800)
    parser.add_argument(
        "--no-status", action="store_true", help="disable the live revision/job display"
    )
    args = parser.parse_args()
    if (
        min(args.jobs, args.revisions) < 1
        or min(args.startup_timeout, args.timeout) <= 0
        or args.replacement_interval < 0
    ):
        parser.error(
            "jobs, revisions and timeouts must be positive; "
            "interval must be nonnegative"
        )
    signal.signal(signal.SIGTERM, interrupt_server)
    # Keep socket paths short, including on macOS (104-byte sockaddr_un paths).
    with tempfile.TemporaryDirectory(prefix="llpc-mux-", dir="/tmp") as directory:
        pool = RevisionPool(
            args.repository.resolve(),
            Path(directory),
            jobs=args.jobs,
            capacity=args.revisions,
            replacement_interval=args.replacement_interval,
            startup_timeout=args.startup_timeout,
            compile_timeout=args.timeout,
        )
        try:
            with MultiplexerServer((args.host, args.port), pool) as server:
                print(
                    f"llpc multiplexer: http://{server.server_address[0]}:"
                    f"{server.server_port} "
                    f"jobs={args.jobs} revisions={args.revisions}",
                    flush=True,
                )
                display = None if args.no_status else StatusDisplay(pool)
                if display is not None:
                    display.start()
                try:
                    server.serve_forever()
                except KeyboardInterrupt:
                    pass
                finally:
                    if display is not None:
                        display.close()
        finally:
            pool.close()


if __name__ == "__main__":
    main()
