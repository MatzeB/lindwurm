#!/usr/bin/env python3
"""Serve a frozen compiler snapshot with N compilation slots.

Each compilation runs cg_test.py in a fresh subprocess. The content manifest
is shared with bench.py; requests must match it before a compiler is started.
The service defaults to loopback; see doc/compilation_server.md.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import signal
import socket
import socketserver
import subprocess
import sys
import tempfile
import threading
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from types import FrameType
from typing import Any

from scripts.compiler_identity import checked_run, compiler_files, digest, file_hash

# Options that can perform actions other than compilation are intentionally absent.
VALUE_OPTIONS = frozenset(
    (
        "--object-format",
        "--function",
        "--scheduler",
        "--regalloc-experiment",
        "--disambiguation",
        "--early-tail-duplication",
        "--tail-duplication",
        "--early-tail-duplication-frame-frequency",
        "--no-place-fold",
        "--rewrite-limit",
        "-unique-section-names",
    )
)
BOOL_OPTIONS = frozenset(
    (
        "--check-regalloc",
        "--check-rewrites",
        "--rewrite-statistics",
        "--register-pressure",
        "--serial-state",
        "--no-select-diamonds",
        "--no-cmov-conversion",
        "--enable-tlsdesc",
        "--regalloc-cost",
        "--no-flag-reuse",
        "--emit-cost",
        "-function-sections",
        "-data-sections",
    )
)
TOGGLE_OPTIONS = frozenset(
    (
        "x86-isel-am-protect",
        "x86-isel-am-latency-folds",
        "loop-latency-order",
        "x86-stack-argument-homes",
        "carry-loop-invariants",
        "stack-coloring",
        "constant-load-state",
        "pure-call-state",
        "safe-div-state",
        "fixed-alloca-state",
        "transparent-intrinsics",
        "llvm-intrinsic-attributes",
        "parallel-read-calls",
        "fp80-stack-regions",
        "demand-placement",
        "merge-equal-arguments",
        "reassociate",
        "reassociate-lengthen",
        "carried-readers-unreached",
    )
)
MAX_REQUEST = 128 * 1024 * 1024


def validate_args(args: list[str]) -> None:
    index = 0
    toggles = {prefix + name for name in TOGGLE_OPTIONS for prefix in ("--", "--no-")}
    while index < len(args):
        option, separator, _value = args[index].partition("=")
        if option in VALUE_OPTIONS:
            if not separator:
                index += 1
                if index >= len(args) or args[index].startswith("--"):
                    raise ValueError(f"missing value for {option}")
        elif option not in BOOL_OPTIONS | toggles or separator:
            raise ValueError(f"unsupported compilation option: {args[index]}")
        index += 1


class CompilationServer(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(
        self,
        address: tuple[str, int],
        root: Path,
        identity: dict[str, object],
        commit: str,
        jobs: int,
        timeout: float,
    ) -> None:
        self.root = root
        self.identity = identity
        self.commit = commit
        self.slots = threading.BoundedSemaphore(jobs)
        self.jobs = jobs
        self.timeout = timeout
        super().__init__(address, CompilationHandler)


class JSONHandler(BaseHTTPRequestHandler):
    def address_string(self) -> str:
        return self.client_address[0] if self.client_address else "local"

    def read_request(self) -> dict[str, Any]:
        length = int(self.headers.get("Content-Length", "0"))
        if not 0 < length <= MAX_REQUEST:
            raise ValueError("invalid request size")
        request = json.loads(self.rfile.read(length))
        if not isinstance(request, dict):
            raise ValueError("expected a JSON object")
        return request

    def reply(
        self, status: HTTPStatus, data: object, retry_after: int | None = None
    ) -> None:
        body = json.dumps(data).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        if retry_after is not None:
            self.send_header("Retry-After", str(retry_after))
        self.end_headers()
        self.wfile.write(body)


class CompilationHandler(JSONHandler):
    server: CompilationServer

    def do_GET(self) -> None:
        if self.path != "/v1/info":
            self.reply(HTTPStatus.NOT_FOUND, {"error": "unknown endpoint"})
            return
        self.reply_info()

    def reply_info(self) -> None:
        self.reply(
            HTTPStatus.OK,
            {
                "identity": self.server.identity,
                "commit": self.server.commit,
                "jobs": self.server.jobs,
            },
        )

    def do_POST(self) -> None:
        if self.path not in ("/v1/compile", "/v1/ensure"):
            self.reply(HTTPStatus.NOT_FOUND, {"error": "unknown endpoint"})
            return
        try:
            request = self.read_request()
            expected = request.get("source_sha256")
            actual = self.server.identity["source_sha256"]
            if expected != actual:
                self.reply(
                    HTTPStatus.CONFLICT,
                    {
                        "error": "compiler revision mismatch",
                        "expected": expected,
                        "actual": actual,
                    },
                )
                return
            if self.path == "/v1/ensure":
                self.reply_info()
                return
            llvm_ir, args = request.get("llvm_ir"), request.get("args", [])
            if (
                not isinstance(llvm_ir, str)
                or not isinstance(args, list)
                or not all(isinstance(arg, str) for arg in args)
            ):
                raise ValueError("expected llvm_ir text and an array of string args")
            validate_args(args)
            # LLVM files do not need the MIR driver's embedded option headers.
            if any(
                line.lstrip().startswith("// RUN:") for line in llvm_ir.splitlines()
            ):
                raise ValueError("embedded driver options are not supported")
        except (ValueError, UnicodeError) as error:
            self.reply(HTTPStatus.BAD_REQUEST, {"error": str(error)})
            return
        # No unbounded job queue: callers can retry when capacity is available.
        if not self.server.slots.acquire(blocking=False):
            self.reply(
                HTTPStatus.SERVICE_UNAVAILABLE,
                {"error": "all compilation slots are busy"},
            )
            return
        try:
            with tempfile.TemporaryDirectory(prefix="llpc-job-") as directory:
                source = Path(directory) / "input.ll"
                source.write_text(llvm_ir, encoding="utf-8", errors="surrogateescape")
                result = subprocess.run(
                    [sys.executable, "cg_test.py", *args, str(source)],
                    cwd=self.server.root,
                    capture_output=True,
                    timeout=self.server.timeout,
                )
            status, data = (
                HTTPStatus.OK,
                {
                    "source_sha256": actual,
                    "returncode": result.returncode,
                    "stdout": result.stdout.decode("utf-8", errors="surrogateescape"),
                    "stderr": result.stderr.decode("utf-8", errors="surrogateescape"),
                },
            )
        except subprocess.TimeoutExpired:
            status, data = (
                HTTPStatus.GATEWAY_TIMEOUT,
                {"error": "compilation timed out"},
            )
        except OSError as error:
            status, data = HTTPStatus.INTERNAL_SERVER_ERROR, {"error": str(error)}
        finally:
            self.server.slots.release()
        # Reply once the slot is free: a client sends its next job when the
        # reply arrives and must not be told that all slots are busy.
        self.reply(status, data)


class UnixCompilationServer(CompilationServer):
    address_family = socket.AF_UNIX

    def __init__(
        self,
        path: Path,
        root: Path,
        identity: dict[str, object],
        commit: str,
        jobs: int,
        timeout: float,
    ) -> None:
        self.socket_path = path
        self.unix_bound = False
        super().__init__(str(path), root, identity, commit, jobs, timeout)  # ty: ignore[invalid-argument-type]

    def server_bind(self) -> None:
        socketserver.TCPServer.server_bind(self)
        self.unix_bound = True
        self.server_name = "localhost"
        self.server_port = 0

    def server_close(self) -> None:
        super().server_close()
        if self.unix_bound:
            self.socket_path.unlink(missing_ok=True)


def interrupt_server(_signum: int, _frame: FrameType | None) -> None:
    raise KeyboardInterrupt


def snapshot(root: Path, destination: Path) -> tuple[dict[str, object], str]:
    files = compiler_files(root, dirty=True)
    for name, expected in files.items():
        target = destination / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(root / name, target)
        if file_hash(target) != expected:
            raise RuntimeError("compiler changed while taking server snapshot; restart")
    if compiler_files(root, dirty=True) != files:
        raise RuntimeError("compiler changed while taking server snapshot; restart")
    python = Path(sys.executable).resolve()
    identity: dict[str, object] = {
        "source_sha256": digest(sorted(files.items())),
        "python": {
            "binary_sha256": file_hash(python),
            "prefix": str(python.parent.parent),
            "version": subprocess.check_output(
                [sys.executable, "--version"], text=True
            ).strip(),
        },
        "environment": {
            name: value
            for name, value in os.environ.items()
            if name.startswith("PYTHON")
        },
    }
    return identity, checked_run(["git", "rev-parse", "HEAD"], root)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--host",
        default="127.0.0.1",
        help="bind address (default: 127.0.0.1; use 0.0.0.0 for all IPv4 interfaces)",
    )
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument(
        "--socket", type=Path, help="listen on a Unix socket instead of TCP"
    )
    parser.add_argument(
        "--root",
        type=Path,
        default=Path(__file__).resolve().parent,
        help="compiler checkout to snapshot",
    )
    parser.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 1)
    parser.add_argument("--timeout", type=float, default=1800)
    args = parser.parse_args()
    if args.jobs < 1 or args.timeout <= 0:
        parser.error("jobs and timeout must be positive")
    signal.signal(signal.SIGTERM, interrupt_server)
    with tempfile.TemporaryDirectory(prefix="llpc-server-") as directory:
        root = Path(directory)
        identity, commit = snapshot(args.root.resolve(), root)
        server = (
            UnixCompilationServer(
                args.socket.resolve(), root, identity, commit, args.jobs, args.timeout
            )
            if args.socket
            else CompilationServer(
                (args.host, args.port), root, identity, commit, args.jobs, args.timeout
            )
        )
        endpoint = (
            f"unix://{args.socket.resolve()}"
            if args.socket
            else f"http://{server.server_address[0]}:{server.server_port}"
        )
        with server:
            print(
                f"llpc server: {endpoint} jobs={args.jobs} "
                f"commit={commit} source_sha256={identity['source_sha256']}",
                flush=True,
            )
            try:
                server.serve_forever()
            except KeyboardInterrupt:
                pass


if __name__ == "__main__":
    main()
