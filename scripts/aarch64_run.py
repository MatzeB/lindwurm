#!/usr/bin/env python3
"""Link AArch64 Linux code and run it under QEMU.

    nix develop .#aarch64 -c python scripts/aarch64_run.py FILE...
        [--dynamic] [--cxx] [--one-insn-per-tb] [-- ARGUMENT...]

Links the files, assembly (`.s`, for the same processor), objects (`.o`)
or LLVM IR (`.ll`, which `llc -mtriple=aarch64-linux-gnu -mcpu=neoverse-v2`
compiles first), with the C runtime, glibc and its libm into a program,
statically unless `--dynamic`, runs it with `qemu-aarch64` and exits with
its status, its output passed through. `--one-insn-per-tb` has QEMU
translate one instruction at a time, to tell a fault of QEMU's from one of
the code.

The tools come from the flake's `aarch64` shell, apart from the others:
`LINDWURM_AARCH64_LINUX_CC` names the cross compiler driver that links,
`LINDWURM_AARCH64_LINUX_STATIC` the directory of static glibc. `tools()` is
None outside that shell, so that run tests can skip; `link()` and `run()`
are the two steps for them. A dynamic program finds its loader by the
absolute store path written into it, which QEMU opens on this machine.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
import tempfile
from collections.abc import Sequence
from dataclasses import dataclass
from pathlib import Path

LLC_OPTIONS = ("-mtriple=aarch64-linux-gnu", "-mcpu=neoverse-v2", "-filetype=obj")
# Neoverse V2's architecture: the GCC driver passes no `-mcpu` to GNU as.
CC_OPTIONS = ("-march=armv9-a",)
TIME_LIMIT = 60


@dataclass(slots=True, frozen=True)
class Tools:
    cc: str
    static_libraries: str
    qemu: str
    llc: str | None


def tools() -> Tools | None:
    """The cross tools, or None where one of them is missing."""
    cc = os.environ.get("LINDWURM_AARCH64_LINUX_CC")
    static = os.environ.get("LINDWURM_AARCH64_LINUX_STATIC")
    qemu = shutil.which("qemu-aarch64")
    if not cc or not static or qemu is None or not Path(cc).exists():
        return None
    return Tools(cc, static, qemu, shutil.which("llc"))


def link(
    tools: Tools,
    inputs: Sequence[Path],
    output: Path,
    *,
    dynamic: bool = False,
    cxx: bool = False,
) -> None:
    """Link `inputs` into the program `output`; raises CalledProcessError
    with the tools' messages where one of them fails."""
    objects: list[str] = []
    for path in inputs:
        if path.suffix == ".ll":
            if tools.llc is None:
                raise FileNotFoundError("llc is needed for LLVM IR inputs")
            obj = output.with_name(f"{output.name}.{path.stem}.o")
            _run([tools.llc, *LLC_OPTIONS, str(path), "-o", str(obj)])
            objects.append(str(obj))
        else:
            objects.append(str(path))
    static = [] if dynamic else ["-static", f"-L{tools.static_libraries}"]
    # The assembler takes the instructions of the processor llc and our
    # backend compile for, LSE and RCPC among them.
    libraries = [*(["-lstdc++"] if cxx else []), "-lm"]
    _run([tools.cc, *CC_OPTIONS, *static, *objects, *libraries, "-o", str(output)])


def run(
    tools: Tools,
    program: Path,
    arguments: Sequence[str] = (),
    *,
    one_insn_per_tb: bool = False,
) -> subprocess.CompletedProcess[bytes]:
    """Run `program` under QEMU, capturing its output; `one_insn_per_tb`
    makes QEMU translate one instruction at a time (doc/aarch64_testing.md)."""
    options = ["-one-insn-per-tb"] if one_insn_per_tb else []
    return subprocess.run(
        [tools.qemu, *options, str(program), *arguments],
        capture_output=True,
        timeout=TIME_LIMIT,
        check=False,
    )


def _run(command: list[str]) -> None:
    subprocess.run(command, check=True, capture_output=True)


def main(argv: list[str] | None = None) -> int:
    arguments = sys.argv[1:] if argv is None else argv
    program_arguments: list[str] = []
    if "--" in arguments:
        at = arguments.index("--")
        arguments, program_arguments = arguments[:at], arguments[at + 1 :]
    dynamic = "--dynamic" in arguments
    single = "--one-insn-per-tb" in arguments
    inputs = [
        Path(a)
        for a in arguments
        if a not in ("--dynamic", "--cxx", "--one-insn-per-tb")
    ]
    found = tools()
    if found is None or not inputs:
        print(__doc__, file=sys.stderr)
        return 2
    with tempfile.TemporaryDirectory() as directory:
        program = Path(directory) / "program"
        try:
            link(found, inputs, program, dynamic=dynamic, cxx="--cxx" in arguments)
        except subprocess.CalledProcessError as error:
            sys.stderr.buffer.write(error.stderr or b"")
            return 2
        result = run(found, program, program_arguments, one_insn_per_tb=single)
    sys.stdout.buffer.write(result.stdout)
    sys.stderr.buffer.write(result.stderr)
    return result.returncode


if __name__ == "__main__":
    sys.exit(main())
