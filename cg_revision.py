#!/usr/bin/env python3
"""Build and serve a pristine Git revision in an owned working directory.

The directory must not exist. A detached worktree is created below it and
`make generated` runs with this interpreter. The current service wrapper can
serve older compiler revisions, which need not contain cg_server.py themselves.
Stopping the launcher kills the server process group, removes the worktree's
Git registration and removes the owned directory. See doc/compilation_server.md.
"""

from __future__ import annotations

import argparse
import os
import re
import shutil
import signal
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from types import FrameType
from typing import Any

from cg_client import request_json
from scripts.compiler_identity import checked_run, checkout_dirty

ROOT = Path(__file__).resolve().parent


def resolve_revision(repository: Path, revision: str) -> str:
    """Only full object IDs are accepted from RPC clients; no fetch is performed."""
    if not re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", revision):
        raise ValueError("revision must be a full Git commit object ID")
    actual = checked_run(
        ["git", "rev-parse", "--verify", f"{revision}^{{commit}}"], repository
    )
    if actual != revision:
        raise ValueError("revision must identify a commit")
    return actual


def terminate_process(process: subprocess.Popen[str]) -> None:
    # A compiler spawned by the server inherits this private process group.
    try:
        os.killpg(process.pid, signal.SIGTERM)
    except ProcessLookupError:
        pass
    try:
        process.wait(timeout=10)
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGKILL)
        process.wait()


@dataclass(slots=True)
class RevisionProcess:
    repository: Path
    directory: Path
    revision: str
    process: subprocess.Popen[str]
    info: dict[str, Any]
    active: int = 0
    compiling: int = 0
    last_request: float = 0

    @property
    def endpoint(self) -> str:
        return f"unix://{self.directory / 'server.sock'}"

    def retire(self) -> None:
        terminate_process(self.process)
        remove_directory(self.repository, self.directory)


def remove_directory(repository: Path, directory: Path) -> None:
    worktree = directory / "checkout"
    if (worktree / ".git").exists():
        subprocess.run(
            [
                shutil.which("git") or "git",
                "worktree",
                "remove",
                "--force",
                str(worktree),
            ],
            cwd=repository,
            check=True,
            capture_output=True,
            text=True,
        )
    shutil.rmtree(directory)


def start_revision(
    repository: Path,
    revision: str,
    directory: Path,
    *,
    jobs: int,
    startup_timeout: float = 600,
    compile_timeout: float = 1800,
) -> RevisionProcess:
    revision = resolve_revision(repository, revision)
    directory.mkdir(mode=0o700)
    worktree = directory / "checkout"
    log_path = directory / "server.log"
    process: subprocess.Popen[str] | None = None
    deadline = time.monotonic() + startup_timeout
    try:
        with log_path.open("w", encoding="utf-8") as log:
            subprocess.run(
                [
                    shutil.which("git") or "git",
                    "worktree",
                    "add",
                    "--detach",
                    str(worktree),
                    revision,
                ],
                cwd=repository,
                check=True,
                stdout=log,
                stderr=log,
                timeout=startup_timeout,
            )
            subprocess.run(
                [
                    shutil.which("make") or "make",
                    "generated",
                    f"PYTHON={sys.executable}",
                ],
                cwd=worktree,
                check=True,
                stdout=log,
                stderr=log,
                timeout=max(0.001, deadline - time.monotonic()),
            )
            if checkout_dirty(worktree):
                raise RuntimeError("revision build changed tracked or untracked files")
            process = subprocess.Popen(
                [
                    sys.executable,
                    str(ROOT / "cg_server.py"),
                    "--root",
                    str(worktree),
                    "--socket",
                    str(directory / "server.sock"),
                    "--jobs",
                    str(jobs),
                    "--timeout",
                    str(compile_timeout),
                ],
                stdout=log,
                stderr=log,
                text=True,
                start_new_session=True,
            )
        while time.monotonic() < deadline:
            if process.poll() is not None:
                raise RuntimeError("revision server exited during startup")
            try:
                info = request_json(
                    f"unix://{directory / 'server.sock'}", "/v1/info", timeout=1
                )
            except RuntimeError:
                time.sleep(0.05)
                continue
            if info["commit"] != revision:
                raise RuntimeError("revision server started at a different commit")
            return RevisionProcess(repository, directory, revision, process, info)
        raise RuntimeError("revision server startup timed out")
    except BaseException as error:
        if process is not None:
            terminate_process(process)
        detail = log_path.read_text(encoding="utf-8", errors="replace")[-4000:]
        remove_directory(repository, directory)
        if isinstance(error, Exception):
            raise RuntimeError(
                f"could not start revision {revision}: {error}\n{detail}"
            ) from error
        raise


def interrupt_launcher(_signum: int, _frame: FrameType | None) -> None:
    raise KeyboardInterrupt


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("revision")
    parser.add_argument("directory", type=Path)
    parser.add_argument("--repository", type=Path, default=ROOT)
    parser.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 1)
    parser.add_argument("--startup-timeout", type=float, default=600)
    parser.add_argument("--timeout", type=float, default=1800)
    args = parser.parse_args()
    if args.jobs < 1 or args.startup_timeout <= 0 or args.timeout <= 0:
        parser.error("jobs and timeouts must be positive")
    repository = args.repository.resolve()
    revision = checked_run(
        ["git", "rev-parse", "--verify", f"{args.revision}^{{commit}}"], repository
    )
    signal.signal(signal.SIGTERM, interrupt_launcher)
    child = start_revision(
        repository,
        revision,
        args.directory.resolve(),
        jobs=args.jobs,
        startup_timeout=args.startup_timeout,
        compile_timeout=args.timeout,
    )
    try:
        print(
            f"{child.endpoint} commit={revision} "
            f"source_sha256={child.info['identity']['source_sha256']}",
            flush=True,
        )
        child.process.wait()
    except KeyboardInterrupt:
        pass
    finally:
        child.retire()


if __name__ == "__main__":
    main()
