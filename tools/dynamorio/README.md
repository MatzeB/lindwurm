# DynamoRIO instruction profiler

This directory supplies the default profiler for `scripts/bench.py --profile`
(and `-e ''`, `--profile-summary`, `--instruction-db`). The old `--callgrind`
and `--callgrind-summary` options remain aliases; use `--profiler callgrind`
to select Valgrind explicitly. `default.nix` describes the pinned upstream
DynamoRIO source and our C client; the root flake.nix calls it with its
input `nixpkgs-dynamorio`, which the root flake.lock pins to a nixpkgs 26.05
revision, and its package `dynamorio` joins both: `nix build .#dynamorio`
from the repository root. bench.py builds it once per state directory
(doc/bench.md, "Toolchain"). Until 2026-10-29 this directory was a flake of
its own with the same revision; the store paths and the client's bytes are
the same. Nothing executes benchmark programs during a derivation. No DynamoRIO sources are
vendored. The client and packaging are BSD-3-Clause (see LICENSE); fetched
DynamoRIO carries its own BSD license and third-party notices.

`nix run .#dynamorio -- drrun ...` runs the pinned launcher.
`nix develop .#dynamorio` provides its SDK, CMake, Ninja, clang,
LLVM and Valgrind. To develop the client without rebuilding the runtime:

```sh
cmake -S tools/dynamorio/client -B /tmp/instruction-counts \
  -DDynamoRIO_DIR="$DynamoRIO_DIR"
cmake --build /tmp/instruction-counts
```

The build uses clang because upstream's configuration misdetects GCC's C23
`bool`. Disabling builtin recognition avoids a forbidden libc dependency in
DynamoRIO's freestanding core. The exact elfutils submodule is fetched
separately, and installed stock clients get extension RUNPATHs. These are
packaging fixes, not changes to DynamoRIO itself.

The client instruments each basic block with an atomic counter, and materializes
ordinary x86 conditional predicates inline with `setcc`. Register-dependent
branches use DynamoRIO's conditional-branch callback. Disabling jump and call
elision retains the original instruction addresses. Records expand block
counts to offsets at process exit. Shared-object blocks contribute to total
Ir but do not emit individual rows. Multiple translated copies of an address
are summed by the reader. Atomic counters support threads; the experimental
`--single-thread` option rejects creation of another thread and is not used by
bench.py.

A fork child resets inherited counters. Before execve or execveat the client
writes and clears a segment, whether exec succeeds or fails. Exclusive file
creation prevents a new client in the same PID from overwriting the previous
image's segments. Each segment names its executable, and the Python reader
only attributes matching images to the benchmark. Exec with live sibling
threads is explicitly rejected: safely separating their concurrent prefix
and suffix needs a stronger protocol. Programs must wait for their children
and propagate child failures. Fatal root signals and unexpected root exit
codes never enter the cache. The validated process protocol is libc fork
followed by execve. vfork and CLONE_VFORK (including posix_spawn paths using
clone/clone3) are rejected before the syscall. Other raw clone-based process
creation is outside this supported protocol; background children must not outlive
the benchmark. Dynamic self-modifying code and JIT instruction
addresses are outside the ELF/objdump interface.

REP-prefixed string operations count as one machine instruction, including
zero-count REP. Callgrind instead counts its translated loop iterations;
`scripts/profile_compare.py` exposes these rows as a policy difference.
Do not compare whole-process totals as though these conventions were identical.
Callgrind can also attribute ELF init/fini/PLT instructions to its unknown
object, whereas DynamoRIO attributes them to their actual image. The shared
reader recovers unknown-object rows when direct PLT calls prove a unique
load bias, or the ELF executable type proves fixed addresses. It never
guesses a mapping or repairs legacy PLT propagation. Ordinary
function rows and conditional branches can be compared directly with
Callgrind's `--skip-plt=no` policy used by bench.py.

Raw segments start with comment metadata (`image`, `pid`, `reason`, `total`,
`main`), followed by `offset,count,taken,fallthrough` CSV. Offsets are relative
to the main module's load base; the adapter adds the lowest ELF PT_LOAD virtual
address, including for non-PIE executables. Empty branch fields mean an
instruction is not a conditional branch. A JSON manifest lists all disjoint
segments, whole-process Ir, each segment's main/other-image totals, and tool
identity. The shared adapter emits the same nine-column instruction rows as
Callgrind, using `scripts/asm_summary.py` for classification.

Run the integration gates with:

```sh
bash scripts/test.sh test/unit/test_dynamorio.py
python scripts/profile_compare.py --out /tmp/profile-comparison -- \
  --external-flake hello=test/bench_external -c llc --march x86-64-v3
```

The tests skip when Nix or the locked build is unavailable. Performance and
accuracy evidence, machine details and remaining limitations belong in
`doc/benchmark_log.md`, not here. AVX-512 decoding is supported by the pinned
runtime; execution requires actual host support and is not emulated.

The pinned runtime follows successful execve, but not successful execveat.
Failed execveat attempts are still segmented correctly. A missing terminal
process segment rejects a successful execveat run instead of publishing a
partial profile; fexecve implementations using execveat have the same limit.
This is an explicit compatibility limit until upstream execveat following
is available. Ordinary exec-family libc wrappers that reach execve work.

Policy failures report DYNAMORIO with a `--profiler callgrind` alternative;
setup failures report SETUP with the same hint. No partial profile is cached.
The client also saves failures as `counts.PID.TID.error` alongside segments,
with the PID, TID, image, syscall and clone flags. The reader checks these
before accepting any root exit status: redirected/closed application stderr
and an ignored child failure cannot hide a rejection. In particular, `popen`
may use the rejected CLONE_VFORK path even when ordinary fork works. Callgrind
may reject that workload too if libc bypasses its `pthread_atfork` probe.
Nix with flakes enabled is required for the default; a suite dev shell need
not include DynamoRIO because the root flake supplies it independently.
