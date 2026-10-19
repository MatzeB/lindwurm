# TODO

## MIR verification

- Detect operation dependency cycles before scheduling, including state joins,
  data edges and mixtures of both, and report the operations in the cycle.
  The current verifier checks cross-block dominance and, after `SCHEDULED`,
  definition-before-use order; it has no explicit cycle check for unscheduled
  MIR. Treat block arguments as boundary inputs so legal CFG backedges and
  loop-carried values are not mistaken for operation cycles.

## Excluded: what not to do

Nobody works on these unless the user lifts the exclusion.

- `strictfp` and constrained floating point: we do not want to continue
  working on them for now. Few programs need them and the exception and
  rounding-mode model would touch every FP operation in MIR. `strictfp`
  functions stay refused for ordinary FP operations (doc/x86_isel.md,
  "Floating-point environment"), and the constrained intrinsics are not
  selected. What already landed (`llvm.get.rounding`/`set.rounding`, the
  attribute check) stays, but nothing builds on it.

- Inline assembly: frozen for now. The first version landed (doc/x86_isel.md,
  "Inline assembly"); the unsupported forms listed in item 8 (early-clobber
  outputs, memory operands of a value, x87 and flag outputs, alignstack,
  Intel syntax, unwinding asm, asm goto) are paused. Do not extend it, and do
  not spend time on minisat, until the user resumes it.
- `setjmp`/`longjmp`, including `__builtin_setjmp`/`__builtin_longjmp`
  and `llvm.eh.sjlj.*`: no further work for now. Programs that need them
  (the four `__builtin_longjmp` cases from the inventory) stay unsupported
  until the user resumes it.

## Backend coverage and next steps

Inventory at `330b077` on 2026-10-17 (doc/benchmark_log.md): of the 141
SingleSource/Benchmarks programs, the 199 MultiSource applications and
benchmarks and two MultiSource UnitTests, all but seven build, link and
pass the suite's check with llpc, and every one passes with llc. All
passing programs are in `scripts/benchmarks.toml`; the inventory additions
are `timed = false` until their runtimes are measured. Since then 7zip,
DOE-ProxyApps-C/SimpleMOC, Applications/oggenc and UnitTests/C++11/frame_layout
build and pass too (2026-10-18). The first error of each remaining program
(fixing one may expose another):

| First error with llpc | Programs |
|---|---|
| Inline assembly (item 8; frozen, see Excluded) | Applications/minisat |

Byval scan on 2026-10-19 (vultr-1, znver2 IR, llvm-test-suite `95569a773`):
the 16 programs whose IR passes `byval` memory (voronoi, McCat 08-main and
09-vor, lencod, RSBench, ALAC encode and decode, Olden bh, SimpleMOC,
Bullet, mason, city, oggenc, dbms, XSBench, obsequi) build with llpc and
pass their checks. Their byval blocks are 12 to 152 bytes, and one of 8216
in lencod; none passes a first-class aggregate.

Flag repair now unfolds a `VUCOMISSrm`/`VUCOMISDrm` whose flags a clobber
separates from their user, which used to stop Bullet, miniAMR and CLAMR.

Next improvements, with priorities to be checked against real inputs:

1. Rerun the whole-program inventory after changes, including MultiSource.
   `scripts/backend_inventory.py` compiles function bodies independently:
   test whole-module emission, linking and execution too before claiming
   that a program works.
2. Extend address preparation beyond fixed layouts (doc/isel.md, "GEP
   preparation"): scalable GEPs, address spaces other than 0 and the x86
   segments' (256 to 258), and non-64-bit pointer representations. Symbolic
   constant-expression indices now expand into ordinary MIR arithmetic.
   Narrow index layouts preserve the upper pointer bits; loop strength
   reduction still assumes 64-bit pointer sums and is skipped for these
   layouts. Scalable vectors and narrow default pointer/index layouts do
   not occur in the cached benchmark IR; defer them until a real input
   needs them. Local fixed vector GEPs go lane by lane. Runtime i128 indices
   truncate through wide-integer legalization, as do i65..i127 indices;
   widths above 128 bits still need it. GEP flags other than those
   carried to the scaling `mul` are dropped. Segment memory operands and
   direct static-alloca memory operands are already implemented; only an
   alloca address needed as a value takes a LEA.
3. Integers wider than 64 bits: i128 add/sub/mul, shifts, comparisons,
   bitwise operations, selects, loop values, non-atomic loads/stores and SysV
   arguments/returns now lower to i64 words (doc/wide_integers.md). I128
   division/remainder and float/double conversions use compiler runtime
   helpers. I128/vector bitcasts bridge through two i64 lanes before vector
   legalization, including constant expressions and unusual lane shapes.
   I65..i127 register arithmetic, comparisons, shifts, casts, loop values
   and arguments/returns now use two words as well, with masked high bits
   and independent register/stack assignment for each argument word.
   Non-atomic memory accesses cover their exact stored bytes, including
   partial high words and volatile accesses, without touching allocation padding.
   Left: widths above 128 bits; i65..i127 runtime helpers and vector
   bitcasts; conversions for other FP formats,
   sharing i128 quotient/remainder helper calls,
   wide switches/intrinsics and nested aggregate members. Native scalar
   quotient/remainder pairs now share one `div`/`idiv` when the same-block
   state edges permit it (doc/x86_isel.md, "Division"). Cross-block sharing,
   reuse across intervening effects and folding a shared divisor load remain.
4. Calls: `byval` memory, `sret` returns, struct and array arguments and
   results in memory follow SysV (doc/x86_isel.md, "Calls"). Left: results
   with a third or fourth float or double, which LLVM returns in x87's ST0
   and ST1; nested aggregates and `i128` members; tail calls and invokes
   returning in memory, and tail calls passing aggregates or `byval`
   memory, where llc jumps for an incoming `byval` block passed on at the
   same position. The inventory's programs pass no first-class aggregate
   and none of these results (2026-10-19 scan of their IR); C structs come
   from clang coerced or as `byval`/`sret`. `inreg`, `inalloca`, `preallocated` and the swift attributes.
   Other calling conventions are parsed but not implemented. Switch lowering with memory result tables;
   see [Switch lowering: remaining steps](#switch-lowering-remaining-steps).
   Vector and aggregate variadic arguments. The varargs prologue saves the
   whole register area; it could skip unused argument registers and guard
   the XMM saves with the incoming AL.
5. Dynamic allocas, `stacksave` and `stackrestore` thread RSP as an SSA
   value and the state, and use the frame pointer (doc/x86_isel.md,
   "Stack"). A call with stack arguments in such a function allocates its
   own area; tail calls and invokes with stack arguments are refused there.
   Allocas aligned beyond 16 bytes are allocated like dynamic ones rather
   than realigning the frame. `inalloca`, `swifterror`, nonzero
   alloca address spaces and oversized frames fail explicitly. Lifetime-based
   slot reuse works for completely modeled direct accesses, including partial
   stores within whole-object lifetime regions. Private spill slots also share
   offsets using contents-SSA interference. Address-taken allocas with complete
   lifetime regions and proven noncapturing uses also share storage. Broader
   pointer propagation and escape analysis remain (doc/stack_coloring.md).
   Consider moving late combining after frame lowering separately, so combines
   can inspect resolved addresses and prologue/epilogue instructions.
6. Floating point: further libcalls, the external fp80 ABI and
   explicit fp80 memory accesses (with them `frem` of `x86_fp80` as `fmodl`;
   `float`/`double` `frem` calls `fmod`/`fmodf`, vectors lane by lane), other
   FP formats, and `llvm.fma`, which requires fusion unlike `llvm.fmuladd`.
   `X86Policy.features` gates vectors, internal fp80 operations, FMA,
   ROUNDSS/ROUNDSD for the rounding intrinsics, and LZCNT, TZCNT and POPCNT
   for `ctlz`, `cttz` and `ctpop`; their vectors stay packed (SSE2 bit
   sums, SSSE3 PSHUFB lookups, doc/x86_vectors.md "Bit counts"), but do not
   use AVX-512's VPOPCNTD/Q, VPOPCNTB/W (BITALG) and VPLZCNTD/Q (CD) yet.
   Vector saturating arithmetic goes
   lane by lane; SSE2's `paddsw`/`psubsw`/`paddusb` and friends would do
   gsm's `<8 x i16>` ones in one instruction. Extend FP select
   diamonds beyond the initial scalar recurrence/expensive-arm heuristic:
   group adjacent selects, use branch profiles and model misprediction cost.
   Internal fp80 arithmetic now uses balanced x87 pseudos with XMM values;
   reduce scratch traffic and model sequence costs before tuning performance.
   Cheap integer-conditioned FP selects still use GPR CMOV; FCmp selects
   have XMM masks/blends and exact min/max patterns. Vector constants come
   from the constant pool and fold into their only reader.
7. Atomics, operand bundles and further intrinsics; prioritize them from the
   inventory. Atomics select directly where x86 has an instruction
   (doc/x86_isel.md, "Atomics"); left are compare-exchange loops for the
   other read-modify-writes, `cmpxchg16b`, and atomic FP/vector accesses.
   The gcc-torture `execute` tests (1404 of 1487 that clang compiles pass,
   every runtime failure also fails with llc) still miss `llvm.prefetch`
   (6), `llvm.returnaddress` (4), `__builtin_longjmp` (4, excluded: see "Excluded"),
   `llvm.frameaddress` and `llvm.ptrmask`. Relax conservative load folding across intervening state only
   with alias and dependency-cycle analysis.
8. Inline assembly (doc/x86_isel.md, "Inline assembly") covers register,
   fixed-register, tied, immediate and indirect memory operands, the common
   modifiers and clobbers; minisat builds and passes. Left: early-clobber
   outputs (`=&r`), memory operands of a value (`m` without `*`), x87 and
   flag-output constraints (`t`, `u`, `=@cc`), `alignstack`, Intel syntax,
   `asm goto` (`callbr`), and a cheaper memory operand than the address in
   a register (`(%rax)` where llc writes `-2(%rsp)`).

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
- Lanes of odd integer widths (`<4 x i24>`) go lane by lane rather than
  promoted.
- A compare of odd lane count whose select or `sext` reads its mask fails
  an assertion in `_chunked()` ("chunk crosses a piece"): the `<3 x i1>`
  mask stays one piece (`X86VectorLegalization.pieces()`) while its data
  widens to `<4 x i32>`. Min/max of odd lane counts therefore still
  unroll rather than expand to a compare and a select (`_expanded_minmax()`).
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
evalloop builds and passes. Left:

- Fold the load of the target into `jmp *table(,%index,8)`, as llc does.
- Copy the dispatch into each handler, as llc's tail duplication does for
  indirect branches: one indirect jump per handler predicts better than the
  one evalloop's handlers all jump back to.
- A block that several `indirectbr` enter is rejected in `llvm2mir`; clang
  merges computed gotos into one, but other optimizers may duplicate it.

## Late combining: flags liveness across blocks

`x86/late_combine.py` turns LEAs whose input and output share a register
back into `add`/`sub`/`inc`/`dec`, and `mov $0` into `xor`, where EFLAGS is
dead. It tracks register-unit liveness backward within each block and keeps
EFLAGS live at every block end once any flags value crosses a block
boundary. Precise inter-block register-unit liveness would let it rewrite
more.

## Spilling under real pressure

The experimental `--regalloc=two-phase` path separates pressure reduction from
preference assignment. Follow-ups toward libfirm's working sets, coalesced
spill slots, weighted matching, and unwind handling are in
`doc/regalloc_two_phase.md`.

`test/x86/regalloc/spill.ll` and `test/x86/regalloc/spill_branch.ll` still spill inside their loops,
where the asm2mir baseline of 2026-09-11 kept them in registers. Things to
look at with `-d regalloc.regalloc` and `-d regalloc.flow`:

- Which values are evicted and whether the doomed-victim rule and the
  callee-saved preference (`_avoid_units()`) pick the same victims a
  frequency-aware choice would. Both loops are hot; the cost model weights
  a store inside them heavily.
- `_emit_deferred_spills()` stores at the definition, at a single eviction
  point where that runs less often, or on the edges into a boundary. The
  cheapest block dominating several eviction points is not considered.
- Whether rematerialisation could cover more of the pressure: constants and
  address computations that we spill today.
- Extend free-register preservation to values live across block boundaries.
  Local fixed-register displacement, call clobbers and input permutations now
  try a compatible free register before spilling (see `doc/regalloc.md`).
  Boundary snapshots currently export only original register locations;
  relocated values need explicit representation through edge reconciliation.
  Any extension that opens an occupied callee-saved register must account for
  saving its incoming value rather than treating the destination as free.
  Tried on branch `cross-block-preservation`: boundary snapshots and SSA
  arguments now carry explicit preservation copies, and call preservation
  may evict a cheaper occupant, charging its save/restore and later reachable
  calls. Result is mixed: `sqlite3ValueText` itself improves 2.39%, but
  whole-program SQLite instructions increase 0.055% over baseline. The cost
  model needs to account for edge moves and preservation copies that later
  get spilled anyway before this is a clear win; kept separate from `main`.

A join argument that arrives in no register on any allocated edge goes to
a slot of its own (`_argument_register()` returns None), so an edge whose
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

## Division by constants: what is left

`_divide_by_constant()` replaces every division and remainder by a non-zero
constant (see doc/x86_isel.md). Not done yet:

- **Remainder directly** (Lemire, Kaser, Kurz, "Faster Remainder by Direct
  Computation", 2019): for a 32-bit `urem` without a use of the quotient,
  `r = mulhi64(lowbits64(c * x), d)` with `c = ceil(2^64 / d)`, two multiplies
  and no subtraction; measured up to 25-30% faster than the quotient route.
  Not practical at 64 bits, where it needs 128-bit fractions.
- **Divisibility tests**: `x % d == 0` is `x * inverse(d) <= limit` for odd
  `d` (with a rotate for even ones), or Lemire's `(c * x mod 2^N) < c`; both
  replace the remainder altogether. LLVM does this in its backend too
  (`TargetLowering::buildUREMEqFold`/`buildSREMEqFold`, from `SimplifySetCC`),
  not in the IR passes, so the input keeps the `urem`/`srem` and `icmp`. A
  comparison pattern, in `_isel_icmp_flags()`.
- **Packed vector division by different divisors**: one constant in every
  lane is packed (`select_constant_divrem()`); different ones per lane go
  lane by lane. LLVM uses per-lane magic numbers, and for the
  different shifts a multiply by a power of two (`pmulhuw` by `2^(16-s)`) or
  a shift per distinct count and blends. Unsigned divisors of at least half
  the range are a compare (`x >= d`) in LLVM; ours run the multiply.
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
- Instruction selection still makes constants and addresses in the entry
  block. It no longer has to for the sake of CSE and could make them where
  they are used.
- A flag consumer (`SETCC`, `CMOV`) is pinned. It could move together with the
  compare that feeds it.
- Loop constants that a call separates from their loop (Misc/pi, FLOPS-3).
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
  dependency-cycle check. Crossing stores or calls still needs an alias/effect
  proof; serial reads and other effects remain conservative barriers.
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
- Flag reuse covers `add`, `sub`, `and`, `or`, `xor`, `neg`, `inc` and `dec`
  compared against zero (`_reuse_flags()`). Not yet: shifts by a nonzero
  constant, which set ZF and SF too; `add nsw`, after which greater and less-or-equal than
  zero would be sound as well; and a LEA selected before the comparison
  whose operands were still pending, which keeps its `test`.
- Narrow `test $imm` to `testb` when the mask fits a byte, in memory also at
  the byte the mask lies in.
- Carry arithmetic (`_isel_carry_arithmetic()`) covers `add`/`sub`/`ptradd`
  of a single-use `zext`/`sext` of an unsigned or zero comparison. Not yet:
  the carry of a `bt` (`x + ((y >> n) & 1)`), of an `add`/`sub` itself
  (`llvm.uadd.with.overflow` feeding an add), a `select c, x + 1, x`, a
  constant other operand, and `sbb %r, %r` for `sext(a <u b)` alone, which
  LLVM selects for `-(a < b)` masks.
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

## Scheduling against a loop-carried register

Misc/pi's loop carries a float in XMM0. Once its comparisons feed `sbb`
directly, the pressure scheduler computes the next value of that float
before an earlier temporary in XMM0 dies, so the value gets another
register and the back edge a `vmovaps`: 20M instructions of the 80M by
which pi trailed llc. Neither the scheduler nor the allocator weighs that a
block argument wants a register a temporary still holds; a preference for
placing the carried value's definition after the temporary's last use, or
for giving the temporary another register, would remove it.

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

`scripts/bench.py --code-size medium` runs the llvm-test-suite MultiSource
programs of `scripts/benchmarks.toml`. The four applications and benchmarks
and the two UnitTests that do not compile yet are in the table under
[Backend coverage and next steps](#backend-coverage-and-next-steps). Every
program of the inventory, JM, sim, ALAC, lambda and 7zip included, builds
and passes its check with llc.

ClamAV stopped compiling between `330b077` and `07b56296`: unwind emission
raises "`@nsis_BZ2_bzDecompress`: the caller's RBX is lost at a call"
(`x86/unwind.py`) on `33_libclamav_nsis_bzlib.ll`. codex_3 is bisecting it.
The cause: `UChar pos[BZ_N_GROUPS]; for (v = 0; v < nGroups; v++) pos[v] = v;`
is vectorized with 32-byte stores into the 6-byte array, on a path only
nGroups of 128 or more takes, which never happens. The frame puts the
pushed RBX right above the array, so the store overlaps its slot, and
the unwind check cannot tell this from a real clobber: by emission the
addresses are RSP offsets, and nothing names the object a store writes.
Reduced: an `alloca [6 x i8]`, a `store <32 x i8>` to it, a call, and a
value loaded before the call returned after it. A store that leaves its
object has undefined behavior; clipping each store to its object needs
the laid-out objects' extents at emission.

## Where llc executes fewer instructions

The ranking in doc/benchmark_log.md ("2026-10-17: where llc executes fewer
instructions") orders the work below by extra callgrind instructions of
llpc over llc. Its re-measurement ("2026-10-18: where llc executes fewer
instructions, re-measured") found the rest of the gap, 6.4e10 extra Ir over
the 187 programs then still slower, mostly in the items from 13 on. Ir
overstates the cycle cost of gathers and masked moves, so time a change
before keeping it.

1. **AVX2 gathers**: kept and selected under constant or variable masks,
   with per-lane address rewrites (doc/x86_vectors.md, "Gathers"). AVX-512
   CPUs are admitted even without FastGather tuning for at least a YMM
   of data; shorter vectors still need that tuning with our AVX2 forms;
   explicit gather avoidance still wins. Runtime shared counts in lencod's
   weighted search paths now use packed shifts. The remaining byte and
   independent shift-count cases are under "Vector legalization: what is
   left". Gathers on AVX-512 CPUs still use AVX2 register pieces. Keep
   whole-program timing alongside Ir when tuning these choices. Lencod's
   default input leaves the weighted shifts cold; the remaining hot
   `SetupFastFullPelSearch` work is sparse lookup packing and EVEX gathers.
   See the 2026-10-18 benchmark-log entry for the native comparison.

2. **Masked memory leftovers**: AVX masked loads and stores of whole XMM or
   YMM registers are `vmaskmov*` now, and wider ones of a power of two of
   them split into those. Still expanded: those narrower than 128 bits
   (LLVM widens them), byte and
   word lanes (AVX-512 only), and masks that `_lane_bound_masks()` keeps
   `<N x i1>`. ReedSolomon `rsenc_204`'s remaining gap is its gathers under
   a variable mask (1); `set_masked_mask()` shows the promotion they need.
3. **Packed integer min/max and saturating truncation**: implemented for
   SSE2 signed words/unsigned bytes, SSE4.1 byte/word/dword forms, and AVX2
   wide forms. Supported power-of-two reductions expand as shuffle trees;
   signed i32 clamps followed by i16 truncation use `packssdw` (+ `vpermq`
   across YMM halves). See doc/x86_vectors.md and the benchmark log for
   PAQ8p and mpeg2. Min/max without an instruction of their own, qwords
   with SSE4.2 among them, are a compare and a select. Remaining: other
   reduction shapes unroll; the narrowed YMM-to-XMM result still carries a
   register-view copy; a qword clamp to the i16 range truncates by shuffles
   and `pslld`/`psrad`/`packssdw` per half where llc packs the clamped
   qwords with two `vpackssdw` (gsm's `Gsm_RPE_Encoding`). PAQ8p's multiply idioms belong to item 5 and mpeg2's `floor` to 10.
5. **Vector multiply idioms and load folding**: adjacent signed word
   products from even/odd shuffles now use `pmaddwd` (whole XMM/AVX2 YMM
   shapes), and qword factors proven to fit dwords use `pmuldq`/`pmuludq`.
   Native `pmulld` tries load folding, and scalar loads fold into lane
   inserts and `movd`/`movq` builds with exact access widths. See
   doc/x86_vectors.md and the benchmark log. Left: other multiply-add
   arrangements and shapes, and folding widening loads into `pmovsx`/
   `pmovzx` rather than keeping separate loads and casts. GSM's factor-four
   `sext <32 x i16>` to `<32 x i64>` now stays in YMM registers, with the
   widening loads folded into `vpmovsxwq` from memory. Shared pointers whose
   constant-offset descendants only address memory now fold into those
   memory operands, reducing PAQ8p's address temporaries and spills. Common-base
   field-pointer joins now carry constant offsets instead of full pointers.
   Scalar word builds and half-word shuffles use MOVD and immediate shuffles;
   promoted arithmetic right shifts prefer sign-extending narrow loads.
   Remaining PAQ8p work includes scalar boolean-mask/flag sequences and
   residual register copies and stack traffic.
8. **YMM shuffle leftovers**: cross-half shuffles have plans
   (x86/isel/ymm_shuffle.py), the low half is read in place, `trunc(add C)`
   narrows, qword lane 1 stores by `vmovhps`, a float lane 0 inserts by
   `vblendpd`/`vblendps`, byte and word lanes within the halves shuffle by
   `vpshufb`, a lane of an XMM vector splats by `vbroadcastss` and the like,
   and shuffles reading more than two pieces have plans; lane splats come
   from the lane's bytes in memory, by `vpermq` for qword lane 1, and
   integer lane-0 inserts are `vmovq`+`vpblendd`. Left: s116's `vmulsd`
   could fold the load that only it
   reads, but that load comes before the vector store, which llc's alias
   analysis proves to be elsewhere and our state chain does not.
   VersaBench/beamformer `begin` (+0.6e9) and Bullet move float lanes by
   `vpshufb` with separate `vmovss` loads where llc has neither; that
   was measured at `07b56296`, before the half/YMM plan choice
   (`9a2ccaca`, `ae85c5af`).
   - **Shuffle chains of constants and splats** (done): a shuffle whose
     lanes trace to constants and one scalar is a broadcast and one blend
     per piece (isel/shuffle_chains.py); ldecod's `ercReset` builds its
     interleave of zeros, a splat and ones so. Left: the constant of such a
     blend is loaded separately where `vpblendd` could take it as its
     memory operand once the operands are swapped, and on SSE2 a blend
     with a constant could be `andps` and `orps` of the constant's part
     instead of three instructions. Chains of two vectors other than
     splats are not composed.
9. **Scalar items** (~1.9e10): shared `fcmp` conditions now keep FP selects
   in XMM registers (doc/x86_isel.md). Signed `cvtsi2ss`/`cvtsi2sd` loads
   now fold, and VEX memory forms share the untouched-register policy for
   undefined upper lanes (doc/false_dependencies.md). Multi-exit latches
   now branch directly along the more probable edge when neither target
   follows (doc/x86_emit.md). Hot-loop allocation now avoids evictions for
   unavailable cross-PHI homes, keeps fixed-only invariants in memory when
   their header register cannot survive, and restores hot memory live-ins
   before simple inner loops by displacing dormant outer values. Netbench
   search and LU's vector bound improve (doc/regalloc.md). Mafft's spilled
   left-hand bound now folds into its comparison by swapping operands and
   every condition user, removing a separate reload (doc/x86_isel.md).
   Further pressure-dependent spills need whole-suite measurement.
   Loop-carried copies and the shared LEA of seidel-2d are under "Smaller
   items".
10. **Small items with large ratios**: `bitreverse` now uses GFNI or SSSE3
    nibble tables for scalar and packed integers, retaining packed vectors
    through legalization (doc/x86_vectors.md). Left: fast-math FMA
    contraction and `rsqrt` (HACC).
    Done: `floor`, `ceil`, `trunc`, `rint`, `nearbyint` and `roundeven` as
    `roundsd`/`roundpd` with SSE4.1 instead of libm (mpeg2 IDCT; not yet
    measured), and `round` as LLVM's `LowerFROUND`; packed ones read their
    load from memory.

11. **`sqrt` with errno: hardware path plus cold libcall** (SmallPT
    `radiance`, +4.4e9 own Ir, 18.8e9 against 14.4e9; stack-reference
    instructions 4.9e9 against 1.8e9): done, `partially_inline_libcalls()`
    (doc/isel.md, "Square roots that set errno"); SmallPT not yet
    measured. A `tail` library call right before the return is a tail jump
    (`duplicate_returns_for_tail_calls()`), as in llc.

12. **Pacing loads that miss** (candidate; Polybench lu, ludcmp): lu's
    `init_array` walks a column, with 32 loads in a row that are 16000
    bytes apart. The same code runs 12-17% faster with a `leaq` and an
    `imulq $1` or `addq $0` in front of each load, faster even than the
    scalar code before gathers, whose `lea`+`imul`+`add` per address spaced
    the loads out by accident (doc/benchmark_log.md, "gathers under
    variable masks; scalar-lane gathers dropped; lu load pacing"). Find out
    why: page walks or fill buffers, with perf's `dtlb_load_misses` and
    `l1d_pend_miss` counters. Check what llc and gcc emit there, then
    consider a scheduler or isel heuristic that spaces such loads out.

13. **Back-edge copies** (~1.5e10, the largest item left): loop-carried
    values that do not get the register of their incoming value are
    copied on the back edge. Often the copy lands in a block of its own
    that ends in a `jmp`, where llc branches back directly. PAQ8p
    `ContextMap::mix1` (3 copies, 4 reloads, 2 constants per iteration),
    salsa20 (the 16 words rotate through registers), both nussinov loops,
    netbench-url `find_destination`, scimark2 `SOR_execute` and
    `SparseCompRow_matmult`, TSVC `s332`, mafft. See "Moves on
    control-flow edges cost a jump each" for the allocator bias this needs.
    Done: a value a commutable tied operation produces (an FMA tied to an
    invariant factor, `x ^= t`) now keeps the header register, as the
    preference reaches the operands the tied one commutes with
    (doc/regalloc.md); `SOR_execute`'s floating-point copies are gone, salsa20 keeps
    three of nine. Left: induction variables whose old value an exit still
    reads (`SOR_execute`'s `leaq 4(%r11), %r12`), and register pressure
    beyond the registers there are (salsa20's 16 words).
14. **YMM compare masks from XMM halves** (~6e9; TSVC Searching `s332`):
    a `<4 x double>` or `<8 x float>` compare that only feeds
    `movmsk`/`cttz` becomes two XMM compares, two `vmovmskp*` and
    `shl`/`or`/`and`; llc has one YMM compare and one `vmovmskp*`. The
    search loop takes 17 instructions per iteration against llc's 9.
15. **Reloads at every use, and values across calls** (~3e9): a spilled
    value is reloaded for each use even when the uses are adjacent
    (IRSmk `rmatmult3` reloads a base pointer for each of three FMAs).
    Small functions with calls reload their values after every call where
    llc keeps them in callee-saved registers (life `living::sums`, Perm,
    CrystalMk, anagram, dijkstra, g721). This is the open M3 item of the
    regalloc research (preservation across calls only into free callee-saved
    registers, `_try_preserve()`); it is most of 7zip's +18% static size,
    which costs it +0.7% executed instructions (doc/benchmark_log.md,
    "7zip's static gap is cold code"). Shelved for now.
16. **Per-row loop setup** (~3e9): guards built with `setb`/`and`,
    sign extensions, copies and `jp` tests before each inner loop (AMGmk
    `hypre_BoomerAMGSeqRelax` and `hypre_CSRMatrixMatvec`, IRSmk, miniGMG
    `smooth`, the row prologue of scimark2's `SparseCompRow_matmult`).
    Compound floating-point branches now test the ordinary comparison before
    parity, so AMGmk's nonzero diagonal skips the second test while retaining
    NaN semantics (doc/x86_flags.md). Guard materialization, sign extensions
    and copies remain to be investigated separately.
    See doc/benchmark_log.md, "ordinary comparisons before parity in AMGmk
    row guards", for the measured scope.
17. **Bit-packing loops** (~2.6e9; huffbench `compdecomp`): `setne` into a
    zeroed register and `add` where llc ORs the `setne` byte into the
    byte being built; the decoder takes one compare more per bit.
18. **Zeroing before each conversion in a loop** (~1.6e9): mostly done.
    The distance counted a call as a write of every register it clobbers,
    so no register reached the clearance in a loop after a call; LLVM
    ignores register masks, and so do we now (doc/false_dependencies.md).
    pi, mandel and most of mafft lost their zeros. Left: mafft's
    Calignm1, Halignmm, MSalignmm and Ralignmm keep some, probably where
    the loop uses every XMM register.
24. **Loop invariants evicted inside the loop** (flops-5, flops-6/8): the
    header takes all sixteen XMM registers with invariants, and the copy a
    tied FMA needs of an invariant operand is the seventeenth. One
    invariant is then evicted in the body, a store every round, and
    reloaded on the back edge into its header register. The loop entry
    budget (`_loop_entry_budgets()`) only holds back values needed after
    the loop. llc leaves three invariants in memory from the start and
    folds their reloads into the FMAs. With a loop peak above the
    registers there are, the entry should leave the least used invariants
    in memory.
25. **AVX-512 hosts** (vultr-2 Genoa builds with -march=native): the IR
    uses scatters, 512-bit vectors, masked stores of word lanes and
    xmm16-31, none of which we select. Scatters expand to a store per lane
    (Shootout-C++/ary2: 1774 instructions against 388), TSVC `init` takes
    twice the instructions in YMM pieces with `vpmuludq` sequences for
    `vpmullq`, flops-8 spills three invariants that llc keeps in xmm16 and
    up, and nbench's `DoAssignIteration` expands about 200 masked accesses
    into 2595 blocks, so that allocation's `compute_flow()` (about 65k
    block summaries over some 340 live values each) takes minutes.
    Masked loads and stores of 32/64-bit lanes wider than 256 bits are
    split into `vmaskmov*` now. Comparisons between llpc and llc on such
    hosts measure the missing AVX-512 support as much as anything else.
19. **Address arithmetic per iteration** (~1.6e9): enc-3des recomputes the
    S-box table addresses by `lea` in each round (llc keeps them in
    registers); PAQ8p `Mixer::p` takes a `lea` per iteration for its second
    address; TSVC `s452`, miniFE.
20. **Call arguments computed elsewhere** (~0.8e9; 8b10b `runTestbench`): a
    shifted argument is computed in `rax` and then copied into `rsi`,
    instead of being computed in the argument register.
21. **Splats of a memory double** (~0.7e9; matmul_f64_4x4, McCat 08-main):
    `vmovddup` from memory then `vbroadcastsd` from the register, where one
    `vbroadcastsd` from memory does; still so after the lane-splat plans.
22. **Store-to-load forwarding between statements** (~0.5e9; TSVC
    `s235`, `s233`): the next statement reloads the value just stored to
    the same address; llc reuses the register (and counts to zero).
23. **Growth since `330b077`**: llpc's own Ir rose with llc's unchanged in
    Ptrdist/anagram (+4.2%), Misc/whetstone (+3.7%), nussinov (+3.7%),
    Stanford/Treesort (+2.5%), cdecl, spiff and five11. Bisect.

Follow-up profiling maps JM/lencod to gathers, TSVC Expansion-dbl and
InductionVariable-dbl to masked memory (done) and cross-half shuffles, and
SmallPT to `sqrt` libcall expansion. See doc/benchmark_log.md, "2026-10-17: shared
search masks and the remaining profile gaps". All four had caught up on
2026-10-18: Expansion-dbl 1.03, InductionVariable-dbl 0.99, SmallPT 0.95,
lencod 1.05 (perf).

## Smaller items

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
- Let targets register their MIR printers and have `mir/print.py` select one
  through a target reference on each `MIFunction` or a future `MIModule`.
  Functions for different targets should coexist and print correctly without
  replacing the global hooks installed by `setup_dunder_str()`.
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

## Pushing callee-saved registers: what is left

Spill slots that only hold the caller's value of a callee-saved register
become pushes and pops (`doc/x86_isel.md`, "Pushing callee-saved
registers"). Left:

- Functions with a frame pointer push nothing. The frame record should
  become the first push, `push rbp; mov rsp, rbp`, the other pushes
  following (a record alone is now `pushq %rax; movq %rbp, (%rsp)`, see
  `doc/x86_isel.md`, "One-slot stack adjustments"); with dynamic allocas the epilogue then restores RSP to below
  the pushes (`lea -8k(%rbp), %rsp`) before popping.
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
  uses and explicitly noncapturing calls. Pointer phis, invokes, unknown calls
  and address observations currently fall back. Preserve the complete scoped
  use proof when broadening coverage; freely moved LEAs are safe only because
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

Instruction selection turns a register use of `undef` or `poison` into the
function's one ARBITRARY value of that register class, never live and without
a register (`mir/arbitrary.py`); `freeze` of one takes zero, as it
promises a single value. Scalar VEX conversion upper lanes now choose a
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

**For later: a table of the intrinsics.** A function called `llvm.*` without
a declaration is declared by the parser, as the assembler does. Without
knowing the intrinsics, the parser guesses: called with one signature the name
stays as written, called with several each gets the name and the type it is
most likely overloaded on (`llvm.umax.i32`), and nothing checks a signature.
LLVM corrects such names where its own rules differ, as far as it can: six
files on the list above end up with names it rejects. A list of the intrinsics
with their overloaded positions would give the exact names, tell an overloaded
intrinsic from a plain one, and let the parser reject a wrong signature.
Instruction selection could match its builtins against the same list.

**Not to do, for now: use-list order.** `uselistorder` and `uselistorder_bb`
say in which order the uses of a value are kept, which a pass walking a use
list can observe. Nothing here depends on that order, so the parser reads the
directives and drops them, and the printer writes none. Should a pass ever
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
