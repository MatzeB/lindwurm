# Testing AArch64 code on an x86 machine

What is there to link and run AArch64 programs here, and what is missing
for macOS. The tests of the backend itself are `.mi` files with expected
output, as for x86; only a few programs run.

## The `aarch64` shell

`nix develop .#aarch64` (x86-64 Linux only) is a shell of its own, so that
the `default` and `bench` shells do not grow:

- the cross compiler driver of GCC 15 for `aarch64-unknown-linux-gnu`,
  which links with the C runtime, glibc and libgcc of the target, named by
  `LINDWURM_AARCH64_LINUX_CC`;
- static glibc for the target, its directory in
  `LINDWURM_AARCH64_LINUX_STATIC`;
- `qemu-aarch64` (QEMU user mode), which runs a Linux program of the
  target with the host's kernel;
- the pinned LLVM 23 of the `bench` shell, for `llc`, `llvm-mc` and the
  object tools.

All of it comes from the binary cache. A dynamic program names its loader
by an absolute store path, which exists on this machine, so QEMU needs no
library prefix; a static one needs nothing at all.

## Running a program

Pass `--cxx` (or `cxx=True` to `link()`) for C++ exception tests. The
cross driver links libstdc++ after the objects. Static links use the
DWARF unwinder from libgcc_eh.

`scripts/aarch64_run.py FILE...` links assembly, objects or LLVM IR
(compiled by `llc -mcpu=neoverse-v2` first) into a program, statically
unless `--dynamic`, runs it under QEMU and exits with its status. The run
tests in `test/unit/test_aarch64_run.py` use its `link()` and `run()` and
skip where `tools()` finds the shell's tools missing, as in the `bench`
shell that `scripts/test.sh` runs in. To run them:

    nix develop .#aarch64 -c .venv/bin/python -m pytest test/unit/test_aarch64_run.py

Their inputs are `.ll` modules in `test/unit/aarch64_run/`: a leaf
function called by a checker that reports failures with `puts` and returns
their number, and `printf` from glibc. They are compiled by llc for now.
They stay below `test/unit/`, where the tests that compile every module of
`test/` with the x86 backend do not look, until the backend compiles
AArch64.

QEMU says nothing about the program's speed, and as it runs the host's
memory model it does not test weak memory ordering. Nor is it free of
faults of its own: qemu-aarch64 11.1.1 has given a wrong condition for an
SMULH, MADD, CMP and CSET in one translation block, whose values were
each right when read out alone. Where a program gives other values under
QEMU than llc's code, run it again with `--one-insn-per-tb` (QEMU's
`-one-insn-per-tb`, one instruction per translation block, also an option
of scripts/integer_sweep.py) before looking for the fault in the
compiler: a difference that goes away is QEMU's.

## macOS

There is no emulation for macOS here. What works: `llvm-mc
-triple=arm64-apple-macosx14 -filetype=obj` and `clang
--target=arm64-apple-macosx14 -c` assemble AArch64 Mach-O objects (the Nix
wrapper of clang warns about the foreign target and then works), and
`llvm-objdump --macho` reads them back. So macOS output is checked against
llc and by assembling it.

What is missing for more: a Mach-O linker (only GNU ld is in the shells;
LLVM's `ld64.lld` would do) and the SDK, whose `libSystem` stubs any
program links against, and of course a Mac to run on.
