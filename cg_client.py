#!/usr/bin/env python3
"""Client for cg_server.py; LLPC_SERVER selects the HTTP endpoint.

Every request names the expected compiler content hash. Transport errors and
identity mismatches fail explicitly. Local fallback on admission rejection is opt-in.
"""

from __future__ import annotations

import argparse
import http.client
import json
import os
import socket
import subprocess
import sys
import time
from collections.abc import Callable
from pathlib import Path
from subprocess import CompletedProcess
from typing import Any
from urllib.parse import urlsplit

from scripts.compiler_identity import checked_run, checkout_dirty, compiler_source_hash


class ServerError(RuntimeError):
    def __init__(self, status: int, data: dict[str, Any]) -> None:
        self.status = status
        self.data = data
        super().__init__(f"compilation server: HTTP {status}: {json.dumps(data)}")


class AdmissionRejectedError(ServerError):
    """A revision cannot currently be admitted; callers may compile locally."""


class UnixHTTPConnection(http.client.HTTPConnection):
    def __init__(self, path: str, timeout: float) -> None:
        super().__init__("localhost", timeout=timeout)
        self.path = path

    def connect(self) -> None:
        connection = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try:
            connection.settimeout(self.timeout)
            connection.connect(self.path)
        except BaseException:
            connection.close()
            raise
        self.sock = connection


# Called in the requesting thread with True when a request starts waiting
# for a busy server (HTTP 503, retried) and with False when that wait ends,
# however the request then ends. bench.py's progress status sets it.
BusyHook = Callable[[bool], None]
_busy_hook: BusyHook | None = None


def set_busy_hook(hook: BusyHook | None) -> BusyHook | None:
    """Install `hook` (None removes it) and return the one it replaces."""
    global _busy_hook
    previous, _busy_hook = _busy_hook, hook
    return previous


def request_json(
    endpoint: str, path: str, payload: object = None, *, timeout: float = 1800
) -> dict[str, Any]:
    hook = _busy_hook
    if hook is None:
        return _request_json(endpoint, path, payload, timeout, None)
    waiting: list[bool] = []
    try:
        return _request_json(endpoint, path, payload, timeout, (hook, waiting))
    finally:
        if waiting:
            hook(False)


def _request_json(
    endpoint: str,
    path: str,
    payload: object,
    timeout: float,
    busy: tuple[BusyHook, list[bool]] | None,
) -> dict[str, Any]:
    """`request_json()`; `busy` is the hook and a list that gets an entry
    once the request waits for a busy server."""
    url = urlsplit(endpoint)
    if url.scheme not in ("http", "https", "unix"):
        raise RuntimeError("compilation server URL must use http, https or unix")
    data = None if payload is None else json.dumps(payload).encode()
    deadline = time.monotonic() + timeout
    while True:
        remaining = max(0.001, deadline - time.monotonic())
        if url.scheme == "unix":
            connection = UnixHTTPConnection(url.path, remaining)
        else:
            cls = (
                http.client.HTTPSConnection
                if url.scheme == "https"
                else http.client.HTTPConnection
            )
            connection = cls(url.netloc, timeout=remaining)
        try:
            connection.request(
                "GET" if data is None else "POST",
                path,
                body=data,
                headers={"Content-Type": "application/json"},
            )
            response = connection.getresponse()
            status = response.status
            result = json.load(response)
        except (OSError, http.client.HTTPException, ValueError) as error:
            raise RuntimeError(f"compilation server: {error}") from error
        finally:
            connection.close()
        if not isinstance(result, dict):
            raise RuntimeError("compilation server returned an invalid response")
        if 200 <= status < 300:
            return result
        if status == 503 and result.get("reason", "").startswith("revision_"):
            raise AdmissionRejectedError(status, result)
        remaining = deadline - time.monotonic()
        if status == 503 and remaining > 0:
            if busy is not None and not busy[1]:
                busy[1].append(True)
                busy[0](True)
            time.sleep(min(0.25, remaining))
            if time.monotonic() < deadline:
                continue
        raise ServerError(status, result)


def server_info(
    endpoint: str,
    expected: str,
    *,
    root: Path | None = None,
    revision: str | None = None,
    pristine: bool | None = None,
) -> dict[str, Any]:
    info = request_json(endpoint, "/v1/info", timeout=30)
    if info.get("multiplexer"):
        root = root or Path(__file__).resolve().parent
        info = request_json(
            endpoint,
            "/v1/ensure",
            {
                "source_sha256": expected,
                "revision": revision or checked_run(["git", "rev-parse", "HEAD"], root),
                "pristine": not checkout_dirty(root) if pristine is None else pristine,
            },
        )
    identity = info["identity"]
    if identity["source_sha256"] != expected:
        raise RuntimeError(
            f"compiler revision mismatch: expected {expected}, "
            f"server has {identity['source_sha256']} (commit {info['commit']})"
        )
    return identity


def compile_remote(
    endpoint: str,
    expected: str,
    llvm_ir: str,
    args: list[str],
    *,
    timeout: float = 1800,
    revision: str | None = None,
    pristine: bool = True,
) -> CompletedProcess[str]:
    result = request_json(
        endpoint,
        "/v1/compile",
        {
            "source_sha256": expected,
            "llvm_ir": llvm_ir,
            "args": args,
            "revision": revision,
            "pristine": pristine,
        },
        timeout=timeout,
    )
    if result["source_sha256"] != expected:
        raise RuntimeError("compilation server returned a different compiler revision")
    return CompletedProcess(
        args, result["returncode"], result["stdout"], result["stderr"]
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--server", default=os.environ.get("LLPC_SERVER"))
    parser.add_argument(
        "--expected-revision", help="compiler content SHA-256 (default: this checkout)"
    )
    parser.add_argument("--revision", help="Git revision to request (default: HEAD)")
    parser.add_argument(
        "--remote-fallback",
        choices=("error", "local"),
        default=os.environ.get("LLPC_REMOTE_FALLBACK", "error"),
    )
    parser.add_argument("-o", "--output", default="-")
    parser.add_argument("llvm_ir", type=Path)
    parser.add_argument(
        "compiler_args",
        nargs=argparse.REMAINDER,
        help="cg_test.py compilation flags after the input file",
    )
    args = parser.parse_args()
    if not args.server:
        parser.error("set LLPC_SERVER or pass --server")
    try:
        expected = args.expected_revision or compiler_source_hash(
            Path(__file__).resolve().parent, dirty=True
        )
        root = Path(__file__).resolve().parent
        revision = checked_run(
            ["git", "rev-parse", "--verify", f"{args.revision or 'HEAD'}^{{commit}}"],
            root,
        )
        pristine = not checkout_dirty(root)
        try:
            server_info(
                args.server, expected, root=root, revision=revision, pristine=pristine
            )
            result = compile_remote(
                args.server,
                expected,
                args.llvm_ir.read_text(encoding="utf-8", errors="surrogateescape"),
                args.compiler_args,
                revision=revision,
                pristine=pristine,
            )
            returncode = result.returncode
            output = result.stdout.encode("utf-8", errors="surrogateescape")
            diagnostics = result.stderr.encode("utf-8", errors="surrogateescape")
        except AdmissionRejectedError:
            if args.remote_fallback != "local":
                raise
            if compiler_source_hash(root, dirty=True) != expected:
                raise RuntimeError(
                    "local fallback compiler revision mismatch"
                ) from None
            local = subprocess.run(
                [
                    sys.executable,
                    "cg_test.py",
                    *args.compiler_args,
                    str(args.llvm_ir.resolve()),
                ],
                cwd=root,
                capture_output=True,
            )
            returncode, output, diagnostics = (
                local.returncode,
                local.stdout,
                local.stderr,
            )
        sys.stderr.buffer.write(diagnostics)
        if returncode == 0:
            if args.output == "-":
                sys.stdout.buffer.write(output)
            else:
                Path(args.output).write_bytes(output)
        raise SystemExit(returncode)
    except (RuntimeError, OSError) as error:
        parser.exit(1, f"cg_client.py: {error}\n")


if __name__ == "__main__":
    main()
