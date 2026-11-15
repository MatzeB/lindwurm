# Design documents

One document per topic: what a pass does, why it is shaped the way it is,
and what is left. A module's docstring states its interface and
requirements; the document behind it holds the algorithm, the reasoning and
the ideas. Generic documents stay target-neutral; what a target adds goes
into `doc/<target>_<topic>.md`. Design documents carry no benchmark
results: those date quickly and go into `doc/benchmark_log.md`, with the
commit they measure.

| Document | Covers |
|---|---|
| `doc/isel.md` | LLVM-to-MIR transfer, state chain, block arguments, and the earlier generic selector design |
| `doc/switch_lowering.md` | Switch lowering plans, LLVM research, and remaining backend integration |
| `doc/passes.md` | Pass execution, hooks, printing, and stop-boundary ordering |
| `doc/mir_tests.md` | Standalone MIR captures, unified pass driver, literal output tests and updates |
| `doc/mir_syntax.md` | Complete MIR text grammar, dialect imports, and operation spellings |
| `doc/mir_self_contained.md` | MIR after `llvm2mir`: compilation-unit data, function and operation properties, symbol references, captures and enforcement |
| `doc/mir_verify.md` | MIR register constraints, lifetimes, and final SSA verification |
| `doc/arbitrary_and_undef.md` | Undef, poison and freeze in generic MIR (LLVM's rules, the rewrites that freeze), `ARBITRARY` as `freeze(undef)` in target MIR after selection: uncommitted and committed instances, selection to immediates, what is left |
| `doc/stack_coloring.md` | Stack-object coverage guarantees, contents SSA reconstruction, and interference-based coloring |
| `doc/x86_stack_coloring.md` | Stack access modeling, frame offset sharing, callee-save exclusions, and coloring switches |
| `doc/regalloc_check.md` | Checking that register allocation preserved value flow (`--check-regalloc`) |
| `doc/regalloc_ideas.md` | Proposals for the allocator's spill choices, with root-cause evidence, the default-off experiments (`--regalloc-experiment`), and the regression ledger a change needs |
| `doc/x86_isel.md` | x86 instruction selection: operand forms, addresses, arithmetic, comparisons, flag reuse, calls, thread-local variables per TLS model |
| `doc/x86_vectors.md` | Fixed SSE2 vectors, wide memory legalization, benchmark priorities, and the remaining vector work |
| `doc/vector_legalization.md` | Vector legalization by type and operation actions after LLVM's LegalizeTypes: the design, the unrolling decision, the steps that replaced the per-graph scalar fallback, what is left |
| `doc/x86_emit.md` | x86 assembly emission: ELF and Mach-O from the target triple, the format descriptor, global data (layout, relocations, sections, linkage), cross-target `llpc` |
| `doc/x86_unwind.md` | Unwind information: which functions get tables, keeping callee-saved values recoverable on paths without a return, CFI rows from the final code, the LSDA, Mach-O, and the plan |
| `doc/infinite_loops.md` | Infinite loops: a never-taken way out (`ALWAYS`, `LOOP_INFINITE`), how other compilers model endless loops, the pitfalls and how ours meets them |
| `doc/x86_cmov_conversion.md` | Turning cmov groups of innermost loops into branches: the critical path model, profitability, the rewrite, LLVM differences |
| `doc/x86_macro_fusion.md` | CPU-tuned adjacent flag/branch scheduling, pressure limits, and preserving pairs through select lowering and edge moves |
| `doc/x86_flags.md` | x86 condition codes: negation versus inversion, the floating-point conditions after `ucomis` and those that need two tests |
| `doc/induction.md` | The fixed loop counter rewrites that strength reduction replaced for x86: rotating updates, counting down to the exit |
| `doc/strength_reduction.md` | LLVM's loop strength reduction and our port of it: analysis, uses, formulas, the x86 policy, checking decisions against LLVM, what is left |
| `doc/placement.md` | Code placement: hoisting, sinking, what is pinned |
| `doc/branch_probability.md` | Static branch probabilities: LLVM's BranchProbabilityInfo ported, stored on MIR blocks, consumers, what is left, timing risks |
| `doc/demand_placement.md` | Shared demand placement: convex hulls, SCCs, budgets, and frequency costs |
| `doc/x86_placement.md` | x86 property copying for demand placement |
| `doc/ssa_construction.md` | Lazy SSA construction: variable maps, sealing predecessors, edge inputs, and trivial argument removal |
| `doc/cse.md` | Function-wide CSE and target policies |
| `doc/load_store_combining.md` | Combining narrow loads and stores: what exists, what LLVM combines, the variants ranked by measured frequency, halves of words computed apart, half tests in x86 selection, runs of constant stores, field copies as vectors, floating-point constants selected and stored as integer bits, and where poison keeps generic MIR from a wide access |
| `doc/memory_disambiguation.md` | Whether two accesses can share a byte and whether a load's bytes stay unchanged along the state graph: affine addresses, distinct objects, the bounded walk, and the plan for folds, calls, TBAA and scopes |
| `doc/generic_simplify.md` | Instruction simplification of generic MIR after combinespec's rules, and checking it against their examples |
| `doc/scheduling.md` | Instruction order within blocks: libfirm's normal scheduler, loop-carried values |
| `doc/x86_cse.md` | The x86 policy: `cmp` sharing the flags of `sub`, recomputing flags |
| `doc/block_layout.md` | Block order for emission: libfirm's greedy scheduler, loop rotation |
| `doc/tail_duplication.md` | Copying small return blocks into the predecessors that jump to them, before and after register allocation |
| `doc/false_dependencies.md` | Zeroing registers an instruction only partly writes, after LLVM's BreakFalseDeps |
| `doc/bench.md` | Benchmark cache layout, process/thread profiles and measurement workflow |
| `doc/bench_lto.md` | Benchmarking under LTO: the proven ThinLTO/full LTO recipes that stop before code generation, symbol resolution, `--lto` in bench.py, cache keys, the staged plan |
| `doc/bench_pgo.md` | Benchmarking with profile-guided IR: clang-trained IR instrumentation, training inputs (`SMALL_PROBLEM_SIZE` or the measured one, flagged), `--pgo` in bench.py, cache keys, reports, what llpc reads from profiles, what is left |
| `doc/benchmark_log.md` | Dated measurements of changes, newest first, with the benchmark setup |
| `doc/llvm_comparison.md` | Why llpc sometimes beats llc, grouped by cause: verified code differences, timing limits and regression-guard proposals |
| `doc/test_performance.md` | What the test suite spends its time on, what made it faster, measurements and what is left |
| `doc/conventions.md` | The long form of the conventions AGENTS.md lists: identity, operands, properties, constants, state, verification, generated files |
| `doc/llvm_constants.md` | LLVM literal constants: the module's constant pool, what is pooled, what stays unpooled |
| `doc/intrinsic_lowering.md` | Intrinsic expansion to ordinary generic MIR before legalization and ABI planning |
| `doc/wide_integers.md` | Wide integer legalization: integers above 64 bits as i64 limbs |
| `doc/state_dag.md` | Parallel loads and state joins: the generic model and source research |
| `doc/x86_state_dag.md` | x86 state DAG integration: lazy selection, folding hazards |
| `doc/regalloc.md` | Register allocation: the allocator as implemented, target hooks, remaining limitations |
| `doc/regalloc_plan.md` | The original comparison of allocator branches and the proposal `doc/regalloc.md` implements |
| `doc/register_pressure.md` | Measuring register pressure of scheduled MIR (`--register-pressure`) |
| `doc/scheduling_plan.md` | Pressure scheduler: design and implementation |
| `doc/scheduling_research.md` | Research for a new basic-block scheduler behind that design |
| `doc/gcc_comparison.md` | GCC's instruction, register and frame choices that could improve our backend |

Other notes: `analysis/README.md`, `asm2mir/README.md`,
`x86/llvmtables/README`, `test/README.md`, and `TODO.md` for open work.
