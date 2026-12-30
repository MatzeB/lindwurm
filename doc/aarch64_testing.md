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

### Exception tests on a Mac

Run the three modules of the exception test in
`test/unit/test_aarch64_run.py`. Use an arm64 Mac with the command
line tools and LLVM 23. Build the assembly in a temporary directory
from the checkout root. The triple change is needed for both compilers.

```bash
set -e
out=$(mktemp -d)
for part in throw cleanup check; do
    sed 's/aarch64-unknown-linux-gnu/arm64-apple-macosx14.0/' \
        test/unit/aarch64_run/eh_"$part".ll > "$out/$part.ll"
    python cg_test.py --verify-each --check-regalloc "$out/$part.ll" \
        > "$out/$part.ours.s"
    for mode in O0 O2; do
        llc -"$mode" "$out/$part.ll" -o "$out/$part.$mode.s"
    done
done
run_eh() {
    xcrun clang++ -arch arm64 "$out/throw.$1.s" "$out/cleanup.$2.s" \
        "$out/check.$3.s" -o "$out/run"
    "$out/run"
}
for ref in O0 O2; do
    run_eh "$ref" "$ref" "$ref"
    run_eh ours "$ref" "$ref"
    run_eh "$ref" ours "$ref"
    run_eh "$ref" "$ref" ours
done
run_eh ours ours ours
```

Expect silent success each time. This tests a throw through a plain
frame, a stack argument, a cleanup in a loop, a typed catch and rethrow.
Also use the LLVM test suite inputs in `SingleSource/Regression/C++/EH`.
Link `simple_throw.cpp`, `simple_rethrow.cpp` and `inlined_cleanup.cpp`
with `xcrun clang++ -arch arm64` and compare their output and status
against llc. On Linux, object checks alone can confirm the personality
and LSDA relocations in `__compact_unwind` and the type references in
`__gcc_except_tab`. They cannot test the system unwinder.

### Debug objects and the debug map on a Mac

Only the arm64 Mach-O objects have been checked on Linux. On a Mac, keep
the object at its original path until dsymutil has read the linker's
debug map. From the checkout root with LLVM 23 on PATH, check a TLS
variable and a subprogram from a separate object.

```bash
set -e
out=$(mktemp -d)
sed s/aarch64-unknown-linux-gnu/arm64-apple-macosx14.0/ \
    test/debuginfo/aarch64.ll >"$out/counter.ll"
python cg_test.py "$out/counter.ll" -o "$out/counter.s"
clang -arch arm64 -c "$out/counter.s" -o "$out/counter.o"
clang -arch arm64 -dynamiclib -undefined dynamic_lookup "$out/counter.o" -o "$out/libcounter.dylib"
dsymutil --dump-debug-map "$out/libcounter.dylib"
dsymutil "$out/libcounter.dylib" -o "$out/counter.dSYM"
llvm-dwarfdump --verify "$out/counter.dSYM"
llvm-dwarfdump --debug-info "$out/counter.dSYM"
```

Check that the map names counter.o and the dSYM has read_counter at its
linked address, counter with DW_OP_form_tls_address, and limit at its
data address. The compiler emits no linker debug-map records itself.
