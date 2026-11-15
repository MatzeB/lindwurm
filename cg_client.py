"""Client for cg_server.py; LLPC_SERVER selects the HTTP endpoint.

Every request names the expected compiler content hash. Transport errors and
identity mismatches fail explicitly; there is no local compilation fallback.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from subprocess import CompletedProcess
from typing import Any

from scripts.compiler_identity import compiler_source_hash


def request_json(
    endpoint: str, path: str, payload: object = None, *, timeout: float = 1800
) -> dict[str, Any]:
    if not endpoint.startswith(("http://", "https://")):
        raise RuntimeError("compilation server URL must use http or https")
    data = None if payload is None else json.dumps(payload).encode()
    request = urllib.request.Request(  # noqa: S310 -- scheme checked above
        endpoint.rstrip("/") + path,
        data=data,
        headers={"Content-Type": "application/json"},
    )
    deadline = time.monotonic() + timeout
    while True:
        try:
            with urllib.request.urlopen(  # noqa: S310
                request, timeout=max(0.001, deadline - time.monotonic())
            ) as response:
                result = json.load(response)
            break
        except urllib.error.HTTPError as error:
            detail = error.read().decode("utf-8", errors="replace")
            error.close()
            remaining = deadline - time.monotonic()
            if error.code == 503 and remaining > 0:
                time.sleep(min(0.25, remaining))
                if time.monotonic() < deadline:
                    continue
            raise RuntimeError(
                f"compilation server: HTTP {error.code}: {detail}"
            ) from error
        except (OSError, urllib.error.URLError) as error:
            raise RuntimeError(f"compilation server: {error}") from error
    if not isinstance(result, dict):
        raise RuntimeError("compilation server returned an invalid response")
    return result


def server_info(endpoint: str, expected: str) -> dict[str, Any]:
    info = request_json(endpoint, "/v1/info", timeout=30)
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
) -> CompletedProcess[str]:
    result = request_json(
        endpoint,
        "/v1/compile",
        {
            "source_sha256": expected,
            "llvm_ir": llvm_ir,
            "args": args,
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
        server_info(args.server, expected)
        result = compile_remote(
            args.server,
            expected,
            args.llvm_ir.read_text(encoding="utf-8"),
            args.compiler_args,
        )
        sys.stderr.write(result.stderr)
        if result.returncode == 0:
            if args.output == "-":
                sys.stdout.write(result.stdout)
            else:
                Path(args.output).write_text(result.stdout, encoding="utf-8")
        raise SystemExit(result.returncode)
    except (RuntimeError, OSError) as error:
        parser.exit(1, f"cg_client.py: {error}\n")


if __name__ == "__main__":
    main()
