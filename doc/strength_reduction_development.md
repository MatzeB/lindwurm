# Strength reduction

`x86.strength_reduction.x86_strength_reduce` is a port of Python's
`llvm_transform/strength_reduction.py` that follows it step by step, so that a change in Python
can be ported where it was made.

## Where things are

| Python | Rust |
| --- | --- |
| `strength_reduce`, `_prepare`, `_Instance.plan`, `_Instance.implement` | `src/llvm_transform/strength_reduction.rs`: `strength_reduce`, `prepare`, `Instance::plan`, `Instance::implement` |
| collecting the uses, formulas, the solver (second half of `plan()`) | `plan_lsr_solution` in `linked_lsr_solution.rs`, with `src/llvm_analysis/{iv_users,lsr_fixups,lsr_candidates,lsr_chains,lsr_selection,lsr_registers,lsr_formula,lsr_policy}.rs` |
| `_rewrite`, `_rewrite_phi`, `_expand_fixup`, `_generate_chain` | `implement_lsr_solution` in `linked_lsr_solution.rs`, `lsr_expand/scheduler/{application,chains,compared}.rs`, `linked_phi_edges.rs` |
| `lsr_expand.py` (`Expander`) | `lsr_expand.rs`, `lsr_expand/` |
| `_optimize_shadow_iv`, `_optimize_loop_term_cond`, `_optimize_max` | `linked_shadow_iv.rs`, `linked_exit_conditions.rs`, `linked_maximum_bounds.rs` |
| `_delete_dead`, `_delete_dead_phis` | `dce.rs`: `delete_dead`, `delete_dead_phis` |
| `sink_joined_increments`, `_move_increments`, `_replace_congruent_phis`, `_rewrite_exit_values` | `linked_congruent_ivs.rs`, `linked_increment_placement.rs`, `linked_exit_values.rs` |
| `loop_simplify.py` (`simplify_loop`, `form_lcssa`, `remove_trivial_phis`) | `linked_loop_simplify.rs`, `linked_lcssa.rs`, `linked_phi_cleanup.rs` |
| `isel/preparation.py` (`lower_geps`) | `linked_gep.rs` |
| `llvm_analysis/recurrence.py` | `src/llvm_analysis/recurrence.rs`, `recurrence/` |

Paths without a directory are in `src/llvm_transform/`. Where the Rust code is built differently
from Python's (the analysis is suspended while the module changes, the rewrite works from a
snapshot, names are made unique at sync points, ...) is listed in the module documentation of
`src/llvm_transform/strength_reduction.rs`.

## State

Against the pinned Python (`git submodule status`):

- The IR after the stage equals Python's on the 400 corpus files of the samples with seeds
  2026 to 2033 and on all but four of the test inputs. Those four differ in the print or in GEP
  lowering: `uselistorder` directives (`debug_records.ll`), an empty phi (`exceptions.ll`), and a
  `getelementptr (..., i64 0)` constant Python keeps (`field_copies_check.ll`,
  `store_runs_check.ll`). The assembly of all of them is equal.
- The plans (see the debug dump below) are equal on the test inputs. On the corpus sample two
  files differ in the order of a sum's terms: `7dcbf16b`, where Python's own order changes from
  run to run, and `1c37f379` (`mdct_forward`).
- Bugs of Python that Rust copies, and places where Rust could do better, are in
  `TODO_PYTHON.md`.

## Checking a change

Rust copies the pinned Python, also where Python is wrong; a suspected Python bug goes into
`TODO_PYTHON.md`. A change is right when the stage output is Python's:

```sh
cargo build
# the stage alone, every test input (the oracle is cached in WORKDIR; use a fresh one after
# moving the pin)
python/.venv/bin/python scripts/llvm2mir_compare.py WORKDIR \
    --stop-after=x86.strength_reduction.x86_strength_reduce
# the whole pipeline
python/.venv/bin/python scripts/llvm2mir_compare.py WORKDIR --asm
# a sample of the benchmark corpus (TODO.md says where it comes from)
python/.venv/bin/python scripts/llvm2mir_compare.py WORKDIR --asm \
    --corpus ~/dev/llparse_bench_ll --sample 50 --seed 2026
```

`cargo build` makes the debug `cg_test` the script runs, which verifies the IR between passes.
Two corpus files (`1c37f379`, `8c1b7556`) fail that verifier after a later pass because of a
Python bug Rust copies (`TODO_PYTHON.md`); compare them with `LLPARSE_VERIFY=0`.

When the IR differs, compare the plans first. Both sides print, per loop, the uses with their
initial formulas (`LSR on loop %header:`) and the chosen plan (`LSR function %header:`):

```sh
LLPARSE_LSR_DEBUG=1 target/debug/cg_test \
    --stop-after=x86.strength_reduction.x86_strength_reduce FILE.ll > rust.txt
python/.venv/bin/python scripts/lsr_debug_python.py \
    --stop-after=x86.strength_reduction.x86_strength_reduce FILE.ll > python.txt
```

`--function=NAME` restricts both to one function. Equal plans and different IR point at the
rewrite (expansion order, reuse of existing values, what is deleted); different plans at the
analysis or the candidates. Two things that looked like differences of the pass and were not:

- The order of a value's uses. Python appends a use when an operand is set, and makes the uses
  of forward references when the function has been read; several decisions take the first use
  that qualifies. A pass that sets operands in another order than Python changes later
  decisions.
- The order of a sum's terms is the order in which the analysis first met them (their rank),
  so describing values in another order than Python changes the dump and the order the
  expander emits a sum in.

## Timing

`LLPARSE_TIMING=1` prints the time per stage. Python's caches of the recurrence analysis live as
long as a loop is reduced; Rust keeps the same ones (`src/llvm_transform/loop_analysis.rs`).
