from __future__ import annotations

import runpy
import shutil
import subprocess
import sys
from collections.abc import Callable
from pathlib import Path
from typing import cast

import pytest

DRIVER = Path(__file__).resolve().parents[2] / "llpc"
type Main = Callable[[list[str]], int]


def _without_default_target(command: list[str]) -> list[str]:
    return [arg for arg in command if arg != "--target=x86_64-apple-macos"]


@pytest.fixture
def driver(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path
) -> tuple[Main, list[list[str]]]:
    monkeypatch.chdir(tmp_path)
    commands: list[list[str]] = []

    def run(command: list[str], *, check: bool) -> None:
        assert check
        commands.append(command)
        output = command[command.index("-o") + 1]
        if output != "-":
            Path(output).write_text("; generated output\n", encoding="utf-8")

    monkeypatch.setattr(subprocess, "run", run)
    return cast(Main, runpy.run_path(str(DRIVER))["main"]), commands


@pytest.mark.parametrize(
    ("options", "output", "stages"),
    [([], "a.out", 4), (["-S"], "main.s", 2), (["-c"], "main.o", 3)],
)
def test_output_modes(
    driver: tuple[Main, list[list[str]]], options: list[str], output: str, stages: int
) -> None:
    main, commands = driver
    assert main([*options, "main.cpp"]) == 0
    assert len(commands) == stages
    assert Path(output).exists()
    assert "-emit-llvm" in commands[0]
    assert commands[1][:2] == [sys.executable, str(DRIVER.with_name("cg_test.py"))]
    assert not Path(commands[0][-1]).parent.exists()


@pytest.mark.parametrize(
    "option", [["--regalloc", "two-phase"], ["--regalloc=two-phase"]]
)
def test_allocator_option_only_reaches_backend(
    driver: tuple[Main, list[list[str]]], option: list[str]
) -> None:
    main, commands = driver
    assert main([*option, "main.c"]) == 0
    backend = commands[1]
    assert backend[backend.index("--regalloc") + 1] == "two-phase"
    for command in (commands[0], *commands[2:]):
        assert not any(arg.startswith("--regalloc") for arg in command)


@pytest.mark.parametrize("feature", ["stack-coloring", "x86-isel-am-protect"])
@pytest.mark.parametrize(
    ("options", "enabled"),
    [
        ([], True),
        (["--no-stack-coloring"], False),
        (["--no-stack-coloring", "--stack-coloring"], True),
    ],
)
def test_boolean_option_only_reaches_backend(
    driver: tuple[Main, list[list[str]]],
    options: list[str],
    enabled: bool,
    feature: str,
) -> None:
    main, commands = driver
    options = [option.replace("stack-coloring", feature) for option in options]
    assert main([*options, "main.c"]) == 0
    assert (f"--no-{feature}" in commands[1]) is not enabled
    for command in (commands[0], *commands[2:]):
        assert not any(feature in arg for arg in command)


@pytest.mark.parametrize("option", ["-S", "-c"])
def test_multiple_sources_and_explicit_output(
    driver: tuple[Main, list[list[str]]], option: str
) -> None:
    main, commands = driver
    assert main([option, "dir/first.cpp", "second.c"]) == 0
    suffix = ".s" if option == "-S" else ".o"
    assert Path("first" + suffix).exists() and Path("second" + suffix).exists()
    commands.clear()
    assert main([option, "main.cpp", "-ocustom name"]) == 0
    assert commands[-1][-1] == "custom name"
    assert Path("custom name").exists()


NO_HARDENING = [
    "-fno-stack-protector",
    "-fno-stack-clash-protection",
    "-fzero-call-used-regs=skip",
]


def test_flags_and_link_order(driver: tuple[Main, list[list[str]]]) -> None:
    main, commands = driver
    assert (
        main(
            [
                "-D",
                "NAME=two words",
                "-I",
                "include dir",
                "-DN=1",
                "-Iother",
                "-std=c++20",
                "-O2",
                "-pthread",
                "main.cpp",
                "support.o",
                "-Wl,--start-group",
                "libfirst.a",
                "-l",
                "second",
                "-lthird",
                "-Wl,--end-group",
                "-L",
                "library dir",
                "-Lother",
                "-o",
                "program",
            ]
        )
        == 0
    )
    frontend, _, assembler, linker = commands
    # No hardening first, so that flags given on the command line win.
    assert frontend[1:4] == NO_HARDENING
    assert _without_default_target(frontend)[4:13] == [
        "-O1",
        "-D",
        "NAME=two words",
        "-I",
        "include dir",
        "-DN=1",
        "-Iother",
        "-std=c++20",
        "-O2",
    ]
    assert "-pthread" in frontend and "-pthread" in assembler
    assert Path(linker[0]).name == "clang++"
    assert _without_default_target(linker)[1:] == [
        "-pthread",
        assembler[-1],
        str(Path("support.o").absolute()),
        "-Wl,--start-group",
        str(Path("libfirst.a").absolute()),
        "-l",
        "second",
        "-lthird",
        "-Wl,--end-group",
        "-L",
        "library dir",
        "-Lother",
        "-o",
        "program",
    ]
    assert "-lthird" not in frontend and "-std=c++20" not in assembler


@pytest.mark.parametrize(
    ("options", "forwarded"),
    [
        (["-target", "x86_64-apple-macos11"], ["-target", "x86_64-apple-macos11"]),
        (
            ["--target", "x86_64-apple-macos11"],
            ["--target=x86_64-apple-macos11"],
        ),
        (
            ["--target=x86_64-apple-macos11"],
            ["--target=x86_64-apple-macos11"],
        ),
        (["-arch", "x86_64"], ["-arch", "x86_64"]),
        (["-march=x86-64-v2"], ["-march=x86-64-v2"]),
        (["-mcpu=x86-64-v2"], ["-mcpu=x86-64-v2"]),
        (["-mtune=generic"], ["-mtune=generic"]),
    ],
)
def test_target_options_reach_frontend_assembler_and_linker(
    driver: tuple[Main, list[list[str]]],
    options: list[str],
    forwarded: list[str],
) -> None:
    main, commands = driver
    assert main([*options, "main.c"]) == 0
    for command in (commands[0], commands[2], commands[3]):
        start = command.index(forwarded[0])
        assert command[start : start + len(forwarded)] == forwarded


def test_frontend_follows_source_language(driver: tuple[Main, list[list[str]]]) -> None:
    main, commands = driver
    assert main(["-c", "source.c", "source.cpp"]) == 0
    assert Path(commands[0][0]).name == "clang"
    assert Path(commands[3][0]).name == "clang++"


def test_x_language_overrides_source_suffix_and_accepts_extensionless_input(
    driver: tuple[Main, list[list[str]]],
) -> None:
    main, commands = driver
    assert main(["-c", "-xc++", "generated", "-x=c", "source.cpp"]) == 0
    assert Path(commands[0][0]).name == "clang++"
    assert _without_default_target(commands[0])[4:7] == ["-O1", "-x", "c++"]
    assert Path(commands[3][0]).name == "clang"
    assert _without_default_target(commands[3])[4:7] == ["-O1", "-x", "c"]


def test_x_none_restores_suffix_inference(driver: tuple[Main, list[list[str]]]) -> None:
    main, commands = driver
    assert main(["-c", "-x", "c", "first.c", "-x", "none", "second.cpp"]) == 0
    assert Path(commands[0][0]).name == "clang"
    assert _without_default_target(commands[0])[4:7] == ["-O1", "-x", "c"]
    assert Path(commands[3][0]).name == "clang++"
    assert "-x" not in commands[3]


def test_link_existing_objects(driver: tuple[Main, list[list[str]]]) -> None:
    main, commands = driver
    assert main(["main.o", "-lm", "-o", "program"]) == 0
    assert len(commands) == 1
    assert _without_default_target(commands[0])[1:] == [
        str(Path("main.o").absolute()),
        "-lm",
        "-o",
        "program",
    ]


@pytest.mark.parametrize("failed_stage", [0, 1, 2, 3])
def test_failure_stops_pipeline_and_cleans_up(
    monkeypatch: pytest.MonkeyPatch, failed_stage: int
) -> None:
    commands: list[list[str]] = []

    def run(command: list[str], *, check: bool) -> None:
        assert check
        commands.append(command)
        if len(commands) == failed_stage + 1:
            raise subprocess.CalledProcessError(7, command)
        Path(command[-1]).write_text("; generated output\n", encoding="utf-8")

    monkeypatch.setattr(subprocess, "run", run)
    main = cast(Main, runpy.run_path(str(DRIVER))["main"])
    assert main(["main.cpp"]) == 7
    assert len(commands) == failed_stage + 1
    assert not Path(commands[0][-1]).parent.exists()


@pytest.mark.parametrize(
    "args", [[], ["-o"], ["-I"], ["-c", "a.c", "b.c", "-o", "a.o"]]
)
def test_invalid_arguments(
    driver: tuple[Main, list[list[str]]], args: list[str]
) -> None:
    main, commands = driver
    with pytest.raises(SystemExit) as error:
        main(args)
    assert error.value.code == 2
    assert not commands


def test_clang_ir_reaches_codegen_unchanged(monkeypatch: pytest.MonkeyPatch) -> None:
    source = (
        'target triple = "x86_64-unknown-linux-gnu"\n'
        '@message = constant [4 x i8] c" #1\\00"\n'
        'define range(i32 0, 2) i32 @"quoted #2"(ptr captures(none) %p) #0 {\n'
        "  %x = load i32, ptr @value, !tbaa !5\n"
        "  ret i32 %x, !dbg !6\n}\n"
        "attributes #0 = { nounwind }\n!5 = !{}\n!6 = !{}\n"
    )
    commands: list[list[str]] = []

    def run(command: list[str], *, check: bool) -> None:
        assert check
        commands.append(command)
        if len(commands) == 1:
            Path(command[-1]).write_text(source, encoding="utf-8")
        else:
            assert Path(command[2]).read_text(encoding="utf-8") == source

    monkeypatch.setattr(subprocess, "run", run)
    main = cast(Main, runpy.run_path(str(DRIVER))["main"])
    assert main(["-S", "main.cpp"]) == 0
    assert len(commands) == 2


@pytest.mark.skipif(
    shutil.which("clang") is None or shutil.which("clang++") is None,
    reason="requires clang and clang++",
)
@pytest.mark.parametrize("debug_flags", [[], ["-gline-tables-only"]])
def test_real_cpp_pipeline(tmp_path: Path, debug_flags: list[str]) -> None:
    (tmp_path / "config.h").write_text("#define EXPECTED 42\n")
    source = tmp_path / "main.cpp"
    source.write_text(
        '#include "config.h"\n'
        'extern "C" int abs(int);\n'
        "int expected = EXPECTED;\n"
        "int main(int argc, char **) { return abs(argc - VALUE) - expected; }\n"
    )
    base = [sys.executable, str(DRIVER), str(source), "-I", str(tmp_path), "-DVALUE=43"]
    base.extend(debug_flags)
    for mode, output in [("-S", "main.s"), ("-c", "main.o")]:
        subprocess.run([*base, mode, "-o", str(tmp_path / output)], check=True)
        assert (tmp_path / output).stat().st_size > 0
    executable = tmp_path / "program"
    linker_flags = [] if sys.platform == "darwin" else ["-Wl,--as-needed"]
    subprocess.run([*base, *linker_flags, "-lm", "-o", str(executable)], check=True)
    subprocess.run([str(executable)], check=True)
