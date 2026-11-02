# Port plan: llvm2mir and the test driver

Reference: Python `isel/llvm2mir.py` (857 lines) with `isel/state.py`, `isel/calls.py`,
`isel/infinite_loops.py`, `llvm_analysis/branch_probability.py`, `mir/state_join.py`,
`mir/arbitrary.py`, and `cg_test.py` for the driver. Milestone 1 of the generic MIR
(`doc/generic_mir_port_plan.md`) is done: the generic dialect parses, verifies and prints
identically to Python for the 284 non-x86 `.mi` files.

## Oracle

`cg_test.py --stop-after=isel.llvm2mir.llvm2mir X.ll` prints the generic MIR of each
function. 510 of the 514 `.ll` files below `test/` produce output (about 200k lines; the four
failures are Python errors on `test/unit/inputs/bench_*.ll`). The Rust result must match byte
for byte; the stages before it (`x86_strength_reduce`) are the existing LSR port, which
matches Python for 502 of 514 files, so differences from that stage are tracked separately.
Operation frequency in the oracle (descending): iconst, call, global, icmp, load, return, add,
store, constant, gep, br, and, state_join, fconst, arbitrary, zext, select, builtin_call,
ptr_add, then a long tail (vectors, atomics, EH, switch, inline asm, indirect_br).

## Driver

`src/bin/cg_test.rs` mirrors the part of `cg_test.py` that exists in Rust:

- input `.ll`: parse, `x86_strength_reduce` per defined function, `llvm2mir`, print (stages
  after `llvm2mir` are not ported; `--stop-after` for them is an error);
- input `.mi`: parse, verify, run the `--run-pass=` list (only the empty list for now), print;
- `--function`, `-o`, `--list-passes`, RUN header options;
- `--check` / `--update` with the output blocks of `mir/output_blocks.py`
  (`// ```output` fences, `.err` file, unified diff), so `.mi` tests with a RUN line whose
  passes are available can run.

## llvm2mir slices

Each slice is compared against the oracle with a script that counts exactly matching files;
the difference is in the commit message.

1. Skeleton: function, blocks, block arguments, state chain (`state.rs`), return/br,
   constants (`iconst`, `global`, `constant`, `undef`, `poison`, `fconst`), arithmetic and
   casts, `icmp`/`select`, branch probabilities (`llvm_analysis/branch_probability.rs`),
   end-infinite-loops, data block (closure of referenced declarations and globals).
2. Memory: load, store, gep/ptr_add, alloca, parallel loads, constant-global loads,
   state-free calls.
3. Calls: `call`, `builtin_call`, `inline_asm_call`, callee properties, ABI attributes,
   `invoke`/EH, `switch`, `indirect_br`, `thread_local`.
4. Vectors, aggregates, atomics, remaining rare operations, strictfp / lifetime validation.

LLVM types and constants stay canonical text in MIR (`Type::Llvm`, `DataValue`), as decided
in the generic MIR plan; the llvm_print type and constant printers produce them.
