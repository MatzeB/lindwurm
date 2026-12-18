# TODO

## External-codegen options

- Support `-basic-block-sections=all` and the list-file form, along with
  `-basic-block-address-map` and `-unique-basic-block-section-names`.
- Support `-partition-static-data-sections` and `-function-splitting=all`.
- Support `-call-graph-section`.

## Pseudo probes

doc/pseudo_probes.md describes what is done.

### Tail merging and the profile's signal

`merge_identical_blocks()` (`scheduler/block_merging.py`) makes one block out
of several without looking at their probes, and those that not all had are
dropped. llc loses the same kind of probes, about as many of them
(doc/pseudo_probes.md, "Merged code"), so nothing has to change to match it.
Two rules would keep more counts. Both concern whole blocks with different
block probes, and blocks that are the tail of others; a tail with the probes
in front of it loses none.

- Keep them all apart: about 1.1% more code. Keeping calls with different
  call probes apart too makes it 1.2%, for calls that hardly ever run.
- Keep them apart only where both copies run often, at least every second
  time the function is entered: nearly all the runs that merging takes the
  counts of, for an estimated 0.04% more code. Not built.

SimplifyCFG sinks and hoists equal calls with different probes before the
backend sees them, so a rule here protects only what it left apart. Judge one
by two generations: build with it, profile that binary, rebuild with the
profile, and compare speed, size and block counts.

## Benchmark harness: stable external PGO training keys

- Keep frozen measurement campaigns on explicitly pinned original profiles;
  a profile or IR hash mismatch must stop before backend compilation.

## LLVM constant graphs

Module-local literal uniquing covers scalar encodings, immutable aggregates
and pure constant expressions (doc/llvm_constants.md). Reference-bearing
expressions and aggregates remain outside the pool: forward symbol resolution
and block-address stripping mutate their operands. Full LLVMContext-style
uniquing for those graphs needs rekeying, recursive user replacement and
merging when a rewrite makes two constants equivalent. Preserve literal
spellings and symbol use lists if that work is undertaken.
Combined use lists still have linear removal costs in the LLVM mutators.
If profiling exposes a large shared-literal list as a bottleneck, improve
unlinking or batch removal while retaining accurate operand/use links.

## Round leads: CPython interpreter dispatch

`_PyEval_EvalFrameDefault` in `cpython/unpack-list` has a shared computed-goto
dispatch. Selection now folds eligible target reads into the memory jump;
`test/x86/conditions/indirectbr_memory_asm.mi` and its runtime checker cover
both targets, frozen addresses and the ordering/sharing boundaries. The
dated round-leads entry in `doc/benchmark_log.md` records the instruction
evidence and the separate `_sre` build blocker.

- **Dispatch copy `mov r32,eax; mov rax,rsi`, small effort.** The Genoa
  round of the plain build (`codex11_cpython_leads`) found 69 sites in the
  evaluator where the zero-extended opcode goes through EAX into RSI before
  the memory-indirect jump. A patched executable with one `mov r32,esi`
  retires 1% fewer instructions on scimark-sor and nbody, but its cycles
  are within noise over the 26 workloads (0.9992). A compact combine
  changes layout; check local placement before calling it a gain. Other
  single-site controls (DEC for ADD -1, float spill width, digit-load
  order, memo addressing) were neutral, so do not expect the evaluator's
  extra instructions to be cycles. scimark-sor was 6% slower at every
  offset there; the dispatch rules of 2026-11-14 (doc/regalloc_ideas.md,
  "Dispatches under a profile") take that much off its cycles on the
  laptop, and Genoa has to confirm.
- **Decode-to-dispatch copies, medium effort.** After loading the next
  opcode, llpc copies the shifted argument through one register and uses
  another temporary to exchange the argument and Python-stack-pointer
  assignments. llc decodes into its persistent argument register and reloads
  the Python stack pointer directly into its persistent register. Done
  2026-11-15: the handler tails pass their values to the latch all
  handlers jump to, and the loop header's registers did not reach the
  latch's arguments once one of its hundreds of edges brought another
  argument in the wanted register. The join now withholds a register
  only for the argument it is expected to hold there
  (doc/regalloc_ideas.md, "Dispatch latch"; doc/benchmark_log.md,
  2026-11-14 and 2026-11-15).
- **Jump handlers exchange the instruction pointer and the argument,
  small to medium effort.** With the header's registers at the tails,
  the handlers that jump still end in three moves: the next instruction
  pointer is an `lea` of the old one and the argument, and the old one
  is stored into the frame after it, so the new one cannot take its
  register and takes the argument's, which the next argument then wants.
  Storing first frees the register. See whether the scheduler can order a
  last use in a store before the definition that wants its register, or
  whether the allocator should exchange at the definition.

## Round leads: scaled bignum carry masks

CF-aware memory additions are implemented in x86 selection, with
`test/x86/memory/rmw_carry_asm.mi` covering flag-only sums and scheduler
reconstruction across a flag clobber. The remaining scaled-mask lead is
independent of memory folding; the dated round-leads entries of
`doc/benchmark_log.md` preserve both investigations.

- **Scaled-carry masks, medium effort.** The generic constant-select rule
  exposes a shifted zero-extended comparison; llpc uses SETcc and a shift
  where llc shares a mask constant and uses CMOV. A general upper-dword CMOV
  prototype passes the value checks but adds a live constant and another
  callee-save. Focused short inputs regress while longer loops improve, so
  that unconditional rule was rejected. Price constant reuse, loop placement
  and entry preservation before enabling it; do not special-case OpenSSL's
  runtime limb count. `test/x86/arith/carry_idiom.ll:carry_select` is the
  smallest existing input. Temporary fixtures also checked inverted CF,
  a high sign bit, shared booleans and non-CF fallback cases.

## CPython portable-interpreter compiler coverage

The dated CPython suite entry in `doc/benchmark_log.md` preserves the frozen
unit audit. Reduced LLVM inputs are in
`~/dev/compilerbench/cpython/reproducers/`; LLVM accepts them, and llpc
reproduces the reported failures. Fix these boundaries before claiming an
interpreter instruction-count comparison:

- **Small: recurrence sign-proof cycle.** `recurrence-cycle.ll`, reduced
  from `Python/intrinsics.c:import_star`, has a wrapping phi/add counter
  sign-extended for an external lookup. `_compute_extended` asks
  `_known_non_negative`, which re-enters `describe`/`_warm_up` before the
  pending analysis is protected. Break the query cycle conservatively;
  do not raise Python's recursion limit or assume the counter cannot wrap.
- **Small/medium: strict scalar FMA.** `fma.ll`, from `mathmodule.c`, needs
  `llvm.fma.f64`, including a correctly rounded library fallback when FMA
  instructions are unavailable. `llvm.fmuladd` may be unfused and is not
  an interchangeable intrinsic. Add exceptional-value and rounding checks.
- **Medium: vector overflow intrinsic results.**
  `vector-umul-overflow.ll`, from `longobject.c`, needs lane-wise
  `llvm.umul.with.overflow` legalization of the product and overflow vector
  aggregate together. Reuse the scalar arithmetic/aggregate machinery;
  disabling frontend vectorization would hide the coverage boundary.

The experimental tail-call interpreter's ABI is implemented: `preserve_nonecc`
takes LLVM 23's register assignment (`preserve-none.ll` reads R12) and every
`musttail` call jumps or is refused with its reason (doc/x86_isel.md,
"Calls"). clang 23's `ceval.c` with `Py_TAIL_CALL_INTERP` compiles and
assembles, its 693 `musttail` calls jumps; the interpreter has not been
built or run. The suite still selects the portable computed-goto loop; a
tail-call configuration would need its own build and reference outputs.

## GCC comparison: backend leads

See `doc/gcc_comparison.md` for the assembly evidence and the dated task-4
entry in `doc/benchmark_log.md` for local weighted budgets. The order weighs
the observed removable work against implementation/proof scope; it does not
rank whole-function compiler totals. Keep allocator experiments default-off.

| Priority | Lead | Local gain / effort | Required boundary |
|---|---|---|---|
| 1 | Decoder exit comparison reuse, huffbench `compdecomp` | Implemented; validation in task-5 log | Late reuse follows surviving exact register flags through unique predecessors; clobbers and joins stop the walk. The loop stays unchanged. |
| 2 | Shared doubling into LEA users, huffbench decoder | Implemented; validation in task-5 log | Exactly two displacement-only 64-bit LEAs absorb a pure doubling after source-register stability and exclusive-use checks. Flag-producing ADDs stay intact. |
| 3 | Shared extending byte loads, Shootout `hash` | Trial rejected; negative result in task-5 log | Closed load/argument promotion passes semantic checks and helps hash, but raises full-suite executed bytes through mafft/anagram regressions. Retain split lowering until representation/allocation costs can be bounded. |
| 4 | Implicit multiply constant placement, hmmer `sre_random` | Implemented; validation in task-5 log | A bounded late rewrite retargets an existing exclusive local MOVABS to RAX, removes its variable copy and proves the original source survives. Shared/hoisted constants and allocator policies stay unchanged. |
| 5 | Character coalescing, sqlite3 `patternCompare` | Done 2026-10-28 | Hammock homes now reach joins whose arms hold loops and win frequency ties; a dying header argument's register serves its next round (doc/regalloc.md, "Choosing locations"). Left: joins with side exits, below. |
| 6 | Cold register demand in hot leaf prologues, `sre_random` | Done 2026-11-06 | The return join is priced where no call or loop follows, so the seeding loop's saves stay on its path (doc/regalloc.md, "Joins without a call or a loop ahead"). Left: the table's address is still computed in the entry, for the seeding path alone. |
| 7 | Branch/SETCC flag reuse, sqlite3 `sqlite3MemCompare` | Medium / medium | Pre-zeroing destroys flags and causes a duplicate CMP; SETCC+MOVZX can retain them and unlock source-load folding. Price the dependent transformations together; GCC's lower call count is inlining, not this gain. |
| 8 | Branch-only conjunction expansion, sqlite3 `likeFunc` | Smaller / medium | GCC's optimized GIMPLE retains boolean AND, then backend expansion branches directly on each pointer comparison. Preserve effects and poison semantics; compare extra branches against SETCC/AND cost. |
| 9 | Cleanup at acyclic clean/dirty joins, `likeFunc` | Implemented | Uniformly dirty single-successor predecessors receive cleanup when their summed frequency is lower; allocated YMM liveness must allow every site. Mixed facts, cyclic joins and intervening YMM writes remain excluded. See doc/x86_vectors.md and the focused benchmark log. |
| 10 | Integer constants retained in spare XMM registers, zstd `ZSTD_compressBlock_doubleFast` | Bytes only, smaller / large | GCC retains hash primes outside the probe loop and uses VMOVQ instead of our MOVABS. A default-off experiment must price setup, cross-bank latency, vector pressure and clobbers; do not credit the entire function gap. |

Plain base-only 64-bit LEA to MOV is implemented in `x86/late_combine.py`;
`test/x86/frame_layout/identity_lea.mi` covers its flags and address boundaries.
This comparison does not justify changes to inlining, IPA, vectorization,
loop counters, rotation or unrolling.

- Parked byte-wide SETcc (`codex_2_setcc_local_width`): kept 640/692 removals.
  CPython pickle gained +0.205% Ir and +4.27% stack accesses, json_dumps +0.366% Ir.
  The extension splits the allocator's live interval and can avoid call spills.
- Parked signed load differences (`codex_2_sext_sub_loads`): zero of 500 suite
  units changed. Fixed-4 saved 80 B, but 19/48 Autovec functions grew (+123 B net).

- Parked join alias majority (`join-alias-majority`): Autovec's
  `.loopexit39` gave R10 to the argument when the live-through value
  already had a slot on every edge. It removed 409,600 incoming copies
  but added 819,200 downstream copies and 409,600 branches. Weighted
  Ir and stack traffic stayed flat as padding disappeared. The simple
  path gained 0.196% Ir from padding. Price downstream reconciliation
  before changing a live-through home.

## Loop pointer lifetimes

- GCC's `hashtab.c:htab_traverse` retains both the old slot pointer and
  `slot + 8` across the scan and callback. The input IR already computes the
  update on each successor of the slot test. Strength reduction leaves one
  pointer induction and separate pointer additions; address selection makes
  the expected LEAs. Placement's hoist/CSE/sink merges those additions into
  the header, the common dominator of the successor comparisons and the
  backedge. The old slot is still needed for the load and callback argument,
  so register allocation cannot coalesce the update with the induction
  register: the backedge needs a copy.
  LLVM instead shares a latch containing the increment and end comparison,
  reached after either the empty-slot test or a successful callback.
  In scratch builds, the proposed placement change rejecting speculative
  CSE merges keeps the additions in their successor arms and removes the
  old/new pointer copy.
  It still computes the next pointer with LEA for the end comparison and
  updates the induction register with ADD in the latch. Factoring the update
  and comparison into a shared latch could remove that duplication while
  preserving the callback's old-pointer argument. Existing
  `--demand-placement` does not change it: definitions
  whose earliest block lies inside a loop are outside its supported scope.
  The speculative-CSE change belongs to the placement work; do not add a
  special case for this function to load narrowing or address selection.
  The GCC measurement entry in `doc/benchmark_log.md` identifies the retained
  IR and profiles for reproduction.

## Preserved bits

- A result with a subregister index has no model for "the other bits of the
  register are preserved" (doc/mir_syntax.md). `SETCC32r` (`x86/setcc.py`)
  works around it with a full-width result tied to a pre-zeroed input, and
  `x86/emit.py` special-cases it to print the byte register. Other x86 partial
  writes (byte and word `mov`, the `cvtsi2sd` merges that
  `false_dependencies.py` breaks) have the same problem. Likely shape: the
  instruction takes the old full register as an extra tied input and its
  result is the full register, plus a property on the operation definition
  (the destination written through a subregister) that emission reads instead
  of naming opcodes. Needs a look at how `WriteRegister` combines a subregister
  with `tied_to`, and at what the verifier and allocator do with a result
  narrower than its tied input. Then `SETCC32r` could be generated `SETCCr`.

## MIR verification

- Detect operation dependency cycles before scheduling, including state joins,
  data edges and mixtures of both, and report the operations in the cycle.
  The current verifier checks cross-block dominance and, after `SCHEDULED`,
  definition-before-use order; it has no explicit cycle check for unscheduled
  MIR. Treat block arguments as boundary inputs so legal CFG backedges and
  loop-carried values are not mistaken for operation cycles.
  The place to start is right after `x86_select_instructions`, under
  `--verify-each`: folding the load of a division's dividend made such a
  cycle, and only the scheduler noticed.

## Excluded: what not to do

Nobody works on these unless the user lifts the exclusion.

- `strictfp` and constrained floating point: we do not want to continue
  working on them for now. Few programs need them and the exception and
  rounding-mode model would touch every FP operation in MIR. `strictfp`
  functions stay refused for ordinary FP operations (doc/x86_isel.md,
  "Floating-point environment"), and the constrained intrinsics are not
  selected. What already landed (`llvm.get.rounding`/`set.rounding`, the
  attribute check) stays, but nothing builds on it.

- Returns-twice calls (`setjmp`, `vfork`, `__builtin_setjmp`) have their
  abnormal edges (doc/returns_twice.md). Left: `__builtin_longjmp` in a function with
  returns-twice calls; giving a web of values joined
  through the dispatch block one stack slot in the allocator, as GCC
  coalesces abnormal phis, in place of the slot SSA repair makes for a
  value its definition no longer dominates; keeping values across the
  setjmp in callee-saved registers, which the jump restores, instead of
  clobbering every register on entry.

## Backend coverage and next steps

Code and regression coverage checked at `38520c6e`. These are remaining
limitations, not a list of features to reimplement. Program inventories and
measurements live in `doc/benchmark_log.md`; `scripts/benchmarks.toml` names
the whole-program inputs. This audit does not rerun that inventory. Item
numbers are stable references.

**1. Whole-program coverage.** `scripts/backend_inventory.py` checks function
bodies independently; it does not establish module emission, linkage or runtime
correctness. Use `scripts/bench.py` to reproduce a reported program failure,
then keep a minimized `.ll`/`.mi` regression for the failing stage. Regression
inputs: the programs in `scripts/benchmarks.toml`; there is no single fixture
covering this integration boundary. See the inventory notes in the benchmark
log and [MultiSource failures](#multisource-benchmarks-what-fails).

**2. Address preparation outside fixed x86 layouts.**
`llvm_ir/gep.py:decompose_gep()` rejects scalable element sizes;
`x86/isel/_isel_address.py` restricts pointer-add address spaces;
`x86/isel/__init__.py:x86_select_instructions()` requires a 64-bit default
pointer representation. `x86/strength_reduction.py:x86_strength_reduce()`
skips narrow-index layouts: recurrence analysis/expansion must preserve their
low-bit wrapping before LSR can run. Indices wider than i128 also need wider
integer legalization (3). GEP flags are not retained beyond the scaling
multiply. Regressions: `test/x86/address/gep_narrow_layout.mi`,
`gep_narrow_memory_asm.mi`, `gep_symbolic.mi` and `address_segments.mi` in that
directory cover the supported boundary; scalable GEPs have no backend fixture.
Defer layout extensions until a real input needs them. See doc/isel.md,
"GEP preparation", for the implemented normalization.

**3. Wide integers: what the limbs do not cover yet.**
`isel/wide_integers.py:lower_wide_integers()` expands integers of 65 to 4096
bits into i64 limbs as LLVM's LegalizeTypes (promotion to a power of two,
halving): memory of any width, bitwise operations, add/sub (x86: `adc`/`sbb`
chains), all comparisons,
shifts by constants and variables, extensions, truncations, selects, freezes,
min/max (as a comparison and select), population counts, saturating
addition and subtraction, funnel shifts, block arguments, and arguments
and results as llc passes them (an invoke whose result goes to memory is
rejected, as for structs). ClamAV's i256 equality networks build and pass. Left, ranked by how likely code needs them,
each diagnosed by name and width now:
1. a runtime routine to bound code size for large schoolbook products;
2. indexed plans for wide switches and selectors wider than i128;
3. division/remainder beyond i128 (LLVM's `ExpandLargeDivRem` loop) and
   i65..i127 runtime helpers; sharing i128 quotient/remainder helper calls;
4. ctlz/cttz above i128, bswap/bitreverse at wide widths other than i128,
   overflow intrinsics above i128 or with whole aggregate results above i64,
   three-way comparisons (`ucmp`/`scmp`) that return odd or wide integers,
   and saturating shifts (`sshl.sat`/`ushl.sat`), which no width has
   (`isel/expand.py`, `_isel_intrinsics.py`);
5. the packed-vector form of wide equality (`vpxor`/`vptest`, as llc does
   for ClamAV's `cli_scanpe`), ordered comparisons as an `sbb` chain, carry
   chains without masking their operands' top limbs;
6. FP conversions other than float/double.

OpenSSL's `fe51_mul` gives a concrete full-product/zero-limb priority:
zero-extended operands currently retain `imul $0` upper cross products and
recompute a low product separately from the full multiply. Simplify the zero
limbs before selection and share low/high results; under BMI2 the products
are `mulx` now. This should remove work before register allocation. The reduced IR is
`~/dev/compilerbench/openssl/reproducers/zext-product.ll`; the official OpenSSL
entry in `doc/benchmark_log.md` records matched assembly and weighted evidence.

Native-width div/rem sharing also stops at compatible same-block state
edges; cross-block/effect-crossing sharing and a shared divisor load remain.
Regressions: `test/x86/arith/cg.wide_limbs.t` (generated by
`gen_wide_limbs.py`, every operation above at 128 to 1000 bits, and the
diagnostics), `wide_limbs_asm.mi`, `wide_carry_asm.mi`, `wide_abi_asm.mi`,
`odd_wide_asm.mi`, `minmax_wide_asm.mi` with `cg.minmax_wide.t`,
`wide_runtime_asm.mi`, `wide_bitcasts_asm.mi`, `wide_equality_asm.mi` and
`pass_divrem_states.mi` in that directory, `test/unit/test_wide_carry.py`
and `test/x86/schedule/carry_chains.mi`.
See doc/wide_integers.md and doc/x86_isel.md, "Division".

Consider merging a quotient and remainder of the same operands at the generic
isel level instead: a generic `divrem` operation (producing both results,
legalized to the target's divide, to a libcall pair or to a quotient plus
multiply-subtract) would let the sharing logic, now x86-specific, serve future
backends and the i128 helper calls too.

**4. Calling-convention boundaries.**
`fp128` (isel/quad.py) has no vectors and no atomic accesses. Vectors of
`x86_fp80` and of `fp128` are refused altogether, at calls as in
arithmetic and in every intrinsic, as are vectors of i24 and i128 as
arguments and results, so the saturating conversions to them; llc takes
them lane by lane. `llvm.lrint` of `x86_fp80` calls `lrintl`, where llc
uses `fistp`. `llvm.sincospi` is refused, as by llc. llc 23.1 itself crashes on `llvm.frexp`
of `<2 x half>` for haswell (and of other vectors of `half`, `float` and
`double`), so the checker of test/x86/arith/math_intrinsics.ll leaves those
out of its comparison with llc.
`x86/calling_convention.py:aggregate_members()` does not accept members of
more than 128 bits. Scalar fp80 arguments, ST0/ST1
results and third/fourth float/double result members now have explicit
bridges, including atomic invoke result drains and fp80 va_arg. `x86/isel/__init__.py:_isel_call()` rejects
memory results on tail calls/invokes, and `_tail_call_obstacle()` declines
aggregate/wide arguments, stack arguments and byval forwarding for calls
other than `musttail` ones, whose placement it checks: LLVM's sibling calls
jump where incoming stack arguments are already in place, which our
`musttail` stores over the incoming slots could serve. Calling conventions
other than C's, `fastcc`, `x86_64_sysvcc` and preserve_none are refused
(`coldcc`, `preserve_mostcc` and `preserve_allcc` are called as C), and
attributes such as `inreg`, `inalloca`, `preallocated` and Swift ABI
attributes need lowering. Vectors at boundaries: left are those of 32
bytes or more on the stack (an outgoing area of that alignment), which is
also where LLVM passes every one of a variadic function, lanes of odd widths
(`<4 x i7>`), `<64 x i1>` with 512-bit vectors but without AVX-512BW, and AVX
without AVX2, whose graphs vector legalization does not give YMM pieces.
`_isel_va_arg()` retrieves scalar integer/pointer/float/double/fp80 values;
`_setup_function_arguments()` does not prune saves or guard XMM saves with AL.
`musttail` stack forwarding loads the incoming stack arguments at the entry:
from there their values occupy registers, often callee-saved ones, or frame
slots, which can keep a fast path inside the frame (`shrink_wrapped` in
`test/x86/calls/musttail_asm.mi`); llc loads them just before the stores.
Refused `musttail` cases: results in
memory or on the x87 stack, another sret pointer, and an indirect target with
every GR64_TC register an argument; also preserve_none's i128 split between
RAX and the stack, on which llc 23 crashes.
Regressions: `test/x86/calls/aggregate_arguments_asm.mi`,
`memory_arguments_asm.mi`, `tailcall_asm.mi`, `preserve_none_asm.mi`,
`musttail_asm.mi`, `cg.tail_dispatch.t`, and the rejection cases in
`test/unit/test_x86_calling_convention.py` and `test_isel_varargs.py`.
See doc/x86_isel.md, "Calls"; result-table switches have their own
[remaining steps](#switch-lowering-remaining-steps).

**5. Stack boundaries and lifetime proofs.**
`x86/isel/_isel_dynamic_stack.py` still needs explicit support for
over-aligned allocas after `stacksave`, `inalloca`/`swifterror` allocations and nonzero
alloca address spaces also need explicit support. `x86/frame.py` limits frame
sizes and displacements to signed 32-bit values. `isel/alloca_lifetime.py`
and `x86/stack_ssa.py` need broader pointer propagation, capture proofs and
byte-range coverage before more indirect objects can share frame storage.
Regressions: `test/x86/frame_layout/dynamic_stack_arguments.mi`,
`overaligned_alloca.mi`, `lifetime_scope_proof.mi` and
`lifetime_region_fallback.mi`; `test/x86/calls/dynamic_stack_calls_asm.mi`
with `cg.dynamic_stack_calls.t`. See doc/stack_coloring.md and doc/x86_isel.md,
"Stack". Frame realignment instead of dynamic allocation for over-aligned
objects is a separate optimization, not missing alignment support.

**6. Floating-point and vector arithmetic boundaries.**
`x86/isel/_isel_fp80.py` now supports the external fp80 ABI, explicit
memory, pure fabs/copysign/sqrt and scalar libm boundaries including fmodl and
single-rounding fmal. Further constrained and extended intrinsics remain.
Expanded scratch costs and bounded stack-aware regions are implemented.
Regions retain one mirrored value across shared expressions and compatible
block arguments; multiple resident values, removing XMM mirrors, wider stack
scheduling and edge reloads remain. Packed bit counts in `_isel_vectors.py`
do not select AVX-512 VPOPCNT/VPLZCNT forms. The select policy in
`x86/isel/lower_selects.py` needs grouped selects and a profitability model
using profiles/misprediction costs. Regressions:
`test/unit/test_isel_fallbacks.py` (internal fp80),
`test/x86/arith/fma_strict_asm.mi`,
`test/x86/vector/vector_fmuladd_features.mi`,
`test/x86/arith/saturating_asm.mi`, and `test/unit/test_mir_select_diamonds.py`.
Other FP formats need target rules too; strictfp remains excluded. See
doc/x86_isel.md, "Internal extended precision", and doc/x86_vectors.md.

**7. Remaining atomics, bundles and intrinsics.**
`isel/atomic_expand.py` makes the RMWs x86 has no instruction for
compare-exchange loops, and x86/isel/atomic_rewrites.py the single-bit
ones locked bit tests and those whose result is only compared the LOCK
forms' flags. `half`/`bfloat` RMWs are computed in `float` through integer
conversions of the bits (isel/half_bits.py); with F16C they could take
the `vcvtph2ps` and `vcvtps2ph` of x86/isel/half_conversions.py, as
`fpext` and `fptrunc` of `half` do. `float_minmax()` of isel/expand.py freezes a
cast of the loop's loaded value that cannot be undef, which keeps a cast
round trip. The flags of a locked instruction that a clobber separates
from their readers come again from a byte a SETcc keeps
(`_capture_flags()` of x86/flags.py). Readers of two condition pairs
would still raise; selection gives them `lock xadd` and a comparison.
Where llc rewrites the readers to test the byte with `test`, `cmp $1` or
`cmp $-127` comes here for some conditions, a byte longer.
`atomic_bits()` rejects types outside native integer/pointer widths.
i128 atomics without CX16 or 16-byte alignment raise where LLVM calls
libatomic's `__atomic_*_16`; a `cmpxchg` of i128 read whole raises, as
wide integers have no `insertvalue`. Atomic FP/vector loads and stores
remain unsupported. `_isel_call()`
rejects operand bundles except on discarded intrinsics. The intrinsic
selector still needs `llvm.ptrmask`.
The [x86 target-intrinsic inventory](doc/x86_intrinsics.md) lists the LLVM 23
signatures, operand properties and current lowering coverage. Use its
family tables to track later work.

1. **Timestamp reads (done).** RDTSC, RDTSCP, RDPMC, RDPID and RDPRU
   thread state and expose their scalar or aggregate results.
2. **Packed byte multiply-add.** XMM and YMM PMADDUBSW select register
   and second-source memory forms and fold literal operands. The MMX
   carrier needs MMX register-bank support. Handle the PMADDWD/PMULH
   follow-ups, additional VNNI signedness variants and IFMA multiply-adds
   in their own width-specific batches. The four AVX-VNNI and AVX-512VNNI
   byte/word dot products select at their native widths.
3. **Packed string comparisons.** Done for all fourteen IDs
   (`x86/isel/_isel_string_compare.py`). A projection sharing the mask
   form's flags looks only for a mask call of the same operand values:
   with an equal constant defined twice, a projection and a mask still
   take two instructions.
4. **Carry and borrow.** Done for `addcarry.{32,64}` and
   `subborrow.{32,64}`. Adjacent links keep CF where it can survive, and
   the public result keeps the intrinsic's byte-first field order.
5. **Random and seed values.** Done for `rdrand.*` and `rdseed.*`: the state
   chain, width-specific results and CF materialization.
6. **Scalar bit manipulation and CRC.** Add BMI memory forms and constant
   folds for BEXTR/BZHI. Audit their feature checks. TBM BEXTRI uses a
   different immediate encoding. Keep the current CRC forms and LLVM's
   old-name upgrade outside the implementation.
7. **Flags and compare results.** Reuse existing PTEST/VPTEST, VTEST and
   KTEST concepts for their result-producing calls. Keep scalar
   COMI/UCOMI exception semantics and SETcc result extension explicit.
   Handle direct EFLAGS reads/writes as ordered machine-state operations.
8. **Contiguous memory.** Start with AVX/AVX2 maskload, maskstore and
   MASKMOV. Preserve access width, implicit pointer operands where
   required, and fault suppression. Put MOVDIRI/MOVDIR64B and the
   read-shared move/conversion families in separate memory-effect batches.
9. **Indexed and packed memory.** Done for the AVX2 and AVX-512 gathers and
   scatters with `<N x i1>` masks. Those with integer masks, which LLVM
   upgrades on reading, are refused.
10. **Target atomics.** Group `atomic.bt*` and `atomic.*.cc` by locked
    update and flag projection. Handle CMPCCXADD and AADD/AAND/AOR/AXOR
    with their own tied operands and memory semantics.
11. **Shuffles and masks.** Add PSHUFB and blend folds and complete their
    memory forms. Implement permutes by lane scope and index semantics.
    Treat mask tests, mask-producing shuffles and VP2INTERSECT's two
    mask results as separate selection batches. Complete VPTERNLOG
    constant folds and the missing wide IDs. LLVM upgrades the legacy
    `avx512.broadcastm{b,w}.*` names to generic splats.
12. **Packed shifts and lane arithmetic.** Cover `psll/psrl/psra` groups
    by scalar, immediate and per-lane count. LLVM's overshift behavior
    differs from an unchecked generic shift. Finish each pack, SAD and
    related arithmetic family with signedness and saturation checks.
13. **Cryptography.** Add 512-bit AES and native ZMM PCLMUL forms.
    Keep CRC's carryless products and memory ternary XORs in their native
    widths through selection and preserve memory-operand folding.
    Audit round-key broadcast folding separately. SHA, GFNI,
    SM3 and SM4 can proceed one family at a time. Key Locker needs fixed
    registers, flag or status results, and separate memory handling.
14. **Floating-point compare and min/max.** Group CMP and FPCLASS by
    predicate and result-mask type. For SSE/AVX/EVEX min/max preserve
    operand order, signed zero, and NaN rules.
15. **Conversions and rounding.** Start with scalar SSE conversions.
    Extend by width, saturation, rounding and SAE controls, then by
    AVX-512/AVX10 half, bfloat and FP8 carrier types.
16. **Floating-point arithmetic and approximations.** Work by family:
    scalar lane-preserving forms, masked vector arithmetic, fused and
    alternating operations, then reciprocal/rsqrt approximations.
    Share existing generic FMA when its rounding and exception contract
    is sufficient.
17. **Cache, wait and vector state.** Done for all 24 IDs
    (`x86/isel/_isel_cache_state.py`), each one instruction in the state
    chain with llc's feature check; the intrinsic VZEROUPPER clobbers
    only the upper halves. Regressions: `test/x86/emit/cache_state_asm.mi`
    and `cg.cache_state.t`. Strength reduction counts neither their
    addresses nor a prefetch's as address uses (`_access_type()` of
    llvm_transform/strength_reduction.py); LLVM's counts the prefetch's.
18. **AMX.** Implement tile types, tile configuration, shape-dependent
    operations and tile memory before accepting tile dot-product calls.
19. **Legacy MMX, XOP and SSE4a.** MMX needs register state shared with x87
    and explicit EMMS. XOP and SSE4a can be separate later target groups.
20. **Other system and platform families.** XSAVE and FXSAVE, segment
    bases, protection keys, the shadow stack, user interrupts, RTM, direct
    stores and the rest of `x86/isel/_isel_system.py` are done, each one
    instruction in the state chain. Left: AMD's LWP, which no current CPU
    has; immediate operands for URDMSR and UWRMSR and a memory operand for
    PTWRITE; and platform-specific SEH. Keep unsupported target modes
    diagnosed.

Regressions: `test/x86/memory/atomics_isel.mi`, `atomics_asm.mi`,
`test/x86/arith/wide_atomic.mi` and `odd_wide_atomic.mi` cover native forms
and rejected wide accesses. The missing intrinsic/bundle cases need minimized
backend fixtures. Alias-aware load folding is tracked under performance item
8; it must also preserve acyclic state/data dependencies.

**8. Inline assembly.**
`x86/isel/_isel_inline_asm.py:select_inline_asm()` and `x86/inline_asm.py`
lack direct value-memory operands, x87 outputs, vector operands other than
128, 256 and 512 bits, `alignstack`, unwinding asm, and flag outputs or
outputs needing a register move in `callbr`/asm goto. Indirect
memory operands also materialize an address register instead of using a
folded x86 memory operand. Regressions: `test/x86/isel/inline_asm.mi`,
`inline_asm_asm.mi` and `cg.inline_asm.t` cover the supported subset,
`inline_asm_vector_asm.mi` and `cg.inline_asm_vector.t` vector operands, and
`test/x86/regalloc/cg.early_clobber.t`, `early_clobber_alloc.mi` and
`early_clobber_asm.mi` the early-clobber outputs; dedicated
rejection fixtures for the remaining constraints are absent. See doc/x86_isel.md,
"Inline assembly".
The register binding and mixed-width spelling now survive MIR readback.
`scripts/asm_fuzz.py` compares executed bindings against llc.

Other forms that llc takes:

- Vector-of-i1 mask constraints. Named mask registers and `^Yk` currently
  take scalar integer values, as in Clang's `__mmaskN` typedefs.
- Operands in R16 to R31 (`{r16}`) with EGPR: the allocator reserves these
  registers (`RESERVED` in x86/regalloc.py), and selection refuses the names.
- Outputs in `{xmm16}` or `{ymm16}` and above with AVX-512: the verifier stops
  after selection, as the reader of the result takes a `vr128` or `vr256`,
  which these registers are not in. Inputs in them work.

## Symbol addresses as immediates: what is left

Static relocation model, small code model (doc/x86_isel.md, the matcher is
`_match_symbol_immediate()`).

Every instruction can hold one (doc/x86_isel.md); what is missing is
selection.

- `addq $symbol, (mem)`: llc folds it, and no suite has it.
- 8-bit immediates, `cmpb $symbol, mem`, for a global whose
  `!absolute_symbol` range fits them. llc folds those under PIC too. An
  instruction of 16 bits or more with a sign-extended 8-bit field needs
  `$symbol@ABS8`, which we neither model (the `ri8` forms are not generated)
  nor write.

## Hardening attributes: what is left

- Stack protector (llvm_transform/stack_protector.py): LLVM orders large
  arrays, then small arrays, then other address-taken locals next to the
  guard's slot, so that an overflow reaches the slot before scalars; frame
  layout puts only the slot itself at the top.
- `"zero-call-used-regs"` (x86/zero_call_used_regs.py): `all`, and `used`
  where x87 or mask registers are used, are refused; LLVM zeroes the x87
  stack with `fldz`/`fstp` and the mask registers with `kxor`.
- `"probe-stack"` (`-fstack-clash-protection`) is still refused.
- Retpolines, LVI, SLS and SES hardening and KCFI are refused
  (doc/x86_attributes.md, "Hardening the backend does not generate").
- `-fcf-protection` is ignored, which is safe but protects nothing. Real
  support: ENDBR64 at the entry of every function whose address may be
  taken, at landing pads, after `returns_twice` calls and at the targets of
  indirect branches other than `notrack` jump tables; `nocf_check`; then the
  `.note.gnu.property` that claims IBT and SHSTK. One object without the note
  turns both off for the whole program.

## Vector legalization: what is left

`isel/vector_legalize.py` now decides per type and per operation, after
LLVM's LegalizeTypes and LegalizeVectorOps (doc/vector_legalization.md):
legal vectors stay whole, operations go lane by lane on their own, short
and odd vectors widen, lanes at a variable index go through the stack.
SSE2 byte builds now join adjacent inserted bytes into words for `pinsrw`;
unpaired bytes and shared intermediates retain individual inserts. Left:

- Aggregates with a vector member that splits, which LLVM never sees as it
  takes aggregates apart into their members (`ComputeValueVTs()`); the
  benchmark IR has none.
- Lanes of odd integer widths (`<4 x i24>`, `<2 x i2>`) go lane by lane
  rather than promoted, and packed ones in memory through an integer of
  their bits (doc/vector_legalization.md). A mask bitcast to two-bit lanes,
  libquantum's `quantum_gate2`, compares each lane on its own where one
  `movmsk` and a test would do, as LLVM combines it. Floating-point lanes
  other than float and double (`bfloat`, `x86_fp80`) still stop
  compilation in `element_bits()`. `half` is held as its bits
  (isel/half_promotion.py, doc/x86_isel.md "Half precision"); left are
  `llvm.is.fpclass`, `llvm.canonicalize` and the reductions of `half`
  vectors, and the scalar rounding to `bfloat` with BF16, which llc does by
  `vcvtneps2bf16`. A `half` argument converted with
  F16C goes through a general register and back (`vmovd` twice) where llc
  converts XMM0 directly. The atomics of
  `half` keep the integer conversions where F16C has instructions
  (x86_half_conversions()).
- A bitcast of a mask to a floating type is refused ("Cannot scalarize this
  vector-to-scalar bitcast"): `<64 x i1>` to `double`, `<32 x i1>` to
  `float`, `<16 x i1>` to `half`. The opposite direction works. Clang emits
  the first for C functions returning a bool vector of 64 lanes
  (`ext_vector_type`), which x86-64 passes as a `double`. Idea: bitcast to
  the integer of that width first, then to the floating type.
- A widened load of an odd lane count on SSE2 puts its last lanes in with
  constant masks, a shift and an `or` (`<3 x i32>`: `movsd`, `movd`, two
  `andps`, `pslldq`, `orps`; test/x86/vector/odd_masks_asm.mi) where LLVM
  takes `movq`, `movd` and `punpcklqdq`.
- Demanded lanes: `remove_unread_loads()` drops the pieces of a split load
  that nothing reads, but not those a vector operation reads only for lanes
  nobody wants. `extractelement (add (shufflevector <4 x i64> load, <0,
  2>), 1), 0` loads both halves and builds `punpcklqdq`; llc loads one
  qword. `extractelement (mul (shufflevector <16 x i32> load, <0, 4, 8,
  12>)), 1` loads four registers, llc one (`SimplifyDemandedVectorElts()`
  through the operation and the shuffle).
- Qword min/max without SSE4.2 unroll; LLVM emulates `pcmpgtq` with dword
  compares. AVX-512's `vpminsq` and the rest are not selected.
- Runtime shared-count word/dword/logical-qword shifts now stay packed on
  SSE2; AVX2 handles independent dword/logical-qword counts. AVX-512VL adds
  arithmetic qwords and, with BW, independent words. Other byte and
  independent counts without a native form still unroll, as do division by
  differing constants, conversions of integer lanes other than i32, qword
  compares without SSE4.1/4.2 and vector GEPs.
- The YMM choice is a rough instruction estimate (`_cost()` in
  `x86/isel/vector_legalize.py`); a few graphs come out longer with YMM
  registers than with 128-bit pieces (JM/ldecod's `erc_api`, football's
  `common`). 256-bit types with AVX alone are not used.
- AVX-512F/BW/VL selects scatters with constant masks and qword indices.
  Generalize to variable masks and dword indices (see item 25).
- The lane decision in loops (`_decide()`, `_crowded_headers()`): the cut
  prices a vector kept whole at one per piece and an extract at the
  policy's cost, and sees neither the registers the lanes take nor what
  folds away once lanes are scalars. Both choices came out within a tenth
  of each other by its count where the code differed fivefold
  (445.gobmk's `reading_cache_init`). The limit on a header's lanes
  stands in for registers, with a counter as one lane; a counter that
  starts from a variable takes a register per lane all the same, and one
  selected into another vector is kept whole only because that vector
  crowds the header (jpeg's `encode_mcu_AC_refine`).

- **Embedded broadcasts.** A splat of a loaded lane that one arithmetic
  operation in its block reads could be its memory operand with AVX-512
  (`vmulps (%rax){1to4}`), as in llc. Only constants of the pool get this
  form today (`x86/constant_broadcasts.py`). A splat that a loop keeps in a
  register has to stay there.
- **Other lane counts of `half`.** Vectors of more than 16 `half` convert
  lane by lane (x86/isel/half_conversions.py); they could convert in pieces
  of 16.

## Float sums and vector math: what is left

Cycles are from a quiet window on a Ryzen 9 9950X with `-ffast-math`
(doc/benchmark_log.md).

1. **Long chains of sums without a loop.** Stanford/RealMM takes 19 percent
   more cycles with products fused into their sums, with 10 percent fewer
   instructions, and as many with llc. Its `rInnerproduct` is 39 sums in a
   row in one block, and where the CPU fuses in 4 cycles and adds in 3,
   each costs a cycle. `_slows_recurrence()` of isel/contraction.py only
   looks at loops. A rule for such chains has to weigh that cycle against
   the instruction saved: short ones hide behind out-of-order execution.
2. **`uitofp nneg` of `<8 x i64>`.** AVX-512DQ has `vcvtqq2pd`; we convert
   lane by lane with `vcvtsi2sd`. Misc/flops-8 for znver5 takes 59 percent
   fewer cycles with llc than on main, 36 percent fewer with contraction.
3. **Signed zeros of `llvm.maxnum` and `llvm.minnum`.** Without `nsz`
   LangRef puts -0 below +0; we give the second operand of two equal
   zeros, llc the first (LLVM issue 174730, `float_minmax()` of isel/expand.py).
   Ordering them as `maximum` does costs three instructions on every plain
   `fmax()` and `fmin()`, 3 to 6 without flags and 1 to 4 with `nnan`
   alone, so it waits until llc does it. With AVX-512DQ, VRANGEPS and
   VRANGESD order the zeros in one instruction.

## Switch lowering: remaining steps

Scalar switch lowering is implemented in `x86/isel/_isel_switch.py`: comparisons,
destination masks, jump tables, and constant/affine/packed results for integer
selectors of 1 through 64 bits. Block-owned jump tables use outgoing edge slots,
with guarded loads, MIR roundtrips and PIC emission for ELF and Mach-O. They are
enabled by default; the planner retains a comparison fallback. See
[the switch lowering design](doc/switch_lowering.md) for the full plan.

- Materialize typed result tables with ABI stride/alignment, exact integer and
  floating-point encodings, and guarded loads that cannot move above their
  range or membership checks. Preserve observable default paths through holes.
- Tune x86 strategy costs and instruction choices against measured execution,
  code/data size and compile time. Consider native-width comparisons, register
  bit tests, profile-guided splits and the interaction with register pressure.
- Extend pointer-result tables when symbolic constants and relocations can be
  retained through emission. Selectors wider than 64 bits need multiword
  comparisons and index arithmetic before x86 can enable them.

## Computed gotos: what is left

`indirectbr` and `blockaddress` work (doc/x86_isel.md, "Computed gotos");
evalloop builds and passes. Several `indirectbr` per target are merged into
one dispatch in `llvm2mir`, and the target read folds into
`jmp *table(,%index,8)`, also through the dispatch's state join. Left:

- Allocated computed-goto tails are copied into handlers, with SSA repair
  and local inverse-copy elimination (doc/tail_duplication.md). Remaining:
  materialize a constant opcode directly in its call register on the
  dispatch backedge rather than copying it from a preserved register.
- A merged dispatch passes every target's arguments from every source, so
  sources that reach few of a large group's targets still feed all of
  them, with undefined values; the edges' moves of those are free, but
  allocation still sees the arguments. Splitting a group by targets, or
  passing only what a target needs beyond what its sources share, would
  shrink them.
- The entry of indirectbr_multi.ll's `run` materializes the table twice
  and shuffles three registers before its first dispatch, where llc does
  one `lea`.
- `_repair_dominance()` in `isel/llvm2mir.py`, after merging dispatches,
  judges an invoke's result by its block's dominance and defines it again
  there, so a path through the landing pad could pass it on; it should
  use `invoke_result_reaches()` (`mir/invoke_results.py`). Needs
  `indirectbr` and `invoke` in one function.

## Debug information: what is left

Milestone 1 (unit, types, subprograms, parameters, globals) is done;
doc/debug_info.md has the design and the later milestones with the MIR
changes they need. Left, in order:

- **Line tables** (milestone 2): `!dbg` locations as an operation property
  kept through every rewrite, `.loc` at each change, `prologue_end`,
  `epilogue_begin`, `is_stmt`.
- **Variable locations** (milestone 3): records back as debug operations
  that are not uses, through selection and allocation; location lists,
  `DW_AT_frame_base` and `DW_OP_fbreg`, entry values; local variables.
- **Lexical blocks, inlined subroutines and abstract subprograms**
  (milestone 4). Until then a type whose scope is a lexical block goes to
  the enclosing subprogram.
- **The rest llc writes** (milestone 5): call sites and the callee
  declarations they name, template parameters, the constants of static
  members (`extraData`), imported entities, labels,
  `.debug_frame` for functions without unwind tables, `DW_AT_GNU_pubnames`
  and accelerator tables where llc writes them.
- **Encodings**: version 5's `DW_FORM_strx1`/`DW_FORM_addrx` with
  `.debug_str_offsets` and `.debug_addr`, as llc writes them (smaller
  units, fewer relocations); `DW_FORM_rnglistx`.
- **Mach-O**: `__DWARF` sections and offsets as differences from section
  start labels in `X86DebugTarget`.
- **Rarer types**: `DIStringType`, Fortran arrays with variable bounds
  (`count: !var`), `DW_TAG_ptr_to_member_type` checks, pointer
  authentication types, `DW_AT_LLVM_*` attributes.

## Late combining: flags liveness across blocks

`x86/late_combine.py` turns LEAs whose input and output share a register
back into `add`/`sub`/`inc`/`dec`, and `mov $0` into `xor`, where EFLAGS is
dead. It tracks register-unit liveness backward within each block and keeps
EFLAGS live at every block end once any flags value crosses a block
boundary. Precise inter-block register-unit liveness would let it rewrite
more.

## Register allocation: direction and next steps

From the review of 2026-11-09 (`~/bench_reports_keep/fable52_regalloc_review.md`:
every open item with its evidence, the mechanisms ranked, the comparison
with LLVM's greedy allocator and libfirm). Losses that follow a wrong static
branch frequency wait for profile data and are no reason for a new rule.

**Where it stands.** Allocation no longer keeps llpc from cycle parity with
llc; what is left is a tail of single functions and a code size problem that
instruction counts do not show (sqlite3 takes more cycles with fewer
instructions). Rules added to the forward walk have become narrower: the
two-part eviction cost moved every SPEC and zstd workload, the four defaults
after it moved little outside the function each was written for, and each
needed the full ledger. Cycle gains ran at a quarter to a third of the
instruction gains. So no further join or eviction predicate goes into the
default before the lookahead of step 2 exists.

**What the design cannot express**, each behind several of the rules in
doc/regalloc.md:

- The lookahead (`regalloc/flow.py:_merge()`) keeps the nearest next use and
  the hottest use weight, which come from different paths. The dispatch
  rule, the hottest-first-use rule and the resumed-loop rule each repair
  that for one shape.
- The eviction cost prices one restore, but how many an eviction causes
  depends on the evictions after it.
- A join decides which values are in registers and which registers they are
  in at once, so it takes a predecessor's whole bundle; the join rules since
  are corrections per value on top of that.
- A loop header is decided before its body, from a pressure count taken
  before allocation, in seven functions with three cost bases
  (`carry_loop_invariants()`, `LoopEntryBudget`,
  `_exchange_dormant_live_in()`, `_place_loop_live_in()`,
  `_displaced_live_in()`, `_keep_unused_loop_values_in_memory()`,
  `_has_room()`).
- Nothing changes a register once it is chosen; ten preference mechanisms
  move single choices earlier instead.
- The cost unit is an instruction: a folded reload costs as much as a
  reload, a push as much as a five-byte store.

**Direction.** The forward walk over SSA values stays, with its handling of
callee-saved values, which is where llpc beats llc. Around it:

1. *The allocated function as code to optimize.* It is still SSA, with
   explicit register values and stack contents, which LLVM's result is not.
   Passes after the walk: stores into a slot that holds the value already,
   copies into a fixed register that holds the value already (two shifts
   by one count copy it into ECX twice, as do MONITOR and MWAIT, or UMWAIT
   and TPAUSE, of one argument; `test/x86/emit/cache_state_asm.mi`),
   partially redundant reloads (a reload on every path into a join where
   the hot path still has the register), recolouring from the walk's
   colouring towards fewer copies, stores and reloads moved by frequency.
   Each takes a change only when it removes weighted work, so a wrong
   decision of the walk becomes cheap to repair instead of needing its own
   rule.
2. *Residency decided per region before the walk.* For a loop, and later a
   region of calls or the phases of a dispatch: which values that live
   through it stay in registers and which in memory, chosen among all
   candidates at once against the region's capacity. The walk keeps the
   temporaries, the constraints and the path-local saves.
3. *One cost function* for both and the walk: a target hook pricing a
   store, a reload, a folded reload, a push, a recreation and a copy.
4. *Rules leave the walk as these take over*, one at a time with a ledger:
   the preference mechanisms once recolouring covers them, the loop
   residency functions once the plan does, join rules once redundant
   reloads go by themselves.
5. *A lazy lookahead.* Most blocks never evict; summaries only where
   pressure can exceed a bank would pay for the passes above in compile
   time (allocation is a quarter of llpc's, "Leads 2026-10-24 compile
   time").

**Next steps**, each a default-off experiment with the ledger of
doc/regalloc_ideas.md, "Regression safety":

1. *Stores and homes that exist already.* (a) Stores into a slot that
   holds the value (L16 below: `hypre_CyclicReduction`, `computeSATD`;
   `ZSTD_compressBlock_lazy2_row`'s pass-through header arguments;
   `sqlite3ExprDelete`'s edge store). Done, default since the ledger of
   2026-11-10 (doc/benchmark_log.md): an edge that brings a value in its
   register into a block that has it in memory leaves the store to
   deferred placement, and `remove_filled_stores()` removes what is left
   after allocation, the slot that holds a block argument on every edge
   (`store-on-edges` and `keep-filled-stores` are the old behaviour). What
   they made worse is small: edge moves hoisted on wrong static
   frequencies once their block has no store left, and a deferred store
   at the definition that runs more often than the edges that needed it.
   Block arguments that receive the same on every edge were two values
   to the allocator, with two registers or slots and copies for both
   (PENNANT's `GenMesh::generateHex` carries four equal counters through
   its loop nest, bzip2's `BZ2_decompress` 24 field addresses through 54
   blocks; test/x86/regalloc/equal_arguments.ll). The value flow check
   knows them as one (doc/regalloc_check.md, "Equal block arguments"), and
   placement replaces them after its CSE (doc/placement.md, "Equal block
   arguments"; `--no-merge-equal-arguments` is the old behaviour), the
   default since its ledger (doc/benchmark_log.md, 2026-11-10), which
   gains on five suites of seven, leaves one alone and loses on zstd,
   where an argument all edges pass one value was also where the
   allocator chose a home anew (step 3b).
   Left of it: two identical induction variables, equal only once
   operations are numbered along with the arguments, and merging in
   generic MIR before selection, where an address behind a merged argument
   could still fold.
   hmmer's `DigitizeSequence` no longer stores back on main. (b) An
   incoming stack argument is its own home: `--x86-stack-argument-homes`,
   same ledger ("Stack-passed parameters" below): a gain on gobmk and
   lencod, and copies on hot edges where the freed register moved other
   values (`pack_vuln`, `matchpat_loop`, `do_dfa_matchpat`,
   `ZSTD_btGetAllMatches_noDict_3`), which is step 3's subject; the default
   waits for that or takes them as they are. (c) A reload that folds into its
   only reader costing no instruction in the victim cost and in
   `_try_preserve()` was tried in two forms and removed: no gain on bzip2,
   a loss on zstd (doc/regalloc_ideas.md, idea 3; doc/benchmark_log.md,
   2026-11-10). What is left of it belongs to step 4, where a loop's header
   could leave a value its loop only folds in memory.
2. *A path probability in the lookahead:* the share of frequency from a
   point that reads the value before its loop runs again or the function
   returns, as `_dispatch_reads()` computes for one block. Consumers move
   to it one at a time: the dispatch rule (and its successor count goes),
   the rare-use test of `_lost_before_use()`, then the restore term of
   `_two_part_cost()` and the join prices.
3. *Copies after allocation.* The inventory is done
   (`analysis/copy_inventory.py` with `--readers` and `--groups`;
   doc/benchmark_log.md, 2026-11-10). Giving one value the register its
   copy moves it to bounds at a fifteenth of a function's copy weight.
   Joining groups, the values that share a register today, in a register
   that is free for both bounds at a ninth, a fifth in `matchpat_loop`
   and a quarter to a half in `ZSTD_compressBlock_opt2`,
   `BZ2_compressBlock`, `propose_edge_moves`; estimated from the profiles
   about one percent of the instructions bzip2 and zstd execute. That is
   the pass to try, default off with its ledger: after allocation, take
   the copies by falling weight, join the two groups where no value of
   one is live with other contents while one of the other is and a
   register the function uses is free of all else along both, rename the
   group and drop the copy. Its open points: the transfers of an edge
   have to stay orderable once two of them change registers; the value
   flow check has to pass; and whether it belongs after allocation or is
   the hint the allocator's join homes lacked (`matchpat_loop`'s pointer
   in rax at one join and rsi at the next). What stays whatever the
   homes, four fifths of the weight: (a) a copy in front of an
   instruction that overwrites an operand read again later, half of the
   weight in `pack_vuln`, `matchpat_loop` and `luaV_execute`; x86 has no
   three-address form left to select for them short of APX, and swapping
   operands helps one in seventy. (b) Copies between block arguments
   whose groups hold different values at once, a loop that passes its
   values on by one place each round (`pack_vuln`); unrolling would
   rename them, no allocator does. (c) A call argument read again after
   the call. Copies with no free register, a thirteenth of the weight
   and up to a quarter in the two zstd functions that replacing equal
   arguments made worse, need other values to move, which is step 4's
   subject. Not looked at yet: salsa20, netbench-url and CPython's decode
   copies by function.
4. *The loop residency plan*, design first: a note mapping the seven
   functions above onto one plan, then a check that a static cost of an
   allocated function predicts its executed count on the ledgers' data.
   Without that no plan can be accepted by cost; a second allocation seeded
   from the first lost for that reason (benchmark log, 2026-10-29, "header
   homes from back edges"). First target, `ZSTD_decompressSequences`:
   its loop enters with eleven arguments, the header reads six and has no
   register to spare, and how many of the other five got a register was
   how many happened to be free at the entry; each one admitted is turned
   out in the header before any read and reloaded on every back edge.
   Done 2026-11-15: such arguments stay out by what the header block
   itself needs (doc/regalloc_ideas.md, "Loop entry: what the header
   turns out unread"; benchmark log, 2026-11-15). Small and next: an
   argument the header has no register for should not take a dormant
   resident's register either, the header turns it out just the same
   (same section, "Left"). Left of the
   plan: the same question for residents and for arguments read in the
   header only after its peak, which needs to know when the header runs
   short, not only whether.

Not now: planning call regions (llpc leads there and four experiments
lost), costs in bytes before it is known which bytes cost sqlite3 its
cycles, scalar spill carriers and xmm16 to xmm31 for block arguments (with
the vector work).

**Measurement** the ledger lacks: a target other than the laptop's
(`FastFullPelBlockMotionSearch` and `hypre_BoomerAMGSeqRelax` change sides
at x86-64-v3); xz, zlib, openssl and the game ports (zlib's `inflate` and
xz's `lzma_lzma_optimum_normal` moved most under header seeds); executed
and static bytes, slots and frame size per function; base and experiment
run from paths of equal length with a fixed environment (CPython hashes
both); one checked-in ledger script and a machine-readable list of the
guard functions in place of each change's own `ledger.sh`; the weighted
cost printed in the loop fixtures, which now pin shape only. Half of the
gaps quoted in the leads below date from 2026-10-22 and want one refresh
before work starts on them.

## Spilling under real pressure

Open, besides the next steps above:

- Whether rematerialisation could cover more of the pressure: constants and
  address computations that we spill today.
- A constant live across calls takes a callee-saved register, pushed and
  popped on every entry, where LLVM's allocator rematerializes it at each
  use (MOV32ri is trivially rematerializable). BEXTR's control word is the
  case that showed it: selected wherever LLVM selects it, it lengthened
  403.gcc's short functions reading mode fields by up to 12%
  (doc/benchmark_log.md, 2026-10-31). `_isel_bit_extract()` therefore
  selects BEXTR only in loop nests without calls, an instruction selection
  rule standing in for an allocation policy; with rematerialization across
  calls it could select BEXTR as LLVM does, and other constants CSE shares
  across a function would gain too.
- **Recreating values after a call instead of storing them** (not started).
  jemalloc's `ecache_alloc` (kernels-ref, PGO+ThinLTO, znver5) makes 4.1
  calls per invocation in our build and in llc's, but stores 34.7 values to
  the stack per invocation against llc's 15.1: 75.0M stores against 32.7M,
  while loads stay close (153M against 142M); over the whole binary stack
  accesses are even, since `ecache_dalloc` makes fewer. Besides the six
  arguments on entry, the stores are values spilled right after their
  definition to survive a later call, slots reused one value after another:
  words just loaded from memory (about 14M), the thread-local base
  (`mov %fs:0, r; lea -0x7b0(r), r`), address arithmetic, and one value
  stored after an `xor` (not checked whether that is a constant at
  allocation or a join). llc keeps such values in six callee-saved
  registers; our hot path pushes four. The idea: a value that can be
  recreated without a store, such as a constant, the thread pointer and
  addresses computed from it, a `lea` of values that stay live, or a load
  that stays valid under the alias rules across the call, is not stored
  before the call but recreated after it. Next: causes and counts over all
  suites before any change. It differs from two things:
  - The rematerialization that exists (doc/regalloc.md) covers only
    instructions without operands: immediates, constant addresses and
    constant-pool loads. It knows neither the thread pointer, nor
    computations from live values, nor loads from ordinary memory.
  - The cold-call eviction rejected on 2026-12-13 (codex_2
    `price-cold-call-eviction`: fewer stack accesses, but Richards +8.5%
    cycles) changed which values keep registers. Recreation keeps the
    assignment and drops a store, so a reload becomes a recreation. It may
    still lose cycles where a reload was off the critical path and the
    recreation is not (a recreated load waits on its address), so it
    needs timings of a few programs early, not counts alone.

  The allocator's experiment `call-exchange`, which swaps an entry value
  for a value read after several calls, is no substitute. On the rule
  branch alone (kernels-ref, PGO+ThinLTO, counted with timed freeing off)
  it costs +88M instructions (+0.84%): `ecache_alloc` makes 16.5M fewer
  stack accesses but 67.2M more instructions, 38.3M of them a zero that it
  rebuilds in the eset loop because `%r15` goes to that loop's `sete`, and
  `ecache_dalloc` makes 13.0M more stack accesses. Plain it gains (-0.20%
  instructions, -3.9% stack accesses). With the wide compare
  as well, which removes that loop's `sete`, it is near neutral (bench
  counts, PGO+ThinLTO): kernels-ref +0.18% instructions and -0.51% stack
  accesses, kernels-train -0.02% and -0.45%; `ecache_alloc` makes 15.4M
  fewer stack accesses for 14.4M more instructions, and `ecache_dalloc`
  12.6M more stack accesses.
- Free-register preservation covers local fixed-register displacement,
  call clobbers and input permutations, and at a call the exchange with a
  caller's entry value (doc/regalloc.md, "Preserving a displaced value",
  "Exchanging a caller's value at a call"). Turning out a useful occupant
  instead lost in each form measured (branch `cross-block-preservation`,
  `call-preserve-exchange`, `call-region-residency`;
  doc/regalloc_ideas.md, "Call preservation").

Loop joins now keep a value in memory when the selected register is
unavoidably clobbered in the same block before its first read, even if
later reads are hot. Ordinary PHIs preserve a coalesced stack copy
from their model edge only when future affinity clobbers cover their whole
class, using original allocation identities after edge rewrites; other
edges reconcile both copies. The hazard guard avoids unnecessary stores
in call-free updating loops. The libquantum regression
bisects to EVEX class widening, which admits PHIs previously kept in
memory. Reload folding and invariant-PHI preprocessing leave the hot
function unchanged. See `doc/regalloc.md` and the libquantum residency
entry in `doc/benchmark_log.md`.

A join argument whose inputs are all rematerializable now takes a free
register (`test/x86/regalloc_loops/regalloc_join_constants.mi`). Other joins
that arrive in no register on any allocated edge still go to
a slot of their own (`_argument_register()` returns None), so an edge whose
value sits in another slot copies it from slot to slot: a load and a
store, where a register would take the load alone. Folding the reload of
`cmp` and `test` against an immediate brought this out in fhourstones'
`ab`: the reload on a cold predecessor had been what gave the join's
arguments a register, and its two hot predecessors now copy two values
each (doc/benchmark_log.md, 2026-10-11). Giving such arguments a free
register fixes `ab` but contradicts
`test_join_does_not_reload_a_phi_spilled_on_every_predecessor`; it needs
the edges' copies weighed against the reloads and the register's
pressure, not a blanket rule.

Constants read from memory by allocation (doc/regalloc.md, "Reading a
constant from memory") cover the constant pool only. Two extensions:

- **Stack-passed parameters** (next steps, 1b). Behind
  `--x86-stack-argument-homes`, off (ledger in doc/benchmark_log.md,
  2026-11-10; next steps, 1b):
  `_incoming_stack_value()` loads them on the frame-ready state, so they
  are rematerializable, as LLVM treats loads from immutable fixed stack
  objects: no store, placement puts the load where the argument is needed,
  and the folds read them in place (doc/regalloc.md, "Reading a constant
  from memory"). gobmk's `incremental_order_moves` goes from 418 to 396
  instructions and from a 72-byte frame to 40. Left: fp80 arguments keep
  the ordered load; a tail call that passed stack arguments would write the
  incoming area, so `_match_tail_call()` must go on refusing those or
  such functions keep the ordered loads; `llpc` does not pass the option
  on.
  Branch `claude_2_home_loops` (`bdd7358d9`, on main `6482a60c3`) keeps the
  entry load of an argument that a loop reads, which avoids a further load
  per round in `ZSTD_encodeSequences`. Over 238 workloads (znver5) no plain
  count is worse and 21 are better, with PGO+ThinLTO 14 are better and one
  is worse (jemalloc kernels-ref, +0.12%, whose counts move with its
  clock): gobmk executes up to 0.6% fewer instructions and 4% fewer stack
  accesses, jemalloc's kernels up to 0.9% and 4.6%. It is still not the
  default, as no cycles came of it: 0.99 to 1.01 on jemalloc, gobmk, zlib
  inflate and json_dumps (doc/benchmark_log.md, 2026-12-15), and with
  PGO+ThinLTO the code grows by 0.3% to 0.4% in jemalloc and 0.16% in xz. The
  branch has not had a full test run.
- **Tied constants.** A constant that ends up as the tied operand of a
  commutative instruction (`movsd .LC, %xmm1; mulsd %xmm0, %xmm1`) cannot
  fold after allocation, where the result's register is fixed; folding it
  while allocating, with the commutation `_fold_reload()` does, ran into
  the join problem the post-allocation fold avoids.

Loop exits that reload from the stack: in zlib's `deflate_slow`, with
`longest_match` inlined (imagecodecs `png-write`, PGO+ThinLTO), the exits
of the match-compare loop back into the hash-chain loop reload the scan
base (`sub 0x10(%rsp)`) and `best_len` (`mov (%rsp)`, on every exit
whose match is no longer) instead of keeping them in registers. llc keeps
both in registers, using rbp as a general register. `deflate_slow` makes
102M stack accesses against llc's 63M; the chain exits account for about
40M of its 3.6G instructions. Small (estimated at most 0.5% of the
workload's cycles), and the allocator's exit-path choices are not cheap
to change. Report in `~/bench_reports_keep/claude_2_png_pgo/report.md`.

## Low vector registers by a loop's need: parked

Branch `claude_2_victim_home` (1fc8e455f, 2026-12-14). Under AVX-512 a value
that may be in xmm16 to xmm31 takes xmm0 to xmm15 first until four are left,
and VEX-only values of a loop can then evict a constant every round while
registers above 15 are free. The branch leaves as many low registers free as
the loop's VEX-only values need at once.

- It gains where that eviction happens: a generic FP32 to FP16 kernel with
  all-ones splats took 0.985 of main's cycles instead of 1.086. Current
  main no longer has the eviction there.
- sphereflake gains nothing: 0.9995, 1.0018, 1.0025 and 0.9995 of main's
  cycles at four placements, with the same number of instructions.
- Misc/perlin executes 8.4% fewer instructions but takes 0.75% more cycles at
  every placement tried. Its FP scheduler is full, and only constant loads
  and register copies went, which do not wait there. The longer encodings
  are not the cause; what is, is unknown.
- If it is taken up: raise the reserve only where the eviction costs a store
  or a chain of instructions, not a constant read from memory.
- `llc -O3` needs 19 to 29% fewer cycles than main for perlin: it selects by
  mask registers (VPTESTNMD and masked moves) where main widens a compare
  (VPMOVSXDQ) for VBLENDVPD. That is for instruction selection.

## BMI2: what is left

The BMI2 selections are described in doc/x86_isel.md and measured in
doc/benchmark_log.md.

- Vector `llvm.pdep`/`llvm.pext` (clang's `__builtin_elementwise_pdep`) are
  not selected: LLVM unrolls them to scalar PDEP/PEXT under BMI2, and else
  expands them lane-wise. Scalar ones are done.
- MULX folds no volatile factor load, which llc does where the width stays,
  and no load with a store before the product, which llc hoists the MULX
  over. A factor in RDX is chosen at selection only: the allocator cannot
  commute MULX's fixed RDX operand with its other factor. A factor shared
  by several products, a limb of a schoolbook multiplication, would better
  stay in RDX than each of its partners be copied there: OpenSSL's curve448
  `sc_montmul` needs a copy per product and two more spill slots with MULX
  than with MUL, as llc's code does too.
- BZHI: `x & zext(mask32)` of an i64 `x`, a mask computed in 32 bits, is a
  32-bit BZHI of `x` in llc, through a narrowing combine we lack. A guard
  `n >= width ? x : x & mask` could be the BZHI alone where `n` is known
  below 256, since BZHI keeps all bits from the width up; llc keeps the
  `cmp`/`cmov` as we do.

## Division by constants: what is left

`_divide_by_constant()` replaces every division and remainder by a non-zero
constant (see doc/x86_isel.md). A remainder compared for equality with a
constant becomes an inverse multiply, bias, rotate and unsigned range
compare before selection, at every scalar width (doc/isel.md,
"Divisibility tests"). A remainder with other users keeps ordinary
lowering, as do vectors. Zero divisors, unit divisors and powers of two
keep their existing paths.

Not done yet:

- **Remainder directly** (Lemire, Kaser, Kurz, "Faster Remainder by Direct
  Computation", 2019): for a 32-bit `urem` without a use of the quotient,
  `r = mulhi64(lowbits64(c * x), d)` with `c = ceil(2^64 / d)`, two multiplies
  and no subtraction; measured up to 25-30% faster than the quotient route.
  Not practical at 64 bits, where it needs 128-bit fractions.
- **Packed vector division by different divisors**: one constant in every
  lane is packed (`select_constant_divrem()`); different ones per lane go
  lane by lane. LLVM uses per-lane magic numbers, and for the
  different shifts a multiply by a power of two (`pmulhuw` by `2^(16-s)`) or
  a shift per distinct count and blends. Unsigned divisors of at least half
  the range are a compare (`x >= d`) in LLVM; ours run the multiply.
- **Masked stores for lanes at a constant stride**: libquantum stores the
  eight qwords of a vector one by one, 16 bytes apart. Edited by hand to a
  `vpermq` and a masked `vmovdqu64` for each half, the program executes 5%
  fewer instructions and takes 1.0% fewer cycles on Zen 5 than with single
  lane stores. A scan of 1202 units of the suites found the pattern in
  little else: two 12-bit forward DCTs of libjpeg-turbo and gobmk's
  `buildSpiralOrder`. Worth doing if a second hot program has it.
- **64-byte copies and clears for accesses in another function**: memcpy,
  memmove and memset use 64-byte accesses only for memory that the same
  function accesses with 512-bit vectors (doc/x86_isel.md). Memory that only
  a callee or the caller reads with 64-byte loads keeps its 32-byte stores,
  and the loads wait for them to retire; the same for an object reached
  through a loaded pointer, and for byval copies. LLVM's rule, 64 bytes
  wherever the CPU prefers 512 bits, covers them on Zen; the branch
  `claude_3_vector_followups` has it. It changed most programs of the suites,
  and timing showed no gain there on Zen 5.
- **YMM for the rest of the cross-half graphs**: lane-wise operations and
  shuffles without a 256-bit form work on halves (doc/x86_vectors.md, "YMM
  registers"); graphs with other reductions, wide movmsk, conversions over a
  factor of two from 256 bits, or incompatible lane widths still use 128-bit
  pieces.

## Code placement: what is left

`ir_transform/placement.py` runs between critical edge splitting and
`schedule_function`. It hoists every operation that is free to move to the deepest definition among
its operands, runs CSE over the whole function with the target's policy,
which at that moment finds every common subexpression, and sinks each
operation to the block of
lowest frequency between there and the nearest common dominator of its uses.
Whatever takes part in the state chain stays in its block, and so does what
reads an unspillable register; the definition of one follows its users.

Left to do:

- Loop invariants: `regalloc/loop_invariants.py` carries the invariants a
  loop has room for in a register of their own (doc/regalloc.md, "Carrying
  invariants through loops"). Left out so far:
  - Rematerializable invariants are carried only through loops without
    calls. In a loop with one, the clone made on the way in got a register
    the call clobbers, while the allocator's handling of loop constants
    keeps the original in one that survives (test/x86/regalloc_loops/regalloc_loop_constants.ll).
    Deciding the clone's register with the same preference would lift that.
  - The callee-saved register an argument needs across a call in the loop
    costs a save and a restore per call of the function, which the choice
    does not weigh against the reloads it saves.
  - The room comes from bank-wide counts measured before any split; a loop
    whose peak is set by fixed registers or a subclass can still spill the
    argument.
  - Values a loop does not read keep their registers through it where the
    loop's pressure leaves room (`_delayed_kept()`, after libfirm's
    `decide_start_workset()`), but only rematerializable ones that an
    enclosing loop reads in place follow that choice. The others keep their
    register at the header regardless and lose it to whatever the loop
    evicts first; choosing them by next use and room as well would decide
    which stay. Ptrdist/ft gained 18M instructions from keeping constants
    whose next use is a single read after their loop, while
    Shootout-C++/lists lost 30M the same way (doc/regalloc.md); telling
    the two apart needs the cost of the register at the later loop.
- Demand placement (`doc/demand_placement.md`) duplicates an operation
  instead of sinking it to the common dominator of its uses, but is off by
  default: a block argument joining copies of a constant loses the
  allocator's rematerialization (doc/placement.md, "Ideas and what is
  left").
- A constant's definitions are chosen for all its uses, however many
  definitions it arrives as and wherever they were built: copies wherever
  one definition above several uses would run on a path that needs none
  (doc/placement.md, "Constants"). Left:
  - zstd's sequence decoders lose by it through allocation
    (doc/benchmark_log.md, 2026-11-14): a zero that only block arguments
    and an overwritten operand take is recreated by the allocator at each
    use and its definition removed, with one definition as with four
    copies, but while it is allocated the one definition holds a register
    in front of the hot loop, and with it one register less is free at the
    loop's entry. The loop then admitted one argument fewer that its
    header turns out unread. The allocator fixed that on 2026-11-15
    (step 4 below "Register allocation: direction and next steps"), and
    the decoders are ahead of where they were. A rule of placement that
    leaves constants which are only passed on under the earlier split
    had restored zstd too and gave up what CPython gains (same entry).
  - A use on an edge or in a fixed register takes an instruction of its
    own wherever the definition is. Leaving such uses out of the decision
    and giving them a definition of their own moves far more code than the
    rule that went in, with gains and losses of several percent in single
    programs (linpack, fannkuch, mandel, fasta; same entry): to pick up
    once the allocator depends less on which values exist.
  - Constants with operands of the ARBITRARY state, such as constant-pool
    loads, are still placed as one operation each, merged only where CSE's
    preview allows.
  - The first copy's register often still holds the constant where a path
    runs two copies (`test/x86/memory/memset_fill_constants_asm.mi`, the
    second `movabs` of `row`): the allocator could know two definitions
    of one constant as one value.
- A flag consumer (`SETCC`, `CMOV`) is pinned. It could move together with the
  compare that feeds it.
- Loop constants that a call separates from their loop (FLOPS-3; Misc/pi
  now loads them once, after its `puts`).
  Placement puts them in the only block above the loop, the one with the
  introductory `puts`, which is right at the block level. The scheduler then
  puts them in front of the call: not Sethi-Ullman's doing, but the order of
  its roots. The call is a dependency of the terminator, since its state
  leaves on the edge, and the terminator's dependencies come after every
  other root, the constants among them. The allocator then loads a constant
  before the call and again after it. Branch `sched-late-constants` moves
  such values after the call in blocks with one; it is parked because the
  allocator makes the gain disappear: fldry reloads a spilled vector
  constant inside its loop instead of before it, and in pi the late
  constants no longer see the clobbers that made the allocator put them
  straight into their loop registers, so copies appear. Take it up again
  together with vector constants from the constant pool and with restoring
  in front of a loop (above).

## Address modes and folding: what libfirm does beyond us

Compared with libfirm's ia32 backend (`ir/be/ia32/x86_address_mode.c`,
`ia32_use_source_address_mode()` and `use_dest_am()` in
`ia32_transform.c`) on 2026-09-27. Both match the same address forms and
fold the common cases across blocks; libfirm's rules paid off on larger
programs than ours, so revisit these once the benchmarks grow.

- **Liveness decides whether a shared address computation is folded.**
  libfirm folds an `Add`/`Shl` with one user always, in any block, and one
  with several users into each of them unless neither operand is an
  immediate and both die in the add's own block (`mark_non_address_nodes()`):
  folding costs no register when the operands live on anyway, while one LEA
  is cheaper when both die. We decide by use instead: a `PtrAdd` whose uses
  are all load/store addresses is folded into every access in any block
  (`_only_addressed` in `x86/isel/_isel_address.py`), with no liveness test, so a
  pointer computed before a loop and used only inside it keeps base and index
  live through the loop where one register would do; a shared value with
  other users stays one LEA even where its operands live on anyway.
  Integer `add`/`shl`/`mul` are only opened with a single use in the same
  block, where libfirm opens a single-use one anywhere. Over the benchmark
  set after isel preparation (12,989 loads and stores), the single-use
  arithmetic in another block never occurs; 124 register `PtrAdd`s are
  folded across blocks and 288 shared ones stay LEAs (36 of them in another
  block than an access), which is where the liveness test would decide
  differently. It needs liveness during selection, which works on LLVM IR,
  or the decision could move after placement, onto MIR.
- **Folding a load into its user across stateful operations.** libfirm folds
  a single-use load in the user's block unless the user's other operands
  depend on the load's memory (`prevents_AM()`, a reachability check on the
  graph). `_match_load_address_operand()` in `x86/isel/__init__.py` now crosses
  ordinary sibling loads with identical input states, with a data/state
  dependency-cycle check, and moves the load past stores the alias query
  separates (doc/memory_disambiguation.md). Calls, serial reads and other
  effects remain barriers until the query knows calls.
- Read-modify-write (`use_dest_am()`) needs load, operation and store in one
  block on both sides; nothing to take over there.

### Future work: address-folding profitability

The address-protection prepass now keeps pointer sums whose register-value
uses collectively cover every path from their definition, including edge
uses on their particular edges. Keep this structural rule as the baseline;
a conditional register use alone must not force materialization onto the
other paths. See `doc/x86_isel.md` for the implemented policy.

Investigate whether a more precise rule improves the remaining tradeoffs:

- Compare base/index liveness and pressure with keeping the computed address
  live, including across calls, loop backedges and joins. Guaranteed
  materialization alone does not guarantee fewer spills or saved registers.
- Account for the dependency introduced by loading through a computed
  address versus folding its arithmetic directly into the memory operand.
- Consider decisions per memory consumer after placement, rather than one
  protection decision for the whole value. Avoid extra computations on
  bypass paths; use frequencies only where the analysis can distinguish them.
- Compare libfirm's liveness-based marks and LLVM's selection/LEA reuse
  policies on concrete cases. Measure dynamic instructions, stack traffic
  and cycles separately with `--no-x86-isel-am-protect` as the control.

## Comparisons: what is left

Instruction selection picks the final instruction for every `icmp`: `cmp`,
`test` and `bt`, in the forms `_isel_icmp_flags()` documents. A `cmp`
next to a `sub` of the same operands shares its flags through the x86 CSE
policy (`x86/cse.py`), which placement runs over the whole function.

- The old combine also merged `mov C; sub C, x` with `cmp x, C`, giving `abs`
  its `neg` + `cmovl` (`test/x86/conditions/abs_asm.mi` has a `test` more since). That needs a
  rule of its own, in the CSE policy or in combine.

Still to do from the list of comparison patterns:

- Research whether flag reuse pays in time, not just in size. It is on by
  default (`REUSE_FLAGS` in `x86/isel/__init__.py`, `cg_test.py --no-flag-reuse` turns
  it off) because it saves the `test`. Open: how `lea` + `test` + `jcc` and
  `mov` + `add` + `jcc` or `dec` + `jcc` count in micro-ops on current cores
  (CPU-tuned macro-fusion scheduling is now implemented; move elimination and
  the flag merge `inc`/`dec` need remain to be evaluated), and
  whether the different code shape affects branch prediction beyond the
  placement effect seen on sieve (see "Code placement makes timings
  unreliable").
- Flag reuse covers `add`, `sub`, `and`, `or`, `xor`, `neg`, `inc`, `dec`
  and full-width immediate shifts compared against zero (`_reuse_flags()`).
  Constant shifts now share ZF/SF when their hardware-masked count is nonzero;
  scheduler reconstruction tests their saved result across clobbers. Variable
  counts, promoted narrow values, rotates and BMI2 shifts retain their
  separate comparisons. The focused benchmark entry records the affected
  decompression and CRC-combine functions. The measured savings are mainly
  setup/header checks; CRC-combine helpers were cold, and alignment NOPs
  made one zstd function longer overall despite less useful work. This does
  not resolve decoder register residency or establish a cycle improvement.
  Not yet: `add nsw`,
  after which greater and less-or-equal than
  zero would be sound as well; and a LEA selected before the comparison
  whose operands were still pending, which keeps its `test`.
- Narrow `test $imm` to `testb` when the mask fits a byte, in memory also at
  the byte the mask lies in.
- Carry arithmetic (`_isel_carry_arithmetic()`) covers `add`/`sub`/`ptradd`
  of a single-use `zext`/`sext` of an unsigned or zero comparison. Not yet:
  the carry of a `bt` (`x + ((y >> n) & 1)`), of a `sub` compared with its
  operands, `llvm.uadd.with.overflow` feeding an add, `select c, 2^32, 0`
  of a carry (llc's `cmov` of a constant register; we `setb` and `shl`),
  a `select c, x + 1, x`, a
  constant other operand.
  Native-width sign extensions of private, same-block integer comparisons
  now use `SETB_C32r`/`SETB_C64r` where carry alone describes the predicate:
  emission is `sbb %r, %r`, optionally inverted for opposite polarity.
  Shared/frozen predicates and signed conditions retain their normal path.
  See `test/x86/arith/carry_masks_asm.mi` and doc/x86_isel.md.
- Extensions nobody reads above their source's width are free
  (`_demanded_low_bits()`), but the operations around them keep their
  width: llc computes CRC32's `(crc ^ zext(c)) & 255` as a 32-bit `xor` and
  a `movzbl`, we as a 64-bit `xor` and `and $255`. Same count; shorter
  encodings. A general demanded-bits pass on generic MIR could also narrow
  constants and drop masks the users make redundant.
- A branch on a floating-point condition that needs the parity flag
  (`oeq`, `une`; `doc/x86_flags.md`) is emitted as two jumps, but block
  layout and `X86CostModel` price it as one conditional branch. Layout
  loses no fall-through by it, as every order needs the `jp`, but the cost
  estimates it compares, and those `--emit-cost` reports, are one
  instruction short per such branch. `X86CostModel.__call__` could add a
  jump where `ccode_needs_parity()` holds; layout would then see the real
  price of the block, if not a different best order.
- A load folded into a compare whose flags feed both a `cmov` and a
  zero-extended `setcc` is read twice: `movzbl (%rdi), %eax; cmpb $2, %al;
  cmovel` and then `xorl; cmpb $2, (%rdi); sete`. Kept in a register it is
  one load, one compare, and the `xor` in front of it. Either don't fold when
  the flags have several users, or keep the flags live across the `xor`.
  Seen in sqlite3's `sqlite3VdbeHalt` (benchmark log, "freezes for merged
  selects").

## Library calls LLVM's backend expands

What llc expands inline among the memory and comparison calls that reach
the backend, against llpc. Calls the middle end rewrites (SimplifyLibCalls,
InstCombine) do not reach it: clang's `-O2` IR has `bzero` as `memset`,
`mempcpy` as `memcpy` and a `getelementptr`, `abs()` as `llvm.abs`,
`memcmp(...) == 0` as `bcmp`, and string calls on constants folded; x86
has no target expansion of `memchr`. Sources: `X86ISelLowering.cpp`
(store budgets), `getOptimalMemOpType()` (`X86ISelLoweringCall.cpp`),
`X86SelectionDAGInfo.cpp` (`rep movs`/`rep stos`), `ExpandMemCmp.cpp` and
`X86TTIImpl::enableMemCmpExpansion()`, LLVM 23.

| Call | llc (x86-64) | llpc | Left |
|---|---|---|---|
| `memcpy`/`memmove`, constant size | loads and stores, at most 8 stores (4 with `optsize`), no byte limit; widest type 32 bytes with AVX (`v32i8`), 16 with SSE2, overlapping last access; the rest after a vector goes as `i64` | the same (doc/isel.md, doc/x86_isel.md) | none |
| `memset`, constant size | the same with 16 stores (8 with `optsize`), the byte splatted | the same; dword splats with SSE2 alone | none |
| leftovers up to 128 bytes, constant size | with ERMSB `rep movsb`, else `rep movsq`/`movsl` for 4-byte aligned copies; `rep stos` for aligned sets; with `minsize` always `rep movsb`/`stosb` | library call | sizes up to 128 bytes that the store budget misses: none with 16-byte vectors, which cover 128 bytes in 8 stores; only targets without SSE2 or with slow unaligned 16-byte accesses and unaligned ranges; `minsize` |
| `llvm.memcpy.inline`/`memset.inline` | expanded at every constant size, whatever the budget | the same | a size not known (`rep movsb`/`stosb` in LLVM) |
| `bcmp`, `memcmp` only compared with zero | `ExpandMemCmp`: at most 2 load pairs per call (`MaxLoadsPerMemcmp`, also with `optsize`; none with `minsize`), 2 per block so one block; loads of 32 (AVX), 16 (SSE2), 8, 4, 2, 1 bytes; overlapping when the greedy split needs more than 2; `xor`, `or`, compared with zero; vectors become `pxor`+`ptest` or `pcmpeqb`+`pmovmskb` | the same in `rewrite_memcmp()` (doc/isel.md, "Comparing memory"), overlapping also on a tie | none |
| `memcmp`, three-way | loads of 8, 4, 2, 1 bytes, at most 2; one load: sizes 1 and 2 subtract, others `llvm.ucmp` or the one predicate a single user tests; two loads: a block per load with byte-swapped values and an early exit to a block selecting -1 or 1 | the same | the allocator copies the second pair into `res_block`'s argument registers, two `mov`s llc does not have (`memcmp_12` in test/x86/memory/memcmp_asm.mi) |
| `llvm.abs` | `neg` + `cmov` | the same (doc/x86_isel.md) | none |

How often the benchmarks call them, constant sizes (calls in the IR, not
executions): 403.gcc `bcmp` 16 (4: 7, 8: 4, 24: 5), 445.gobmk `bcmp` 17 (2
to 6 and 16 bytes), 456.hmmer `bcmp` 29 (5 bytes: 21), most against string
constants; `memset` above 256 bytes that 16 32-byte stores cover:
445.gobmk 400 bytes 43 times, zstd 376 bytes 3 times; three-way `memcmp`
of a constant size: none.

Also left from this comparison:

- A 16-bit compare against an immediate that is no `imm8`, as of a
  `pmovmskb` mask with 0xffff (`cmpw $65535, %ax`), has a length-changing
  prefix that stalls the decoders of Intel cores. LLVM's `EmitCmp`
  compares in 32 bits instead, zero- or sign-extending both sides, unless
  the CPU has `TuningFastImm16` or the function is optimized for size; a
  `pmovmskb` result is extended already.

## Round leads: llvm-test-suite programs behind llc

From the Genoa round of the plain build (`codex11_llvm_ts_leads`; numbers in
`doc/benchmark_log.md`). Ordered by cycles lost; the first two are cheap.

- **Load before the memory-add in min-plus cells, small effort.**
  Polybench `floyd-warshall`: llpc orders load A, add-memory, load B, compare,
  cmov, store; llc issues the independent load B first. Swapping them in a
  copy of the binary gains 9% with equal layout. Add a latency-aware
  ready-load tie-break to `scheduler/schedule.py` and keep it through
  `scheduler/pressure.py` under the same pressure budget. The reducer
  `min_plus` of the report shows the order; test aliasing among the three
  pointers and the store order.
- **Independent divide started late, small effort.** `Misc/flops-7`: the
  scalar FMA/divide independent of the packed reduction starts after it;
  starting it first recovers 1.2% of 6.4%. Give divide latency to the
  ready-operation choice without reassociating, keeping the flops-6/8
  pressure guards. The rest of the gap is open (see "FMA ties versus
  scheduling" below).
- **ZMM work split into YMM, large effort.** IRSmk and PAQ8p `Mixer::p`
  now take ZMM pieces (item 25); JM `lencod` is left: its hot loops are
  128-bit gathers whose indices are four strided words, which llpc puts
  together with `movzwl`/`vpinsrw` where llc takes them with a masked
  `vmovdqu16` and `vpermt2w`.
- **Mask widths: what the conversion count leaves, small effort.**
  ReedSolomon's round trip is gone: a mask made from masks takes the lane
  width with the fewest conversions (`_settle_widths()`,
  doc/vector_legalization.md). Left: masks that no compare or truncation
  feeds keep 32-bit lanes whatever their readers take, because byte lanes
  inserted one by one legalize worse than dword lanes truncated
  (`llvm.smul.with.overflow.v2i64` with its flags stored as bytes, 13
  instructions more); and the count treats every conversion alike, though
  a qword mask of eight lanes is two registers and a narrowing two
  instructions, a widening three. Do not undo the scalar multiply combine
  in `rsdec_204`, whose equal-layout control loses.
- **SIBsim4: what the one-word load leaves, small effort each.**
  `link_msps` loads its `<2 x i32>` as one word into a general register
  for the rejecting guards and moves it to XMM only where it subtracts
  (isel/extracted_lanes.py), which recovers about three of the five
  percent behind llc; the rest is unexplained. Left: a lane that is the
  only reader, `trunc(lshr(word, 32))` of a load with no other use, takes
  `movq`, `shrq` and a move where a load of the upper half does
  (`single_high` in test/x86/vector/shared_signed_extracts.ll); and
  vectors of more than 64 bits keep their `pextr` in front of scalar
  readers. Loading such lanes on their own beside the vector load is not
  the answer where the line misses the first-level cache: each further
  load waits for the same fill (doc/benchmark_log.md, 2026-11-15).
- **8b10b branch structure and placement, medium investigation.** Intel
  reproduces the cycle loss with near-equal instruction counts. Duplicating
  the second bit test by predecessor, with or without removing the join
  jump, lowers cycles and branch misses at some offsets but slightly
  regresses another. Keep that regression visible: precise predictor
  aliasing/history versus frontend effects and the residual remain open.
  Profile-aware tail duplication needs address sweeps and LBR evidence;
  the current controls do not justify a default-on policy. What llc does
  in `calc`: its tail duplication before register allocation copies the
  join between the two table tests, a store, a `test` and the conditional
  branch, into both predecessors (three instructions, within the four of
  `-O3`), and layout then lets each copy fall into one of the two
  successors. Ours copies returns before allocation and two-instruction
  blocks that jump on after layout (doc/tail_duplication.md, "Not done":
  conditional tails). Copying this join needs its block arguments repaired
  in both successors and a layout that uses the two copies, and our join
  has five instructions, since placement hoists the `and` with 29 that
  both successors share into it.
  After layout, conditional tails of up to six instructions are now copied
  into predecessors that jump to them (doc/tail_duplication.md,
  "Conditional tails after layout"); the early design, which also gets the
  copies placed, is in "Conditional tails before allocation: a design".
- **siod and enc-3des: Genoa losses do not reproduce as stable Intel
  aggregate losses.** siod changes sign across offsets, while enc-3des
  stays near parity despite extra instructions. Keep siod's timing
  layout-sensitive. The latter's table-base residency/extraction copies
  remain instruction-count leads, not a proved local cycle regression.
  All five workloads now enable timing: their old check-only metadata
  recorded uncertainty pending measurements, not a demonstrated exclusion.
  Intel controls and limits are in `doc/benchmark_log.md` and
  `~/bench_reports_keep/codex2_unproven_losers/report.md`.
- **Masks.** TSVC Searching-dbl now tests a mask register with
  `kortest` and blends under it, and Expansion s253 loads and stores under
  it (item 25); CrossingThresholds scalar scatter keeps many carried
  addresses live.

## Scheduling against a loop-carried register

Misc/pi's loop carries a float in XMM0. Once its comparisons feed `sbb`
directly, the pressure scheduler computes the next value of that float
before an earlier temporary in XMM0 dies, so the value gets another
register and the back edge a `vmovaps`: 20M instructions of the 80M by
which pi trailed llc. Neither the scheduler nor the allocator weighs that a
block argument wants a register a temporary still holds; a preference for
placing the carried value's definition after the temporary's last use, or
for giving the temporary another register, would remove it.

The copy is still there, but it costs an instruction rather than latency:
Zen 4 eliminates the register move at rename, and llvm-mca prices the loop
the same with and without it. pi's cycle gap on Zen 4 came from its float
recurrence, `yran - ymod*(float)(long)(yran/ymod)`, going through a GPR
for the truncation. llc keeps it in the XMM register with
`vcvttps2qq`/`vcvtqq2ps`, and so does selection now (doc/x86_isel.md,
"Round trips through an integer"). llvm-mca still finds about 2% between
the two loops after that: llpc groups the loop's divisions, which leaves
more of them waiting for the divider.

## Carried sums with many accumulators

`isel/contraction.py` keeps a product out of the sum that a loop carries where
a fused operation takes longer than an addition. With enough accumulators the
ports limit such a loop rather than its chains, and fusing would save an
operation per product: Haswell adds on one port and fuses on two. Not
measured on an Intel CPU, so there is no rule for it. A rule would compare
the recurrence with the operations per iteration over the ports. With four
accumulators on Zen 5 the unfused loop is still the faster one.

Also left out there, with LLVM doing both: `x * (y + 1)` as `x * y + x`
(`visitFMULForFMADistributiveCombine()`, needs `contract` and `ninf`), and
`-(a * b)` with `nsz` as a fused operation with a zero, which saves nothing.

## Loop order after allocation: loops through a back-edge block

`scheduler/loop_order.py` reorders only blocks that branch to themselves.
A loop whose back edge runs through a block of its own, such as the one
that rebuilds constants in the fbgemm SpMDM kernels, is left alone. A patch
that also takes those (only the body is reordered; the back-edge block
runs in front of it as before) is in
`~/bench_reports_keep/claude_3_uni2/lo/backedge_block.patch`. It is not
applied because it measured neutral: the kernels' loops dispatch about 3 FP
operations per cycle, near the pipe limit, so they are bound by throughput
and no order helps them, although their FP scheduler is full in about 40%
of the cycles. The test whether an order can help is FP operations per
cycle well below the pipe limit (perlin: 2.1), not the scheduler stall
alone. Apply it when a loop of that shape that is latency bound turns up.

## Constants rebuilt on a loop's back edge

In the fbgemm SpMDM fp16 kernel for 508 columns all 32 vector registers
are taken in the hot loop, 25 of them by loop-invariant constants. Three
values that need a register of xmm0 to xmm15 (VEX-only `vpblendvb`) find
all sixteen low ones holding constants; `_evict_register()` evicts the
cheapest, `_spill_value()` drops them as rematerializable, the header keeps
them as arguments, and `reconcile_edge()` rebuilds a zero and two
broadcasts in the back-edge block in every iteration. More than 32 values
are live, so some value is rebuilt whatever the assignment; llc keeps 23
constants there and folds none of the broadcasts.

A proposal (claude_2's, not tried): a rematerializable value live through a
loop whose every reader in the loop has a memory form enters the header
without a register, and each reader folds the pool load (broadcasts become
`{1toN}` through `shrink_vector_constant_reads()`), as `_slot_serves_loop()`
does for spilled values with a filled slot. `_fold_allocated_constants()`
only folds a value with one reader in its own block. Counted on znver5
after allocation (default, folly, imagecodecs, zstd): of about 8800 such
rebuilds only about one in ten has every reader foldable, three quarters of
them in the synthetic Adobe-C++ tests; fp16_508 would lose 2 of 84
instructions per iteration (its zero sits where no memory form reads it).
Not worth allocator work alone; reconsider together with embedded
broadcasts.

The low-register demand comes from selection: the rounding and overflow
mask group of the conversion to half stays in vector registers (`_saves()`
of `x86/isel/mask_groups.py`; in mask registers it was 10% slower), and
its two blends were VEX `vpblendvb`. Branch `claude_3_ternlog_blend`
(option `--ternary-logic-blends`, not on main) selects such blends, XMM
and YMM lanes under a vector mask with AVX-512VL, as `vpternlogd`, which
takes any of the 32 registers and overwrites an operand only the blend
reads. It removes two of the three rebuilds per iteration and all of them
in the generic fp16 kernel: 1.5% fewer executed instructions in the
508-column kernels, 2% in the generic one, 55 functions changed in the
suites (static -29 instructions, -28 stack accesses). Cycles are neutral:
on Zen 5 `vpternlogd ymm` has twice the throughput of `vpblendvb` and the
same latency, and over 8 code offsets the kernels move by -0.3% to +0.4%;
the gains and losses of one placement were placement. Not landed; the
topic of these constants is closed unless a loop turns up where the
rebuilds are on the critical path.

## Pressure search: what is left

From the review of 2026-11-10 and the ledger after it (benchmark log,
2026-11-11); the search is `scheduler/pressure.py`, its design
`doc/scheduling_plan.md`. `cg_test.py --register-pressure` prints what the
search did per function.

- **Tied copies do not steer the search.** Copies in front of tied operands
  and values that cross a call rank last among partial schedules, behind
  peaks and live areas, and only choose among the complete ones a beam has
  left; over the blocks the search changes their weighted count does not
  move. The copy inventory has the copies in front of tied operands as a
  fifth of all copy weight.
  A pass over the ties of a finished schedule, as `_hoist_above_calls()`
  is one over its calls, could move the other reader in front where the
  cost key allows; ranking copies earlier in the partial key lost
  schedules without excess when it was tried.
- **A dead end discards the greedy run.** Where no ready operation stays
  within the peak bound the search returns its baseline, whatever it had
  placed. With the bound at capacity that happens half as often in short
  blocks; stepping back one operation, or handing the block to a beam,
  would use the rest.
- **Losses of the retry of long blocks**, each a schedule the model
  prefers: oourafft `cftmdl` +0.11% (the function the retry of short
  blocks was made for), IRSmk `rmatmult3` +0.30%, smg2000
  `hypre_SMGResidual` +0.34%; of the bound at capacity: CoMD `eamForce`
  +0.16%, espresso `massive_count` +0.39%, rijndael `decrypt` +0.49%.
  Compare their allocated code with the model's count. In
  `test/x86/calls/fp80_abi_asm.mi` a vector computation moved behind a
  call now keeps its integer input in a callee-saved register, a push and
  a pop where a vector store and load were.
- **Blocks with calls.** Most blocks left above capacity contain a call,
  and wider beams change next to none of them; what crosses a call is
  counted (`crossed`) but only weighed after the peaks.
- **Effort by frequency.** Every block gets the same budgets. Beams of 64
  and 256 states for short blocks moved no executed count, so more effort
  needs a reason per block, such as its frequency times its excess.
- **A shorter vector part costs scalar spills.** Branch
  `claude_3_shift_truncate` (dadefc087, reverted on main) makes a right
  shift and a truncation in an XMM register one `vpshufb`. In
  `png_do_read_transformations` of libpng (haswell), the loop from RGB to
  gray without a gamma table, unrolled by eight, tests bytes of vectors for
  eight groups of `cmov`; with the shuffle the rest of the block comes out
  in another order and more scalars are live at once: per eight pixels 5
  instructions (253 to 258) and 17 stack accesses (40 to 57) more, and 9%
  more cycles in a driver of `png_set_rgb_to_gray()` on Zen 5, at two
  placements. Each of the two shuffles in the loop causes all of it on its
  own, the three elsewhere in the function nothing, and their constants
  take no general register. The order is the suspect; its choice has not
  been traced. The shuffle comes back when this loop does not lose by it.
  No benchmark of ours runs the loop.
- **Code.** `_restore_flags()`, `_dominance_query()`,
  `_schedule_dependencies()` and `_problem()` define inner functions, which
  AGENTS.md asks to avoid; `schedule_adjacent()` runs before and after the
  search with a liveness computation each.

## Remaining macro-fusion work

CPU-supported flag/Jcc pairs are clustered by both schedulers, within their
dependency and pressure limits (`doc/x86_macro_fusion.md`). Still to do:

- Cost the post-allocation choice between retaining fusion and hoisting an
  edge copy that removes a jump. A conflicting copy currently stays on its
  edge to preserve the pair.
- Recover pairs split by register allocation where physical dependencies
  permit it. There is no general post-allocation clustering pass.
- Model finer per-CPU fusion differences beyond the generated LLVM tuning
  flags, including newer AMD OR/XOR forms and final byte-placement limits.

## Code placement makes timings unreliable

Shootout/sieve takes 2.25s or 2.76s depending on three bytes in front of its
loops: flag reuse replaced `leal -1(%r15), %r15d; testl` with `decl` in a
block laid out before them. `perf stat` shows the same 25.0G instructions
either way, but 143M branch misses instead of 67M and 10.4G cycles instead of
8.5G; moving the loops back with a three-byte `nop` gives 75M misses and
8.9G cycles. Where the branches of a hot loop land matters to the predictor,
and we align nothing but functions.

- Block layout aligns hot loop blocks entered by a jump to 16 bytes, with
  LLVM's rule (`doc/block_layout.md`, "Loop alignment"), and the headers of
  innermost loops that run eight times per fall-through. Averaged over code
  positions the latter gains 4% on sieve and nothing elsewhere (2026-10-13);
  the threshold is the one value measured.
- Loop rotation (`doc/block_layout.md`, "Rotation") weighs a loop's entries
  and exits only as a tie-breaker against its iterations, because static
  estimates make multi-exit loops look like they hardly iterate. The
  estimates are LLVM's now (doc/branch_probability.md), but a loop with
  twelve exiting branches still comes out at under three iterations; try
  weighing entries by frequency once timings of the probability change
  are in.
- Functions start at llc's alignment for an assembler other than its own,
  `.p2align` of `prefalign(N)` or 16 bytes (doc/x86_emit.md, "Function
  alignment"). llc 23's integrated assembler pads only as far as a
  function's size calls for (`.prefalign`), so in its objects a function
  of 8 bytes or less starts less aligned and the next one moves up. Writing
  `.prefalign` ourselves needs clang 23's assembler (GNU as 2.46 and clang
  21 reject it); computing it needs encoded sizes, which we do not have.
- With a profile, a small function entered very often has its entry
  aligned to 32 or 64 bytes, so that what each entry runs stays within one
  64-byte line (`x86/entry_alignment.py`, doc/x86_emit.md). Not done: a hot
  block after a call in any other function, where the return lands, can
  straddle a line the same way; llc avoids it in ackermann's `Ack` only by
  chance. It needs byte sizes at layout or executed padding; no rule yet.
- `scripts/bench.py --offsets 4 -r 3` averages over the four 16-byte
  positions of a function in a cache line; single-position timings of these
  benchmarks are not to be trusted.
- Measure with `perf stat -r 5 -e cycles,instructions,branch-misses`,
  pinned to a performance core (`taskset`), rather than by wall time: other
  work on the machine and the efficiency cores skew the latter. Judge a code
  change by instructions first and by more than one benchmark's cycles.

## Branch probabilities: what is left

doc/branch_probability.md has the design; its "Risks for a timing run" the
places to measure first.

- Joins of live-through values now compare summed edge frequencies for
  matching complete register-and-memory bundles (`_join_model_edge()`).
  The matching early exits in `@best_pair` outweigh its loop path without
  independent per-value votes or their register rotations. Admission and
  loop-entry rules remain unchanged (doc/regalloc.md).
- Join arguments now weigh their known loop-header destination on backedges
  among existing incoming registers (doc/regalloc.md). This fixes nsieve's
  count changing register between its join and header under the zero
  heuristic. The live-through join-state vote above remains separate.
- Audited late combine and tail duplication after the epilogue: late
  combine keeps branch terminators, and return duplication copies only
  single-successor EXIT terminators, which have no explicit probability
  tuple. Neither drops valid probabilities; `late_branch_probabilities.mi`
  guards their weighted branches through both passes. Future replacements
  of multi-successor terminators must preserve unchanged edge slots.
- `scripts/branch_probability_compare.py` checks the IR analysis against
  opt; nothing checks MIR's probabilities against llc's machine block
  probabilities (`llc -print-after=finalize-isel` prints them).
- On sqlite3's profile-guided IR (2026-11-09) every block with `!prof`
  agrees with opt. 42 of 16478 static ones do not:
  - 40 switches without weights and with a duplicate successor are one
    numerator off, a rounding of the summed slots;
  - two loop exits in `sqlite3BtreeRollbackStmt` get 0.2% where LLVM gives
    3.12%.

## Profile-guided IR: what llpc does with it

`scripts/bench.py --pgo` (doc/bench_pgo.md) gives both backends IR clang
optimized with a training profile. llpc already takes its `!prof` branch
weights, and compiles what the profile calls cold for size. What is left:

- **Section prefixes by default: measured, not adopted.**
  `function_section_prefix()` (x86/elf_sections.py) puts functions into
  `.text.hot.` and `.text.unlikely.` as CodeGenPrepare does, but only where
  a section option is given (`-function-sections` and the like); otherwise
  everything goes to `.text`. llc does it with every profile. Doing the same
  gained no cycles and lost some on zstd and folly's iobuf
  (doc/benchmark_log.md, 2026-12-13). It may pay together with an order
  within the hot section (below), or in programs larger than these.
- **Tails of cold blocks: measured, not adopted.** Keeping tail copies out
  of cold blocks and sharing their common tails slows code the training did
  not reach, which looks like code that never runs (doc/cold_code.md, "What
  was left out"). Limiting them to functions that training entered leaves
  too little to be worth a rule of its own.
- **Common-tail frequency cap: keep 0.05.** At caps 0.05, 0.20, 0.50
  and 1.00, mvfst `writeFrame` emits 9,206, 9,197, 9,172 and 9,172 bytes.
  The largest cap closes 34 of the 3,087 bytes to llc and raises estimated
  direct jumps from 1.300 to 1.358 per call. It saves 38,180 bytes in
  CPython and 15,552 in GCC, with another 15.89M and 2.35M direct jumps
  projected over training. The six Folly reference images save 0–366
  bytes each. Cap 0.20 already adds a jump site to `scanstring_unicode`,
  `_parse_object_unicode` and `scan_once_unicode`, all with training
  count zero. The December `json_loads` regression shows the cost that
  this profile can miss. Defer a region pass. Start any follow-up with a
  concrete repeated cleanup and check its successor code, operand homes
  and unwind states (doc/block_merging.md, "What is left").
- **Cold blocks of warm functions.** Cold functions are compiled for size,
  and cold blocks get no padding (doc/cold_code.md). llc chooses smaller
  instructions by block too.
- **The frequency cap under real counts.**
  `BlockFrequencyInfo.bounded_weight()` caps at 10^6 visits per entry,
  which flattens the hot loop nests of a `main`.
- **Rules tuned on the static estimates.** Loop trip count 32 and 62.5%
  comparisons were the only inputs so far. Block layout's joins take
  LLVM's profile thresholds (51%, 68% for triangles) in profiled
  functions. Allocation, layout alignment, tail duplication, edge-move
  hoisting (`_MIN_SHARE`), cmov conversion and demand placement need a
  ledger under skewed weights.
- **Cmov conversion beyond the bias.** Weights tell how often a branch
  goes each way, not how well it is predicted; the conversion now assumes
  the bias's mispredictions (doc/x86_cmov_conversion.md). What the
  measured cases leave open: `!unpredictable` is not carried onto CMOVs
  yet; selects instcombine rebuilt (`!"unknown"`) and those of min/max
  intrinsics have no weights at all; and the critical-path gain
  overestimates loops that are not latency-bound (PAQ8 `ContextMap::mix1`
  keeps converting at 70-77% with weights, bzip2's binary searches would
  convert at 50/50 if the upper-bits guard let them).
- **Switch peeling.** SelectionDAG peels a case above 66% before building
  the tree. Only profiles make one that dominant, and `isel/lower_switch.py`
  has no peeling.

Beyond llc (surpass, not match):

- **Function order by entry count** within the hot section: llc keeps
  source order, so hot callers and callees can sit pages apart.
- **Cold-block splitting** into `.text.unlikely.` parts of a function:
  llc leaves it off by default (MachineFunctionSplitter), though profiles
  say exactly which blocks never ran.
- **Layout from edge counts** instead of chain heuristics: with exact
  counts, an ExtTSP-like order is affordable. llc keeps its greedy chains
  unless an option enables ExtTSP.
- **Spill placement on measured frequencies across calls:** the
  call-exchange pricing (doc/regalloc_ideas.md) guesses how often a
  value's calls run, and a profile knows.

## Block placement against LLVM's MachineBlockPlacement

Compared on sqlite3 and zstd with `--code-bytes --include-padding`,
DynamoRIO instruction rows and the executed 64-byte lines they touch
(doc/benchmark_log.md, 2026-10-28, has the numbers). The hottest pending
chain now goes next (doc/block_layout.md, step 4); what is left:

- **The footprint is code size, not layout.** sqlite3 touches more
  executed lines than llc's build in about the proportion by which the
  executed instructions take more bytes; the lines a perfect packing
  would need grow alike, and both compilers spread the hottest bytes
  over a similar multiple of that packing. The bytes come from longer
  encodings (more `(%rsp)` accesses than llc, which pushes and pops
  more), see "Narrow copies and spills" and "Pushing callee-saved
  registers"; layout cannot make that up.
- **Ties between a branch's arms.** With no static bias (a pointer `<`
  compare, which no LLVM heuristic covers) layout lets the IR branch's
  false successor fall through, LLVM the block that comes next in the IR,
  usually the `then` arm. In `sqlite3VdbeExec`'s `OP_Column` header loop
  the `then` arm always runs and takes three branches per iteration with
  us, one with llc. Preferring the taken edge instead lost (more jumps in
  zstd, longer branches in sqlite3), so the IR block order itself would
  have to reach layout; split blocks are inserted after their source and
  do not keep it. Weigh deriving it against carrying an order number from
  `llvm2mir` (both ends need care: inserted blocks have no IR position).
- **Static estimates at the opcode dispatch.** In `sqlite3VdbeExec` the
  most frequent path into the switch dispatch jumps over a never-run
  block and a less frequent one to reach it, because the estimates make
  the release path the likelier fall-through. llc's dispatch is entered
  by jumps as often; it is not a difference to llc, but tail duplicating
  the dispatch (LLVM's `TailDupIndirectBranchSize`, see "Tail
  duplication") would remove those jumps for both.
- **Cold blocks inside loops.** Loop compaction keeps every member of a
  loop together, so cold members stay inside the loop (at its end, since
  the hottest chain goes first); LLVM does the same without profile data
  (`collectLoopBlockSet()`). Moving blocks the estimate makes very cold
  (into `unreachable`, `noreturn` or `cold` calls) behind the function's
  hot code would shrink sqlite3VdbeExec's hot span; a chain also still
  extends into a cold fall-through successor where it ends.
- **Executed padding** is lower than llc's in sqlite3 and zstd. The
  largest, the copy loop of `ZSTD_decompressSequences`, runs about once
  per entry but is estimated at 32 iterations and aligned by both
  compilers (the `_PADDED_ITERATIONS` rule and LLVM's alignBlocks()); no
  static rule tells it apart from a long loop.

## Tail duplication

Small return and tail-call blocks are duplicated both before register
allocation, where this removes join arguments and exposes placement
opportunities, and after frame lowering, where it removes jumps to short
epilogues (`scheduler/tail_duplication.py`, `doc/tail_duplication.md`). Still
open are duplicating small blocks with successors or indirect branches, which
requires SSA repair, and choosing only hot predecessors using profile
frequencies rather than duplicating into every eligible predecessor.

## Analysis manager and pass results

Design an analysis manager to compute and cache analyses on demand. Have passes
report which IR properties and analyses they preserve and which properties they
establish, change or invalidate. Integrate these reports with `passes/run.py` so
the manager can reuse valid results and invalidate affected analyses, including
their dependents, after each pass. This should also supersede the
`before_regalloc` / `after_regalloc` callbacks in `cg_test.py`.

The case that makes this urgent is block frequencies. Placement, register
allocation, edge-move hoisting, frame layout, `vzeroupper` insertion and
block layout each compute them afresh (`compute_block_frequencies()`), even
where the CFG did not change in between. CPython's `_PyEval_EvalFrameDefault`
(`Python/ceval.c`) dispatches by computed gotos, so most of the function is
one irreducible SCC of thousands of blocks, solved again at each of the
about eight computations. Under `--pgo train --lto thin` the profile inlines
far more into it. Exact dense elimination of such an SCC made the unit miss
bench.py's `COMPILE_TIMEOUT`; an SCC above `EXACT_IRREDUCIBLE_LIMIT` blocks
is now approximated by bounded power iteration as LLVM's upstream main does,
with `!irr_loop` header weights pinned where a profile supplies them
(doc/branch_probability.md). The approximation still runs at every
computation, and the rest of the unit's time is spread over passes that
recompute other analyses too. Retaining the frequencies until a pass changes
the CFG or the branch probabilities would remove the repeats.

## Moves on control-flow edges cost a jump each

Critical edge splitting gives an edge its own block for the moves it needs;
an empty one is forwarded away by block layout, but one with a move has to
jump to its target, since only one predecessor of a join block can fall
through into it. `hoist_edge_moves()` (`scheduler/edge_moves.py`) moves the
register-only instructions of the block of an edge from a conditional branch
in front of the branch, where the other paths do not need what they write,
so that the block empties. On 2026-09-26 that took 118 of 525 local jumps out
of the 78 programs `scripts/bench.py` had built; 126 jumps still end a block
of only moves, 101 of them register copies. Why blocks stay, in that corpus:

- **The other path needs the register.** Most often a loop's back-edge copies
  write registers the exit path still reads. Bias the allocator towards
  giving a block argument the register its incoming values have, as llc's
  allocator mostly does, weighted by edge frequency, so that the back edge of
  a loop and other hot edges are the last to carry a move.
- **The predecessor is an invoke** (56 blocks with any content): moves cannot
  go in front of the call. **It ends in a plain jump** (38): a chain the
  forwarding of layout does not merge. **The edge is rare** (60): less than a
  third of the other successors' frequency.
- **A static profile that misses.** With no probability to go by, a branch
  splits evenly, and the share test hoists a move onto the hot path: gobmk's
  `simple_ladder_defend` runs `mov $5, %eax` in front of a `jne` that goes
  the other way three times in four, to save a `jmp` on the rare path.
- **Both edges need the same move.** When the blocks of both edges of a
  branch copy the same value into the same register (heapsort's
  `movq %rcx, %r8`), hoisting one makes the other redundant but keeps it
  and its jump: r8 is now live on that path. Drop a copy into a register
  that already holds a copy of the same value.
- **Reloads and flag writes** stay put: a reload would need its state
  rethreaded, a zeroing `xor` has to stay a `mov` (the pass runs before late
  combining for that reason).
- **Tail duplication (block layout / emission).** Where the target of such a
  block is short and ends in a branch or a return, copy it into the block:
  the block then ends with the target's own branch instead of a `jmp`. Trades
  code size for the jump; only for a few instructions, and only where the
  edge is frequent enough to matter.

## MultiSource benchmarks: what fails

Use `scripts/bench.py --code-size medium` with the MultiSource entries in
`scripts/benchmarks.toml` to refresh whole-program status (backend item 1).
The historical inventories and failures are in doc/benchmark_log.md;
parser/selector coverage alone is not a runtime result.

**For later: flake variants.** Consider packages such as `benchmark-simd`
alongside `benchmark`, with consistent names for size and run-type variants.
Keep compiler/source variants separate from workload sizes and test/train/ref
selection, and let variants share fetched inputs and committed references.
Settle the naming before extending `--external-flake` selection.

## The gcc configuration: what is left

`-c gcc` (doc/bench.md, "GCC") builds and checks the default sets, zstd,
sqlite3 and the SPEC2006 suite. What keeps it from a full third column:

- **Functions by name.** gcc names its clones after the original
  (`.constprop.N`, `.isra.N`, `.part.N`) and the cold parts it splits off
  `.cold`, so the per-function tables of bench.py and bench_diff.py show a
  function as missing in gcc's build. Folding those suffixes into the
  original name would compare the clones; inlining still differs, which
  needs attribution by source line (`-g` line tables in both) rather than
  by function.
- **consumer-typeset.** Wrong output at gcc -O3 from lout's out-of-bounds
  trailing array, a program bug. Per-program gcc flags in
  `benchmarks.toml` (`-fno-aggressive-loop-optimizations` there) would
  admit it; until then it fails. Prefer the source repair proposed in
  [upstream PR #405](https://github.com/llvm/llvm-test-suite/pull/405).
  The separate llpc failure was a logical-select canonicality bug, fixed
  independently; see the consumer-typeset investigation in the benchmark log.
- **Local `.ll` files** have no sources and cannot take gcc.
- **Other toolchains.** The program is linked with the `--toolchain`'s
  clang; bench-llvm23 links GCC 15.3.0's libstdc++, the version of
  bench-gcc. `--toolchain path` or a `nixpkgs` update may pair gcc's
  headers with another libstdc++; nothing checks that they match.
- **Flags only clang knows.** `CLANG_ONLY_FLAGS` holds the one the
  llvm-test-suite records; a suite recording others fails in gcc until
  they are added.
- **Timing.** No gcc timing round yet; `--offsets` padding does not move
  gcc's `.text.startup` and `.text.unlikely` code (doc/bench.md).

## Leads 2026-10-22 vector and media programs

Measured on main `16709397`. The sets are 19 media and proxy programs (lencod,
ldecod, consumer-lame, consumer-jpeg, cjpeg, mpeg2decode, telecomm-gsm, toast,
susan, g721encode, SMG2000, AMGmk, miniGMG, miniFE, CoMD, HPCCG, PENNANT,
XSBench, Linpack) and the 36 TSVC programs, at bench.py's default
`-march=native` (i5-1340P) and at `--march x86-64-v3`. The counts are
DynamoRIO executed instructions of the benchmark executable, compared with llc
on the same IR; the totals are in doc/benchmark_log.md, "2026-10-22: leads
round, vector and media programs". Each lead below was checked by reading both
hot loops in the annotated profiles (`*.dynamorio.asm`). Deltas are llpc − llc
at native unless marked otherwise. Effort is a guess: S is a local rule, M a
pass change with tests, L a design change. Leads that existing items already
cover say so; regalloc ones were recorded without a fix.

**L1. Strided transposes of wide vectors (done 2026-10-25).** lencod
`HadamardSAD8x8` and mpeg2 `Reference_IDCT` went lane by lane. Four stages
fixed it (benchmark log 2026-10-25, "strided transposes", stages 1 to 4;
doc/vector_legalization.md, "Strided shuffles"): packed integer `abs`, whose
lack had unrolled HadamardSAD's graph; transpose trees of interleaves for
shuffles that take one lane of each source, from sources as wide as the
column or wider, within the 128-bit halves of YMM registers and then across
them; conversions of byte and word lanes through dwords; and reductions of
shuffles that take every lane of one vector once, without the shuffles.
HadamardSAD8x8 now executes about half of llc's instructions. What is left
is allocation: `Reference_IDCT` is still about
16% over llc, almost all of it spill traffic. The allocator reloads a
spilled coefficient or row value once into a register for several
`vfmadd*pd` where llc folds the reload into each of them (165 folded stack
operands against none; `RELOAD_FOLDS` has the 256-bit FMA forms, the
choice is the allocator's). Smaller, untaken: `abs` of qwords and without
SSSE3 (a sign mask, `pxor`, `psub`), and transposes whose sources give
several lanes each.

**L4. Rows of one global at constant distances get one pointer each (LSR,
M).** TSVC `s1232`: +169M (+80.7%), with 12 pointer IVs and 12 `add $0x2000`
per iteration, where llc has one IV, displacements and `cmp`. Also `s231`
+109M (+39.8%) and `s235` +234M (+42.3%, partly L7), `s2233` +107M, and
`s343`'s eight bases. llc's LSR shares one register among addresses that
differ by an immediate, and counts the IV to zero (`add; jne`). Ours prices a
separate pointer per row as cheaper. Check the formula costs in
`x86_strength_reduce` against `scripts/lsr_compare.py`.

**L5. An IV more than needed, or no count to zero (LSR, M).** TSVC `s4114`:
+400M (+10%), with a separate pointer for the store (`add $8,%rdx`) where llc
uses `0x8(%r14,%rax,8)`. `s172`: +291M (+16.7%), with the exit test on
`lea (%r14,%rax),%rcx; cmp`, where llc compares the IV itself. `s211`: +213M
(+5%), with `add; cmp; jne` where llc has `add; jne` to zero. This overlaps
L4; take the cases together in the LSR cost comparison.

**L6. Loads repeated after stores to another global (memory state, M–L).**
TSVC `s292`: +376M (+31.2%). Five unrolled statements reload `b[im1]` and
`b[im2]` after each store to `a[]`, where llc reuses the registers: its DAG
chains a load past a store that alias analysis separates, here two distinct
globals at constant offsets. `s211` reloads `b[i+1]` the same way. The state
chain orders every load after every store. A disjointness test for two
global-plus-constant addresses would allow CSE across the store.

**L7. Store-to-load forwarding (existing item 22).** TSVC `s322`: +213M
(+13.8%), reloading `a[i-1]` and `a[i-2]` that the previous statements stored.
`s235`'s rows and `s233` likewise. This confirms item 22's TSVC cases on
current main.

**L9. Row prologues of short CSR rows (allocation, M).** Parts (a) and (c)
are done (benchmark log 2026-10-23, "short rows"): row bounds load with
`movslq` and compare through their low halves, the remainder join's exit and
unrolled sums share one register, so the `vmovaps` copies are gone, and
strength reduction's `shr/and/shl` trip count is one `and`. AMGmk
`hypre_CSRMatrixMatvec` and SciMark `SparseCompRow_matmult` now execute as
many instructions as llc. What is left is allocation. In
`hypre_CSRMatrixMatvec`, `xorl %esi,%esi`, the zero start of a later loop's
counter, is still rematerialized on the edges in front of the `ja`.
`hypre_BoomerAMGSeqRelax`'s row header now matches llc (`leaq 1(%r11),%r14;
cmpl %ecx,%r14d`), but it keeps +500M (2 per row) in two reloads of a base,
plus a `jmp` to the shared row tail. HPCCG `HPC_sparsemv` keeps +94M (+3.5%):
a spill and reload of the column pointer and `mov` shuffles. Part (b), not
hoisting edge copies in front of a branch whose edge is cold
(`hoist_edge_moves`), is open. TSVC s123 shows the same speculation costing
an instruction on the taken path under a static 50/50 guess. Item 16 covers
AMGmk/miniGMG row guards.

**L10. Short remainder loops of vectorized code (LSR/regalloc, M).** Mostly
done (benchmark log 2026-10-23, "short rows"). Strength reduction keeps the
start of an enclosing recurrence whole when it reassociates a nested one, as
LLVM's CollectSubexprs does past depth 3. Linpack `main`'s XMM epilogue
therefore keeps the resume index as its counter, entering it takes
`vpshufd` and one reload, and `main` executes fewer instructions than
llc's. Left, for allocation: the resume index still passes through
`112(%rsp)` and the bounds through `120/128(%rsp)`.

**L11. Saturating i16 add and i16 products widened to 64 bits (selection,
S).** gsm `Short_term_analysis_filtering`: +82M (+37%); `Gsm_Preprocess` +9M.
`llvm.sadd.sat.i16` becomes `add`/`xor`/`xor`/`test`/`cmovs` (sometimes with a
branch), where llc has `add %r16; cmovo` with the saturation value from
`sar`/`xor`. Products feeding `(x*y << 33 + c) >> 48` are computed as
`movswq a; movswq b; shl $33; imul` in 64 bits, where llc multiplies in 32
bits (`imul %ebp,%r10d; shl $0x21`): only the low 31 bits of the product are
demanded.

**L12. Vector qword multiplies from narrower values (selection with known
bits): implemented.** `qword_product_opcode()` decides PMULDQ/PMULUDQ by
sign bits and known zero high dwords, as LLVM's `combineMulToPMULDQ()`
does, through constants, extensions, shifts, masks, logic and sums
(x86/isel/integer_multiply.py): zstd `HUF_compress_internal`'s `and
splat(255)` times `zext` is one `vpmuludq`, gsm `Gsm_RPE_Encoding`'s sums
of word extensions times constants are `vpmuldq`. Left: a factor that is
a broadcast scalar (one product in `Gsm_RPE_Encoding`); LLVM follows the
scalar's bits. See `test/x86/vector/multiply_bounds_asm.mi`. Results in
`doc/benchmark_log.md`.

**L13. `llvm.abs` on qword vectors scalarized (vector legalization):
implemented.** Vector legalization expands qword `abs` without AVX-512, and
dword `abs` without SSSE3, to `(x ^ s) - s` (`expands_abs()`); selection
makes the qword sign with `pshufd`/`psrad` on SSE2 and with SSE4.1 blends
`0 - x` and `x` on the sign bit (`psubq`, `blendvpd`, in YMM with AVX2), as
llc does; AVX-512 with VL selects `vpabsq`. See doc/x86_vectors.md and
`test/x86/vector/vector_abs_asm.mi`. Left: byte and word `abs` without
SSSE3 (LLVM's `smax`/`umin` of x and `0 - x`); the legacy `blendvpd` takes
a copy of x for XMM0, which the allocator could avoid when x dies there.
Results in `doc/benchmark_log.md`.

**L14. FP negation folded into FMA (selection): implemented.**
Signed FMA selection now absorbs negated addends as well as factors, after
moving signs through products and splats whose uses all permit absorption.
The shared forms cover FMSUB/FNMSUB, memory operands and packed widths;
rounding points and independently used negations are preserved. See
`doc/x86_isel.md` and `test/x86/arith/fma_addends*.mi`. Corpus validation and
instruction-count results are recorded in `doc/benchmark_log.md`.

**L15. Narrow integer loads before conversions (selection, S).** lame
`window_subband`: 20M `movzwl mem; movswl %ax,%eax` before `vcvtsi2sd`, where
llc has `movswl mem` (also in `Reference_IDCT`). lame `fft_long`/ `fft_short`:
+6.7M/+4.9M (+70%) for `sitofp <4 x i16>` of four loaded halves as
`movswl`/`vcvtsi2ss`/`vinsertps` per lane, where llc uses `vpinsrw` and one
packed conversion.

**L16. Spills and stores of unchanged values (regalloc; next steps, 1a).** SMG2000
`hypre_CyclicReduction`: +309M (+11.8%). At each middle-loop iteration it
reloads seven values and stores them back unchanged into their own slots
(`mov 0x250(%rsp),%rsi` … `mov %rsi,0x250(%rsp)`). Also miniGMG `DoBufferCopy`
+44M (+48%), lencod `OneComponentChromaPrediction4x4_regenerate` +73M and
`computeSATD` +71M (both `mov [rsp]`), miniFE
`Hex8::gradients_and_invJ_and_detJ` +90M (+22%, YMM spills) and lame
`window_subband` (ten YMM reloads per outer iteration). TSVC `s343` adds
+171M (+17%); its loop rematerializes a global's `lea`
in every taken branch, doc/regalloc_ideas.md. Storing back a value that was
reloaded from the same slot and not changed is the cheapest of these to stop.

**At x86-64-v3.** The media set is +4.1% over llc (native +5.4%). Clang
unrolls and vectorizes differently with generic tuning, so some functions
change sides. lencod `FastFullPelBlockMotionSearch` goes from −683M to +260M.
llc's loop is no longer unrolled and keeps one invariant in memory
(`imul 0x70(%rsp),%ecx`). llpc stores and reloads `%r14` around the taken
block (`mov %r14,0x10(%rsp)` … `mov 0x10(%rsp),%r14`), 2 per taken iteration:
item 24's case, outside floating point. lencod `SetupFastFullPelSearch`
(+150M; no gathers with generic tuning) and `HadamardSAD4x4` (+55M) spill
more. AMGmk `hypre_BoomerAMGSeqRelax` turns to −502M with the 4-way unrolled
IR. TSVC is +4.7% (native +5.1%), and one new lead appears. TSVC `s4117`
(IndirectAddressing): +500M (+27.8%). Each pair of statements recomputes
`c[i/2]`'s index with `mov %rcx,%rdx; shr $1,%rdx` (or `lea 0x2(%rcx)`/`shr`),
where llc's LSR finds that `i/2` of an IV with even start and step is itself
an add recurrence. It addresses `0x9c440(%rax,%rbx,1)` and counts to zero.
`llvm_analysis/recurrence.py` should describe an exact `lshr`/`udiv` of such
an IV (LSR, M). `s128` flt grows to +364M (+49.9%, L3). The other leads repeat
with the same deltas.

**Static size, unexecuted.** The media set is 19.2% larger than llc's code,
with 75% more `(%rsp)` accesses (TSVC: 6.4%). The largest functions are
SMG2000's `hypre_StructMatvecCompute` (+85.6%, 2,600 more stack accesses) and
`hypre_SMG*BuildRAP*` (+64% to +127%), all spills. lencod `calc_MAD` (+982%,
never executed) has `llvm.masked.gather` with constant pointer vectors,
columns of a global, and expands each gather into scalar loads and a
scalarized `llvm.abs.v8i32`. A gather of constant addresses is a set of loads
at known offsets, and its abs need not leave the vector.

**Already listed elsewhere, rechecked.** TSVC `s332` (then item 14): +5.12G
dbl, +2.24G flt (+89%/+78%), the largest gap of the round, is done: one YMM
compare, `tzcnt` of its `movmsk` for the found lane, and a post-increment
exit test (doc/benchmark_log.md, "s332: one YMM compare"). `s116` (item
8): +457M dbl, +228M flt. `s351` (+370M flt) still reloads its shuffle masks
and permutes per piece. susan `susan_smoothing` (+35M) uses `vpmulld` where
llc forms `vpmaddwd` (item 5).

**Where llpc executes fewer instructions (for doc/llvm_comparison.md once
verified in cycles).** lencod `FastFullPelBlockMotionSearch` at native: −683M
(−14.4%). llc's unrolled loop reloads three invariants from the stack in the
taken path and shuffles registers with six `mov`s; llpc keeps them in
registers. This does not hold at x86-64-v3, see above. lencod
`SetupFastFullPelSearch`: −106M. Its gathers use dword indices (`vpmovzxwd`,
`vpgatherdd`) where llc widens to qwords (`vpmovzxwq`, `vpsubq`), and it
spills less. XSBench `hash`: −147M (−32.5%) from `imul $0x21` against
`shl`/`add`/`mov`; this is a count win only, since the loop-carried chain
takes 3 cycles against 2. PENNANT `QCS::setCornerDiv`: −54M, where llc spills
scalar doubles (115M `vmovsd` to and from the stack). miniFE
`Hex8::diffusionMatrix_symm`: −103M, with fewer loop-control instructions.
lame `BF_addEntry`: −4.2M (−28%), with no pushes or pops on the hot path. TSVC
`s122`: −291M (−11%), with the scaled index in the address where llc adds a
`lea`. `s128` dbl: −255M, and `s127`: −146M. `s212`/`s241`: −160M each, from a
rotated loop without llc's `jmp`. At x86-64-v3, TSVC `s244` comes out −480M
(−12.5%) and `s212`/`s241` −320M each. These have a rotated loop where llc's
has `cmp; je` and a `jmp`, and an FMA form chosen to need no copy, where llc
copies with `vmovapd %xmm2,%xmm3`.

## Round leads: openssl cases behind llc

From the 2026-11-17 and 2026-11-18 openssl entries of `doc/benchmark_log.md`;
the reports with the hand experiments are
`~/bench_reports_keep/fable52_openssl_gaps/report.md` and
`~/bench_reports_keep/fable52_openssl_remaining/report.md`.

- **Byte extraction as PSHUFB (AES).** Done for 128-bit vectors
  (x86/isel/byte_shuffles.py). Left: 256-bit chains whose bytes stay in
  their 128-bit half (one `vpshufb` with AVX2), chains through bitcasts, and
  composing with an existing PSHUFB or a two-source shuffle.
- **BLAKE2b cycles.** Reassociation after scheduling
  (`ir_transform/reassociate.py`) and reloads read by the LEA they feed after
  allocation (`_fold_allocated_reloads()`) take the hand edits' shapes; their
  counts are in the benchmark log, their cycles are not measured yet. What
  reassociation leaves out is in doc/reassociation.md. With PGO+ThinLTO
  `blake2b_compress` still executes 8.7% more instructions than llc's and
  27% more stack accesses (spill stores and reloads, rbp stores): an
  allocator lead.
- **AES with PGO: constant masks and byte extensions.** The final round's
  bytes are `vpextrb` now (isel/truncated_lanes.py). With PGO, the copies
  inlined into `CRYPTO_ctr128_encrypt` still reload 9 constant masks per
  block (XMM rematerialization in the outer loop) and use four
  `vpmovzxbd` where llc uses one `vpshufb` (insert-and-zero-extend chains
  as one byte shuffle, an extension of x86/isel/byte_shuffles.py).
- **Carried values beyond the bank (SHA3 PGO, BLAKE2b).** With PGO
  `KeccakF1600` carries 25 lanes through one loop and spills more of them
  than llc, permuting them on the back edge. Honouring the header's
  placement at the next values, Belady ranking and recolouring were tried
  and do not help (doc/regalloc_ideas.md, "Carried values beyond the
  bank"): what is spilled decides it. Left: victim choice that weighs the
  demand of the stretch ahead, within the forward walk.
- **Unread values through an overfull block (ECDH PGO).**
  `field_sqr`'s inlined squaring keeps 17 values it never reads in
  registers and reloads the two pointers it reads five times each.
  `--regalloc-experiment=unread-out-first` turns them out at the block's
  top and wins there, but loses more in zstd's and zlib's decoders
  (benchmark log, 2026-11-18). Left: tell the ECDH block from those, or
  price the reloads a full block repeats in the eviction cost.
- **SHA-512: ALU ports.** Both compilers issue the same ALU uops; llpc
  saves only memory operations. Indexing `K512` through a pointer instead of
  a `lea` per round is the one cheap gain found.

## Where llc executes fewer instructions

These stable item numbers refer to the rankings in doc/benchmark_log.md,
"where llc executes fewer instructions" and its re-measurement. Gaps in the
numbering are intentional: completed work and categories whose remaining
work belongs to another item have been removed. Code/fixture boundaries
below were checked at `38520c6e`; a named benchmark is historical evidence,
not a claim that its old instruction count still applies. Reproduce such a
case on the current revision before changing code. "Coverage" names the
closest checked-in regression; missing minimized cases are stated explicitly.
Keep new measurements in the benchmark log, and measure cycles as well as
instructions for gathers, masked memory and scheduling changes.

**1. Gather width and sparse lookup packing.**
`x86/isel/_isel_gather.py:select_gather()` selects AVX2 forms even on AVX-512
CPUs. EVEX gathers and packing sparse lookup work around lencod's
`SetupFastFullPelSearch` remain candidates; variable masks are already handled
by `isel/masked_memory.py:lower_masked_memory_masks()`. Coverage:
`test/x86/vector/gather_avx512_policy_asm.mi`, `gather_masked_memory.mi`
and `gather_narrow_indices_asm.mi`; no minimized fixture isolates the remaining
lencod packing cost. Byte/independent shifts belong to vector legalization.
See doc/x86_vectors.md, "Gathers".

OpenSSL's `AES_encrypt` and `AES_decrypt` table indices now retain their
dword representation when `zext nneg` or known sign bits prove it safe
(`gather_bounded_indices_asm.mi`). The remaining byte-extraction lead is
separate: the hot rounds use shifts, masks and `vpshufd`, where llc folds
the byte selection, lane permutation and zero fill into `vpshufb`.
A target combine should recognize the byte map and preserve poison/undef
lanes, without making a gather-specific AES rule. Reproduce and price the
shuffle constants' live ranges as well as the removed arithmetic before
choosing it; the dated round-leads entry in `doc/benchmark_log.md` keeps the
measurement boundary.

**2. Masked memory shapes.** The target legality hook in
`x86/isel/memops.py:_legal_masked_load_store()` retains supported whole
XMM/YMM accesses and power-of-two multiples, which vector legalization
splits into native masked operations. AVX-512BW/VL keeps byte/word lanes
in whole registers or low halves of XMM registers. Remaining short
shapes and variable masks left as `<N x i1>` still expand. Coverage:
`test/x86/memory/masked_memory_avx_asm.mi`, `masked_memory_wide_asm.mi`
and `test/x86/vector/masked_memory_legalize.mi` cover supported shapes;
`test/unit/test_masked_memory_legality.py` covers the generic legality hook,
not all target-specific shape boundaries. See doc/isel.md, "Masked memory
intrinsics". Variable-mask gathers are item 1; AVX-512 forms are item 25.

- **Masked pointer vectors.** Defer the native forms. The narrower
  `codex_2_masked_ptr` experiment (`90474aa99` versus `0793acc77`) kept
  variable-mask stores of computed vector lanes and left pointer loads,
  scalar broadcasts, and known-mask stores on the scalar paths. PGO GCC
  and the default hash programs had identical assembly. The four PGO JPEG
  workloads used 0.20–0.47% fewer instructions, but their cycle geomean
  rose 0.89%. The clean encode and transcode runs were 1.44% and 1.19%
  slower, respectively, across the measured placement ranges. Preserve
  scalar lowering for now. The timing table is in
  `~/bench_reports_keep/codex2_masked_ptr/timing/cycles.md`.


**3. Min/max reductions and narrowing clamps.**
`x86/isel/vector_legalize.py:_shuffle_reduction()` and `_expanded_minmax()`
restrict packed expansion to supported power-of-two shapes. Odd masks need
compatible splitting; qword comparisons without SSE4.2 still unroll.
`x86/isel/_isel_vectors.py:_saturating_truncate()` handles i32-to-i16 clamps,
not the qword-to-i16 clamp/pack opportunity reported for gsm's
`Gsm_RPE_Encoding`; narrowed YMM results can also retain a register-view copy.
Coverage: `test/x86/vector/packed_minmax_legalize.mi`,
`packed_minmax_asm.mi` and `saturating_truncate.mi`; the qword clamp needs a
minimized fixture. Byte/word vector saturating add/subtract use SSE2/AVX2
packed instructions (including GSM's `<8 x i16>` operations); dword lanes, and
qwords with SSE4.2, expand into vector operations, and a truncated `usub.sat`
of extended words narrows to `psubusw` (zlib's `fill_window`;
isel/vector_saturation.py). Left: qwords without SSE4.2; the dword clamp of
that narrowing on SSE2 is a compare and a select, as LLVM's, but its
truncation shifts and packs where LLVM saturates with `packssdw` after a
signed clamp; a YMM narrowing joins two identical halves with
`vinserti128` where llc packs once; odd-length vectors (`<3 x i32>`,
`<6 x i16>`) load and store lane by lane where LLVM widens an access that
its alignment keeps within reach (`saturation_lanes` usub_3i32 is worse
expanded than unrolled for that reason) (doc/x86_vectors.md). Truncated vector squares now compute at the result lane
width; general products with distinct nonconstant operands still need a
narrowing cost policy. See doc/x86_vectors.md.

**5. Multiply idioms and blocked widening-load folds.**
`x86/isel/integer_multiply.py` recognizes specific even/odd signed-word dot
products; other lane arrangements, unsigned products and escaping
intermediates need separate proofs. `_extend_load()` in
`x86/isel/_isel_vectors.py` already folds legal widening loads, but its shared
load matcher rejects multiple readers, volatile/atomic accesses and unsafe
state contraction. Coverage: `test/x86/vector/multiply_idioms_isel.mi`
(`dot_unsigned`, `dot_bad_lanes`, `dot_escaping`) and `widen_asm.mi`
(shared-reader and SSE2 fallback cases). Remaining PAQ8p boolean sequences
belong to 17 and register traffic to 13/15; do not redo the implemented
common-base pointer joins or scalar word builds. See doc/x86_vectors.md.

**8. General shuffle chains, constant blends and state-limited folding.**
`isel/shuffle_chains.py:R_COMPOSE_SHUFFLE_CHAINS` only composes constants
and one scalar; chains of two non-splat vectors remain. In
`x86/isel/_isel_vectors.py:_in_place_logic()`, simplify SSE2 constant blends
instead of always emitting the full mask/and/and-not/or sequence. What
`plan_shuffle()` does not know yet: a splat of another lane than the first
from memory (`vpbroadcastb 33(%rdi)`), `vpblendvb` with its second input from
memory, bytes of two inputs with AVX2 alone in fewer than nine instructions
(`vpermd` first, then `vpshufb`), the truncating `vpmovwb` of two YMM inputs
joined in a ZMM register, and a merge by mask register where the mask
constant costs more. Coverage:
`test/x86/vector/shuffle_chains_asm.mi` (`interleave_24`,
`interleave_12_sse2`) and `ymm_shuffle_asm.mi`; the general two-vector chain
needs a minimized fixture.
`x86/isel/__init__.py:_match_load_address_operand()` also cannot prove that
s116's intervening vector store is disjoint from a scalar load.
`test/unit/test_isel_binary_load.py` guards state-safe folding; the s116
alias proof needs a minimized fixture. Recheck the older beamformer/Bullet
lane-move reports after the half/YMM plan changes before classifying them as
open gaps. See doc/x86_vectors.md and doc/x86_isel.md.

**10. Fast-math contraction and reciprocal square roots.**
`x86/isel/lower_generic.py:_lower_fmuladd()` handles explicit `llvm.fmuladd`,
but does not form it from eligible multiply/add graphs or introduce an
approximate reciprocal-square-root sequence. Define the permitted fast-math
flags and error contract before using HACC's reported opportunity. Coverage:
`test/x86/vector/vector_fmuladd_features.mi` and
`test/x86/arith/fma_strict_asm.mi` guard the distinction from required-fusion
`llvm.fma`;
there is no minimized HACC contraction/rsqrt fixture. Rounding and bitreverse
implementations are documented in doc/x86_isel.md and doc/x86_vectors.md.

**12. Load pacing — experimental candidate.**
`scheduler/schedule.py` and `scheduler/pressure.py` have no model for page-walk
or fill-buffer pressure. Reproduce the column-walking loads in Polybench
lu/ludcmp's `init_array` before adding any spacing heuristic, and distinguish
latency from extra address instructions using the hardware counters described
in doc/benchmark_log.md, "gathers under variable masks; scalar-lane gathers
dropped; lu load pacing". Regression inputs:
`Polybench/linear-algebra/solvers/lu/lu.c` and
`Polybench/linear-algebra/solvers/ludcmp/ludcmp.c` in llvm-test-suite;
there is no minimized `.mi` that establishes a profitable pacing policy.

**13. Loop-edge register copies.**
`regalloc/regalloc.py:_inherit_tied_preferences()` now reaches dying operands
that commute with a tied operand; remaining carries can still conflict in
`_carried_preferences()`, `_move_carried_value()` and
`_coalesce_header_registers()`. In particular, an induction variable whose
old value an exit still reads cannot reuse that live register, and salsa20's
working set exceeds the available registers. `scheduler/edge_moves.py` only
hoists edge transfers when they are safe. Resolve these residual copies
without adding spills on hotter paths. Coverage:
`test/x86/regalloc/regalloc_tied_edge_hint.mi`,
`test/x86/frame_layout/loop_rotation_asm.mi` and
`test/x86/regalloc_loops/regalloc_loop_carried_fp_asm.mi`.
`test/x86/loops/carried_update_exit_asm.mi` covers the SOR shape: constant
reassociation and initial address matching retain an already tested next counter, rather
than rebuilding its exit expression from the old counter. This removes an
artificial overlap before allocation; it does not relax the rule for a real
old-value exit read. Reproduce PAQ8p `ContextMap::mix1`, nussinov, netbench-url
and `SparseCompRow_matmult` before assigning their residual cost to this
mechanism. See doc/regalloc.md
for the implemented commutation preference and
[Moves on control-flow edges](#moves-on-control-flow-edges-cost-a-jump-each).

**15. Values across calls and repeated reloads.**
At a call, a value takes the callee-saved register of a caller's entry
value where that saves reloads in the call's block (default since
2026-11-06; doc/regalloc.md, "Exchanging a caller's value at a call").
Otherwise `regalloc/regalloc.py:_try_preserve()` only considers free
surviving registers, and `_fold_reload()` does not establish residency
across adjacent uses and calls. Left: regions of calls whose callee-saved
registers hold useful values, which need a plan per region rather than a
decision per call (doc/regalloc_ideas.md, "Call preservation"). Coverage:
`test/x86/regalloc/regalloc_fold_reload.mi`,
`test/x86/regalloc/regalloc_call_exchange*.mi`,
`test/x86/regalloc_loops/regalloc_loop_call_args.mi` and the call-preservation
cases in `test/unit/test_regalloc_preservation.py`. Minimize the reported
IRSmk `rmatmult3` and Perm/CrystalMk/anagram/dijkstra/g721 cases before
changing policy. The 7zip evidence is
in the benchmark log, not a reason to reopen its stack/alloca implementation.

**16. Remaining per-row guards, extensions and copies.**
`isel/branch_conditions.py` and `x86/isel/branch_conditions.py` deliberately
materialize some compound guards; `isel/generic_rewrite.py` and register
allocation determine the residual extensions/copies. Minimize and cost the
AMGmk, IRSmk, miniGMG `smooth` and scimark2 row-prologue cases separately.
AMGmk's row bounds and `a[i] + 1` first index, and the epilogue join's
second sum, are done (L9); the rest is allocation.
Coverage: `test/x86/conditions/branch_conditions.mi` and
`test/x86/conditions/fcmp_branch_order.mi`; the latter protects the completed
parity-order fix, not the remaining setup cost. There is no minimized fixture
isolating the remaining benchmark row prologue. See doc/x86_flags.md and the
benchmark-log entry "ordinary comparisons before parity in AMGmk row guards".

**17. Scalar bit-packing idioms.**
`x86/isel/__init__.py:_setcc()` and `x86/setcc.py:widen_setcc()` choose boolean
carriers without a dedicated huffbench byte-accumulator combine. Reproduce
`compdecomp`'s zero-extend/add versus byte-OR encoding and its extra decoder
comparison, then prove any bit-disjointness/narrowing rewrite.
Coverage: `test/x86/conditions/byte_booleans.mi` and
`test/x86/memory/setcc_store.mi` protect related byte/flag uses; no minimized
huffbench encoder/decoder fixture exists. PAQ8p's reported boolean sequences
need their own reproducer rather than assuming the same rule applies.

**18. Conversion zeros when no cold source is available.**
`scheduler/false_dependencies.py:_writes()` now counts only explicit call
results, not the call's clobber mask. This removed the reported zeros in pi,
mandel and most of mafft. `x86/false_dependencies.py:_pick_undef_source()`
also handles destinations in the low XMM half of a YMM value. Remaining:
mafft's `Calignm1`, `Halignmm`, `MSalignmm` and `Ralignmm` retain some local
zeros; verify whether all suitable registers are recently written before
proposing a reserved loop-invariant source. No minimized fixture establishes
that cause for these functions yet. Coverage:
`test/x86/frame_layout/undef_conversion_sources.mi` protects clearance after
calls, low-half destinations and the recent-dead/live fallbacks;
`test/x86/arith/fp_conversion_memory_asm.mi` covers memory conversions.
See doc/false_dependencies.md and the vultr half-run notes in the benchmark
log. A general hoisted-zero reservation before allocation remains absent.
Done for the other side: Misc/mandel's conversions read `%xmm4`, which the
`hypot` call of the previous point writes; the undefined source is now the
highest cold register, `%xmm15` as in llc (benchmark log, 2026-10-29). Left
open: a callee that does write the high registers still makes the source
recent without the pass knowing, and the SSE forms, which wait for their
destination, still ignore what a callee wrote into it; neither has been
seen in a profile.

**18a. VersaBench/ecbdes vector construction.** The program takes 6.8%
more cycles than llc (full round of 2026-10-29) while its `des_encrypt`
executes 0.4% fewer instructions: it builds vectors from `vpinsrq`,
`vinserti128`, `vpermq`, `vextracti128`, `vpsrldq` and `vmovddup` (1.41G
more of them), where llc uses `vpbroadcastq`, `vpblendd` and `vpshufd`
(0.98G). Its FP-domain `vxorps`/`vandps` were ruled out by hand. Reduce
one round to a `.mi` reproducer and compare the shuffle chains' latency.

**19. Address recomputation under pressure.**
`x86/isel/_isel_address.py:protected_addresses()`, `isel/address_uses.py`,
`ir_transform/placement.py` and `regalloc/loop_invariants.py` trade folded
addresses against retaining a register. The reported enc-3des S-box LEAs,
PAQ8p `Mixer::p` second address, TSVC `s452` and miniFE need current captures
that distinguish selection, placement and spill/rematerialization costs.
Coverage: `test/x86/address/offset_tree.mi`, `address_arguments.mi` and
`test/x86/loops/demand_placement.mi`; no minimized fixture isolates all of
those hot-loop reports. See doc/x86_placement.md and doc/regalloc.md.

**20. Computing call arguments in their required registers.**
`regalloc/regalloc.py:_desire()` uses next-use and edge hints, which must
balance fixed call operands against other uses and clobbers. Capture 8b10b's
`runTestbench` shift-to-RAX then copy-to-RSI case and determine why the
preference loses before changing the policy. Coverage:
`test/x86/regalloc/regalloc_carry_fixed.mi` and
`test/x86/regalloc_loops/regalloc_loop_call_args.mi`; no minimized fixture
covers this exact shifted-argument case.

**21. Floating scalar load broadcasts: implemented.**
The selector forms supported floating splats at the original scalar load,
retaining its access width and state edges. A wide broadcast requires a
same-block wide demand, so conditional wide uses do not widen narrow paths.
Scalar and narrow readers use the low lane/half; aliasing stores and calls
remain ordered around the original read. This resolves matmul and
beamformer's missed memory broadcasts without allocator changes.
`load_splats.ll`, selection
and emission captures, and its LLVM runtime checker cover shared readers,
feature gates, volatile fallbacks, aliasing and guarded memory widths.
Integer broadcasts and splats of arbitrary shared whole-vector loads keep
their existing matching restrictions. See doc/x86_vectors.md and the dated
memory-broadcast entry in doc/benchmark_log.md.

**22. Store-to-load forwarding.** `isel/simplify/load.py` folds constant
globals; `isel/store_merging.py` merges stores. Neither provides general
state-aware forwarding of a preceding store's value to a later load. Add
alias/range and intervening-effect proofs for the reported TSVC `s235`/`s233`
case before reusing values across statements. Coverage:
`test/x86/memory/byte_combine_rewrite.mi` covers adjacent byte-load
composition, not this optimization; no minimized store-forwarding fixture
exists. Loop countdown is a separate strength-reduction question.

**23. Re-establish reported whole-program regressions before bisecting.**
Use `scripts/bench.py` with the same cached IR and two checkouts to reproduce
the changes reported since `330b077` for anagram, whetstone, nussinov,
Treesort, cdecl, spiff and five11. Then minimize the differing hot function
and identify its owning pass; `scripts/bench_diff.py` can rank the static
assembly differences by function. Regression inputs: those entries in
`scripts/benchmarks.toml`; no single compiler function or minimized fixture
is established yet. The historical magnitudes are in doc/benchmark_log.md,
"where llc executes fewer instructions, re-measured".

**24. Loop invariants evicted inside the loop.**
`regalloc/regalloc.py:_loop_entry_budgets()` reserves internal demand when
admitting values needed only after the loop, but not when admitting all
loop-used invariants. In flops-5/6/8, those invariants fill the XMM bank;
a tied FMA then needs a temporary copy, evicts an invariant inside the body
and reloads it on the backedge. Consider keeping less-used invariants in
memory from entry and folding their reads instead of restoring header
registers on every backedge.
Coverage: `test/x86/regalloc_loops/regalloc_loop_dormant_exchange.mi` and
`regalloc_loop_bound_residency.mi` protect related admission/restoration
choices; `invariant_polynomials.ll` / `.mi` isolate the floating-point FMA
peak. Deferred spills now consider the entering definition and adjacent
independent restores fold after allocation. Admission still needs to account
for copies introduced by ties as well as SSA liveness. See doc/regalloc.md.

**25. AVX-512 forms and expanded-mask compile time.**
`x86/isel/memops.py:_legal_scatter()` handles constant masks with qword
indices. Retain variable masks and choose signed dword index forms where
address analysis can prove they fit.
ZMM pieces (doc/x86_vectors.md, "ZMM registers") cover lane-wise
arithmetic, memory, conversions, splats, reductions, PMADDWD and compares
into mask registers, and masked loads and stores of 32- and 64-bit lanes
under them; a graph with a gather or a shuffle across the 256-bit halves of
a 512-bit vector keeps YMM pieces where it lacks EVEX gathers or the
necessary shuffle plans. A mask that an edge passes
on is its lanes, which the block after it turns back into a mask register
(`vpmovq2m`). A reduction reads the low 256 bits through
`vextracti64x4 $0`, and a lane extract the low 128 bits through
`vextracti32x4 $0`, where LLVM reads the register in place. Allocation uses
xmm16 to xmm31 for instructions with an EVEX form of the same operands
(x86/evex.py, doc/x86_vectors.md "xmm16 to xmm31"), but not for block
arguments, nor for instructions whose EVEX form has another name, and it
hands out xmm0 to xmm15 first even to values that could live above.
Missing word-mask stores, packed qword multiplication and those extra
registers affect
Shootout-C++/ary2, TSVC `init` and flops-8 on Genoa-native IR. Wider masked
loads/stores of supported lanes now split into `vmaskmov` (item 2).
Nbench's `DoAssignIteration` still turns unsupported masked accesses into
many CFG blocks; `regalloc/flow.py:compute_flow()` repeatedly processes
large live sets there. Coverage: `test/x86/memory/masked_memory.mi`,
`masked_memory_wide_asm.mi` and
`test/x86/vector/gather_avx512_policy_asm.mi` protect expansion/splitting and
the AVX2 gather fallback; no minimized nbench compile-time fixture exists.
Separate missing target forms from allocator quality when comparing against
llc on AVX-512 hosts. See doc/x86_vectors.md and the benchmark log for the
measured expansion and compile-time costs.
openzl's pivco kernels are AVX-512 F/BW/VL/VBMI without DQ, where no
`vpmovd2m`/`vpmovq2m` reads a mask of dword or qword lanes:
`mergeVectorVector`'s `<8 x i1>` compare mask of a masked `<8 x i8>` load
keeps those functions on YMM pieces; llc uses the compare's mask register.
A group whose readers all take the mask register needs no lanes at all.
A masked truncation with fewer lanes than its result (`vpmovqd` of 256
bits) blends with its lanes, where the instruction's own mask would do, and
a graph cut for a 512-bit intrinsic copies the low half of a ZMM register
out with `vextracti64x4 $0`, which could be read in place.
A gather of eight dwords by qword indices is one `vpgatherqd` of a ZMM
register only in graphs that need ZMM registers anyway
(`gather_wide_index()`); in all others it is two of YMM registers, where
llc takes the one. Taking it everywhere changes Adobe `loop_unroll`,
Shootout `matrix` and `ary2`, Stanford `Oscar` and linpack's `dmxpy`: not
timed.
Compress and expand of dwords and qwords are refused without BW and DQ for
the same moves, though the instructions need only AVX-512F; every CPU with
VL has both. The 128- and 256-bit forms of the AVX-512 permutes,
multishift and truncating stores (VL) are missing too.
Shuffles of vectors wider than 512 bits never take ZMM pieces: libjpeg's
`h2v2_fancy_upsample` keeps YMM pieces for its `<32 x i32>` recurrence
(lanes 31 to 62 of two vectors, a `valignd` per ZMM piece in llc), and
`jpeg_fdct_islow` two of its four graphs for the 8x8 transpose of
`<64 x i32>` strided loads and interleaved stores, where llc works in ZMM
registers throughout (vector legalization would have to split such
shuffles into ZMM pieces, as `narrow_lanes()` splits them into halves).
`known_bits()` does not know products: with the high zeros of a product
that cannot wrap, a product of a product of bytes becomes PMADDWD as
well, but a scalar `select` lowered to a multiply then loses its `lea`
(test/x86/conditions/shift_flags_asm.mi). A qword-to-byte truncation of
a YMM register takes two `vpmov*` steps where llc has one `vpmovqb`
(`_step_casts()`).
`vextracti32x4 $0` is not read in place as `vextracti128 $0` is
(`_combine_low_half()` in x86/combine.py), so the width cost counts every
ZMM quarter (`_extract_cost()`). The same fold with a
`x.vr512_0_15<sub_xmm>` use works, but register allocation then copies the
whole ZMM register (`vmovaps %zmm0, %zmm12`) before such a use instead of
keeping the value in zmm0 to zmm15 (Shootout-C++ `ary2` in a ZMM loop);
both together would let the cost drop the low quarter.

**26. Portable comparison folds, cold tail calls and packed idioms.**
Packed integer comparisons now use the load folder with the source-vector
width, preserving alignment, single-use and state checks. AVX memory compares
use VEX forms so unaligned accesses remain legal. The cached Puzzle `Place`
case still keeps separate loads under those checks; it needs a fresh state/
alignment reduction rather than a missing compare-folder hook. See
`test/x86/vector/packed_compare_load_asm.mi` and doc/x86_vectors.md.
TSVC Expansion/Searching's shared
`check` keeps `printf` calls followed by pops/returns where llc tail calls it.
Portable uuencode `encode_line` uses separate byte-shuffle/mask/OR sequences
where llc uses wider unpack/interleave operations. HACC's reassociable
floating reductions use ordered scalar steps in `isel/vector_intrinsics.py`;
keep ordered behavior by default, but use a packed tree when flags allow it.
The overflow flags of vector products of bytes and dwords
(`test/x86/arith/vector_overflow_asm.mi`) take about twice llc's
instructions: llc multiplies bytes as words and packs the halves, and takes
the high dwords with `pmuludq` (signed: the correction of
`_multiply_high_dwords()`), where the expansion legalizes products in twice
the width.
These are distinct from AVX-512 legalization; see the portable static-gap
investigation in doc/benchmark_log.md.

## Smaller items

- A signed saturation (`llvm.sadd.sat`/`ssub.sat`, isel/expand.py) keeps
  its value in the overflowing 16- or 32-bit `add`/`sub`, which ties its
  first operand: where that operand lives on, allocation copies it first
  (`movl %edi, %eax; addw %si, %ax`), where llc forms the value with a
  32-bit `lea` and adds again only for the flags. A three-address `lea`
  for a tied `add` whose flags are dead and whose operand needed a copy
  (LLVM's convertToThreeAddress) would save that copy, one instruction per
  saturation in gsm's filters; after allocation, late combine would have
  to build it from the sub-registers' full registers and keep what
  x86/extension_analysis.py knows of the upper bits.
- The terms of `llvm_analysis/recurrence.py` are frozen dataclasses, so
  their hash and equality walk the whole term, along every path through
  shared subterms. Invariance and ranges are remembered by identity
  (doc/strength_reduction.md), but `LoopRecurrences.linear()` still keys a
  dict by terms and the rank table by terms and forms. Deeper carry chains
  than curve25519's would make that the next walk that doubles per level.
  Uniquing terms on creation, as SCEV's `UniqueSCEVs` folding set does,
  would let identity stand for equality everywhere.

- A select of two floating-point constants whose result floating-point
  arithmetic reads goes through an integer CMOV and a move to XMM, or stays
  in XMM on an FCmp. LLVM's DAGCombiner
  (`convertSelectOfFPConstantsToLoadOffset`) loads it from a two-entry pool
  array instead, at `zext(c) * size`: SETcc and one load straight into XMM.
  Worth it where the value feeds arithmetic; for a value only stored, the
  integer select and store (isel/float_bits.py) are shorter.

- `bench.py --profiler bolt` (doc/bench.md) misses the functions BOLT
  cannot rewrite, and which ones depends on the compiler: in zstd llpc's
  `HUF_readDTableX1_wksp`, whose jump-table `lea` placement puts before the
  range check's `ja`, so BOLT's pattern search within the jump's block does
  not find it, and in both llpc's and llc's code
  `ZSTD_compressBlock_fast_extDict_generic` (4.6% of `zstd/decompress`).
  Keeping the table address in the jump's block would make llpc's code
  instrumentable, if that costs nothing. Fork and exec are not supported;
  a `pthread_atfork` child handler could clear BOLT's counters as the
  callgrind helper does, and exec would need a dump before it. On 403.gcc
  99-122 non-simple functions hold 21% of the instructions (jump-table
  bases kept in a register across a loop, indirect tail calls through
  hooks), and covered functions are 0.08% off DynamoRIO, from BOLT's
  spanning-tree inference (doc/benchmark_log.md).
- Whole-vector zero tests (doc/x86_vectors.md "Zero tests") do not use
  the carry flag of `ptest`: whether all lanes of a mask are set, and the
  `or` of inverted compares, which LLVM tests as the `and` of the
  compares against all ones, keep a `movmsk` or the inversions.
- zstd (`~/dev/compilerbench/zstd`, doc/benchmark_log.md "zstd on the Silesia
  and Canterbury corpora") executes 4-10% more instructions than llc's code,
  most in `ZSTD_decompressSequences` and
  `HUF_decompress4X1_usingDTable_internal`. Under pressure llpc reloads the same
  spilled table bases before each use where llc reloads them once per iteration;
  find out why in the allocator before changing anything. Its cycles also want a
  quiet machine: three of its four workloads ran disturbed.

- Rotating loop-carried copies now preserve the old value into its free
  header home before defining its successor (`_move_carried_value()` in
  regalloc). This removes the extra next-node copy in lists. Header-local
  floating-point carries can share a spare register with their disjoint
  next-round definitions, moving seidel-2d's copies to entry. Late combining
  folds its shared LEA into local memory addresses once physical source
  registers are proved unchanged (doc/regalloc.md, doc/x86_isel.md).

- Have `make generated` run `ruff format` on what the generators write
  (`x86/gen/`, `asm2mir/gen/`), so that formatting the tree does not change
  generated files and they come out the same way every time.
- Let targets register their MIR printers and have `mir_print/print.py`
  select one through a target reference on each `MIFunction` or a future
  `MIModule`. Functions for different targets should coexist and print
  correctly without replacing the global hooks installed by
  `setup_dunder_str()`.
- ELF `-fno-plt` now covers `nonlazybind` declarations and, with
  "RtLibUseGOT", library calls introduced by lowering, including tail jumps
  and invokes. Local callees keep direct branches (doc/x86_isel.md).
- Consider moving `split_edge()` from `ir/critical_edges.py` to `ir/mutate.py`.
- Associate `subregister_index: SubRegIndex | None` with each `BlockEdgeOperand`.
  Decide where to store this metadata while keeping MIR layered on top of IR.
- The register allocator freed a last-use operand's register before the
  operation's other operands were resolved, so a reload for a later operand
  could land in it (found by the register verifier once LEA read two dying
  values). Fixed by deferring the frees; the same pattern may still lurk in
  `_pin_fixed_and_tied()`, whose copies free registers mid-operation.

## Narrow copies and spills: what is left

Steps 1 and 2 are done (doc/x86_isel.md, "Copies, spills and reloads keep
the width" and "Values read narrow move narrow"): values of a subregister
type, and whole register values whose readers all read 32 bits or fewer,
are copied with `movl` and spilled to 4-byte slots. Left:

- Call arguments and returned values of `i32` and narrower types are
  whole registers to the allocator (`%1:x.rdi` as the operand of a call),
  so a value passed or returned keeps `movq` and 8 bytes. The ABI leaves
  the upper half undefined; selection could give these operands and the
  exit block's return argument a subregister, and the value-flow check
  would then accept the truncation there.
- Late combining keeps an identity `movl` whose upper half is not known to
  be zero and whose result reaches a block argument, even one read narrow:
  removing it changes the facts of that argument, which other rewrites may
  have read already. A post-allocation `narrow_reads()` that runs before
  the rewrites could decide these.
- Narrow values read as whole registers by an instruction with a memory
  form keep 8-byte slots so the read still folds; a slot of 4 bytes and a
  `movl` reload before such a reader would save the frame space and lose
  the fold.
- `i8` and `i16` values could take 1- and 2-byte slots; `movl` keeps
  partial register writes out, and 4 bytes cost little.
- Frame layout orders objects by density, so a 4-byte slot with half the
  accesses of an 8-byte one ties with it and can take offset 0, the only
  rsp-relative offset without a displacement byte (gobmk `do_trymove`,
  lua `luaD_precall`). Putting the most accessed object first where the
  displacement bytes estimated from block frequencies say so was tried
  and reverted: the static frequencies count a large local of gobmk's
  `find_connection_moves` above its spill slots, and the slots moved
  beyond 8-bit reach. A fix needs frequencies that rank stack accesses
  correctly, or a layout that keeps the 8-bit range for the small slots.
  Rechecked on f3720e54 against executed accesses per offset (benchmark
  log, 2026-12-02): with a profile, sqlite3 and gobmk execute fewer
  disp32 stack accesses than llc, and density puts the right slots in
  reach. What is left is not order: in plain sqlite3
  `sqlite3VdbeRecordCompare` the static estimate weighs five slots at one
  access per call that run as often as its hottest; in gobmk
  (`order_moves`, `komaster_trymove`) the 8-bit window is full of hotter
  slots and what lies beyond is callee-saved registers saved with `mov`
  (their stores run less often than frame setup, `_pushes()`), spills
  touched once per call and incoming arguments, all of it a question of
  frame size against llc's.

## Base registers and REX prefixes

Investigated without a change (doc/regalloc_ideas.md, idea 8): r13 and rbp
bases with a zero displacement, r12 bases with a SIB byte and avoidable REX
prefixes are rarely the result of a tie the allocator could have broken
differently, and rbx in front of r8 in the class order costs stack traffic.
Left:

- floyd-warshall's inner loop addresses through r13 because the outer
  loops' values, which the inner loop does not read, hold every other
  register at its entry. A loop entry that moves such values aside when the
  loop's addresses want their registers would remove the disp8 bytes of
  the suite's hottest instance; it is a spill decision and needs the
  regression ledger.

## Pushing callee-saved registers: what is left

Spill slots that only hold the caller's value of a callee-saved register
become pushes and pops (`doc/x86_isel.md`, "Pushing callee-saved
registers"). Left:

- The pushes share the frame's save point. When the frame is needed at the
  entry but the callee-saved registers only on a rarer path, frame layout
  keeps the spills rather than pushing on every path (`recSearch` in
  McGill/exptree saves six registers after two early exits). Pushing at a
  save point of their own, after the entry's SUB, moves RSP inside the
  blocks it dominates, so every other stack address there differs by the
  pushed size from its address outside them.
- A leaf function aligns a nonempty frame to 16 bytes like any other, so
  two pushes still come with a `sub $8`. Only calls and 16-byte-aligned
  slots need that.

## Sharing frame space between objects that are not live together

Private spill-slot sharing is implemented and enabled by default. After
allocation, `x86_reconstruct_stack_contents()` models stores, reloads, folded
loads, and edge transfers as stack-contents SSA. `color_stack_objects()` uses
SSA liveness to group slots whose contents never interfere, including dead
writes and partial overwrites. Frame layout assigns each group one offset,
reserving its maximum size and alignment; object identities stay distinct.
`--no-stack-coloring` disables this offset sharing.

Push selection happens **before** coloring. Incoming/outgoing argument areas
and pushed callee-save slots cannot share colors; callee-save spills left as
ordinary memory accesses can, subject to their contents liveness. See
`doc/stack_coloring.md` and `doc/x86_stack_coloring.md`. The old SQLite frame
comparison here predates spill coloring; dated measurements belong in
`doc/benchmark_log.md` (including the 2026-09-29 spill-coloring entry).

Directly accessed allocas can now use the same contents analysis when every
reference is a supported constant-offset memory access. Address-taken allocas
and objects with unsupported accesses remain opaque to contents SSA.
Whole-object lifetime markers survive selection and scheduling and cut contents dependencies,
including across CFG joins and repeated loop regions. Partial extents and
unresolved pointers remain conservative. Opaque objects whose derived pointers
have only memory uses and explicitly noncapturing calls can use separate
lifetime-region colors, after state-SSA validation and a final CFG check. Left:

- Extend complete access coverage beyond recognized direct memory operations.
  A materialized address currently prevents promotion even if its uses do not
  escape; indirect loads/stores need to participate in the contents model.
- Extend lifetime reuse beyond pointer casts, byte offsets, direct memory
  uses, calls and invokes. Inline assembly that may capture, partial extents
  and comparisons in a block with a boundary of the object fall back. So do
  regions left open on a returning path, which the conflict rule itself would
  allow (`doc/stack_coloring.md`, "Why the conflict rule is sound"). Preserve
  the complete scoped use proof when broadening coverage; freely moved LEAs are safe only because
  every indirect memory user stays ordered inside a region. Missing or
  inconsistent lifetime information must retain the conservative fallback.
- Improve packing only where measurements justify it: contents merge operands
  can conservatively extend interference, and whole-object colors do not pack
  simultaneously live smaller objects into different subranges of a larger
  slot. Existing spill liveness and frame-offset sharing need not be rebuilt.

## Global data: what is left

`x86/emit_data.py` writes every global variable the SingleSource benchmarks have
(`doc/x86_emit.md`), along with aliases, thread-local aliases, ifuncs (ELF)
and vectors of addresses; functions in comdats go into their section group
with their jump and exception tables. Of the forms `test/llvm_parse/globals.ll`
has, these remain:

- Ifuncs on Mach-O, which need lazy-pointer stubs as llc makes them.
- Thread-local variables (doc/x86_isel.md): the sequences of the large
  code model and of x32, once the backend supports those at all.
- Address spaces other than 0 and target extension types in data.

The parser also carries GC names, prefix/prologue data, personality
functions and metadata attachments; parsing and round-tripping them does not
provide their backend lowering.

## Unwind information

Functions with unwind tables get complete frame descriptions: the CFA and
where the caller's values of the callee-saved registers are, kept alive by
the traps (`TRAP_KEEP`) and the never-taken ways out of infinite loops
(`LOOP_INFINITE`). Functions with landing pads get exception tables, so
exceptions are thrown, caught and cleaned up after in code we compile.
doc/x86_unwind.md has the design; ELF and Mach-O are done, the size of the
tables is measured in doc/benchmark_log.md. The call-site tables cover
every stretch between invokes that holds a call, also where all its calls
are `nounwind`, which llc leaves out: carrying `nounwind` on calls to
emission would make the tables about a third smaller.

`TRAP_KEEP` is worth revisiting:

- Every trap of a function with tables keeps the values, though only those
  after a call that may throw need them for correctness; the others serve
  debuggers and profilers, as LLVM's prologue saves do. Narrow it if the
  register pressure on cold paths shows up in measurements.
- Its fold is one instance of a general operand kind: the value has to exist
  at this point, but a known stack slot satisfies it as well as a register,
  and nothing reloads it. Statepoints and stack maps for garbage-collected
  languages want exactly this (LLVM's `gc-live` and `deopt` operands of
  `gc.statepoint`, `llvm.experimental.stackmap`), and inline assembly's
  `rm` operands, which take a register or memory, come close. Make it a
  constraint the allocator knows,
  rather than a special opcode with a target fold, once a second user
  appears.

`Shootout-C++/EH/except.cpp`, which throws on purpose, passes. Of the other
programs with catch clauses, spirit, stepanov_container and reversefile
need checking with programs that throw.

## `poison` and `undef`: what is left

Instruction selection turns each register read of `undef` or `poison` into
an `ARBITRARY` instance of its own, never live and without a register, and
the readers of a `freeze` of one into readers of one instance, committed
where they must agree (doc/arbitrary_and_undef.md). Left:

- A freeze whose readers would all take an immediate could give each a 0
  and need no instance; selection takes the immediate only for a single
  read in the freeze's block (`_frozen_undefined_once()`). The address
  forms (`lea`) do not take it even there.
- One generic read that selection turns into several x86 reads, where one
  folds the undef as an immediate and another reads an instance, can see
  two different values, as before the instances: such reads should all take
  the immediate or all one committed instance.
- The undefined limbs of an aggregate argument or result
  (`from_abi_parts()` in x86/isel/_isel_eh.py) are shared by all readers of
  the aggregate, so they are committed and live.
- Passes before allocation other than placement and edge splitting that
  move a read of an uncommitted instance to another block (cmov
  conversion) leave it committed, costing a register.
- Rematerialize an operation that reads an uncommitted instance where its
  result does not depend on the instance's bits: every use of the instance
  is in that operation, as in `xor %u, %u`. The allocator rematerializes
  only operations without register operands so far
  (`_is_rematerializable()` in regalloc/regalloc.py).

Scalar VEX conversion upper lanes now choose a
source with good clearance after allocation, reusing true dependencies and
zeroing only dead registers (`doc/false_dependencies.md`). For other untied
reads, emission names the first register of the class, which can make the
instruction wait for whatever last wrote
that register. A register the instruction writes anyway, or one not written
nearby, would avoid that, as would a zeroing idiom where the read matters to
the pipeline.

## LLVM IR parser and printer: state and what is left

Two scripts measure it; rerun them to see what moved, and on other inputs to
find what these did not exercise.

- `scripts/parser_fidelity.py` compares against LLVM itself: a file `llvm-as`
  accepts is parsed and printed, the result goes to `llvm-as` too, and LLVM's
  own printing of both modules has to be the same. On 2026-09-21 with LLVM
  21.1.8: all 423 modules clang makes of the llvm-test-suite SingleSource
  benchmarks (at -O3, -O0 and -O2 -g, C and C++) come back the same. Of 7,549
  files of LLVM's tests that this LLVM accepts (Assembler, Bitcode, Verifier,
  InstCombine, SimplifyCFG, GlobalOpt, CodeGen/X86), 7,495 come back the same,
  45 the same but for the place of intrinsic declarations, and 9 do not. Those
  9 are listed in `scripts/parser_fidelity_expected.txt`, each with a word
  for why it stays that way; the script fails on any other difference and on
  a listed file that no longer differs.
- `scripts/parser_inventory.py` needs no LLVM: it only checks that our parser
  reads what our printer wrote, and groups the files that fail by their first
  error. It started at 3,374 failing files of 7,647 and is at 77, most of them
  not valid for LLVM either.

**Not to do: IR upgrade mechanisms.** LLVM reads IR of older versions and
rewrites it on the way in: intrinsics by their former names or signatures,
typed pointers, constant expressions, linkages and calling conventions that
are gone. This parser reads the IR of a current LLVM and does not follow. It
is what `Assembler/autoupgrade-lifetime-intrinsics.ll` on that list is about,
and most of what the inventory script still reports.

**For later: the signatures of the intrinsics.** `make generated` writes a
table of the target-independent and x86 intrinsics, their names, whether
they are overloaded and their function attributes (llvm_ir/intrinsics.py),
which state planning reads for a declaration without attributes. It does
not hold
their types. A function called `llvm.*` without a declaration is declared by
the parser, as the assembler does. Without knowing the intrinsics, the
parser guesses: called with one signature the name stays as written, called
with several each gets the name and the type it is most likely overloaded on
(`llvm.umax.i32`), and nothing checks a signature. LLVM corrects such names
where its own rules differ, as far as it can: six files on the list above
end up with names it rejects. The type descriptors of `Intrinsics.td`
(RetTypes, ParamTypes, the overloaded positions) in the same table would give
the exact names, let the parser reject a wrong signature, and let the
attributes apply only to a valid one, as `Intrinsic::isSignatureValid()`
does before LLVM assigns them. Argument attributes (`immarg`, `nocapture`)
are not in the table either; nothing reads them of an intrinsic yet.
Instruction selection could match its builtins against the same list.

**For later: pure intrinsics that are not speculatable.** Every x86
intrinsic that is `memory(none)` lacks `speculatable` (`bzhi`, `bextr`,
`pdep`, `crc32`), as do a few target-independent ones, so state planning
keeps them on the chain, where they order against loads and stores and
fold no load. SelectionDAG gives a `memory(none)` intrinsic no chain at all;
only moving it to another path needs `speculatable`. A state class for calls
that are free of memory but pinned to their block would match that. Until
then a builtin of this kind that folds a load takes the load's place in the
chain with `contract_load_state()`, as division does, rather than a check of
its own.

**Not to do, for now: use-list order.** `uselistorder` says in which order
the uses of a value are kept, which a pass walking a use list can observe.
Nothing here depends on that order, so the parser checks the directives as
LLVM does and drops them, and the printer writes none. Should a pass ever
need reproducible use lists this can be revisited; it has low priority.

What else is left:

- The printer normalizes rather than preserves: besides the use-list order,
  the ThinLTO summary is read and dropped, numbered values and globals are
  renumbered, a declaration made for an undeclared intrinsic is printed.
- `module asm(target_features: "...", target_cpu: "...")`, a recent addition
  this LLVM does not know either.
- LLVM 21 reads a `0xH` literal of more than four digits, newer versions
  reject it and so does this parser.

Beyond parsing: nearly everything the parser accepts is more than instruction
selection compiles; `scripts/backend_inventory.py` ranks what is missing
there. Calling conventions other than C are recorded but not honoured.

## Leads 2026-11-03 TSVC

Current-main AVX2 scan on `7b502d4b`, all upstream double/float CMake
variants, common LLVM 23 native `-O3` IR and DynamoRIO. Every native
reference/profile passes. Rank by extra body instructions, excluding
alignment no-ops; raw/padding/body counts and relative ranking are in
`doc/benchmark_log.md`, "TSVC AVX2 kernel scan", and the complete machine
readable ledger in `~/bench_reports_keep/codex2_tsvc/`.
Pure padding differences do not become optimization leads. Paired loops
and instruction rows are retained; the list is not a cycle prediction.

| Body rank | Workload / kernel | Cause and next step |
|---:|---|---|
| 1, 6 | LinearDependence-dbl / LinearDependence-flt `s116` | Implemented for both precisions in `b49816d1` / `2a45a31a`: later groups use overlapping packed memory operands after a state proof; the first loop-carried prefix remains. Both body gaps close. See the loaded-window ledgers in doc/benchmark_log.md. |
| 2, 3 | IndirectAddressing-dbl / IndirectAddressing-flt `s4114` | Implemented in `7a6ed717`: the recurrence analysis describes a constant offset from a global as the global plus the offset, as SCEV does, so the store shares the loads' index. Both bodies match llc. See doc/benchmark_log.md, "constant offsets from a global as SCEV describes them". |
| 4, 5 | Symbolics-dbl / Symbolics-flt `s172` | Implemented in `7a6ed717`, the same cause: the counter is compared as it is. Both match llc; `s175` goes below llc. |
| 7, 8 | Recurrences-dbl / Recurrences-flt `s322` | Implemented in `1b2e4e3a`: same-block stored-value forwarding keeps earlier recurrence results across a disjoint write, closing both body gaps. No cross-iteration memory assumption. See the forwarding ledger in doc/benchmark_log.md. |
| 9, 10 | StatementReordering-dbl / StatementReordering-flt `s211` | Implemented in `7a6ed717`, the same cause: one register indexes every array and counts up to zero. Both match llc. |
| 11, 12 | LoopRestructuring-dbl / LoopRestructuring-flt `s235` | Forwarding implemented in `1b2e4e3a`; the compare/countdown and row-base updates in `7a6ed717` (the same cause as `s4114`): the inner loops are llc's, both bodies match llc. |
| 13 | ControlFlow-dbl `s279` | Branch/return-to-join homes introduce a three-copy register permutation and extra tied-FMA copies. Allocation/edge choices; no policy change without its ledger. |
| 14 | InductionVariable-flt `s128` | The float vector induction has qword-lane updates/extracts around strided stores. Isolate the update/extract order and redundant induction setup before changing legalization. |
| 15, 16 | LoopRestructuring-dbl / LoopRestructuring-flt `s231` | Forwarding in `1b2e4e3a`; row addresses off one base and the count to zero in `7a6ed717`. Both bodies are below llc. |
| 17, 18 | LoopRestructuring-dbl / LoopRestructuring-flt `s2233` | Forwarding in `1b2e4e3a`; the row base and exit counter in `7a6ed717`. Both bodies match llc. |
| 19, 20 | LoopRestructuring-dbl / LoopRestructuring-flt `s233` | Forwarding in `1b2e4e3a`; the row recurrence and induction in `7a6ed717`. Both bodies match llc. |

The same stored-value rule also improves `s275` in both ControlFlow
variants and `s126` in both InductionVariable variants. All changed bodies
improve; the complete raw/padding/body and class ledger is in
`doc/benchmark_log.md`, "forward stored TSVC recurrence values before FMA
selection". The known window and reload causes above are implemented;
this is still the initial scan's ranking, not a new broad profile.

The LSR leads had one cause, in the analysis rather than the policy: a
constant offset from a global was an opaque term, so every array of
`global_data` had a base of its own (`7a6ed717`). What `lsr_compare.py`
still finds different in the TSVC modules is narrower:

- `set2d` (all variants): LLVM takes the constant out of an outer loop's
  recurrence, `{%arg + 2048,+,16384}`, as an immediate and keeps the outer
  recurrence as the register; we make the shifted recurrence a register of
  its own (three registers against two). Initialization only.
- `check`: we cost the loop without the global's register.

A pointer analogue of generic MIR's integer offset-argument coalescing
could reuse the new relative-pointer proof, but needs its own
profitability and assembly guard; this round only queries those relations.
No allocator policy change is included. Both implemented memory rules use
the shared bounded history query in `isel/memory_disambiguate.py`
(`393a4149`); read-modify-write across unrelated stores now uses it as
well (doc/memory_disambiguation.md).

Largest relative leaders outside that absolute shortlist: `s2710` float
(control-flow/selection) and `s126` in both precisions (loop-carried scalar
copies). `s232` in both LoopRestructuring variants copied its multiplicand
before every tied FMA of `x = x * x + b[i]`, because the allocator marked
the untied read as the last use; a tied operand now takes that marker
(doc/regalloc.md, "Tied operands and commutation"), and the loops match
llc's. Two copies in its outer loop remain. Their exact ratios and body deltas are in the
same log. This refreshes the older TSVC leads; historical magnitudes in
those sections are not current ranking evidence.

## Leads 2026-11-02 llvm-test-suite round

One AVX2 laptop scan of the 290 suitable LLVM SingleSource/MultiSource
workloads, `365a9c9e` versus LLVM 23.1.0 llc on shared native `-O3` IR.
No optional external suite, wall-time experiment, or remote run. Extra
instructions below are function-local llpc − llc; percentages divide by
llc's function total. These are instruction leads, not cycle predictions.
All configurations passed output checks. Full accounting, including
padding and the small regressions of the spill changes, is in
`doc/benchmark_log.md`, "invariant spill placement and independent restore
folding". Evidence: `~/bench_reports_keep/codex2_tsuite_leads2/`, including
selected IR, both assemblies, shared class/opcode rows and current-main
checks. No new reduced input has been produced for these follow-ups.

Every function below was recompiled on `101eeb8a` after its pool-constant
folding change; all retained bodies are identical to the measured compiler.
Almabench `planetpv` is deliberately outside the ranking: that newer change
already folds five pool-load/arithmetic pairs, so its old gap cannot be
assigned to those pairs again. No profiles were rerun after rebasing.

### Largest remaining gaps with assembly evidence

| Rank | Workload / function | Extra instructions | Gap | Lead and scope |
|---:|---|---:|---:|---|
| 1 | Nussinov `main` — implemented | +2,742,488,940 | +8.7% | Earlier join/header hints retain the accumulator through the max chain; complete integer-field vector reassembly now becomes a bitcast instead of unpacking and repacking its bits. The remaining gap meets the focused task's stopping threshold, including without alignment padding. See doc/benchmark_log.md, "retain Nussinov's carried maximum through an unallocated join" and "fold Nussinov's serialization back into a vector". |
| 2 | Lua `luaV_execute` | +2,111,250,443 | +4.2% | Dispatch/handler joins and address formation: a handler returns PC through R12→R15, and addresses use separate LEAs and spills. llc keeps different homes. The shifted/masked operand offsets are done (2026-11-03, benchmark log). LEA attribution is audited (2026-11-04): dominant sites correspond to llc ADDs; the reduced conditional fold has no net gain. Dispatch residency remains the larger lead, medium/high. |
| 3 | Misc/evalloop `eval` — implemented | +1,585,100,000 | +128.9% | The original gap above is addressed by allocated computed-goto tail duplication and safe inverse-copy elimination. The measured ledger is in doc/benchmark_log.md, "unfactor evalloop computed-goto tails after allocation". Constant-to-call moves and target-load folding remain separate follow-ups; Lua's switch joins are unchanged. |
| 4 | Misc/salsa20 `salsa20` | +1,143,078,946 | +2.8% | The ARX loop has a four-register backedge permutation; llc keeps stable round-state homes. Both use LEA/RORX, and ours has fewer stack accesses, so this is not simply missing arithmetic selection. Unlike SOR, there is no reassociated integer exit to repair: tied results compete for established header homes under pressure. Coordinated scheduling/home assignment remains open; a local copy count alone cannot price extra spills. Loop copies/ties, medium. |
| 6 | Ooura `cftmdl` — adaptive pressure retry implemented | — | — | The existing pressure objective recognizes spill-free butterfly orders, but the narrow beam discards their prefixes. A bounded wider retry for short over-capacity blocks retains the invariant factors and removes the hot scalar-loop spills. See doc/scheduling.md and the adaptive pressure-retry entry in doc/benchmark_log.md. |
| 7 | enc-3des `des3_crypt` — free-width narrowing implemented | — | — | `combine.bitwise.free-width` exposes the narrow permutations and existing rotate selection. Repeated SB1…SB8 address materialization remains: retaining bases competes with live data and callee-save setup. This requires a separate allocator residency ledger; the current instruction-count results are in doc/benchmark_log.md. |
| 8 | netbench-url `find_destination` | +742,050,704 | +10.0% | Search join copies the updated position before the next lookup; llc gives it the loop home directly. Ours saves stack reads elsewhere but adds register moves. Loop-phi coalescing, medium. |
| 9 | VersaBench/8b10b `calc` — bit equality implemented | — | — | Private native-word bit extractions compared with arbitrary words now use BT/SBB in `efa592ed`, with range-checked counts and ZF/SF recovery after clobbers. The residual gap consists of a taken join jump and extra moves; those layout/home choices are separate. See doc/benchmark_log.md, "select an extracted bit into carry for 8b10b equality". |
| 10 | mafft `G__align11_noalign` | +659,530,609 | +2.8% | Dynamic deltas trade llc LEAs for MOV/SUB/ADD sequences and more join copies. Address arithmetic and loop homes are candidates; the dominant individual sequence is not isolated yet, exploratory. |
| 11 | SciMark2-C `LU_factor` | +562,230,934 | +5.4% | Not FMA ties: the update loops are the same instructions as llc's, `vfnmadd213pd` with a negated product where llc negates the multiplier once. The gap is the integer glue around them, reloads of row pointers and bounds before each inner loop (`mov 0x68(%rsp)`, four in the remainder setup), the Linpack cleanup/base-setup problem below. Exploratory. |
| 12 | Ptrdist/anagram `FindAnagram` | +528,775,167 | +15.6% | Guarded sinking of a fixed global read is implemented: the second signature read now runs after the first rejection. Extra spills/reloads and recursive-call homes remain; investigate pressure and next-use paths separately (doc/placement.md). |
| 13 | TSVC LinearDependence-dbl `s116` | +456,852,892 | +25.0% | llc reuses overlapping stored data as a memory source for later packed multiplies; ours rebuilds shifted lanes with VPERMPD/VBLENDPD and extra scalar loads. Memory/shuffle combine, medium; AVX2 case. |
| 14 | TSVC LoopRestructuring-dbl `s235` | +212,998,394 | +38.6% | Four unrolled recurrence steps load the value just stored, then use FMA213; llc forwards that accumulator and folds the other source into FMA231. Store-to-load forwarding, medium; the float sibling has the same shape. |

SIBsim4 `link_msps` is also high in the absolute ranking, but its bound
branches, lane extraction and loop-counter changes are not isolated enough
to propose a fix. Its counts and assemblies remain in the evidence bundle.
Do not label its RBP-relative heap accesses as frame spills.

### FP scheduling follow-up

The audit on `4cc433ca` confirms that these two leads need separate work
(doc/scheduling.md, "Floating-point loop investigations"; dated results in
doc/benchmark_log.md). The bounded pressure-search retry is implemented;
a latency-aware extension remains a separate project.

- **Ooura `cftmdl`: output completion and invariant residency.** The selected
  scalar loops form later output differences and FMAs before the first
  stores. Memory state joins order the input reads before the stores, but
  do not require those later register-only computations to precede the
  first stores. Delaying a difference alone can extend both input lifetimes,
  so the complete output group and retained invariants need to be priced.
  The resulting lifetimes displace twiddle factors and a temporary.
  Arithmetic counts match llc; the extra executed stack traffic
  is real work, not an equal-count latency loss. The same shape remains
  with the normal scheduler alone, so disabling pressure scheduling does
  not resolve it. Checked pre-allocation permutations and a process-local
  wider-beam experiment avoid the hot-loop spills and improve the measured
  program. The existing objective correctly prefers these orders: search
  breadth, rather than a missing latency model, is the immediate issue.
  The adaptive wider retry now handles short blocks whose incumbent exceeds
  bank capacity, with compile-time and allocation-regression ledgers. The
  retry preserves the ordinary result for healthy, large or clobbering
  blocks. Reordering after allocation while retaining the spills does not
  test this opportunity. Cold/vector paths and total static size are not
  optimized by this focused pressure fix.
- **SciMark `LU_factor`: distinguish setup from overlap.** Both schedulers
  leave the main packed loop's loads interleaved with FMAs; llc groups its
  independent loads first. The MIR already exposes those loads on parallel
  state edges. There is no memory-alias prerequisite to exploring the other
  order, but an out-of-order CPU can hide the difference. Row-pointer,
  bounds and remainder setup contribute to the function's instruction gap
  and remain an independent lead. Whole-SciMark cycles include the other
  kernels. An isolated comparison confirms the function's loss, with hardware
  load/store deltas matching the stack reload/spill work after including RMWs.
  Instruction-fetch and branch-recovery counters do not explain that loss;
  grouping the loads alone did not improve it. Reduce the row-pointer,
  bounds and remainder setup before adding a latency policy.
- **SciMark `SparseCompRow_matmult`: frontend/layout control.** Cycle samples
  put most of the whole-program slow-position excess in this kernel. A
  manual alignment-only control removes that mode and nearly eliminates its
  decoded-uop-cache/decoder-switch events, with the other hot function
  addresses and instruction streams unchanged. It moves both the hot short
  loop and an earlier guard, so the exact offending boundary is not isolated.
  This loop currently falls outside the stronger alignment policy because
  padding can run on every outer iteration. Investigate bounded padding or
  function-placement controls; retain the chomp/sieve/functionobjects guards
  against making row-entry padding more expensive. No alignment default
  changed. See doc/block_layout.md and the dated counter experiment.

### Large relative gaps with a narrower starting point

| Workload / function | Extra instructions | Gap | Lead and scope |
|---|---:|---:|---|
| miniFE `generate_matrix_structure<CSRMatrix<double,int,int>>` — implemented | +82,168,760 | +167.1% | The original gap is addressed by keeping supported compare/select mask groups packed before vector legalization. See doc/benchmark_log.md, "keep miniFE bounds mask chains packed". Scalar boolean splats, full-lane mask materialization and blend matching remain narrower follow-ups; reduce those before changing policy. |
| lambda `var_node::reduce_vars` — implemented | +140,073,444 | +150.0% | Indirect sibling jumps now use epilogue-safe target/address registers with the existing register-argument eligibility rules. See doc/benchmark_log.md, "indirect sibling jumps in lambda". |
| hexxagon `BitBoard64::co` | +40,544,952 | +133.3% | Two adjacent complemented 32-bit loads are shifted/combined; llc loads and complements one 64-bit word. Adjacent-load/bitwise-pack combine, small/medium. No game-derived source is committed. |
| VersaBench/dbms `penalty` — copy width implemented | — | — | Outgoing byval copies use the shared memcpy width/alignment/store policy in `d8e903cd`, with AVX YMM moves and cleanup. Symbolic stack addresses are also selected directly; scalar spill width remains a separate follow-up below. See doc/benchmark_log.md, "share memcpy planning with dbms byval copies". |

### dbms scalar spill-width follow-up

`penalty` uses packed copies and symbolic stack-object addresses directly
from selection. Its address setup and retained callee-saved base are resolved.
The floating result must survive another call. Its spill/reload still move a
whole vector register where llc uses the scalar width; both use the same number
of instructions. Narrowing that slot needs scalar/lane demand information and
is a separate value-width/allocator task requiring its own ledger. It is not
an explanation for an instruction-count gap. No allocator policy or
memory-disambiguation extension is part of the address-selection fix.

### Lambda follow-ups after indirect sibling calls

The per-function audit is in doc/benchmark_log.md, "indirect sibling jumps
in lambda", with paired assembly and hot-instruction rows in
`~/bench_reports_keep/codex2_lambda/`. The remaining opportunities are
separate from indirect sibling eligibility:

- **`lam_node::reduce`: placement and call residency.** The hot path
  reconstructs its stack environment address before calls that clobber the
  register and reloads the object root from the stack; llc retains the root
  in a saved register and computes the frame address later. Reduce eager
  address/zero materialization and rematerialization before changing policy.
  Its frame-local environment must remain alive across child calls. Medium.
- **`lam_node::operator==`: null predicates and roots.** SETE values and
  repeated pointer tests implement the both-null case where llc uses a
  pointer OR on the null branch. Separate that boolean/CFG idiom from the
  objects' saved-register-versus-stack residency. Medium.
- **Clones and deleting destructors: object roots across calls.** Their
  required post-call work remains; isolate root spill/reload and join homes
  before an allocator change. Lower payoff, medium.
- **Void print wrappers discarding integer results.** `var_node::print`
  retains CALL/RET around printf where llc jumps. Permit discarded integer
  ABI returns only with proper exit-edge results and sret checks; unused
  x87 returns must still be popped. This also affects ordinary direct calls
  and needs a separate guard/validation scope. Small/medium.

### Spill-placement guard follow-up

The source-definition candidate fixes the flops invariants but can cross a
fast-path guard. Adobe functionobjects' function-pointer `quicksort`
previously kept the empty/singleton path frame-free; an entry spill now
requires a frame there. VersaBench/dbms `query` also stores an incoming
value before a query-type guard. Consider an available dominating point
*after* the guard, not only the SSA definition, and price the newly covered
paths and frame setup. Preserve the flops reductions and the existing
allocator ledger before changing the default. PAQ8p `Mixer::p` additionally
changes pressured-loop reconciliation and needs its own reduction. These
are measured small regressions, not correctness failures; see the ledger.

### Guarded dynamic reads: profitability

`isel/guarded_loads.py` currently sinks only fixed global symbol-plus-offset
reads. A broader dynamic-base/index variant removed reads but regressed `ks`,
`perimeter` and `sim`: address inputs live across the guard changed copies,
spill homes, callee-save setup and branch/layout choices. Before extending the
rule, price the live address inputs and register banks, and inspect downstream
folding and frame costs. Fewer reads and unchanged memory contents alone are
insufficient profitability criteria. Preserve the guarded fast paths and the
countercases in doc/benchmark_log.md; keep allocator policy changes separate.
Fixed external globals can still require GOT reads, and sharing/rematerializing
those bases changes homes, address arithmetic and frame setup (`espresso`'s `massive_count`).
Retain the disclosed copy/home and loop-padding countercases when tuning this
eligibility rule; fixed addresses are not universally free.

## Leads 2026-10-25 llvm-test-suite round

From the LLVM test-suite round on main `bf0a608a` (doc/benchmark_log.md,
2026-10-25, both entries; the counts are there). Workloads where llc takes
fewer cycles than llpc. Ranked within each group by the instructions a fix
would remove.

### claude_2: life, flops, bintr, lists, ft

Fixable without register allocation:

1. **Order the other readers of a tied input before the instruction that
   overwrites it (done 2026-10-26).** Misc/flops-7. The pressure scheduler
   charges a copy for a tied input that outlives its instruction, unless a
   dying input can be commuted in (doc/scheduling.md, "The pressure
   scheduler"; benchmark log 2026-10-26). Left: in lua's `luaV_execute`
   the dispatch join's argument moved from RBX to R14 while most handlers
   still bring the value in RBX, so each copies it on its way back. The
   allocator picks a join argument's register without weighing what its
   incoming edges bring (regalloc, recorded only). zstd's
   `ZSTD_decompressSequences` trades stack accesses for more moves and
   `xchg` at its joins, likewise from allocation.
2. **Before a call, schedule what turns several values live across it into
   fewer (done 2026-10-26).** Prolangs-C++/life `grass::next`. The
   pressure scheduler counts each value saved around a call once and,
   after its search, moves work behind a call in front of it where that
   saves spills, copies or saved values (doc/scheduling.md; benchmark log
   2026-10-26). Left: the count is per block, so it cannot tell which of
   two values crossing a call lives on into later blocks (Olden/tsp
   `build_tree` lets `n` cross the first call and computes `n/2` after
   it); and it does not see that a reload folds into its only use, which
   a value computed in front of the calls loses (Misc/whetstone keeps
   `t*sin*cos` across two `cos` calls, and the dividend of `vdivsd` cannot
   be a memory operand).

Register allocation:

3. **Values read after several calls** (life `living::sums`). Done
   2026-11-06 for a caller's entry value that only waits for the return:
   the exchange priced by the reloads it saves in the call's own block is
   the default (doc/regalloc.md, "Exchanging a caller's value at a call";
   doc/regalloc_ideas.md has what `call-exchange`,
   `call-preserve-exchange` and `call-region-residency` lost). Left:
   - the join rule that takes the caller's value in memory where nothing
     after the join needs its register (`close_pattern_list`,
     `note_stores`);
   - the edge store into a slot that already holds the value
     (`sqlite3ExprDelete`; next steps, 1a);
   - regions whose callee-saved registers hold useful values rather than
     entry values (sqlite3's `RecordCompare`, zstd's decoder and matcher):
     trace with the call preservation tracer in git history
     (`analysis/call_preservation.py` at 5f7ea696).

   Items 4 to 6 are done: carried invariants spill at their entering
   definition, adjacent single-reader restores fold after allocation, and
   a return join without a call or loop ahead is priced (doc/regalloc.md).
7. **Give a block argument the fixed register its first use wants when it
   dies there** (Shootout-C++/lists, the two delete loops). The node
   pointer is the loop's argument, read once to load its successor and
   then passed to `operator delete` in RDI; llpc carries it in R14 and
   copies it to RDI and its successor from R15 to R14 every round, llc
   carries it in RDI and copies only the successor. The counts explain
   only a fraction of this workload's cycle gap.

No lead: Ptrdist/ft executes fewer instructions than llc in every function
that differs, with as many branch misses; its cycle gap needs a cycles
profile per function, outside this phase.

### claude_3: sqlite3, methcall, fib2

Three timed programs where llpc takes more cycles than llc. Each was checked
in the DynamoRIO per-instruction rows of the round and the code of both
binaries; one window of front-end counters followed ("2026-10-25: round
leads, sqlite3, methcall and fib2" in the log).

**R1. sqlite3: hot code too large for the front end.** Fewer instructions
than llc, yet more cycles at every code position, so this is not a layout
accident. The difference is in the front end: more L1i and DSB misses, more
instruction cache stall cycles and a larger front-end bound share in the
topdown counters, with branch misses and back-end stalls about even. What
the program executes takes more distinct bytes than llc's code (counted in
64-byte lines, in executed instructions and in bytes). Most of the extra
bytes are rsp-relative spill code, followed by longer encodings and longer
jumps. The parts, by owner:

- **Frame objects in first-use order (done 2026-10-25).** Frame layout now
  allocates by frequency-weighted access density, the densest nearest the
  addressing register (doc/x86_stack_coloring.md, "Frame layout").
- **More spill instructions and slots (regalloc).** Most of the
  growth is the allocator spilling in more places than llc: far more
  distinct executed rsp instructions, nearly twice the slots in
  `sqlite3VdbeExec`, and a frame twice the size of llc's (log). This is
  allocator work and is recorded only; it belongs with "Spilling under real
  pressure".
- **Shared two-instruction tails cost a jump (done 2026-10-25).** After
  layout, a jump to a block of two instructions that jumps on takes a copy
  of it, and layout forwards blocks that only end a lifetime
  (doc/tail_duplication.md, "After layout"). Copying before layout was
  tried and dropped. Left: a shared tail whose successor it dominates reads
  its values directly and would need new block arguments in the copies.
- **Narrow switch selectors planned in signed order (done 2026-10-25).**
  A narrow selector whose cases lie closer together unsigned is
  zero-extended before planning (doc/switch_lowering.md, "Selector
  extension").
- **Copies the allocator does not coalesce (regalloc, done 2026-10-28
  for `patternCompare`'s search loop).** Its character and pointer copies
  are gone (doc/regalloc.md, "Choosing locations"; benchmark log,
  "Coalescing join homes"). Left:
  - A join whose region has a side exit gets no home. `patternCompare`'s
    loop over the pattern loads each character into r14 and copies it
    into r15, where the join keeps it across the recursive calls; the
    end of the pattern returns from inside the region. Letting such
    regions have a home removes the copy but moves blocks and adds a
    static instruction elsewhere in the function: measure it suite-wide.
  - The home is whatever the first allocated arm left the value in, even
    a cold arm's; a hot arm that follows it pays a copy when the join
    then picks another register by frequency (zstd's
    `ZSTD_compressBlock_fast`). Choosing the home by allocated incoming
    frequency fixed that and cost more in `ZSTD_decompressSequences`.
  - `sqlite3VdbeExec` and `sqlite3BtreeMoveto` execute more moves than
    llc's code; most of the latter's are call argument setup.
- **Stack accesses in place of pushes.** llc saves callee-saved registers
  with pushes where llpc spills around calls; llpc executes fewer stack
  accesses in all, but each rsp-relative access is three to seven bytes
  longer than a push, and in sum the stack traffic takes more bytes
  (log, "LLVM 23 timing baseline"). A preservation choice that counted
  bytes in front-end bound code would weigh this.
  Three cheaper ways are not worth a rule. Bounds for FBGEMM's
  EmbeddingSpMDMAutovec, 354,847 bytes larger than llc's, and what a trial
  saved in 60 of its kernels (620,877 bytes): the most used slots within
  reach of a one-byte offset, 94,017 and 380; one store in place of several
  where it runs no more often, about 53,000 and 200; a push in place of a
  later `mov` of a callee-saved register, 32,332, not tried.

**R2. methcall: same instructions, cycles depend on placement.** The hot
loops are instruction for instruction the same as llc's: a virtual call
per iteration to `Toggle::activate` or `NthToggle::activate`, which update
the object in memory. The only differences are addresses, main's frame
(llpc pushes two registers, llc four) and a duplicated `mov; ret` tail in
`NthToggle::activate`. In the round, each binary is stable across its runs
at a given code position, and llpc is slower at three of the four
positions. In the counter run, from a shell with a much larger environment
(which moves the stack), llpc's cycles rose and varied from run to run of
the same binary, while llc's stayed where they were. The extra cycles are
back-end and memory bound in the topdown; L1i, DSB and branch misses are
negligible in both. So the cause sits in the memory pipeline and depends
on addresses, such as 4K aliasing between the stack (return addresses) and
the object, or the store forwarding predictor on the object's
read-modify-write chain. It is not code quality. Next step, when a timing
window allows: `ld_blocks.store_forward`, `ld_blocks_partial.address_alias`
and `mem_trans_retired` for both binaries under `setarch -R` with a few
environment sizes. No compiler change is proposed until that points at
something we emit.

**R3. fib2: position, not code.** llpc runs fewer instructions than llc
(shrink-wrapped base case: `cmp; jb; mov; ret` against llc's pushes and
pops on every call), with the same number of calls, returns and taken
branches. Cycles follow the code position far more than the compiler: the
spread across the four positions is several times the round's difference
in means, and runs at one position agree closely. The counters show
fetch-latency bound code whose share and branch misses move with the
offset, in both binaries. Not a regression; leave it. Two optional
follow-ups:

- **Base case of a self-recursive function as fall-through (S, weak).**
  `n < 2` is taken on most calls, since a recursion tree has more leaves
  than inner nodes, but the static probabilities make it the unlikely side.
  A hand edit that lays out the base case as the fall-through, removing a
  taken branch per leaf call, came out slightly faster on average, but by
  less than the position spread. Only worth a heuristic in
  `llvm_analysis/branch_probability.py` (branches to a block that returns
  without the recursive call are likely) if other recursive benchmarks
  agree. LLVM has no such heuristic.
- **Reporting.** Mark workloads whose position spread exceeds their ratio
  to llc as position-dominated in the round report, instead of ranking
  them with real differences. More offsets would also help, such as eight
  steps of 8 bytes.

## Rewrite builders

The rule bodies build with the freestanding functions of
`isel/generic_build.py`; a rewrite context builds nothing (doc/isel.md,
"Registered rewrites"). Left:

- **A comparison behind a disjoint store.** A comparison the terminator
  reads stands at the end of its block. Its load sinks there past stores
  of other bytes only if no edge reads the state at that point, which an
  edge does at the end of a block: `sink_load_state()` could hand the
  edges the joined state as it does the operations.
- **Other private builders.** Gather and several lowering passes still
  adapt constant construction or carry pass-specific context. Prefer the
  shared builders where the caller already has the block or function.

## Leads 2026-10-24 pass merging

Which adjacent passes of `pipeline_stages()` can share their walks of the
function. Every stage walks the whole function at least once, and so does
the verification after it (`verify_mir()`, on in `llpc` and
`scripts/bench.py`), which costs several times each small pass
(doc/benchmark_log.md, 2026-10-24). The passes' own walks have nothing to
share in general: each collects its own operations, iterates to a fixpoint, or walks in
postorder, over the dominator tree or backwards, and each needs what the one
before left. Merged passes (doc/passes.md) therefore run them as before and
verify once. Each call-preparation boundary runs target-selected
registries through `isel.rewrite.rewrite_calls`, one family after the
other, which keeps block creation order within each boundary. Other merged
passes keep their stages for `--run-pass`, `--start-*`,
`--stop-*` and `--print-*`, which most of their `.mi` tests use.

Merged:

- `x86_rewrite_libcalls`, `duplicate_returns_for_tail_calls`, then
  `x86_rewrite_memory_calls`. Registered callbacks and shared helpers cover
  scalar libcalls and memcmp before return duplication, and memory intrinsics
  and masked accesses after it. Return duplication sees cold `sqrt` calls and
  unexpanded tail memory calls. `remove_unread_loads` also remains
  separate; it does not dispatch calls.
- `remove_unread_loads` and `cse_constants` (uses backwards, dominator tree).
- `lower_x86_mir` to `split_x86_conditions`: each needs what the one before
  exposed (constant expressions, GEPs as `PtrAdd`, wide integer pairs).
- `plan_x86_abi` to `legalize_scalar_operations`: the plan must see LLVM
  types before type legalization, materialization the carriers.
- `x86_layout_frame` and `x86_prologue_epilogue`.
- `x86_late_combine` to `x86_break_false_dependencies`.

Left, and why:

- `legalize_x86_vectors` and `lower_x86_switches` between the merged runs,
  and every pass from selection to `hoist_edge_moves`: large passes, where
  a failure is best placed by verifying each. The generic lowering and the
  legalization runs stay apart for the same reason, at the change of types.
  Joining any of them is a one-line change in `pipeline_stages()`.
- `x86_emit_function`'s result is verified after the assembly is written;
  only `prune_constant_pool()` changed the MIR. Verifying the pool pruning
  alone, or nothing, would save another walk per function.
- Decided 2026-10-25: `llpc` and `scripts/bench.py` keep verifying by
  default at this stage of development. Make verification cheaper, not
  optional.
- Call preparation runs its families one after the other, a call snapshot
  each.
  `lower_x86_mir` runs its lowering rules and the generic ones in one
  registry and one fixpoint of the shared `isel/rewrite.py` runner; every
  rule has a key, with no unkeyed fallback.
  Tail-return duplication and unread-load removal stay separate.

## Leads 2026-10-22 SPEC (claude_2)

From the SPEC CPU2006 remeasurement on main `16709397` (doc/benchmark_log.md,
2026-10-22). Executed instructions are DynamoRIO counts summed over the
measured workloads: gcc train.integrate, ref.166, ref.scilab and
ref.c-typeck; gobmk's eight train inputs; hmmer and libquantum train.
"+" means llpc executes more than llc. Each lead was verified by reading the
hot loop in both binaries with per-instruction counts
(`RUN/<config>/<bench>/*.instructions.csv`); the bench state is
`~/llparse_bench_state_claude2_spec`, run `spec_prof/run-cq_hbkdo`. Ranked by
the executed instructions a fix would remove.

Status of the 2026-10-20 diagnoses: the `GET_CODE` narrow load
(`cmpw $0x3d,(%rsi)`), the `<2 x i64>` zero test (`vptest`), fastlib's
abortgo division in the entry, `board[pos + 20]` folding, P7Viterbi's
stored-to row reloads and libquantum's dead lane loads are fixed.
The argument stores on gobmk's hot paths remain (lead 1). Leads 2 (`or` of
two `setcc ne 0`), 3 (htab_traverse's pointer kept twice), 4 (sign
extension of a sum of two values, a `zext nneg` and a `sext` of one load)
and 6 (sbitmap_union_of_diff's `andn` from memory and pointer IVs) are done
(doc/benchmark_log.md, 2026-10-23 to 2026-10-25); unexplained from the way
there: 27d6c692 gained hmmer `P7Viterbi` 282M that the final version does not.
Left of lead 4: strength reduction expands a trip count's `zext nneg` as a
plain `zext` (gobmk `special_rescue_moves`), which a `sext` of the same
load then does not absorb, so `movl` and `movslq` both stay.

1. **Values stored on every call or every round although their slot is
   valid, or stored where a register would do** (spills; register
   allocation; next steps, 1a and 1b). About 5G over gobmk, gcc, hmmer
   and libquantum together.
   - gobmk `incremental_order_moves` +2.37G (+22%): 11 arguments, five on
     the stack. On every call llpc copies the incoming stack arguments into
     new frame slots and stores the register arguments
     (`mov 0x70(%rsp),%r11; mov %r11,0x10(%rsp)`, ...); later code reloads
     the copy, not the caller's slot. Each of the four neighbour cases then
     stores the same value again (`mov %rcx,0x48(%rsp)` three times on one
     path). llc pushes six callee-saved registers and loads the two stack
     arguments it needs. Fixes: use an incoming stack argument's own slot as
     its spill home (LLVM's fixed stack objects; "Stack-passed parameters"
     above); drop a store when an earlier store of the same SSA value
     reaches it on every path.
   - gobmk `compute_connection_distances` +1.92G (+15%): the queue loop's
     round around the `countlib` call is 88 instructions against llc's 67,
     with 22 stack stores against 13; the inner four-direction loop keeps
     its counter in memory (`mov 0x5e0(%rsp),%r13 ... mov %r13,0x5e0(%rsp)
     ... cmpq $0x4,0x5e0(%rsp)`).
   - gobmk `order_moves` +735M: the argmax index's initial 0 goes through
     a slot every round (`xor %r11d,%r11d; mov %r11,0x50(%rsp)` then
     `mov 0x50(%rsp),%r13`); a constant block argument input should be
     rematerialized, not stored. All six register arguments are stored at
     the entry.
   - gobmk `fastlib` (part of +1.66G): `mov %rsi,(%rsp); mov %rdi,0x8(%rsp);
     mov %rdx,0x10(%rsp)` on all calls, reloaded at once.
   - gcc `compute_use_by_pseudos` +297M (+52%): the bit-scan loop stores
     and reloads two values every iteration (`mov %r14,0x8(%rsp)` ...
     `mov 0x8(%rsp),%r14; mov (%rsp),%r15; bt %rcx,%rbx`), although only the
     rare set-bit path with calls needs them in memory.
   - hmmer `DigitizeSequence` +81M: the loop bound is reloaded and stored
     back on every one of 40M iterations (`mov (%rsp),%rax ... mov
     %rax,(%rsp) ... cmp (%rsp),%r14`), while rbx holds a global address
     that llc recreates with `lea` inside the loop.
   - libquantum `quantum_swaptheleads` +28M: two loop-invariant ymm values
     are stored to the stack before the call in every round
     (`vmovups %ymm1,(%rsp); vmovups %ymm0,0x20(%rsp)`) and a zero is stored
     and reloaded (`mov %rsi,0x48(%rsp) ... mov 0x48(%rsp),%rsi`).
   Effort: medium to large.

5. **Loop-carried values permuted on back edges** (register assignment,
   edge copies; next steps, 3). gobmk `matchpat_loop`
   +535M (+10%; the innermost loop is equal at 7 instructions, the pattern
   loop around it rotates three values through a temporary,
   `mov %rbx,%rsi; mov %r15,%rbx; ...; mov %rsi,%rbx`); gcc
   `mark_used_regs` +281M (seven copies per round on the `goto retry`
   back edge, llc four); gcc `constrain_operands` +452M (three global
   addresses, a constant and a stack reload recreated on the switch loop's
   shared back edge every iteration: `lea ...(%rip),%rcx; lea
   ...(%rip),%r9; mov 0x318(%rsp),%rdi; mov $0x6017,%esi`); the back edges of
   `bitmap_operation` (5-6 copies against 2-3). Fix: assign loop-carried
   block arguments their incoming registers, and rematerialize at the cases
   that need a value rather than on the shared back edge. Effort: medium.

8. **Bit-test switch cluster against compares on the hot cases** (switch
   lowering). gcc `ggc_mark_rtx_children_1` +242M, 197M iterations of the
   format-string loop: llpc `cmp $0x56; jl; sub $0x56; cmp $0x1f; ja; bt;
   jae`, llc tests the hot 'e' and 'u' cases with two compares first. A
   constant 1 is also set on every back edge (`mov $0x1,%r14d`, 147.5M;
   which block argument it feeds is not verified). Fix: weigh bit tests
   against compare trees by case probability. Effort: small to medium.

9. **Lane loads of a split vector load all scheduled up front**
   (scheduling, register pressure). libquantum `quantum_toffoli`: the 16
   live lanes are loaded at the top of each 16-element round (`mov
   0x30(%r8),%rax; mov 0x20(%r8),%rsi; ...`), so three lanes, the mask and
   the counter go to the stack: about 8 stack accesses per round, 41.9M
   rounds (rsp loads +338M, stores +168M against llc). Loading each lane
   next to its test needs no spill. libquantum as a whole is still 9%
   under llc in instructions and 35% in cycles (scalar lane tests instead
   of `vpcmpeqq`/`vpextrb`). Effort: medium.

10. **Variadic prologue saves all XMM registers** (calling convention).
    libquantum `quantum_objcode_put` +14M: on every call llpc stores
    `%xmm0`-`%xmm7` to the register save area, llc skips them with
    `test %al,%al; je` (AL holds the number of vector registers used).
    Effort: small.

Not localized: gcc `cse_insn` +521M (+16%) is spread over a 5.5k-instruction
function, no block runs more than 5.2M times.

**Where llpc beats llc** (for doc/llvm_comparison.md):

- Callee-saved values are ordinary SSA values, so a value live across a
  call on some paths goes to a slot there and the common path saves no
  register: gcc `canon_rtx` -1.32G (-18%; llc pushes r14, rbx and a pad on
  all 307M calls, llpc's fast path `movzwl (%rax),%esi; cmp $0x3d,%si;
  jne` saves nothing), `splay_tree_splay_helper` -749M, `side_effects_p`
  -732M, `note_stores` -709M, `rtx_equal_p` -498M; gobmk `trymove` -983M
  (-23%; llc pushes six and copies six arguments, llpc stores six),
  `findlib` -836M, `approxlib` -447M, `komaster_trymove` -419M,
  `chainlinks2` -315M, `common_vulnerability` -207M (-47%).
- gcc `compute_dominance_frontiers_1` -995M (-15%): llc reloads an array
  base (`mov (%rsp),%rcx`) in both inner search loops, 490M iterations
  each; llpc keeps it in r13.
- gcc `scan_loop` -381M (-24%): llc vectorizes the addresses of stride-24
  loads as a ymm vector of pointers (`vpsllq`, `vpaddq`, `vmovq`
  extracts); llpc computes one scalar base and loads at constant offsets.
- hmmer `P7Viterbi` -2.58G (-1.1%): both reload nine array pointers per
  iteration of the inner loop, which runs 4.0G times; the stored-to row
  that llpc reloaded five times per iteration on 2026-10-20 is reloaded
  once.
- libquantum `quantum_cnot` -714M (-48%) and `quantum_toffoli` (cycles):
  scalar `and`/`cmp`/`jne` lane tests instead of llc's
  `vpcmpeqq`/`vpextrb`/`test`.

## Leads 2026-10-22 integer C programs and zstd

This is a measurement-only investigation of the current default backend.
The external and LLVM integer C reviews are complete. The measured revision,
ranked instruction deltas, coverage and artifact paths belong in
[the benchmark log](doc/benchmark_log.md#2026-10-22-integer-c-zstd-and-function-kernel-leads).
The snippets below are abbreviated AT&T assembly from
both sides of the same shared IR. They explain candidates, not proven fixes
or wall-time improvements. Recheck every candidate against the full corpus;
do not enable the earlier boundary allocation experiments on this evidence.

### zstd: remaining losses and counterexamples

By absolute executed excess, prioritize Salsa20 reconciliation and the
sequence/Huffman decoders, then call-heavy lazy matching. By relative
expansion, prioritize the packed absolute-value and narrow multiply patterns.
The shift-mask/BZHI and BLSR/BSR follow-ups are implemented at the
selection boundaries below. Checksum/histogram selection remains a contained
integer lead; broader allocation changes rank behind localized selection work.
Keep the largest relative vector expansions as a separate target
legalization workstream.

- **Sequence decoding: shift-count masks and BZHI extraction implemented.**
  Full-width register shifts and BT now bypass safe zero extensions and one
  redundant count AND. BMI2 selection recognizes single-use
  `x & ~(-1 << n)` for i32/i64, retaining the original BZHI index and its
  explicit masks. The legality and sharing boundaries are documented in
  [x86 instruction selection](doc/x86_isel.md); the measured gains and stack
  traffic tradeoffs are in the
  [follow-up benchmark entry](doc/benchmark_log.md#2026-10-23-shift-count-masks-and-bzhi-extraction).
  This covers the sequence, Huffman and FSE shift-mask lead at that exact
  scope. The other mask formulations followed with the BMI2 survey (see
  "BMI2: what is left"); narrow data keeps ordinary selection. Nested count masks retain the existing one-AND
  boundary because a shared range test can still need the intermediate
  value. Remaining decoder stack traffic and high-byte extraction are
  separate follow-ups. The BLSR/BSR follow-up is described below.

- **Huffman and histogram high-byte extraction implemented.**
  `HUF_decompress4X1_usingDTable_internal` stores a table entry's symbol
  with `movb %ah, (out)` and `HIST_count_parallel_wksp` indexes with
  `movzbl %dh, index`, as llc does: a zero extension or byte store that is
  the only reader of a shift right by 8 reads the high byte
  (`MOVZX32rr8_NOREX`, `MOV8mr_NOREX`). Their operands and addresses ask for
  `x.gr64_abcd` and `x.gr64_norex`; values take those classes before
  allocation, which keeps them there (doc/x86_isel.md, "High-byte
  registers"; benchmark log 2026-10-26). A value keeps the class only
  while it lives within its block and the values narrowed beside it leave
  a register of the class; other readers take a copy. Left: the count does
  not foresee the copies later readers will need, so values narrowed early
  can fill the class and a later copy spills one; a value copied for two
  high-byte readers takes two copies; fixed registers of the class (RCX
  shift counts, RAX/RDX for division) are not counted, and neither the
  pressure scheduler nor spill choice sees the class; LLVM's
  `xor %ah, %al` parity step; 16-bit shifts. The Huffman decoders no
  longer keep variable-shift count masks: the shift-mask work removed
  them, and their shifts match llc's in number. What remained of that
  difference was each bit-stream reload's `neg; add` for
  `ptr -= bitsConsumed >> 3`, now one `sub` as in llc (doc/x86_isel.md,
  "Late combining"). Selecting that SUB instead tied the pointer and cost
  spills in `ZSTD_decompressSequences`; a negation that also feeds an
  address, or a LEA into a third register, stays.

- **Decode table residency is a local issue, not the whole remaining gap.**
  The sequence loop reloads bases from stack slots after clobbering their
  registers; llc groups more table-field reads before killing each base.
  The Huffman loop reloads its table while llc keeps the table and spills
  output pointers instead. Nevertheless, both llpc functions execute less
  aggregate explicit stack traffic than llc in the measured decompression
  run. Investigate scheduling and value lifetime alongside victim costs;
  a broad allocator change justified only by a table reload is unsafe.
  This is medium-to-large effort with a complete per-function regression
  ledger, not a proposed default change.

- **Clear-lowest-bit idiom in row matching implemented.**
  `ZSTD_RowFindBestMatch_noDict_5_4` now uses BLSR for its candidate walk.
  Full-width i32/i64 `x & (x - 1)` folds when BMI is available and the
  decrement has one use; both AND orders and add-minus-one/sub-one match.
  Zero/sign consumers can reuse BLSR flags, while conditions needing CF/PF
  retain separate comparisons. Shared decrements, narrow logical widths
  and compare-only TEST folding remain outside this boundary. See
  [instruction selection](doc/x86_isel.md) and the
  [measurement and coverage review](doc/benchmark_log.md#2026-10-23-blsr-and-poison-bit-scan-index-idioms).

- **Bit-scan idiom in optimal matching implemented.**
  Private poison-on-zero `ctlz(x, true) xor (width - 1)` now selects BSR
  for i32/i64, except when the target tunes LZCNT faster. Defined-zero
  counts, shared counts, freeze boundaries and other XOR masks keep their
  existing selection. Loads remain separate and the existing tied ARBITRARY
  destination model is retained; destination dependencies still prevent
  inferring latency from instruction counts. `ZSTD_compressBlock_opt2`
  recovers the direct index idiom and preserves its immediate-IMUL stride
  calculations. Changed allocation adds stack traffic on measured paths;
  the benchmark entry records that tradeoff. Repeated no-update-path spill
  traffic and any future memory-form or dependency work remain separate.

- **Lazy matcher call-region residency and dispatch.**
  `ZSTD_compressBlock_lazy2_row` stores and reloads several live loop values
  around `ZSTD_RowFindBestMatch_noDict_5_4`. llpc's call setup includes
  `mov %r8,slot; mov %r10,slot; mov %r9,slot`; llc carries corresponding
  loop state through preserved registers and has fewer surrounding loads.
  Trace the victim/path decisions before changing allocation;
  medium-to-large effort. Do not attribute the whole function's excess to
  the call-site snippet. Traced (2026-10-28, the call-exchange entry in
  doc/benchmark_log.md): the excess is at the loop header, not the call.
  The split edge from the call's block back into the header (`bb273_bb55`
  in the zstd18 IR) permutes nine registers and stores three values per
  round; the other back edge reloads about eleven values into the
  registers the header expects; and the header stores header arguments
  that only pass through unchanged, every round, although their slots
  still hold them. Entry-value exchange at calls cannot reach any of it:
  the fix is coalescing the header's argument registers with the back
  edges' (claude_2's copy/coalescing area), or keeping a pass-through
  header argument in memory once its slot is valid (next steps, 1a, takes
  the stores). The independent dispatch difference is fixed: llpc
  materialized singleton bit masks for `bt` where llc compares the
  invariant selector against constants. Bit tests now need a destination
  with two comparisons, and a compare chain omits its last test when the
  default is unreachable, as in LLVM (doc/switch_lowering.md).

- **Checksum constant residency versus destructive memory folding: the
  loop gap was the schedule.** `ZSTD_XXH64` emits
  `movabs multiplier,tmp; imul (input),tmp` per lane where llc keeps the
  multiplier in a register and emits `mov (input),tmp; imul multiplier,tmp`.
  Both take two instructions per lane, as does a register copy of the
  constant in front of the folded multiply, and selecting without the
  fold also needs one more callee-saved register. Memory folding stays
  as it is. The difference to llc was four back-edge copies: the pressure
  scheduler grouped the lanes' rotations ahead of their multiplies, so no
  new accumulator could take its old one's register. It now counts those
  copies and ignores values that only pass through a block
  (doc/scheduling.md), and the loop matches llc's. Left:
  - The folded form was longer: a 10-byte `movabs` before each folded
    `imul` against llc's 3-byte load. The allocator now keeps a 64-bit
    immediate that a loop reads tied in a register where the loop's peak
    demand leaves one (doc/regalloc.md, "Tied operands and
    commutation"), and both XXH64 loops match llc. Left: zstd still
    executes about twice llc's `movabs`. `doubleFast_extDict_generic`'s
    back edge rebuilds its three hash multipliers, with about ten stack
    reloads, every iteration, and the loop has no room by the
    pre-allocation count, which over-counts; `fast_extDict_generic`,
    `compressBlock_fast` and the row matchers rebuild theirs too. A room estimate from the allocation
    itself, or a byte-aware spill cost, would reach them.
  - The same change reorders blocks in front of the loops of
    `ZSTD_btGetAllMatches_noDict_3` (still ahead of llc) and gobmk's
    `get_next_move_from_list`; their loop blocks keep their order, but
    the allocation then needs more back-edge copies. lua's `str_gsub`
    spills more. Recovering these is allocator work
    (doc/regalloc_ideas.md).
  - The competitor rule of the carried copies counts a candidate, not a
    certainty: in a long loop block such as
    `HUF_compress1X_usingCTable_internal`'s, every order has a value
    defined between an old value's last read and the new definition, so
    the count no longer separates orders, and a pointer advanced twice per
    iteration then takes two back-edge copies. Following the chain of
    values that hand one register on (old, intermediate, new) would
    separate them.

- **Vector legalization inside this otherwise integer suite.**
  `ZSTD_splitBlock` extracts packed qwords, applies scalar
  `neg/test/cmovs`, then reinserts them for absolute values. llc retains
  packed `vpsubq/vblendvpd`; its sign mask comes from a bounded difference
  before a shift. `HUF_compress_internal` uses the general packed-qword
  multiplication expansion where llc uses a single `vpmuludq`, because
  the operands have known-zero upper dwords. The multiply pattern also occurs in `HUF_estimateCompressedSize` and
  `HUF_optimalTableLog`, which have large relative but small absolute gaps.
  These are medium-effort legalization/known-bits leads with range proofs. Hand them to the vector
  workstream; this round does not alter legalization or retarget the suite.

Preserve these verified llpc wins as counterexamples when changing the above:

- `ZSTD_btGetAllMatches_noDict_3` keeps the mask and table base in registers
  in its hot tree walk (`and %r15d,index; lea (base,index,4),ptr`), where
  llc reads the mask from the stack and reloads the base. Its loop also
  needs fewer setup copies. The paired branch counts identify the same
  path; the snippet supports a residency lead, not attribution of every
  saved instruction to that one sequence.
- `ZSTD_compressBlock_fast` retains the hash shift count and table base
  across its hot probes. llc reloads both, sometimes also the multiplier.
  llpc wins here despite rematerializing the multiplier, the opposite
  outcome from `ZSTD_XXH64`. A blanket rejection of rematerialization or
  memory folding would miss this tradeoff.

### Function kernels: loss and preservation leads

The external run's material function-kernel loss is **Salsa20**. Treat its
scheduling and loop-home copies separately from total spill traffic: llpc
executes more instructions despite slightly fewer explicit stack accesses.
Its backedge has `mov %rsi,%r9; mov %rcx,%rax; mov %rdx,%rcx`; llc's body
finishes closer to the next iteration's register homes. There is also a
localized redundancy: `mov slot,%rsi; load other_slot; mov %rsi,slot` on the
backedge, with the entry path likewise loading the value before storing it
back. A stack-content-based redundant-store cleanup is small-to-medium
scope, provided every incoming path proves the same contents. Trace why
reconstruction/late cleanup leaves it before choosing a pass. Changing the
schedule or loop allocation is larger and needs the full regression ledger;
no victim-cost change follows merely from the presence of a spill.

Preservation cases from the paired profiles:

- **tak and fib:** llpc's base cases return before saving registers, whereas
  llc sets up the frame first. Keep cold-frame and early-return tests when
  changing callee-save opening costs. tak's recursive arm has additional
  explicit stack traffic; total instruction savings still favor llpc.
- **Byte sieve:** llpc indexes the marking store with the register whose
  low half was just updated. llc first copies that low half to another
  register. Preserve zero-extension knowledge and address-operand reuse.
- **Bit sieve:** llpc shares the masked bit index between BT and SHLX;
  llc repeats the copy and mask. Keep this as a counterexample when
  changing demanded-bit or mask placement rules.
- **Spectral norm:** llpc shares the common integer base for adjacent
  triangular-index products; llc recomputes it. Scalar FP operations match.
  Preserve this integer-expression sharing without claiming a latency win.
- **Puzzle:** llpc and llc have effectively equal hot vector-loop counts.
  Clang's second IR optimization narrows the induction and avoids wide-index
  shuffles. This is an optimizer/vector lead for that workstream, not
  evidence of a large backend gap between llpc and llc.

The current Ackermann loop retains the previously documented LEA argument
formation win: `lea -1(%rax),%esi` replaces `dec %eax; mov %eax,%esi` on
recursive calls. Preserve that case when changing ties or argument copies.
The current profile also executes an alignment NOP where llc takes a loop
entry jump; those cancel in instruction totals. Treat the layout advantage
as a taken-branch observation, not an extra instruction saving or a new
latency claim. The exact count decomposition is in the benchmark log;
[the existing Ackermann discussion](doc/llvm_comparison.md#ackermann-avoid-rotating-a-frequently-entered-recursive-loop)
describes the corresponding paths.

Cold-code follow-up: the HUF repeat wrappers copy stack arguments through
GPRs and open callee-saved registers where llc uses a vector copy and a direct
constant store. This is a medium-effort ABI argument-copy/coalescing lead,
with little executed work in these workloads. The largest static doubleFast
variant expansions are separately recorded in the log; an unexecuted
`dictMatchState` variant is a footprint observation, not hot-path evidence.

### LLVM integer C: ranked follow-up leads

The completed shared-IR sweep and its coverage audit are in the linked
benchmark-log entry. The absolute ranking below prioritizes emitted-code
problems, with the large percentage cases called out separately. It is not
a ranking of expected cycle savings. The suite's `bmm` was accidentally
included: its matrix kernel is floating point, so its evidence is ancillary
to this integer workstream. Mixed applications remain useful for their
integer mechanisms; do not claim their FP/vector work as scalar coverage.

- **Huffbench `compdecomp`: narrow the bit accumulator, preserve comparison
  flags, and fold scaled addresses.** This is the largest whole-program
  instruction excess. The encoder uses `xor %edi,%edi; test ...;
  setne %dil; add %edi,%r10d`; llc keeps the accumulator byte-sized with
  `test ...; setne %r8b; or %bpl,%r8b`. The decoder's table search ends in
  `cmp %r11,%rsi; jb search; cmp %r11,%rsi; jne decode`; llc reuses flags
  across the branches. llpc also uses `mov node,tmp; add tmp,tmp` before
  forming the alternative child addresses, versus llc's scaled LEAs.
  Small-to-medium work for each isolated combine, medium for byte-width
  propagation. Trace the first pass losing the usable flags; preserve both
  branch conditions and all non-byte uses. Executed alignment padding
  offsets part of the comparison difference in this build, so count the
  whole paths rather than adding local savings blindly.

- **Lua `luaV_execute`: dispatch residency and address formation.** This
  is a large function loss hidden inside a whole-program win. llpc saves
  the bytecode pointer and decoded field around dispatch (`mov
  %r15,0x20(%rsp)` and `mov %r14,0x58(%rsp)`); llc saves its next-bytecode
  pointer but keeps the decoded field in a register. That is the larger
  dispatch allocation and reconciliation study. The decoded operand fields
  became one shift and an already scaled mask (doc/isel.md, masked right
  shifts; benchmark log 2026-11-03), which halved the function's gap. What
  is left:
  - **Spills:** the rsp-relative stores around dispatch.
  - **LEA attribution audited:** the dominant destination-pointer and
    bytecode-PC LEAs correspond to llc ADDs, and both compilers materialize
    the jump-table base. Required helper pointer arguments account for
    other sites. A reduced conditional address fold removes some LEAs but
    adds exactly as many moves and increases executed bytes, so retain the
    matcher. See the benchmark log, "Lua LEA attribution; conditional
    folding rejected". Further work should explain complete path costs,
    rather than rank the LEA category as avoidable instructions.
  - **Smaller items:** extensions and taken branches.
  RBP is also a live program pointer here: RBP-based traffic must not be
  relabelled as spills.

- **Netbench URL `find_destination`: backedge homes and layout.** llpc
  copies `%rsi` to `%rbx` and `%rax` to `%rcx`, jumps to the header, then
  copies `%rcx` back to `%rsi`. llc uses a conditional backedge and a single
  `%eax` to `%r15d` copy. llpc keeps the comparison limit in a register;
  llc's `cmp 0xc(%rsp),%ecx` is folded, so fewer stack reads does not imply
  fewer instructions. Medium-to-large effort: trace loop argument homes,
  reconciliation and layout together. Do not turn this observation into a
  general eviction-cost change.

- **8b10b `runTestbench`: avoid breaking an argument-register tie.** llpc
  emits `mov (%base,%index,4),%esi; mov %rsi,%rax; shr $8,%eax;
  movzbl %sil,%edi; mov %rax,%rsi; call calc`. llc orders the byte extraction
  first and then shifts `%esi` in place. A small reduced scheduling/tie
  reproducer should distinguish schedule choice from allocator repair;
  medium effort to fix safely. The companion `calc` retains
  `mov; shr $18; and $1; cmp`, where llc uses `bt $18; mov; sbb $0`
  to compare a bit with a boolean. That is a separate medium-effort flag
  idiom requiring a proof of the boolean range and correct carry use.

- **Evalloop `eval`: copies on address-taken dispatch joins.** This is the
  largest whole-program percentage loss. A typical llpc handler passes
  through `mov %r15,%rdx; mov %r13,%r15`, then the shared block reverses
  them with `mov %r15,%r13; mov %rdx,%r15`, before another jump to the call.
  It also moves the opcode through `%r14` back to `%rdi`. llc sets `%edi`
  and jumps directly to the common call, retaining the bytecode pointer
  in `%rbx`. llpc loads an indirect target then jumps through its register;
  llc folds that load into `jmp *(table,index,8)`. Large join/coalescing
  investigation, with the indirect-memory jump as a separate medium
  selector lead. Preserve address-taken block identities and every
  incoming value; ordinary CFG-only edge reasoning is insufficient here.

- **Salsa20:** the LLVM suite confirms the external kernel's copy-heavy
  loop with less explicit stack traffic. Reuse the reconciliation and
  redundant stack-store leads above; its driver's improvement partially
  hides the kernel loss. Do not count this as an independent root cause.

- **DES `des3_crypt`: table-address residency.** Free-width bitwise
  demotion now exposes the narrow permutations and rotates. A wide right
  shift stays wide when meaningful high bits enter the observed word.
  Repeated `lea table(%rip),tmp; xor (tmp,index,8),acc` remains: llc retains
  several table bases. Confirm sharing and investigate residency of table-address
  values against live data and callee-save setup; indexed x86 operands cannot
  also use RIP-relative addressing. This is not a stack-reload loop. Include
  the XXH constant-materialization and fast-compression countercases from
  the external review in the allocator regression ledger.

- **Anagram `FindAnagram` and spiff `G_do_miller`: path-sensitive residency.**
  The guarded second signature read is now sunk to the acceptance path
  (doc/placement.md). The anagram reject loop still reloads a carried stack
  value that llc retains. Both sides store the evolving result state, so
  those stores are not unique llpc spills.
  In spiff, the `_Z_myalloc` call has several llpc save/reload pairs versus
  llc's narrower preservation sequence. Large allocation/placement study;
  identify the actual victim and next-use paths before proposing a shared
  heuristic. Same-name regressions alone are not common-cause evidence.

- **Four-in-a-row `value`: recognize a mask-subset predicate.** Repeated
  `mov mask,tmp; and bits,tmp; cmp mask,tmp; cmove` contrasts with llc's
  `andn mask,bits,tmp; cmovne` using the complement test. llpc also reloads
  more masks. Medium predicate/flags combine with a separate residency
  investigation. FP scoring operations surround these integer predicates;
  leave arithmetic transformations to the numeric workstream.

- **SIBsim4 `link_msps`: narrow vectors and unused work on reject paths.**
  llpc loads adjacent fields separately and forms scalar differences before
  the rejection branch; llc loads the pair as a qword, reuses the fields,
  and uses `vpsubd; vpabsd` on the accepted path. llpc instead expands ABS
  to `mov; neg; test; cmovs`. Hand the packed part to the vector workstream;
  retain a medium scalar scheduling/demand-placement lead for values needed
  only after rejection. Do not infer that scalar spill tuning fixes this.

Additional percentage cases worth reduced tests:

- **Stanford Perm and Lua `luaL_addlstring`: frame placement can lose too.**
  llpc puts a frame before Perm's base-case branch and before Lua's empty-
  string test; llc tests first. Medium-to-large save-region/allocation work,
  gated by the opposite fib/tak and Lua return-path wins below. In Perm's
  `Permute` (rechecked 2026-12-02 on f6d7ed96) the frame follows from
  placement's CMP/SUB merge: the IR tests `n == 1` in the entry and
  computes `n - 1` only on the recursive path; the static estimate makes
  the base case unlikely, so the merged `sub` goes into the entry, `n - 1`
  lives in a callee-saved register from there, and shrink-wrapping cannot
  sink the frame past the test that half the calls leave by. With a
  profile both decisions see the real share and llpc executes fewer
  instructions than llc; a fix without one would have to price the
  register and frame a merge pulls above a frame-free exit.
- **Stanford Treesort:** llpc has `mov field,tmp; cmp tmp,key; jg ...;
  cmp tmp,key; jge ...`; llc folds the load and reuses comparison flags.
  It also preserves insertion state across malloc more economically.
  Medium flags/folding lead; call preservation is a separate larger task.
- **Large fasta:** llpc advances both an index and a table pointer while
  searching; llc advances the pointer and loads the selected character at
  its final displacement. Medium strength-reduction/use-rewriting lead.
  The floating-point comparison is unchanged in the inspected search loops.
- **Rijndael `decrypt`:** the executed decryption path shows repeated table
  base materialization and `mov; shr $8; movzbl` versus llc high-byte reads.
  Reuse the DES and high-byte encoding leads, including REX restrictions.
  The separate `encrypt` function is not executed by this workload.
- **nbench `MoveMemory`:** llpc lowers the tail memory intrinsic to
  `push; call memmove; pop; ret`; llc uses `jmp memmove`. Small-to-medium
  tail-call propagation lead, with ABI/unwind tests. This is wrapper work,
  not a claim about libc's copy loop.
- **dbms `penalty`: copy width implemented.** Byval and small memory
  intrinsics share access planning, feature/tuning gates and store budgets.
  Stack addresses are selected directly; scalar spill width remains separate;
  FP volume calculation is unchanged. This may also cover the older zstd
  wrapper shape, without an external-suite measurement in this task.
- **SQLite:** the dispatch loop has extra preservation and separate
  load/extend paths, but both compilers spill there. The program wins overall
  despite `sqlite3VdbeExec` losing. Large follow-up requiring opcode-path
  comparisons, not a blanket allocation change from its static size.

### LLVM wins to preserve

Candidates for `doc/llvm_comparison.md`, with numbers and qualifications in
this round's log:

- **fib and tak:** the paired loops confirm the external suite's frameless
  base-case win. Preserve the contrast with Perm and Lua empty-string losses.
- **Lua `luaD_poscall`:** llpc tests the hook flag before setting up the
  exceptional frame; llc saves registers and allocates it unconditionally.
  The common result-copy loops perform the same work.
- **Lua `luaH_get`:** llpc uses a comparison tree and avoids unconditional
  callee-save traffic; llc uses a jump table after saving registers. The
  numeric-key path also reuses the scalar conversion result. Do not call
  this a universal preference for branches over jump tables: key distribution
  and rare generic paths matter.
- **ReedSolomon `rsdec_204`:** llpc uses `imul $255; sub` for a remainder
  reconstruction where llc uses `mov; shl $8; sub; add`. The matched paths
  establish a selection win, not a blanket IMUL latency advantage.
- **Ancillary bmm:** llpc forms `lea 1(base,index),tmp` where llc has
  `lea (base,index),tmp; inc tmp`. FP FMA work matches. Share the integer
  address-combine guard with the numeric workstream rather than counting
  this floating-point workload as primary integer coverage.

Static-only priorities stay separate. ClamAV's large decompressor expansions
are mostly unexecuted by the supplied input, and its biggest static function
barely runs. Footprint evidence is real, but runtime coverage does not reach
those inner loops. See the log's explicit cold-function list before ranking
these ahead of the demonstrated hot paths.

## Leads 2026-10-22 floating point and C++

Measurement and assembly review on `16709397`, without compiler changes.
The dated floating-point/C++ entry in `doc/benchmark_log.md` holds the
instruction counts, paired assembly excerpts and reproduction commands.
These are leads for experiments, not claims about cycles. TSVC belongs to
the separate vector review and is excluded here.

### Investigation order

The log ranks individual workloads by absolute and relative instruction
excess. For experiments, group related mechanisms and prioritize evidence
that isolates a change; the final C++ application batch is attributed in the
follow-up below:

| Priority | Mechanism and strongest cases | Effort |
|---|---|---|
| First | Short-row/unroll-edge setup and carried-register copies: SciMark SOR, CrystalMk and mafft; AMGmk relaxation spills (sparse rows and Linpack setup done, L9/L10) | Medium/high across LSR, placement and allocation |
| Done | Negative FMA addends: SciMark FFT, ffbench and miniGMG | Signed scalar/packed forms and safe load folding; see the follow-up log |
| Done | Memory broadcasts: matmul and beamformer | Floating splats selected at the original scalar read; see the follow-up log |
| Next | Immutable loads and call preparation: almabench, fbench and Whetstone | Medium state/alias proofs and placement |
| Next | C++ hot helper overhead: functionobjects comparator and Spirit shared-count/reference handling | Small/medium ABI, tail-call and RMW coverage |
| Then | Wider shuffle retention and scalar-predicate masks: McCat matrix and Olden power | Medium/high legalization, smaller local select rules |
| Separate integer case | Nussinov accumulated-maximum join preferences | Medium allocation/edge placement |
| High relative cost, smaller budget | Basicmath fp80 and exception selector elimination | High x87 design; small/medium EH proof |

### Floating-point leads

- **Remainder-loop setup: Linpack `main`.** Done (vector/media L10):
  strength reduction keeps the resume index as the narrow loops' counter
  instead of rebuilding pointer bases and a trip count. Left for
  allocation: the resume index and the bounds still go through the stack.
- **Load/splat fusion: `matmul_f64_4x4` `wrap_mul4`: implemented.**
  Floating scalar loads now supply full memory broadcasts at their
  original read point. Shared scalar/narrow users read the same value,
  including across aliasing output stores. The follow-up benchmark log
  records the paired assembly and instruction counts. Integer and
  whole-vector shared-load matching remain separate follow-ups.
- **Immutable coefficient loads across libm calls: almabench `planetpv`.**
  llpc loads constant-table coefficients before `sin`, spills them across
  the call and reloads them into separate arithmetic instructions. llc
  folds those table reads into arithmetic after the call. The IR tables
  are constant globals. Investigate state-independent modeling of proven
  immutable reads and address retention across calls; do not move arbitrary
  mutable loads past a call. `x86/isel/__init__.py` currently requires an
  independent load to cross such a barrier. Medium effort, with alias/state
  proofs and focused call-boundary fixtures. Library instructions dominate
  the whole program, so use the whole-process result alongside the client
  assembly improvement.
- **Lane construction: Ooura FFT `cftmdl`.** The whole program executes
  fewer instructions with llpc, masking this function's remaining loss.
  llpc constructs paired lanes with duplicate-plus-shuffle sequences where
  llc uses unpack. The separate scalar-product negations now fold into
  signed FMA forms, with `fourn` below. Lane concatenation remains a
  small/medium follow-up; the larger static function gap includes cold
  paths and should not set the priority by itself.
- **Forward a just-stored value: ADI's backward substitution in `main`.**
  llpc reloads the result stored by the first unrolled step; llc retains it
  and folds the next coefficient load into multiplication. The IR addresses
  are differently written GEPs for the same array element. Prove equality
  after affine-address normalization, then forward the stored scalar through
  the state chain. This gives item 22 a non-TSVC case. Medium effort;
  preserve alias and intervening-effect
  checks rather than assuming arbitrary neighboring iterations are safe.
- **Perlin hash loads:** separately sign-extended memory loads can fold
  into `movslq` from memory. This is a small/medium selection lead shared
  with AMGmk. The complete function uses fewer stack accesses despite
  executing more instructions; do not diagnose this as a spill regression.
- **Call preparation and scalar idioms: `Misc/mandel`, function `mandel`.**
  Native NaN tests now self-compare instead of materializing zero. A sole
  scalar volatile read folds into `fadd` at its original state position,
  preserving its width, address and input/output state. Equal-demand call
  operands follow ABI argument order, removing the extra `hypot` argument
  copy and reload. The follow-up folds shared scalar pool constants in
  clobbering loops and puts a subtracted quotient's sign into its constant
  divisor, exposing the add's memory operand. Exceptionally cold recovery
  arms in natural innermost loops with a call on every completed iteration
  stay out of rotation and return beside the loop's hot members,
  removing the hot pixel setup jump. The remaining invariant restores on
  incoming edges and full-XMM scalar spill carriers are allocator proposals
  in `doc/regalloc_ideas.md`; values still spill across `hypot` because they
  live on. The long column-exit encoding remains a layout tradeoff. The
  dated Mandel entries in `doc/benchmark_log.md` record the
  complete gates, local regressions, padding tradeoffs and SPEC fallbacks.
- **FMA ties versus scheduling: `flops-7`, function `main`.** llpc copies
  each factor before a tied FMA because the original is still needed for
  packed-lane construction. llc constructs and consumes those lanes first,
  then overwrites the dead factor directly. There is no hot stack traffic.
  Medium effort: account for destructive ties when scheduling, but preserve
  the option to start the divide early when its latency matters.
- **Invariant eviction and reload folding: `flops-6` and `flops-8`.**
  The repeated carried-step store and adjacent independent reloads are
  addressed: carried invariants spill at their entering definition and
  adjacent single-reader restores fold after allocation. Item 24
  retains the header-residency question and nonadjacent or commuted folds.
  Remaining work must account for peak tie pressure and scalar upper-lane
  facts when commuting VEX arithmetic. Keep all three flops cases as guards
  for changes in admission and reload placement.
- **Scheduling across libm calls: fbench `trace_line`.** llpc prepares a
  later `asin` argument before an earlier call, carries intermediates
  through stack slots, and uses standalone reloads. llc prepares the later
  argument afterward with folded arithmetic operands. Review placement and
  folding together; the observed `asin`/`sin`/`tan` call counts agree.
  Medium effort, with whole-process impact diluted by library work.
- **Negative FMA addends: SciMark FFT and ffbench `fourn`: implemented.**
  Selection now absorbs product and addend signs into scalar and packed
  FMADD/FNMADD/FMSUB/FNMSUB, including memory forms and existing tie rules.
  Propagation through products and splats retains rounding points and
  shared signs. Load folding checks the actual FMA's dependencies when
  an intermediate negation disappears. MIR captures and an LLVM runtime
  checker cover signed zero, NaNs, fused rounding and aliasing stores.
  The follow-up measurement in `doc/benchmark_log.md` records the corpus
  results and remaining gaps. Allocation remains unchanged. Ooura's lane
  construction and miniGMG's address-pressure gaps remain separate leads.
- **Narrow before vector multiplication: BiCG and GEMVER initialization.**
  llpc expands a wide integer multiplication and then extracts the low
  lanes; llc narrows first and uses `vpmulld`. The FP kernels themselves
  have similar instruction counts. Medium effort in vector demanded bits
  and truncation propagation, coordinated with the vector review. Keep
  initialization separate from the numerical kernel when evaluating it.

SciMark `LU_factor` independently repeats the Linpack cleanup/base-setup
problem around otherwise matching vector bodies.

The Linpack cleanup observation independently agrees with vector/media
lead L10; the completed FMA-addend work also covers that review's miniGMG case.

### Application leads

- **AMGmk, sparse multiply and relaxation:** extension folding and the
  accumulator copies of the skipped unrolled path are done (vector/media
  L9), and `hypre_CSRMatrixMatvec` matches llc. Left for allocation: the
  relaxation's two base reloads and `jmp` on its skip edge. Medium.
- **Beamformer, `begin`: memory broadcasts implemented.** Complex FIR
  coefficient loads now use direct broadcasts, including short float
  vectors. The lane swap still uses a constant-mask byte shuffle where
  llc uses an immediate shuffle; that separate local selection opportunity
  remains. The memory-broadcast log records the verified loop changes.
- **SMG2000, `hypre_CyclicReduction`:** both compilers spill stencil address
  bases, but llpc also spills the hot trip counter and reloads a stride
  separately instead of folding it into the increment. Large row-entry
  base construction compounds the problem. Medium/high address-pressure
  and allocation work; a local reload fold is a smaller independent lead.


- **SciMark sparse rows: copies for a path that is not entered.** Done
  (vector/media L9): the accumulator copy for the skipped unrolled path is
  gone, the bounds load with `movslq`, and `SparseCompRow_matmult`
  executes as many instructions as llc's.
- **SciMark SOR: loop-carried integer and FP copies.** The unrolled body
  computes a new index in another register, then copies it into the header
  register on every backedge; llc updates in place. Its scalar cleanup
  likewise copies an FMA result into the carried accumulator instead of
  selecting the tie/form that writes it directly. Medium-effort header
  coalescing and FMA tie placement. Numerical arithmetic agrees.
- **mafft `G__align11_noalign`: redundant IV and score copy.** The DP
  arithmetic agrees, but llpc advances an extra input pointer beside its
  shared byte index and copies the carried FP score on the backedge.
  Its character-score conversion loop similarly has separate pointers
  where llc uses one scaled index. Medium-effort LSR/redundant-IV and
  header coalescing. The other alignment routine wins enough to hide this
  function loss at program scope; no hot-spill diagnosis is justified.
- **CrystalMk short rows: setup and spills around matching arithmetic.**
  `Crystal_Cholesky`'s dominant remainder loops and `Crystal_div`'s main
  unrolled loop have matching instruction counts; llpc spends more on
  row setup, base reconstruction and state transfers. A common path saves
  a live register, zeroes it, stores the zero index, then restores the
  register, before later reloading the index. Minimize that spilled-constant
  sequence separately from the medium/high-effort LSR/allocation-pressure
  work. Related to Linpack and the existing short-row leads; the displayed
  zero sequence does not explain the entire gap.
- **Olden power: scalar predicate to vector select.** `optimize_node`
  builds an all-bits mask through scalar sign extension, byte shuffle and
  lane extension, then AND/ANDNOT/OR. llc broadcasts the predicate byte,
  shifts only the lane sign bits and uses BLENDV. Small/medium effort for
  a dedicated scalar-condition vector-select rule; preserve unordered FP
  predicate behavior. Constant reloads, FMA ties and backedge copies also
  contribute, so the mask rewrite is only part of this gap.
- **McCat `MultMatrixHPoint`: width lost through a transpose.** A wide
  load followed by strided column shuffles feeds legal YMM multiply/FMA
  operations in the IR. llpc computes two XMM halves; llc retains YMM
  arithmetic after permutes/unpacks and folds broadcasts from the byval
  argument. Medium/high effort in shuffle legalization and width retention,
  related to vector/media lead L1, plus the smaller memory-broadcast case.
  This explains the largest function in a high-percentage program gap;
  other object/traversal routines contribute too.
- **Basicmath `SolveCubic`: fp80 scratch traffic.** Internal extended
  precision uses the balanced x87 pseudos documented in `doc/x86_isel.md`:
  local expression trees now fuse into one balanced pseudo, keeping their
  intermediate values on the x87 stack. Costed regions retain one value
  across shared expressions and compatible block arguments, and another in
  a local ten-byte spill. Their XMM copies disappear where all uses can read
  the x87 homes. Scalar x87 call results with local x87 readers use
  private frame homes, and x87 readers load constants directly. General
  spill homes for other live values and scheduling more residents remain
  follow-ups. Preserve extended precision and the empty-stack invariant
  at calls.

miniAMR repeats the vector seed-broadcast and short-row setup patterns;
miniGMG `smooth` now uses the signed FMA forms. Its `DoBufferCopy`
address-pressure gap remains only partially attributed. Keep that and
miniAMR as follow-ups after the larger, more isolated cases above.

### C++ leads

- **Spirit shared-count constructor: hot tail call and cold argument.**
  `boost::detail::shared_count` from `weak_count` prepares the exception
  allocation size on the successful path and calls mutex unlock followed
  by a return. llc leaves the constant on failure paths and tail-jumps to
  unlock. `_match_tail_call()` rejects both a discarded non-void result in
  a void caller and any function with an alloca; this function has cold
  exception-object allocas. Medium effort: prove ABI compatibility and
  absence of live local-storage arguments, then extend eligibility. Keep
  exception-only constants on their demanded paths. A hot case for item 26.
- **Byte-return boolean materialization: functionobjects comparator.**
  `_Z19less_than_function2dd` returns a `zeroext i1` comparison. llpc
  pre-zeros the whole return register before SETCC; llc writes only the
  low byte. Trace demanded ABI return width through boolean materialization
  before SETCC fixup, preserving widening when a caller needs it. Small/
  medium effort, with zeroext/signext and wider-consumer fixtures. The
  surrounding quicksort wins overall, so program totals hide this lead.

- **Spirit reference-count decrement across unlock.** `get_definition`
  loads/copies/decrements/stores the count and retains the old integer
  across the unlock call for a later test. llc uses memory DEC and carries
  its boolean result across the call. Medium effort in RMW folding plus
  predicate placement, preserving mutex and memory ordering. Pointer/result
  spills also differ; do not attribute the entire function gap to the RMW.
- **C++ random-number loop: carried-register mismatch.** The unrolled
  remainder arithmetic agrees, but llpc copies its final state into the
  header's register each iteration; llc keeps the carried state in one
  register throughout. Medium-effort header/backedge coalescing around
  implicit multiply constraints, with no hot spills. Lower priority than
  the FP and hidden C++ function gaps.
- **Exception microbenchmark: redundant single-catch selector test.**
  `hi_function`/`lo_function` keep a selector comparison on entry to a
  landing pad with one typed catch and no cleanup; llc enters the catch
  directly. Small/medium effort to prove the selector from the personality
  and LSDA contract, with cleanup, multiple catches and forced unwinding
  kept distinct. High relative difference, small absolute instruction budget.

### Integer workload in the Polybench selection

**Nussinov `main`: accumulated-maximum join preference — implemented.**
An ordinary join now exposes its known loop-header destination to the
definitions feeding it, before its first incoming arm has seeded a home.
Existing tied/commutable preferences keep the accumulator in that register;
the converted final cmov copies only when the candidate wins. See
doc/benchmark_log.md, "retain Nussinov's carried maximum through an
unallocated join". The next largest cost, unpacking floating-point bits
into scalar fields only to rebuild a vector for serialization, now becomes
a bitcast of the original bits. See "fold Nussinov's serialization back
into a vector" in the same log. Residual stack/address copies fall below
the focused task's stopping threshold and were not pursued. The measured
branch bias is workload evidence rather than a proof that every maximum
reduction has that bias.

### Leads where llpc executes fewer instructions

Candidates for `doc/llvm_comparison.md`, with the scope caveats retained:

- **SciMark `Random_nextDouble`:** llpc reuses SUB flags through LEA and
  folds the vector decrement constant from memory; llc inserts a TEST and
  materializes an all-ones vector. Extra index extraction partly offsets
  those wins. Preserve this comparison beside SciMark's FP-kernel losses.
- **SmallPT `radiance`:** llpc spills ray components on the unexecuted
  library-square-root fallback; llc spills several on every entry. Preserve
  this cold-spill placement while addressing the remaining FMSUB patterns.
  Random, recursive and libm call counts match; this is not different path
  sampling.
- **C++ ray tracing, `Group::intersect`:** llpc delays callee-save stores
  until the path that visits children and places VZEROUPPER before the
  child loop. llc pushes more saved registers on every entry and executes
  VZEROUPPER before each virtual call. Preserve both save placement and
  upper-lane state handling when comparing these equivalent call paths.
- **C++ loop-invariant division microbenchmarks:** llpc divides at full
  width directly; llc checks for a narrow fast path before each division.
  llpc executes fewer instructions, but llc may win divide latency. Keep
  this as an explicit instruction-count-versus-latency comparison, not a
  recommendation to remove the guard without timing.
- **C++ recursive Fibonacci:** the base case returns before creating a
  frame with llpc; llc saves/restores registers on every entry. Recursive
  call counts and the hot recursive loop agree. Preserve this frame-placement
  win when changing allocation and return handling.
- **C++ functionobjects, function-pointer quicksort:** llpc reloads the pivot
  directly into comparator argument registers, while llc reloads into an
  intermediate register and copies it before each call. llpc also returns
  from the base case before creating a frame and avoids maintaining an
  extra distance induction variable. Comparator call counts agree; this is
  an ABI placement, frame placement and loop-control comparison.
- **SYR2K, SYRK, LU, Cholesky and Gram-Schmidt:** gather-address induction keeps scalar
  bases and vector byte offsets instead of rebuilding full vector addresses
  with expanded multiplication. LU and Cholesky wins chiefly occur in
  initialization; SYR2K and SYRK demonstrate the same advantage in their
  numerical update kernels.
- **Spectral norm:** reuse of related index expressions and fewer induction
  variables reduce instruction count, but llpc performs more integer
  multiplication. This is a strength-reduction cost tradeoff to measure.
- **Mandelbrot variants:** `mandel-2` avoids an induction-register copy by
  placing a flag-preserving update after the comparison. This is separate
  from the losses around libm calls in `mandel`.
- **`flops-3`:** loop rotation avoids an unconditional backedge jump; the
  floating-point arithmetic and copy counts are otherwise comparable.
- **N-body:** fewer saved registers and simpler loop/index maintenance;
  executed alignment padding also contributes, so do not attribute the
  whole difference to arithmetic or register allocation.

### C++ application batch: paired-loop attribution complete

The follow-up attribution is in the dated C++ loop entry of
`doc/benchmark_log.md`, including exact deltas, paired snippets, addresses,
coverage and artifact paths. It analyzes the original measurement snapshot,
not current main; re-reduce each lead before implementation. Signed FMA and
floating scalar memory broadcasts, load-extension folding and shift-count
mask selection have since landed or been measured separately. No allocator
changes were made in this review. Both
emitted hot paths were inspected, with class totals as supporting evidence.

Largest application gaps first; the log separately ranks whole-program and
function percentages. Effort is an initial estimate for a guarded reduction,
not a commitment to replace an entire hot function.

| Priority | Workload and function | Verified mechanism / next reduction | Effort |
|---|---|---|---|
| High | PAQ8p `ContextMap::mix1` | Recheck historical load/sign-extension and shift-count-extension cases against the newly landed folding and mask-selection work. Remaining addressing/control-flow costs need a reduction. | Small/medium |
| High | PAQ8p `Mixer::p`, `contextModel2` | Main vector bodies match in instructions per iteration; repeated max/rounding setup, wide-factor multiplication and surrounding copies remain. | Medium |
| High | Bullet support-point scan, stackless ray walk | Scalarized short vectors, eager FP blend chains and scalar predicates rebuilt as vector masks; packed compares/conversions survive in llc. Shares the vector/media legalization lead. | Medium/large |
| High | Minisat `Solver::propagate` | Duplicate bit test and predicate materialization on the common watch path, consumed only on a less frequent path; end-pointer copies also differ. | Medium |
| Done | Life `living::sums` | The exchange of a caller's entry value at a call keeps the inputs in callee-saved registers (2026-11-06). | - |
| High | HACC gravity kernels | Explicit fast/contract/reciprocal permissions are not used for multiply/add contraction and reciprocal-square-root refinement; constants and accumulators add pressure. Keep strict-FP behavior separate. | Medium/large |
| Medium | HPCCG `HPC_sparsemv` | Main multiply body matches; round-down shifts/masks, duplicate zeroing and tail/edge setup add work per row. | Small/medium |
| Medium | tramp3d momentum/energy loops | Separate induction registers and repeated index extensions; boolean masks where predicate subtraction suffices. Preserve wrap and extension semantics. | Medium/large |
| Medium | miniFE coordinate generation | Scalar compare/cmov/address chains versus packed predicate arithmetic. Coordinate with the vector/media lead. | Medium/large |
| Medium | miniFE gradients/Jacobian | Shared whole-vector loads and lane splats leave many partial results live; llc uses scalar broadcasts and memory arithmetic. Outside the scalar-load broadcast fix. | Medium/large |

Additional local leads include losses inside applications that win overall:

- **Hexxagon boolean conversion:** two independent memory comparisons and
  boolean results versus a load/OR/nonzero test. Preserve load ordering;
  small/medium combine. Its `getBit` also subtracts the register width before
  a shift whose hardware count already masks those bits; do not disturb the
  beneficial cold-default placement while simplifying that arithmetic.
- **Lambda `var_node::reduce_vars`:** an indirect call followed by return
  versus an indirect tail jump. Prove ABI/unwind legality; medium.
- **Obsequi `pack_safe`:** `x & -x` is now BMI1 `blsi`, as llc selects it;
  other spills/control flow remain.
- **PENNANT `calcVols`:** the historical negative-addend FMA mechanism is
  addressed; FP predicate accumulation still uses boolean materialization
  and addition versus flags-based accumulation. Medium, with NaN/condition
  semantics checked independently.

Additional coverage and limits:

- ALAC encode has scalar predictor bodies on both sides with different
  pointer/coefficient spills; `dyn_comp` offers a predicate-arithmetic
  reduction. Start with the pointer/coefficient pressure and that idiom.
- CLAMR wins overall, but FP-selected payloads move through GPR conditional
  moves in the large finite-difference function. Reduce the cross-bank
  pressure case; the net result mixes several other improvements.
- Ocean's initialization has the same call-survivor issue as life, with
  lower weight and allocation-library calls.
- Employ and hbd have very low executed weight in these inputs. Their local
  percentages are supporting evidence, not high-priority timing targets.
  Kimwitu's printer/switch gap is mixed and still needs a narrow reduction.
- Primes' dominant filter body matches in instruction count. No new lead.
- Preserve the verified wins: cold defaults and path-local register
  preservation in Hexxagon/Lambda/city/hbd, direct zero predicates in simul,
  and selected-exit constant materialization in ALAC decode. The mechanisms
  and their limits are also recorded in `doc/llvm_comparison.md`.

All application workloads received a paired assembly review; this does not
claim exhaustive attribution of every function or every instruction. In
particular, Bullet contact conversion and CLAMR retain mixed effects, and
some historical FP differences are already addressed by subsequent work.

## Leads 2026-10-24 compile time

Ranked by share of `llpc` CPU time over a 17-unit corpus of large modules
(gcc, gobmk, zstd, tramp3d-v4, sqlite3, lua, ClamAV) on main da183a8d
with this branch's fixes; measurements, profiles and the corpus are in
doc/benchmark_log.md (2026-10-24, "compile time: verifier use lists").
Done there: each operand's use-list membership checked once, and indexed
for long lists; the allocator's register pressure computed once, only for
the blocks of loops. Earlier: flow initialization in CFG postorder and
LoopSimplify's predecessor order (2026-10-21), merged passes verified once
(2026-10-24). "Algorithmic" means the cost grows faster than the function;
"constant" means a linear walk that is merely slow.

1. **Verification, about 28% (constant; policy).** `check_function()`
   still runs after 23 passes per function, each a full walk: per operation
   the generic and MIR structure, constraint and spec checks (each with a
   context object and a closure), a dominator tree and the dominance walk
   (about 7% of all time before the merge), and after allocation
   `check_register_lifetimes()` (`_check_overlap`, `_live_outs`). Decided
   2026-10-25: `llpc` and `scripts/bench.py` keep full verification by
   default. Ways to make it cheaper: push contexts
   only when an error is reported (check first, describe on failure), and
   share the dominator tree between verifications of a function whose CFG
   did not change.
2. **Register allocation, about 25% (constant).** `compute_flow()` is the
   largest part (about 12% of all time): `_exit()` builds each successor's
   live-in summaries with `_shift()`, `dataclasses.replace()` and
   `_merge()`, a new frozen `Summary` per step, two or three per value and
   edge. Fusing the shift with the edge adjustments and constructing
   `Summary` directly instead of `replace()` keeps the algorithm. Register
   pressure of loop blocks remains about 6% on loop-heavy units, most of it
   `_match_count()`'s bipartite matching and `instruction_pressure()` per
   instruction; their results depend only on the instruction's constraints,
   clobbers and which operands cross, so they can be cached by that
   signature. Also: when `carry_loop_invariants()` changes the function,
   the pressure is measured again in full, though only the entering blocks
   and headers changed.
3. **Strength reduction, about 14%, most of it gobmk `readconnect.c`
   (algorithmic).** Recurrence description (`_merge`, `_warm_up`, `linear`)
   dominates `compute_connection_distances`; `_merge` drops provisional
   descriptions after each phi, and keeping them needs a proof about cycles
   (codex_3's note, 2026-10-21). Separately, `strength_reduce()` computes
   the function's loops twice and its dominator tree once per innermost
   loop (`function_loops()` in the driver and in `_prepare()`,
   `dominator_tree()`): O(loops × function size). LoopSimplify may add
   blocks between loops, so reusing them needs invalidation on CFG change;
   loop objects are also modified in place by `simplify_loop()`.
4. **Scheduling, about 12% (bounded search).** `schedule_pressure()` is a
   beam search with up to 20,000 evaluations per ordinary search of a
   block and 100,000 for its retries
   (`PressureScheduleOptions`); its cost is `step()` and
   `instruction_pressure()` (cached per operation and crossing set). Lower
   budgets change schedules, so that is a code-quality trade, measured
   with benchmarks. `schedule_adjacent()` and `schedule_pressure()` each
   compute liveness (under 1%): reusing it needs the live-out dicts' order,
   which feeds the search's value numbering, to stay the same.
5. **Edge-move hoisting, about 1.5% (algorithmic).** `hoist_edge_moves()`
   hoists one block per round, then rescans from the first block and
   re-solves register liveness from empty sets: O(hoists × blocks). Keeping
   the decisions identical needs the first acceptable block in order each
   round; an incremental solve must not keep registers a hoist made dead.
6. **The rest, constant.** Emission about 3%, selection 2%, `llvm2mir` 2%,
   parsing and output 3%, frame layout and stack contents about 1% each.
   Dataclass construction is about 7% of self time across passes.

### What still grows faster than its input (2026-12-14)

Found with generated initializers of growing size; none is the bulk of the
compile time of a real input we have, so each waits for one that needs it.

- **Descriptions repeated per loop.** `_remember_tested_invariants()` of
  `llvm_transform/strength_reduction.py` describes, for every loop, each
  value tested in a block above it (`_warm_up()`, `linear()` of
  `llvm_analysis/recurrence.py`): loops times tests in a long chain of
  loops. Either keep descriptions across loops and invalidate them as
  strength reduction rewrites, or skip those no loop asks for and accept
  slightly different code: describing a value ranks its terms, and the
  ranks order the additions built later.
- **Positions in long blocks.** `list.index()`, `insert()` and `remove()` on
  `block.operations` in `insert_before()`, `_fold_allocated_reloads()`,
  `_fold_unchanged_private_reload()` and `invalidate_operation()` walk the
  block for each inserted, folded or removed instruction. It takes block
  lists that know the position of an operation.
- **Allocator summaries.** `_shift()` and `_merge()` of `regalloc/flow.py`
  and the liveness sets touch every live value in every block: values times
  blocks where many values live through a long function.

## LLVM benchmarking-only coverage follow-up (2026-10-29)

The root-suite inventory, every missing target and the compiler diagnostics
are in the dated coverage audit of `doc/benchmark_log.md`. These are observed
first blockers, not promises that each program will compile after one fix.
Keep allocation changes outside this work. The user assigned 7zip and the
`disable-tail-calls`/`no-builtin-*` attribute issues to another agent; retain
them here for tracking, not implementation in this audit. Bitcode input
remains excluded by policy even after individual Halide blockers are fixed.
Prioritize reductions by effort:

1. **Packed high-word multiply intrinsic selection — small.** Halide blur's
   driver and bitcode use `llvm.x86.sse2.pmulh.w` and `pmulhu.w`. Select the
   signed/unsigned high-half packed word forms with the appropriate feature
   and exact memory-width rules. Reduce both signednesses and check extreme
   lane values against an independent LLVM checker. This does not address
   its separate shared-runtime attribute blocker.
2. **Honor `disable-tail-calls` — small/medium.** All Halide bitcode targets
   reject it on their shared runtime's `default_malloc`. Carry the function
   policy into every path that creates a tail call; test both suppression
   and normal tail-call selection. Do not simply ignore the attribute.
3. **Honor `no-builtin-memcmp` — small/medium.** MicroBenchmarks/MemFunctions
   rejects it on `RealMemCmp`. Preserve the actual library call, including
   through our own partial inlining and memcmp expansion. Add a function
   policy test and a runtime call-observer test; do not silently erase the
   benchmark's request to measure the library implementation.
4. **Wide XOR/OR equality networks — medium.** ClamAV's `cli_scanpe` in
   `libclamav_pe.c` has `i256` loads XORed with constants, ORed together and
   compared with zero. Existing wide equality legalization rejects the
   bitwise network. Reduce that shape before proposing arbitrary wide
   arithmetic support; preserve each load's access width and state ordering.
5. **Vector-result constant GEP typing — medium.** 7zip's `Alloc.c`, beginning
   in `VirtualAlloc`, uses vector constant indices into `g_HugePageAddr` and
   pointer-vector phis. `llvm_ir/gep.py` rejects the result type before machine
   selection. Model the vector result and then legalize its lane addresses;
   cover vector indices, vector bases, poison flags and constant expressions.
   Keep 7zip's calibrated benchmark mode excluded from fixed-work defaults.
6. **Alternative inline-assembly operands — medium/large.** Google Benchmark
   barriers produce `=*r|m`, rejected by our decoder. Affects Builtins/Int128,
   LCALS subset B/C raw and lambda loops, LoopInterchange, all LoopVectorization
   drivers and SLPVectorization. Choose a legal alternative while preserving
   indirect output storage, tied inputs, element types, clobbers and memory
   effects; do not remove the barrier just because its template is empty.
   Reduce a barrier from the saved IR before changing constraint selection.
   See also "8. Inline assembly" above for the related output constraints.

The passing image drivers and LCALS subset A checks are useful correctness
coverage, but their normal Google Benchmark commands calibrate the amount of
work. A future opt-in collection should state fixed iteration commands and
preserve every file VERIFY; distinguish exit-only smoke checks from output
oracles. They should not enter the default measurement set via an implicit
argument rewrite. No eligible SingleSource/MultiSource program is missing
from the current catalog; successful policy-skipped runs do not justify
removing their documented suitability exclusions.

## Strength reduction: ideas not taken (2026-11-01)

The Rust port's comparison listed ways our LSR output could improve
(`~/python_improvements.md`, triaged on `claude_2_lsr_ideas`; the report is
`~/bench_reports_keep/claude2_lsr_ideas.md`). These are left, with reasons:

- **Reuse program values for an expression** (SCEVExpander's
  `ExprValueMap` with `canReuseInstruction()`, which drops the flags that
  could make the value poison). Ours reuses nearby identical instructions,
  six back in the insertion block, invariants a dominating branch tested,
  and, for the registers of an exit compare's formula, a flag-free value
  found by walking up from the expression's leaves, else the compare's own
  operand (`_compared_invariant()`, claude_3_lsr_open; with it `_min_max()`
  takes selects against constants, which alone made heapsort's `main`
  rebuild its trip count). Other expansions still build anew: reusing a
  value elsewhere needs its flags dropped or its whole chain flag-free,
  and a map from descriptions to values rather than the bounded walk.
  Two ideas wait for that:
  - **LoopSimplify form for enclosing loops before LSR**, as llc's pass
    order gives it: expansion hoists into the outermost loop where a value
    is invariant, and without a preheader of its own that is a block that
    also branches past the loop (queens). In a new preheader the
    six-instruction window finds nothing, so values are rebuilt there
    (`zext %r` beside `%r64`). Queens' assembly kept its instruction
    count: MIR placement already sinks the speculated instructions.
  - **An outer recurrence the program computes** (`%rem = sub nsw 99, %k`
    in test/x86/loops/lsr_epilogue_resume.ll, `{99,+,-1}<outer>`) gets a
    new `lsr.iv` phi, as in LLVM 23. Reusing `%rem` means dropping its
    `nsw`, which our nearby reuse refuses for flagged instructions.
- **A reused phi whose description relies on `nsw`** (`_reusable_phi`:
  start `sext (add nsw %lo, 1)` described as `sext %lo + 1`) serves uses
  where it is poison and the expression is defined. LLVM reuses the same
  way. Dropping flags does not help: without `nsw` the phi computes a
  different value. Being sound means not reusing such a phi for uses that
  do not derive from it; no input has shown the case.
- **Post-increment start `a - s`** (`@rows_ok` in
  test/x86/loops/invariant_phis_check.ll): the same as LLVM 23. Starting
  at `a` and reading before the increment saves a `sub` before the loop
  but keeps the old and new counter live together in it, which costs a
  copy per iteration with two-address `add`.
- **Integer counters for a global base** (`phi ptr [null, ...]` with
  `ptrtoint`, test/x86/loops/short_rows.ll): the same as LLVM 23, and
  `ptrtoint` selects to nothing; the loop addresses `(%base,%iv)` either
  way.
- **Deterministic tie-breaks** in `_narrow_by_picking_winner_regs` and
  `delete_formula`: both follow LLVM, whose `RegUses` is an insertion
  ordered `SetVector` and whose `DeleteFormula` swaps with the last
  formula. A different order would lose parity with LLVM's decisions in
  ties, which `scripts/lsr_compare.py` relies on.
- **Folding constant expressions while reading, and a strict mode that
  checks what LLVM's verifier checks**: the reader keeps the text as
  written on purpose (`llvm_parse/parser.py:parse()`); neither changes
  code.

## gobmk training inputs on Genoa (2026-11-11)

llpc needs about 4% more cycles than llc on the eight 445.gobmk training
inputs at equal instruction counts (benchmark_log, "445.gobmk on Genoa"). No
single function exceeds 0.6 points: argument residency across a cold call
(`approxlib`), hot edge fallthrough and loop-edge copies (`matchpat_loop`),
stack traffic (`order_moves`, `do_play_move`), pointer update before the
dependent load (`popgo`). Each needs a controlled toggle and a ledger.

## Leads from the doom and zstd investigations (2026-11-11)

- doom `R_DrawSpan`: load independent lookup pointers ahead of the index
  arithmetic (1.3% of the program in a binary copy), within a pressure
  budget and without moving over aliasing stores. Not `or` versus `add`,
  the loop test or stack traffic. Needs a ledger. (`R_DrawColumn`'s add
  chain is one addition since `R_COMBINE_REPEATED_ADDS`; cycles to be
  confirmed on Genoa.)
- xz `lzma_mf_bt4_find` (+0.6 points, more stack accesses and instructions),
  zlib `longest_match` and `compress_block`: allocation and placement
  candidates, no isolated patch.
- Keep llpc's direct-branch trees for small switches (xz `rc_encode`, 1.45%
  over llc's table jump). Original five-command lowering and runtime guards
  are in `range_command_switch.mi` and its LLVM checker; no policy retuning
  is needed to preserve this measured win.
- zstd `ZSTD_compressBlock_lazy2_row` (+1.5 points on train: more `mov`, more
  unconditional jumps) and `HUF_decompress4X1_usingDTable_internal`.
- The xxh64 byte-load combine has independent original-IR regression coverage
  in `hash_byte_composition.ll` / `.mi`, including disjoint ADD fields and
  overlap/volatile rejection. Keep this hash advantage separate from codec
  and renderer performance.

## PGO and ThinLTO: where llpc loses more than llc (2026-11-13)

Under `--pgo train --lto thin` llc gains more than llpc on CPython and Doom
(doc/benchmark_log.md, "PGO and ThinLTO against llc on Genoa"). The frame
loads, stores and LEAs of `_PyEval_EvalFrameDefault` were its dispatch
(doc/regalloc_ideas.md, "Dispatches under a profile"); what is left
there: the dispatch block stores an argument it keeps in a register into
its slot every round, where a store in front of the calls that need the
copy would do, and the cycles on Genoa are to be measured. Leads: ackermann's
argument stored and reloaded around its recursive call where llc keeps the
decremented value in a callee-saved register (one instruction and a
store-to-load forward per call are left), pathfinder (1.41 against 1.02
without PGO). Doom's reversal has no per-function study yet. Selects
their profile predicts are branches now, as llc's (ks, fourinarow, half of
the profiled selects of Doom and CPython); the suites need their cycles
measured again.
