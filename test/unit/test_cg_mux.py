from __future__ import annotations

import io
import sys
import tempfile
import threading
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from http import HTTPStatus
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock

import pytest

import cg_client
import cg_mux
import cg_revision
import cg_server
from scripts import bench
from scripts.compiler_identity import checked_run, compiler_source_hash

ROOT = Path(__file__).resolve().parents[2]
HASH = "a" * 64
REVISIONS = tuple(f"{n:x}" * 40 for n in range(1, 8))


class RecordingPool(cg_mux.RevisionPool):
    def __init__(self, path: Path) -> None:
        super().__init__(ROOT, path, jobs=2, capacity=2, replacement_interval=300)
        self.started: list[cg_revision.RevisionProcess] = []

    def start(self, revision: str) -> cg_revision.RevisionProcess:
        child = cg_revision.RevisionProcess(
            ROOT,
            self.directory / revision,
            revision,
            Mock(),
            {"identity": {"source_sha256": HASH}, "commit": revision},
        )
        self.started.append(child)
        return child


@pytest.fixture
def pool(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> RecordingPool:
    result = RecordingPool(tmp_path)
    monkeypatch.setattr(cg_revision.RevisionProcess, "retire", Mock())
    return result


def use(pool: cg_mux.RevisionPool, revision: str) -> None:
    with pool.lease(revision, HASH):
        pass


def test_capacity_lru_cooldown_and_return(
    pool: RecordingPool,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    now = [1000.0]
    monkeypatch.setattr(cg_mux, "time", SimpleNamespace(monotonic=lambda: now[0]))
    use(pool, REVISIONS[0])
    now[0] += 1
    use(pool, REVISIONS[1])
    now[0] += 1
    use(pool, REVISIONS[0])
    use(pool, REVISIONS[2])
    assert set(pool.children) == {REVISIONS[0], REVISIONS[2]}
    retired = pool.started[1].retire
    assert isinstance(retired, Mock)
    retired.assert_called_once()
    with pytest.raises(cg_mux.RejectionError, match="revision_cooldown") as error:
        use(pool, REVISIONS[1])
    assert error.value.retry_after == 300
    assert len(pool.started) == 3
    use(pool, REVISIONS[0])  # Resident jobs are unaffected by the cooldown.
    now[0] += 300
    use(pool, REVISIONS[1])  # Retired revisions are not blacklisted.
    assert REVISIONS[1] in pool.children
    assert len(pool.children) == 2


def test_active_jobs_cannot_be_retired_and_counts_recover(pool: RecordingPool) -> None:
    with pool.lease(REVISIONS[0], HASH, job=True) as first:
        with pool.lease(REVISIONS[1], HASH, job=True):
            assert first.compiling == 1
            with pytest.raises(cg_mux.RejectionError, match="revision_all_busy"):
                use(pool, REVISIONS[2])
        use(pool, REVISIONS[2])
        assert REVISIONS[0] in pool.children
        assert first.active == 1
    assert first.active == first.compiling == 0
    with (
        pytest.raises(RuntimeError, match="revision mismatch"),
        pool.lease(REVISIONS[0], "wrong", job=True),
    ):
        pytest.fail("mismatched compiler must not be leased")
    assert first.active == first.compiling == 0


def test_concurrent_requests_reuse_one_child(pool: RecordingPool) -> None:
    use(pool, REVISIONS[0])
    with ThreadPoolExecutor(8) as executor:
        list(executor.map(lambda _: use(pool, REVISIONS[0]), range(20)))
    assert len(pool.started) == 1
    assert pool.started[0].active == 0


def test_status_rows_and_plain_output(
    pool: RecordingPool, monkeypatch: pytest.MonkeyPatch
) -> None:
    output = io.StringIO()
    monkeypatch.setattr(cg_mux.sys, "stdout", output)
    display = cg_mux.StatusDisplay(pool)
    with pool.lease(REVISIONS[0], HASH, job=True):
        display.render()
        assert "jobs 1  ready" in output.getvalue()
    display.render()
    assert "jobs 0  ready" in output.getvalue()
    assert "queued 0 (no server queue)" in output.getvalue()
    assert "\x1b" not in output.getvalue()
    before = output.getvalue()
    display.render()
    assert output.getvalue() == before


@pytest.fixture
def mux(pool: RecordingPool, monkeypatch: pytest.MonkeyPatch) -> Iterator[str]:
    monkeypatch.setattr(
        cg_mux, "resolve_revision", lambda _repository, revision: revision
    )
    with cg_mux.MultiplexerServer(("127.0.0.1", 0), pool) as server:
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        try:
            yield f"http://127.0.0.1:{server.server_port}"
        finally:
            server.shutdown()
            thread.join()


def payload(revision: str, **extra: object) -> dict[str, object]:
    return {
        "revision": revision,
        "source_sha256": HASH,
        "pristine": True,
        "llvm_ir": "",
        **extra,
    }


def test_rpc_admission_and_pristine_identity_checks(
    mux: str, pool: RecordingPool
) -> None:
    for revision in REVISIONS[:3]:
        cg_client.request_json(mux, "/v1/ensure", payload(revision))
    with pytest.raises(cg_client.AdmissionRejectedError) as error:
        cg_client.request_json(mux, "/v1/ensure", payload(REVISIONS[3]))
    assert error.value.data["reason"] == "revision_cooldown"
    count = len(pool.started)
    with pytest.raises(cg_client.ServerError, match="pristine"):
        cg_client.request_json(mux, "/v1/ensure", payload(REVISIONS[3], pristine=False))
    assert len(pool.started) == count
    with pytest.raises(cg_client.ServerError, match="revision mismatch"):
        cg_client.request_json(
            mux, "/v1/ensure", payload(REVISIONS[1], source_sha256="b" * 64)
        )


def test_global_job_limit_and_exception_release(
    mux: str,
    pool: RecordingPool,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    pool.jobs = 2
    use(pool, REVISIONS[0])
    use(pool, REVISIONS[1])
    entered = threading.Barrier(3)
    release = threading.Event()

    def forward(*_args: object, **_kwargs: object) -> dict[str, object]:
        entered.wait(timeout=10)
        assert release.wait(10)
        return {"source_sha256": HASH, "returncode": 0, "stdout": "asm", "stderr": ""}

    monkeypatch.setattr(cg_mux, "request_json", forward)
    with ThreadPoolExecutor(2) as executor:
        jobs = [
            executor.submit(
                cg_client.request_json, mux, "/v1/compile", payload(revision)
            )
            for revision in REVISIONS[:2]
        ]
        entered.wait(timeout=10)
        try:
            assert pool.running == 2
            with pytest.raises(cg_client.ServerError, match="compilation slots"):
                cg_client.request_json(
                    mux, "/v1/compile", payload(REVISIONS[0]), timeout=0.05
                )
            assert {child.compiling for child in pool.children.values()} == {1}
        finally:
            release.set()
        assert all(job.result()["stdout"] == "asm" for job in jobs)
    assert pool.running == 0
    assert all(child.compiling == 0 for child in pool.children.values())


def test_slot_and_lease_are_free_when_the_reply_is_sent(
    mux: str,
    pool: RecordingPool,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    # A client sends its next job as soon as a reply arrives: it must find
    # the compilation slot free and the revision no longer compiling.
    use(pool, REVISIONS[0])
    seen: list[tuple[int, int, int, int]] = []
    reply = cg_mux.MultiplexerHandler.reply

    def checked_reply(
        handler: cg_mux.MultiplexerHandler,
        status: HTTPStatus,
        data: object,
        retry_after: int | None = None,
    ) -> None:
        slots = handler.server.slots
        free = 0
        while slots.acquire(blocking=False):
            free += 1
        for _ in range(free):
            slots.release()
        child = pool.children[REVISIONS[0]]
        seen.append((pool.running, child.compiling, child.active, free))
        reply(handler, status, data, retry_after)

    monkeypatch.setattr(
        cg_mux,
        "request_json",
        lambda *_args, **_kwargs: {"source_sha256": HASH, "stdout": "asm"},
    )
    monkeypatch.setattr(cg_mux.MultiplexerHandler, "reply", checked_reply)
    for path in ("/v1/compile", "/v1/ensure", "/v1/compile"):
        cg_client.request_json(mux, path, payload(REVISIONS[0]))
    assert seen == [(0, 0, 0, pool.jobs)] * 3


def test_unix_socket_transport_and_cleanup() -> None:
    with tempfile.TemporaryDirectory(prefix="llpc-unix-", dir="/tmp") as directory:
        path = Path(directory) / "server.sock"
        with cg_server.UnixCompilationServer(
            path, ROOT, {"source_sha256": HASH}, "commit", 1, 30
        ) as server:
            thread = threading.Thread(target=server.serve_forever)
            thread.start()
            try:
                endpoint = f"unix://{path}"
                assert cg_client.server_info(endpoint, HASH)["source_sha256"] == HASH
                result = cg_client.compile_remote(
                    endpoint,
                    HASH,
                    (ROOT / "test/inputs/minimal.ll").read_text(encoding="utf-8"),
                    [],
                )
                assert result.returncode == 0, result.stderr
                assert result.stdout
            finally:
                server.shutdown()
                thread.join()
        assert not path.exists()


def test_bench_fallback_restarts_under_local_cache_key(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setenv("LLPC_SERVER", "http://unused")
    monkeypatch.setenv("LLPC_REMOTE_FALLBACK", "local")
    config = bench.Config("llpc", "llpc", ROOT, source_sha256="source")
    ll = tmp_path / "input.ll"
    ll.write_text("IR", encoding="utf-8")
    benchmark = bench.Benchmark("input", ll)
    seen: list[bool] = []

    def identity(current: bench.Config) -> dict[str, object]:
        return {"remote": current.remote}

    def compile_stub(current: bench.Config, _ll: Path, out: Path) -> None:
        seen.append(current.remote)
        if current.remote:
            raise cg_client.AdmissionRejectedError(503, {"reason": "revision_cooldown"})
        out.write_text("local asm", encoding="utf-8")

    monkeypatch.setattr(bench, "compiler_identity", identity)
    monkeypatch.setattr(bench, "compile_assembly", compile_stub)
    result = bench.assembly(benchmark, config, ll, tmp_path / "state")
    assert result.read_text(encoding="utf-8") == "local asm"
    assert seen == [True, False]
    assert config.remote  # Fallback does not mutate other workers' configuration.
    # A later admission rejection reuses the local artifact without recompiling.
    bench.assembly(benchmark, config, ll, tmp_path / "state")
    assert seen == [True, False, True]


def test_launcher_builds_compiles_and_removes_worktree(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setenv("LLPARSE_X86_JSON", str(ROOT / "build/gen/x86.json"))
    revision = checked_run(["git", "rev-parse", "HEAD"], ROOT)
    with tempfile.TemporaryDirectory(prefix="llpc-revision-", dir="/tmp") as directory:
        owned = Path(directory) / "r"
        child = cg_revision.start_revision(ROOT, revision, owned, jobs=1)
        try:
            expected = compiler_source_hash(owned / "checkout")
            assert child.info["identity"]["source_sha256"] == expected
            assert (owned / "checkout/x86/gen/instructions.py").is_file()
            result = cg_client.compile_remote(
                child.endpoint,
                expected,
                (ROOT / "test/inputs/minimal.ll").read_text(encoding="utf-8"),
                [],
            )
            assert result.returncode == 0, result.stderr
        finally:
            child.retire()
        assert not owned.exists()
    registered = checked_run(["git", "worktree", "list", "--porcelain"], ROOT)
    assert f"worktree {owned.resolve() / 'checkout'}\n" not in registered


def test_invalid_revision_does_not_create_directory(tmp_path: Path) -> None:
    target = tmp_path / "owned"
    with pytest.raises(ValueError, match="full Git commit"):
        cg_revision.start_revision(ROOT, "HEAD", target, jobs=1)
    assert not target.exists()


def test_failed_build_removes_worktree_and_preserves_existing_directory(
    tmp_path: Path,
) -> None:
    repository = tmp_path / "repository"
    repository.mkdir()
    checked_run(["git", "init", "-q"], repository)
    (repository / "Makefile").write_text("generated:\n\tfalse\n", encoding="utf-8")
    checked_run(["git", "add", "."], repository)
    checked_run(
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
        repository,
    )
    revision = checked_run(["git", "rev-parse", "HEAD"], repository)
    before = checked_run(["git", "worktree", "list", "--porcelain"], repository)
    directory = tmp_path / "owned"
    with pytest.raises(RuntimeError, match="could not start revision"):
        cg_revision.start_revision(repository, revision, directory, jobs=1)
    assert not directory.exists()
    assert checked_run(["git", "worktree", "list", "--porcelain"], repository) == before
    directory.mkdir()
    sentinel = directory / "keep"
    sentinel.write_text("existing content", encoding="utf-8")
    with pytest.raises(FileExistsError):
        cg_revision.start_revision(repository, revision, directory, jobs=1)
    assert sentinel.read_text(encoding="utf-8") == "existing content"


def test_real_mux_routes_old_revision_and_rejects_churn(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setenv("LLPARSE_X86_JSON", str(ROOT / "build/gen/x86.json"))
    source = (ROOT / "test/inputs/minimal.ll").read_text(encoding="utf-8")
    with tempfile.TemporaryDirectory(prefix="llpc-mux-test-", dir="/tmp") as directory:
        repository = Path(directory) / "repository"
        checked_run(
            ["git", "clone", "-q", "--shared", str(ROOT), str(repository)], ROOT
        )
        checked_run(
            [
                "git",
                "rm",
                "--ignore-unmatch",
                "cg_server.py",
                "cg_client.py",
                "cg_mux.py",
                "cg_revision.py",
            ],
            repository,
        )
        checked_run(
            [
                "git",
                "-c",
                "user.name=Fixture",
                "-c",
                "user.email=fixture@example.com",
                "commit",
                "--allow-empty",
                "-qm",
                "compiler without server scripts",
            ],
            repository,
        )
        old = checked_run(["git", "rev-parse", "HEAD"], repository)
        checked_run(
            [
                "git",
                "-c",
                "user.name=Fixture",
                "-c",
                "user.email=fixture@example.com",
                "commit",
                "--allow-empty",
                "-qm",
                "same compiler at another revision",
            ],
            repository,
        )
        revision = checked_run(["git", "rev-parse", "HEAD"], repository)
        checked_run(["make", "generated", f"PYTHON={sys.executable}"], repository)
        expected = compiler_source_hash(repository)
        state = Path(directory) / "state"
        state.mkdir()
        pool = cg_mux.RevisionPool(repository, state, jobs=1, capacity=1)
        try:
            with cg_mux.MultiplexerServer(("127.0.0.1", 0), pool) as server:
                thread = threading.Thread(target=server.serve_forever)
                thread.start()
                endpoint = f"http://127.0.0.1:{server.server_port}"
                try:
                    identity = cg_client.server_info(
                        endpoint, expected, revision=revision, pristine=True
                    )
                    assert identity["source_sha256"] == expected
                    result = cg_client.compile_remote(
                        endpoint, expected, source, [], revision=revision
                    )
                    assert result.returncode == 0, result.stderr
                    # Both commits have identical compiler sources.
                    # Neither contains the server scripts.
                    cg_client.server_info(
                        endpoint, expected, revision=old, pristine=True
                    )
                    assert set(pool.children) == {old}
                    result = cg_client.compile_remote(
                        endpoint, expected, source, [], revision=old
                    )
                    assert result.returncode == 0, result.stderr
                    with pytest.raises(cg_client.AdmissionRejectedError):
                        cg_client.server_info(
                            endpoint, expected, revision=revision, pristine=True
                        )
                finally:
                    server.shutdown()
                    thread.join()
        finally:
            pool.close()
        assert not list(state.iterdir())


def test_bench_mismatch_never_falls_back(
    mux: str,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setenv("LLPC_SERVER", mux)
    monkeypatch.setenv("LLPC_REMOTE_FALLBACK", "local")
    config = bench.Config(
        "llpc",
        "llpc",
        ROOT,
        source=ROOT,
        source_sha256="b" * 64,
        source_revision=REVISIONS[0],
    )
    source = tmp_path / "input.ll"
    source.write_text("IR", encoding="utf-8")
    with pytest.raises(cg_client.ServerError, match="revision mismatch"):
        bench.assembly(
            bench.Benchmark("input", source), config, source, tmp_path / "state"
        )
