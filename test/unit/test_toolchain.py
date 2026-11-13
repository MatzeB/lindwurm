"""--toolchain selection, the pinned flake packages and their cache links."""

from __future__ import annotations

import hashlib
import os
import sys
from argparse import Namespace
from collections.abc import Iterator
from pathlib import Path

import pytest

from scripts import dynamorio, toolchain
from test.unit.test_bench import any_host_tool, bench

CONFIGURE = bench.configure_toolchain


@pytest.fixture
def _restore(monkeypatch: pytest.MonkeyPatch) -> Iterator[None]:
    """configure_toolchain() sets module state; put it back afterwards."""
    monkeypatch.setattr(bench, "CLANG_ENV", dict(bench.CLANG_ENV))
    monkeypatch.setattr(bench, "TOOLCHAIN", dict(bench.TOOLCHAIN))
    bench.tool_version.cache_clear()
    yield
    bench.tool_version.cache_clear()


def fake_toolchain(directory: Path) -> Path:
    directory.mkdir(parents=True)
    for tool in ("clang", "llc"):
        path = directory / tool
        path.write_text(f"#!/bin/sh\necho '{tool} version 99.0.0'\n")
        path.chmod(0o755)
    return directory


@pytest.mark.parametrize(
    ("spec", "package"), [("llvm21", "bench-llvm21"), ("llvm23", "bench-llvm23")]
)
def test_pinned_toolchains_name_flake_packages(spec: str, package: str) -> None:
    selected = toolchain.parse_toolchain(spec)
    assert (selected.package, selected.directory) == (package, None)


def test_path_toolchains(tmp_path: Path) -> None:
    assert toolchain.parse_toolchain("path") == toolchain.ToolchainSpec("path")
    selected = toolchain.parse_toolchain(f"path:{tmp_path}")
    assert (selected.package, selected.directory) == (None, tmp_path.resolve())


@pytest.mark.parametrize("spec", ["clang", "llvm", "path:", "PATH:/usr/bin", ""])
def test_unknown_toolchain_lists_the_choices(spec: str) -> None:
    with pytest.raises(
        toolchain.ToolchainError, match="llvm21, llvm23, path, path:DIR"
    ):
        toolchain.parse_toolchain(spec)


def test_package_key_hashes_name_and_contents(tmp_path: Path) -> None:
    lock = tmp_path / "flake.lock"
    lock.write_text("one")
    client = tmp_path / "client"
    client.mkdir()
    (client / "counts.c").write_text("int x;")
    inputs = (lock, client)
    key = toolchain.package_key("bench-llvm23", inputs)
    assert key == toolchain.package_key("bench-llvm23", inputs)
    assert key != toolchain.package_key("bench-llvm21", inputs)
    lock.write_text("two")
    assert toolchain.package_key("bench-llvm23", inputs) != key
    lock.write_text("one")
    (client / "counts.c").write_text("int y;")
    assert toolchain.package_key("bench-llvm23", inputs) != key


def test_dynamorio_key_covers_flake_and_client() -> None:
    files = toolchain.input_files(dynamorio.INPUTS)
    assert toolchain.ROOT / "flake.lock" in files
    assert toolchain.ROOT / "flake.nix" in files
    assert toolchain.ROOT / "tools/dynamorio/default.nix" in files
    assert toolchain.ROOT / "tools/dynamorio/client/counts.c" in files


def test_existing_link_is_reused_without_nix(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    store = tmp_path / "store"
    store.mkdir()
    link = toolchain.package_link(
        tmp_path / "state", "bench-llvm23", toolchain.FLAKE_FILES
    )
    link.parent.mkdir(parents=True)
    link.symlink_to(store)

    def nix_build(*_: object) -> Path:
        raise AssertionError("nix must not run")

    monkeypatch.setattr(toolchain, "nix_build", nix_build)
    found = toolchain.flake_package("bench-llvm23", state=tmp_path / "state")
    assert found == store.resolve()


@pytest.mark.parametrize("stale", [False, True])
def test_missing_link_builds_once_per_state(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, stale: bool
) -> None:
    store = tmp_path / "store"
    store.mkdir()
    state = tmp_path / "state"
    link = toolchain.package_link(state, "bench-llvm21", toolchain.FLAKE_FILES)
    if stale:
        # A link whose store path the garbage collector removed.
        link.parent.mkdir(parents=True)
        link.symlink_to(tmp_path / "collected")
    builds: list[tuple[str, Path | None]] = []

    def nix_build(package: str, out_link: Path | None) -> Path:
        builds.append((package, out_link))
        assert out_link is not None
        out_link.unlink(missing_ok=True)
        out_link.symlink_to(store)
        return store

    monkeypatch.setattr(toolchain, "nix_build", nix_build)
    assert toolchain.flake_package("bench-llvm21", state=state) == store.resolve()
    assert toolchain.flake_package("bench-llvm21", state=state) == store.resolve()
    assert builds == [("bench-llvm21", link)]
    assert link.parent == state / "toolchains"


def test_missing_nix_says_what_to_use_instead(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(toolchain.shutil, "which", lambda _: None)
    with pytest.raises(toolchain.ToolchainError, match="--toolchain path"):
        toolchain.nix_build("bench-llvm23", None)


def test_directory_toolchain_comes_first_without_shell_wrapper_flags(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, _restore: None
) -> None:
    directory = fake_toolchain(tmp_path / "bin")
    monkeypatch.setenv("PATH", "/shell/bin")
    monkeypatch.setenv("NIX_CFLAGS_COMPILE", "-isystem /shell/include")
    monkeypatch.setenv("NIX_LDFLAGS", "-L/shell/lib")
    monkeypatch.setenv("NIX_HARDENING_ENABLE", "stackprotector")
    monkeypatch.setenv("HOME", "/home/someone")
    CONFIGURE(f"path:{directory}", tmp_path / "state")
    env = bench.CLANG_ENV
    assert env["PATH"] == f"{directory}{os.pathsep}/shell/bin"
    assert "NIX_CFLAGS_COMPILE" not in env and "NIX_LDFLAGS" not in env
    assert env["NIX_HARDENING_ENABLE"] == ""
    assert env["NIX_ENFORCE_NO_NATIVE"] == "0"
    assert env["HOME"] == "/home/someone"
    assert bench.tool_version("clang") == {
        "path": str((directory / "clang").resolve()),
        "version": "clang version 99.0.0",
    }
    assert {"spec": f"path:{directory}", "store": None} == bench.TOOLCHAIN


def test_pinned_toolchain_enters_keys_and_results(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, _restore: None
) -> None:
    store = tmp_path / "store"
    fake_toolchain(store / "bin")
    requests: list[tuple[str, Path | None]] = []

    def flake_package(package: str, *_: object, state: Path | None = None) -> Path:
        requests.append((package, state))
        return store

    monkeypatch.setattr(toolchain, "flake_package", flake_package)
    ll = tmp_path / "input.ll"
    ll.write_text("IR")
    before = bench.assembly_key(bench.Config("llc", "llc"), ll)
    CONFIGURE("llvm23", tmp_path / "state")
    assert requests == [("bench-llvm23", tmp_path / "state")]
    # The compilers run with the toolchain first on PATH; llc's key names it
    # by its resolved path rather than by PATH.
    assert bench.CLANG_ENV["PATH"].startswith(str(store / "bin"))
    assert bench.assembly_key(bench.Config("llc", "llc"), ll) != before
    assert bench.tool_version("llc")["path"] == str((store / "bin/llc").resolve())
    assert {"spec": "llvm23", "store": str(store)} == bench.TOOLCHAIN


def test_path_toolchain_keeps_the_environment(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, _restore: None
) -> None:
    directory = fake_toolchain(tmp_path / "bin")
    monkeypatch.setattr(bench, "CLANG_ENV", {"PATH": str(directory), "NIX_X": "1"})
    CONFIGURE("path", tmp_path / "state")
    assert {"PATH": str(directory), "NIX_X": "1"} == bench.CLANG_ENV
    assert bench.TOOLCHAIN == {"spec": "path", "store": None}


@pytest.mark.parametrize("spec", ["path:{tmp}", "gcc"])
def test_unusable_toolchain_fails(tmp_path: Path, _restore: None, spec: str) -> None:
    with pytest.raises(SystemExit, match="--toolchain"):
        CONFIGURE(spec.format(tmp=tmp_path), tmp_path / "state")


def test_gcc_comes_from_the_flake_per_state(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    store = tmp_path / "store"
    (store / "bin").mkdir(parents=True)
    for tool in ("gcc", "g++"):
        (store / "bin" / tool).write_text("#!/bin/sh\necho 'gcc (GCC) 15.3.0'\n")
        (store / "bin" / tool).chmod(0o755)
    requests: list[tuple[str, Path | None]] = []

    def flake_package(package: str, *_: object, state: Path | None = None) -> Path:
        requests.append((package, state))
        return store

    monkeypatch.setattr(toolchain, "flake_package", flake_package)
    monkeypatch.setattr(bench, "GCC", dict(bench.GCC))
    monkeypatch.setattr(bench, "GCC_ENV", {})
    monkeypatch.setenv("NIX_CFLAGS_COMPILE", "-O0")
    try:
        bench.configure_gcc(tmp_path / "state")
        assert requests == [("bench-gcc", tmp_path / "state")]
        assert bench.GCC["store"] == str(store)
        assert bench.gcc_version("gcc")["version"] == "gcc (GCC) 15.3.0"
        # The shell's wrapper flags do not reach the pinned gcc.
        assert bench.GCC_ENV["PATH"].startswith(str(store / "bin"))
        assert "NIX_CFLAGS_COMPILE" not in bench.GCC_ENV
        assert bench.GCC_ENV["NIX_HARDENING_ENABLE"] == ""
    finally:
        bench.gcc_version.cache_clear()


@pytest.mark.parametrize(
    ("argv", "spec"), [([], "llvm23"), (["--toolchain", "llvm21"], "llvm21")]
)
def test_main_configures_the_toolchain_in_the_state(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, argv: list[str], spec: str
) -> None:
    calls: list[tuple[str, Path]] = []
    monkeypatch.setattr(bench, "configure_toolchain", lambda *a: calls.append(a))
    monkeypatch.setattr(bench, "configure_path", lambda *_, **__: None)
    # Whether this host has perf and the other run tools is not the test's.
    monkeypatch.setattr(bench, "host_tool", any_host_tool)
    captured: list[Namespace] = []
    monkeypatch.setattr(bench, "run_benchmarks", captured.append)
    monkeypatch.setattr(sys, "argv", ["bench.py", "--state", str(tmp_path), *argv])
    bench.main()
    assert calls == [(spec, tmp_path.resolve())]
    assert captured[0].toolchain == spec


def test_dynamorio_comes_from_the_flake_per_state(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    root = tmp_path / "dynamorio"
    (root / "bin64").mkdir(parents=True)
    (root / "lib").mkdir()
    (root / "bin64/drrun").write_text("#!/bin/sh\necho 'DynamoRIO version 11.3.0'\n")
    (root / "bin64/drrun").chmod(0o755)
    (root / "lib/libinstruction_counts.so").write_bytes(b"client")
    requests: list[tuple[str, tuple[Path, ...], Path | None]] = []

    def flake_package(
        package: str, inputs: tuple[Path, ...] = (), state: Path | None = None
    ) -> Path:
        requests.append((package, inputs, state))
        return root

    monkeypatch.setattr(toolchain, "flake_package", flake_package)
    dynamorio.setup.cache_clear()
    try:
        tools = dynamorio.setup(tmp_path / "state")
    finally:
        dynamorio.setup.cache_clear()
    assert requests == [("dynamorio", dynamorio.INPUTS, tmp_path / "state")]
    assert tools.identity()["store"] == str(root)
    assert tools.client_hash == hashlib.sha256(b"client").hexdigest()


@pytest.fixture
def _restore_path(monkeypatch: pytest.MonkeyPatch, _restore: None) -> None:
    """configure_path() sets module state; put it back afterwards."""
    monkeypatch.setattr(bench, "BENCHMARK_ENV", dict(bench.BENCHMARK_ENV))
    monkeypatch.setattr(bench, "TOOL_PATH", dict(bench.TOOL_PATH))


def fake_tools(directory: Path, tools: tuple[str, ...]) -> Path:
    directory.mkdir(parents=True)
    for tool in tools:
        (directory / tool).write_text(f"#!/bin/sh\necho '{tool} 1.0'\n")
        (directory / tool).chmod(0o755)
    return directory


def flake_packages(
    monkeypatch: pytest.MonkeyPatch, packages: dict[str, Path]
) -> list[str]:
    requests: list[str] = []

    def flake_package(package: str, *_: object, **__: object) -> Path:
        requests.append(package)
        return packages[package]

    monkeypatch.setattr(toolchain, "flake_package", flake_package)
    return requests


def test_flake_path_builds_the_environment_from_scratch(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, _restore_path: None
) -> None:
    """With the flake's bench-path, the compilers see PATH of store
    directories, the variables their keys hash and TMPDIR; the benchmarks
    PATH alone of the shell's; perf, git and nix stay the shell's."""
    path = tmp_path / "bench-path"
    fake_tools(path / "bin", bench.PATH_TOOLS)
    compilers = tmp_path / "toolchain"
    fake_toolchain(compilers / "bin")
    shell = fake_tools(tmp_path / "shell", ("perf", "git", "prlimit"))
    requests = flake_packages(
        monkeypatch, {"bench-path": path, "bench-llvm23": compilers}
    )
    monkeypatch.setenv("PATH", str(shell))
    for name, value in (
        ("HOME", "/home/someone"),
        ("CPATH", "/shell/include"),
        ("LD_LIBRARY_PATH", "/shell/lib"),
        ("NIX_CFLAGS_COMPILE", "-isystem /shell/include"),
        ("PYTHONHASHSEED", "0"),
        ("LLVM_SYMBOLIZER_PATH", "/shell/bin/llvm-symbolizer"),
        ("TMPDIR", "/scratch"),
    ):
        monkeypatch.setenv(name, value)
    for name in ("LLVM_BOLT", "PYTHONPATH", "PYTHONNOUSERSITE"):
        monkeypatch.delenv(name, raising=False)
    bench.configure_path(False, tmp_path / "state")
    CONFIGURE("llvm23", tmp_path / "state")
    assert requests == ["bench-path", "bench-llvm23"]
    assert {
        "PATH": f"{compilers / 'bin'}{os.pathsep}{path / 'bin'}",
        "PYTHONHASHSEED": "0",
        "LLVM_SYMBOLIZER_PATH": "/shell/bin/llvm-symbolizer",
        "TMPDIR": "/scratch",
        "NIX_STORE": str(tmp_path),
        "NIX_ENFORCE_NO_NATIVE": "0",
        "NIX_HARDENING_ENABLE": "",
    } == bench.CLANG_ENV
    assert {
        "PATH": str(path / "bin"),
        "HOME": "/dev/null",
        "TZ": "UTC",
    } == bench.BENCHMARK_ENV
    assert {"store": str(path), "bolt": None} == bench.TOOL_PATH
    # The wrappers in front of a program come from the flake, perf from the
    # shell, by its path, since the program's PATH does not have it.
    assert bench.host_tool("prlimit") == str(path / "bin/prlimit")
    assert bench.host_tool("perf") == str(shell / "perf")
    assert bench.host_command("perf") == str(shell / "perf")
    assert bench.host_tool_version("perf")["version"] == "perf 1.0"
    assert bench.host_output(["git", "--version"]) == "git 1.0"
    bench.host_tool_version.cache_clear()


def test_flake_path_names_the_tools_it_lacks(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, _restore_path: None
) -> None:
    path = tmp_path / "bench-path"
    fake_tools(path / "bin", ("sh", "cmake", "ninja"))
    flake_packages(monkeypatch, {"bench-path": path})
    with pytest.raises(SystemExit, match=r"lacks tclsh, make, .*--host-path"):
        bench.configure_path(False, tmp_path / "state")


def test_flake_path_without_nix_points_to_host_path(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, _restore_path: None
) -> None:
    def flake_package(*_: object, **__: object) -> Path:
        raise toolchain.ToolchainError("nix build failed")

    monkeypatch.setattr(toolchain, "flake_package", flake_package)
    with pytest.raises(SystemExit, match="nix build failed\n--host-path"):
        bench.configure_path(False, tmp_path / "state")


def test_host_path_keeps_the_shell(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, _restore_path: None
) -> None:
    flake_packages(monkeypatch, {})
    clang, benchmark = dict(bench.CLANG_ENV), dict(bench.BENCHMARK_ENV)
    bench.configure_path(True, tmp_path / "state")
    assert clang == bench.CLANG_ENV and benchmark == bench.BENCHMARK_ENV
    assert bench.TOOL_PATH == {"store": None, "bolt": None}
    assert bench.base_environment() == dict(os.environ)


def test_bolt_comes_from_the_flake_unless_named(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, _restore_path: None
) -> None:
    path = tmp_path / "bench-path"
    fake_tools(path / "bin", bench.PATH_TOOLS)
    bolt = tmp_path / "bolt"
    flake_packages(monkeypatch, {"bench-path": path, "bolt": bolt})
    monkeypatch.delenv("LLVM_BOLT", raising=False)
    bench.configure_path(False, tmp_path / "state", bolt=True)
    assert bench.bolt_tool() == str(bolt / "bin/llvm-bolt")
    monkeypatch.setenv("LLVM_BOLT", "/mine/llvm-bolt")
    assert bench.bolt_tool() == "/mine/llvm-bolt"


@pytest.mark.parametrize(
    ("argv", "host"),
    [([], False), (["--host-path"], True), (["--toolchain", "path"], True)],
)
def test_main_configures_the_path_first(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, argv: list[str], host: bool
) -> None:
    calls: list[tuple[bool, Path]] = []
    monkeypatch.setattr(
        bench, "configure_path", lambda host, state, **_: calls.append((host, state))
    )
    monkeypatch.setattr(bench, "configure_toolchain", lambda *_: None)
    monkeypatch.setattr(bench, "host_tool", any_host_tool)
    monkeypatch.setattr(bench, "run_benchmarks", lambda _args: None)
    monkeypatch.setattr(sys, "argv", ["bench.py", "--state", str(tmp_path), *argv])
    bench.main()
    assert calls == [(host, tmp_path.resolve())]
