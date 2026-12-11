from __future__ import annotations

import subprocess
import sys
import threading
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from http import HTTPStatus
from pathlib import Path

import pytest

import cg_client
import cg_server
from scripts import bench
from scripts.compiler_identity import compiler_source_hash

ROOT = Path(__file__).resolve().parents[2]


@pytest.fixture
def service() -> Iterator[tuple[cg_server.CompilationServer, str]]:
    with cg_server.CompilationServer(
        ("127.0.0.1", 0), ROOT, {"source_sha256": "expected"}, "commit", 1, 30
    ) as server:
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        try:
            yield server, f"http://127.0.0.1:{server.server_port}"
        finally:
            server.shutdown()
            thread.join()


def test_mismatch_never_compiles(
    service: tuple[cg_server.CompilationServer, str],
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    _, endpoint = service

    def unexpected(*_args: object, **_kwargs: object) -> None:
        pytest.fail("compiler must not start on an identity mismatch")

    monkeypatch.setattr(cg_server.subprocess, "run", unexpected)
    with pytest.raises(RuntimeError, match="revision mismatch"):
        cg_client.server_info(endpoint, "wrong")
    for expected in ("wrong", None):
        with pytest.raises(RuntimeError, match=r"409.*revision mismatch"):
            cg_client.request_json(
                endpoint,
                "/v1/compile",
                {
                    "source_sha256": expected,
                    "llvm_ir": "",
                    "args": [],
                },
            )


@pytest.mark.parametrize("name", ["assembly_bytes.ll", "module_ident.ll"])
def test_compile_and_diagnostics(
    service: tuple[cg_server.CompilationServer, str],
    name: str,
) -> None:
    _, endpoint = service
    path = ROOT / "test/x86/emit" / name
    source = path.read_text(encoding="utf-8")
    local = subprocess.run(
        [sys.executable, "cg_test.py", str(path)],
        cwd=ROOT,
        capture_output=True,
        check=True,
    )
    remote = cg_client.compile_remote(endpoint, "expected", source, [])
    assert remote.returncode == 0
    assert remote.stdout.encode("utf-8", errors="surrogateescape") == local.stdout
    failed = cg_client.compile_remote(endpoint, "expected", "this is not LLVM", [])
    assert failed.returncode != 0
    assert failed.stderr
    assert cg_client.compile_remote(endpoint, "expected", source, []).returncode == 0


@pytest.mark.parametrize(
    "args",
    [
        ["--output=/tmp/unwanted"],
        ["-o/tmp/unwanted"],
        ["--update"],
        ["--debug=os"],
        ["--scheduler"],
        ["other.ll"],
        ["--stack-coloring=yes"],
    ],
)
def test_reject_driver_actions(args: list[str]) -> None:
    with pytest.raises(ValueError):
        cg_server.validate_args(args)


def test_compile_options() -> None:
    cg_server.validate_args(
        [
            "--no-stack-coloring",
            "--scheduler=current",
            "--regalloc-experiment",
            "example",
            "--tail-duplication",
            "0",
            "--check-regalloc",
        ]
    )


def test_slots_and_client_retry(
    service: tuple[cg_server.CompilationServer, str],
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    server, endpoint = service
    entered, release = threading.Event(), threading.Event()

    def compile_stub(
        *_args: object, **_kwargs: object
    ) -> subprocess.CompletedProcess[bytes]:
        entered.set()
        assert release.wait(10)
        return subprocess.CompletedProcess([], 0, b"assembly", b"diagnostic")

    monkeypatch.setattr(cg_server.subprocess, "run", compile_stub)
    with ThreadPoolExecutor(2) as pool:
        first = pool.submit(cg_client.compile_remote, endpoint, "expected", "", [])
        assert entered.wait(10)
        try:
            assert not server.slots.acquire(blocking=False)
            with pytest.raises(RuntimeError, match=r"503|timed out"):
                cg_client.compile_remote(endpoint, "expected", "", [], timeout=0.05)
            waiting = pool.submit(
                cg_client.compile_remote, endpoint, "expected", "", []
            )
        finally:
            release.set()
        assert first.result().stdout == "assembly"
        assert waiting.result().stderr == "diagnostic"


def test_snapshot_content_identity_and_isolation(tmp_path: Path) -> None:
    root, frozen = tmp_path / "checkout", tmp_path / "snapshot"
    root.mkdir()
    bench.checked_run(["git", "init", "-q", str(root)])
    (root / "cg_test.py").write_text("original", encoding="utf-8")
    bench.checked_run(["git", "add", "."], root)
    bench.checked_run(
        [
            "git",
            "-c",
            "user.name=Fixture",
            "-c",
            "user.email=fixture@example.com",
            "commit",
            "-qm",
            "fixture",
        ],
        root,
    )
    frozen.mkdir()
    identity, _ = cg_server.snapshot(root, frozen)
    assert identity["source_sha256"] == compiler_source_hash(root, dirty=True)
    (root / "cg_test.py").write_text("edited", encoding="utf-8")
    assert identity["source_sha256"] != compiler_source_hash(root, dirty=True)
    assert (frozen / "cg_test.py").read_text(encoding="utf-8") == "original"
    generated = root / "x86/gen/table.py"
    generated.parent.mkdir(parents=True)
    generated.write_text("table", encoding="utf-8")
    with_table = compiler_source_hash(root, dirty=True)
    generated.write_text("changed table", encoding="utf-8")
    assert compiler_source_hash(root, dirty=True) != with_table


def test_bench_remote_identity_and_compilation(
    service: tuple[cg_server.CompilationServer, str],
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    _, endpoint = service
    monkeypatch.setenv("LLPC_SERVER", endpoint)
    config = bench.Config("remote", "llpc", ROOT)
    config.source_sha256 = "expected"
    assert bench.compiler_identity(config)["source_sha256"] == "expected"
    out = tmp_path / "out.s"
    bench.compile_assembly(config, ROOT / "test/inputs/minimal.ll", out)
    assert out.read_text(encoding="utf-8")
    config.source_sha256 = "wrong"
    with pytest.raises(RuntimeError, match="revision mismatch"):
        bench.compiler_identity(config)
    with pytest.raises(RuntimeError, match="revision mismatch"):
        bench.compile_assembly(config, ROOT / "test/inputs/minimal.ll", out)


def test_frozen_compiler_runs(
    service: tuple[cg_server.CompilationServer, str],
    tmp_path: Path,
) -> None:
    server, endpoint = service
    frozen = tmp_path / "frozen"
    frozen.mkdir()
    identity, _ = cg_server.snapshot(ROOT, frozen)
    server.root = frozen
    server.identity = identity
    expected = str(identity["source_sha256"])
    result = cg_client.compile_remote(
        endpoint,
        expected,
        (ROOT / "test/inputs/minimal.ll").read_text(encoding="utf-8"),
        [],
    )
    assert result.returncode == 0, result.stderr
    assert result.stdout


def test_the_slot_is_free_when_the_reply_is_sent(
    service: tuple[cg_server.CompilationServer, str],
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    # A client sends its next job as soon as a reply arrives; with one slot
    # it must not be told 503 busy because the slot is released after it.
    server, endpoint = service
    free: list[bool] = []
    reply = cg_server.CompilationHandler.reply

    def checked_reply(
        handler: cg_server.CompilationHandler,
        status: HTTPStatus,
        data: object,
        retry_after: int | None = None,
    ) -> None:
        if handler.path == "/v1/compile":
            acquired = server.slots.acquire(blocking=False)
            if acquired:
                server.slots.release()
            free.append(acquired)
        reply(handler, status, data, retry_after)

    monkeypatch.setattr(
        cg_server.subprocess,
        "run",
        lambda *_args, **_kwargs: subprocess.CompletedProcess([], 0, b"asm", b""),
    )
    monkeypatch.setattr(cg_server.CompilationHandler, "reply", checked_reply)
    for _ in range(2):
        assert cg_client.compile_remote(endpoint, "expected", "", []).stdout == "asm"
    assert free == [True, True]
