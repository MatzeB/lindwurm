# TODO

## Excluded: what not to do

Nobody works on these unless the user lifts the exclusion.

- `strictfp` and constrained floating point (doc/x86_isel.md).
- Extending the support for returns-twice calls beyond what
  doc/returns_twice.md describes.
- Bitcode input and upgrades of IR from older LLVM versions
  (doc/llvm_parser.md).
- Vector forms of these intrinsics on AArch64, which Clang's -O2 output
  and the corpus never contain (probed and counted at every legal lane
  type): `sshl.sat`, `ushl.sat`, `is.fpclass`, `lround`, `llround`,
  `lrint`, `llrint` of more than one lane, `minimumnum`, `maximumnum`,
  `canonicalize`, `arithmetic.fence`, `frexp`, `modf`, `sincos`,
  `vector.reverse`, `vector.extract` and `vector.insert` of fixed vectors,
  `vector.interleave2`, `vector.deinterleave2`, `stepvector`,
  `get.active.lane.mask`, `experimental.vector.match`,
  `experimental.vector.compress`, `masked.expandload`,
  `masked.compressstore`, `masked.udiv`, `masked.sdiv`, `masked.urem`,
  `masked.srem`, `experimental.vector.histogram.*`,
  `vector.partial.reduce.add` of one lane, `vector.partial.reduce.fadd`,
  `ptrmask`, `clmul`, `pext`, `pdep`, the fixed-point multiplications and
  divisions, and all `vp.*`. llc refuses `loop.dependence.*` without SVE,
  `matrix.transpose`, `sincospi` and a `vector.compress` of one lane, so
  we refuse them too.

## External-codegen options

- Support block sections (all and list), address maps and unique block
  section names, static data partitioning, function splitting and call
  graph sections (doc/external_backend.md).

## Pseudo probes

- Test keeping frequently executed copies with distinct block probes
  apart in tail merging. Compare speed, size and counts after profiling
  and rebuilding the changed binary (doc/pseudo_probes.md).

## Benchmark harness: frozen PGO campaigns

- Check frozen campaigns against pinned profiles. Stop on an IR or profile
  hash mismatch before compiling with the backend (doc/bench_pgo.md).

## LLVM constant graphs

- Unique graphs with symbol and block references. Rekey after mutation,
  merge equal results recursively and preserve spelling and use lists.
  If long shared use lists prove expensive, batch removals or speed up
  unlinking (doc/llvm_constants.md).

## Interpreter dispatch

- Check the remaining opcode copy through EAX into RSI under controlled
  layout. In jump handlers, try storing the old instruction pointer
  before computing its successor so the update can reuse its register.
  Compare with exchanging registers at the definition
  (doc/regalloc_ideas.md, "Dispatch latch: header registers at the
  handler tails, now the default").
- Build and run the tail-call interpreter with separate reference outputs
  (doc/bench.md and doc/x86_isel.md, "Calls").

## Scaled bignum carry masks

- Price CMOV against SETcc and a shift with constant reuse, loop placement
  and callee saves included. Start with `carry_select` in
  `test/x86/arith/carry_idiom.ll` (doc/x86_isel.md).

## GCC comparison: backend leads

See doc/gcc_comparison.md for the comparisons and local budgets.

- Extend character coalescing to joins with side exits and sink the
  table address in `sre_random` to the seeding path.
- In `sqlite3MemCompare`, price SETcc plus MOVZX against pre-zeroing
  that loses flags. Include the duplicate comparison and load folding.
- In `likeFunc`, weigh branching directly on each pointer comparison
  against SETcc and AND. Preserve effects and poison semantics.
- Price keeping hash primes in spare XMM registers in the double-fast
  loop. Account for setup, transfer latency, pressure and clobbers.

## Loop pointer lifetimes

- In `htab_traverse`, try a common latch for the pointer update and end
  comparison after the empty-slot test or callback. Keep the old pointer
  for the callback and avoid computing the increment twice
  (doc/placement.md and doc/strength_reduction.md).

## Preserved bits

- Model partial writes with an old full register tied to the full result
  and a destination subregister on the instruction definition. Check
  ties in the verifier and allocator, then replace the special emission
  of `SETCC32r` (doc/mir_syntax.md, doc/false_dependencies.md).
- `value_extension()` takes a narrow constant's carrier to hold its signed
  value, as x86 materializes it; AArch64's `_constant` masks it to the
  source bits. Nothing on AArch64 relies on the generic declarations yet
  (its selection extends compare operands again, and its carrier
  analysis asks the target), but a block argument fed by a negative
  constant declares SIGN there. Materialize signed or let the target say.
- AArch64 could answer carrier extensions on selected instructions with
  x86's `KnownExtensions` (x86/extension_analysis.py, its core moved to
  mir/) and an AArch64 rule, in place of isel/carrier_extensions.py, so
  the answer follows folds selection decides after the question.

## Backend coverage and next steps

- Check whether combining AArch64 displacements blocks a pre-indexed
  access when another use still needs the intermediate pointer. In
  `subs_STMultiExcept`, using the original base at +20 keeps an ADD of
  4 that the first store used to absorb. This cost 1,168 bytes across
  80 functions in the L2 survey at ce0c8656b.

- AArch64 accesses of B to D width at a displacement no form reaches
  take an ADD each (`str d` at +300, +308, ...), where llc shares one base
  and pairs; `_q_bases()` does it for Q only. On the AArch64 survey (l2,
  l2v, apps, l2f sample) at 169494289, 611 such ADDs feed one access
  each, of which sharing a base in the block would save 105 and add 24
  pairs: 129 instructions, a quarter in one function
  (compute_connection_distances). Extend `_q_bases()` once that grows.

- AArch64 halves of an i128 shift by a constant are UBFM and a shifted
  ORR where llc writes one EXTR (`lshr i128 %x, 13`, or the high half of
  a 64x64 product shifted right by 51): one instruction each, rare today,
  worth it once 51-bit limb arithmetic reads such halves.

- AArch64 vectors of odd lane widths (`<2 x i5>`, `<4 x i19>`) become
  scalar lanes; llc promotes them in the register, so a truncation costs
  nothing and a zero extension one AND (`odd_truncations_asm.mi`: 14
  instructions where llc writes 3). Needs a promoting type action in the
  shared vector legalizer.

- AArch64 stores of many vector constants stay single STR Q when the
  scheduler loads all constants first: each holds its V register up to
  its store, so the pairing step finds no free register for the second
  of two stores (a function filling an array of 31 or more constants,
  where llc pairs them). Needs constant loads placed next to their
  stores; no scheduler change for it now.

- AArch64 memset with an eight-byte tail after Q stores could store the D
  subregister of the same fill, saving a scalar multiply for variable bytes.

- Preserve alias scopes and tbaa.struct on memory builtins and their expanded
  accesses where valid. Check the resulting code on both targets.

- Try object offset bounds on x86 over the full corpus. The quick sample
  gave identical assembly in 172 compiles (doc/memory_disambiguation.md).

- Lower raw Darwin `llvm.global_dtors` to registration functions as in
  LLVM LowerGlobalDtors. AArch64 currently refuses it by name.
- With AArch64 FP support, save D0–D7 and D16–D31 as well as the extra
  GPRs over calls in Darwin cxx_fast_tlscc dynamic initializers.
- Fold an AArch64 TLS descriptor result plus the thread pointer into
  a single register-offset access of 4 or 8 bytes with no displacement.
- Consider Darwin `memset_pattern16` for large constant fills once the
  lowering can create a private 16-byte pattern in the module. The
  December 30 survey found 72 constant fills of at least 64 bytes and
  34 more with a variable length in the Darwin integer sample.
- Measure AArch64 loop alignment on ARM hardware before enabling it.
- AArch64 odd-width integer arguments: storing the last word of an i65 or
  i129 that arrived in registers masks it twice (`and x3, x3, #0x1` two
  times), and an i96's last word is masked with `#0xffffffff` before `str
  w`; llc masks once and stores W without a mask. The truncation and
  extension of the boundary's words meet the store's own legalization
  (`even_pair`, `three_words` in test/aarch64/wide_integers_asm.mi).
- AArch64 atomic i128: loads and stores as LDP/STP under LSE2, LDXP/STXP
  loops otherwise, `cmpxchg` as CASP and the read-modify-writes as CASP
  loops, as llc (doc/aarch64_isel.md, "Atomic operations"). All refuse now.
- Add AArch64 sysreg stack guards for kernel builds if needed.
- For AArch64 ctpop use CSSC's scalar CNT where the CPU has it.

- Split the ADRP and ADD of an AArch64 jump table off its
  JUMP_TABLE_DEST as an operation of its own that may leave a loop, as
  llc's machine LICM moves them, and keep LDRSW, ADR and ADD at the BR
  in the state chain (doc/aarch64_isel.md, "Jump tables"). Leave it
  alone for now. Of 100,809 executions in step17 on 93f984776, 100,000
  are already once per function invocation in evalloop.

- AArch64 sibling calls with stack arguments that fit the caller's
  incoming area, written in place as llc's sibcalls do, and `musttail`
  with stack arguments or forwarded unnamed registers; a branch to a
  block holding only a tail jump emitted as that jump, as for RET
  (doc/aarch64_isel.md, "Sibling calls").
- The AArch64 allocator spills an indirect callee from X0 when the first
  argument takes X0, at BLR and BR alike, where llc moves it to a free
  register (`mov x8, x0`).

- The divisibility test against a nonzero constant `k` adds a bias
  constant, where llc subtracts `k` from the dividend first (one SUB);
  and `ule limit` where llc compares `ult` with the bias itself, which
  shares one constant. Both are in the shared rule (x86 output changes).
  The step17 IR has just two direct matches for nonzero unsigned or zero
  signed comparisons with a divisor of magnitude above one, one unexecuted.

- Try AArch64 CCMP across blocks (doc/aarch64_isel.md). Measure cycles on
  hardware to weigh fewer mispredictions against speculative work.

### Address preparation

- When a real input needs it, extend GEP preparation to scalable element
  sizes, other pointer layouts and address spaces. Preserve narrow index
  wrapping through recurrence expansion before enabling LSR and audit
  GEP flags beyond the scaling multiply (doc/isel.md).

### Wide integers

- Follow the remaining cases in doc/wide_integers.md. Bound large products,
  expand div/rem beyond i128 and support intermediate widths. Finish wide
  counts, reversals, overflow and saturating shift intrinsics, odd and wide
  three-way comparison results, FP conversions and aggregate boundaries.
- Try packed equality and omit redundant top-limb masks in carry chains.
  Share quotient and remainder helpers at i128. Consider a generic divrem
  for common operands across blocks or effects and for a shared divisor
  load (doc/x86_isel.md, "Division").
- AArch64 signed i128 `sadd`/`ssub.with.overflow` compares signs after
  the chain (EOR, CMP, CCMP, CSET) where llc reads V of the last ADCS or
  SBCS; the overflow bit could become a builtin on the top link, as the
  32- and 64-bit ones are (doc/aarch64_isel.md).
- An ordered compare of an i128 with zero becomes `g.wide_compare` (CMP and
  SBCS, `cmp` and `sbb` on x86) where the top limb's sign decides SLT and
  SGE alone; `llvm.abs.i128` and signed saturation read such compares.

### Calling-convention boundaries

See doc/x86_isel.md, "Calls".

- Support wide vectors on the stack, including variadic calls, with an
  outgoing area aligned to their size. Finish unusual vector lane widths,
  unsupported mask layouts and wide aggregate members.
- Extend sibling calls to stack, aggregate, wide and byval arguments.
  Delay forwarded stack loads until the stores. Cover memory returns on
  invokes and tail calls, x87 tail results, changed sret pointers and
  indirect targets with every eligible register occupied. Handle the
  preserve_none i128 split between RAX and the stack.
- Extend calling conventions and parameter lowering for `inreg`,
  `inalloca`, `preallocated` and Swift attributes. Broaden `va_arg`, prune
  unused register saves and guard vector saves with AL.
- If a hot AArch64 function in a real program combines a VLA and stack
  arguments, try adjusting SP directly for the call area. See
  `bench_reports_keep/aarch64_2026-12/dynamic_stack/adjust_sp.patch`.
- Handle over-aligned allocations after `stacksave`, nonzero alloca
  address spaces, `inalloca` and `swifterror`. Consider frame realignment
  for over-aligned objects and frames beyond signed dword displacements.

### Remaining atomics, bundles and intrinsics

- Use F16C for half RMW conversions, avoid the redundant freeze in the
  min/max loop and support multiple condition pairs across a flags
  clobber. Prefer a byte test to comparing a materialized flag with a
  constant when possible (doc/x86_isel.md).
- Cover atomic vectors and i128 library fallbacks without alignment or
  CX16. Lower operand bundles on surviving calls (doc/isel.md).
- Complete missing and partial families in doc/x86_intrinsics.md. In
  particular, share string comparison flags across equivalent constants,
  finish BMI folds and memory operands, and account for prefetch
  addresses in strength reduction (doc/strength_reduction.md).
- Complete fp128 vectors and atomics. For fp80, use a direct integer
  conversion for `lrint` and investigate more resident values, fewer
  mirrors, wider scheduling regions and edge reloads (doc/x86_isel.md).

### Inline assembly

- Support x87 outputs, other vector widths, stack alignment and unwinding,
  plus flag and register-move outputs on asm goto. Cover vector masks, EGPR
  operands and upper XMM/YMM outputs (doc/x86_isel.md, "Inline assembly").

## Symbol addresses as immediates: what is left

- Select memory adds with symbol immediates and byte compares where
  `!absolute_symbol` permits them. Model and emit `@ABS8` for sign-extended
  fields (doc/x86_isel.md).

## Hardening attributes: what is left

- Order vulnerable arrays and address-taken locals next to the stack
  guard. Extend register clearing to x87 and mask registers.
- With register clearing on x86, every return repeats the whole zeroing:
  a generated set of functions with many returns ends in four times as
  many returns as llc under `all-gpr`. x86 zeroes after breaking false
  dependencies, and bare returns are copied after that; AArch64 zeroes
  before block merging and shares return tails at any frequency outside
  loops (`CommonTails.returns_at_any_frequency`).
- Cover stack probes, retpolines, LVI, SLS, SES and KCFI. For control-flow
  protection, cover indirect entries, landing pads and returns-twice
  continuations, `notrack` and `nocf_check`, then emit the property note
  (doc/x86_attributes.md).

## Vector legalization: what is left

See doc/vector_legalization.md and doc/x86_vectors.md.

- Promote odd-width integer lanes and combine mask bitcasts to two-bit
  lanes into one movemask and test. Improve SSE2 odd loads with unpacking
  and propagate demanded lanes through arithmetic and shuffles.
- Improve qword comparisons and min/max without SSE4.2 and select native
  AVX-512 min/max and packed bit counts. Keep more byte and independent
  shifts, integer conversions and vector GEPs packed.
- Refine the YMM cost model for mixed widths and AVX alone. Include
  register pressure, counter initialization and folded scalar uses in
  the lane cut for loops.
- Put a mask of an integer's bits (`bitcast iN to <N x i1>`) into a mask
  register with `kmov` and shifts also where the masked access splits
  into pieces or is shorter than 128 bits; only a whole 128-bit piece does
  so now. `<13 x i16>`, `<7 x i8>` and `<3 x i64>` loads still spread the
  bits into vector lanes and back: 18, 39 and 20 instructions against 11,
  10 and 10 in llc (masked loads of odd widths, doc/x86_vectors.md).
- Generalize generic scatter selection to variable masks and dword indices.
  Fold single-use loaded splats into embedded broadcasts without moving
  loop-invariant loads back into loops.
- Finish half-vector class tests, canonicalization and reductions, convert
  long vectors in pieces and avoid round trips through general registers
  on F16C. Use BF16 for scalar rounding (doc/x86_isel.md, "Half precision").

## Float sums and vector math: what is left

- Price the extra latency of contraction on long straight-line sums
  (`rInnerproduct`), balancing it against saved work on short chains.
  Select packed AVX-512DQ conversions for nonnegative qwords in flops-8
  (doc/x86_isel.md and doc/reassociation.md).
- Group selects and price them using profiles and misprediction costs
  (doc/x86_cmov_conversion.md).

## Switch lowering: remaining steps

- Materialize integer, floating and pointer result tables with exact
  encodings, ABI layout and relocations. Keep loads behind range and
  membership guards and preserve defaults for holes.
- Tune comparisons, bit tests and splits for execution, size, compile
  time and pressure. Extend indexed plans beyond 64 bits and selectors
  beyond i128 (doc/switch_lowering.md).

## Computed gotos: what is left

- Check folding a target load into an indirect memory jump in evalloop.
  Preserve address-taken blocks and incoming values.
- Materialize constant opcodes directly in their call registers on the
  dispatch backedge. Reduce arguments at merged dispatches by grouping
  sources by reachable targets or passing only needed differences
  (doc/x86_isel.md and doc/tail_duplication.md).

## Debug information: what is left

- Carry locations through rewrites for line tables, then track variable
  locations without adding uses. Emit lexical blocks, inlined instances,
  call sites, labels, frame information and accelerator tables.
- Finish indexed encodings outside split units, Mach-O emission and rare
  types including variable array bounds, string and authenticated pointer
  types. Check pointers to members and remaining target attributes
  (doc/debug_info.md, "Later milestones").

## Register allocation: direction and next steps

Try each change separately, off by default. See doc/regalloc_ideas.md
for the earlier trials and doc/regalloc_check.md for value flow.

- Revisit call and return swap temporaries only with a hot case. Free
  registers barely helped on Arm and added moves on x86 with alignment.
- Estimate the probability of a read before return or another iteration.
  Try it first in place of the dispatch successor heuristic, then in
  `_lost_before_use()`, restore costs and join prices.
- Optimize allocated SSA. Look for partially redundant reloads and
  copies into fixed registers. Extend analysis/copy_inventory.py to the
  remaining decode, salsa20 and URL cases. In descending copy weight,
  try assigning both groups a common free register already in use in
  the function. Check interference, edge transfer order and value flow.
  Compare with steering join homes earlier (`matchpat_loop`).
- Validate predicted static cost against executed counts before planning
  loop residency. Track when the header first runs short, including
  residents and arguments used after peak pressure. Include the dormant
  resident case in doc/regalloc_ideas.md and folded-only uses. Recheck
  exit reloads of the scan base and best length in `deflate_slow`.
- Price folded reloads, stores, saves, copies and rematerialization
  through a common target hook. Retire displaced heuristics one at a
  time against the same guard functions. Try computing lookahead only
  where pressure can force eviction.
- Automate the ledger with machine-readable guards, equal path lengths
  and a fixed environment. Refresh older leads. Include x86-64-v3, xz,
  zlib, openssl and game ports, executed and static bytes, slots and
  frame sizes by function, and weighted costs in loop fixtures.
- Try numbering operations with block arguments to find equal induction
  variables, and merging arguments before selection while addresses
  can still fold (doc/placement.md).

## Spilling under real pressure

See doc/regalloc.md and doc/regalloc_ideas.md.

- Before retrying sparse recipes on x86, check MOVABS and header copies
  in varint main and the swap before ceval's indexed jump (handler 13151).
  Repeat the equal-address comparison in doc/benchmark_log.md, 2026-12-29.
- Try call-clobbered registers for loop recipes without an incoming home
  (agrep PAT_FILE and findwinner lib and mymove).
- Check whether free preserved registers and counting fixed reads repair
  the x86 keep-addresses losses of 2026-11-29 in doc/benchmark_log.md.
- In `run_bytes`, try low address registers for stores of AH, BH, CH and DH
  or shift the byte down. Moving an R12 index for BH spills a product.
- Time `release_sparse_recipes` on AArch64 hardware when available.
- Count avoidable stores across calls by cause across suites. Test
  recreating constants (including BEXTR control words), thread-relative
  addresses, LEAs with surviving inputs and loads proved valid across
  the call. Time early since a new address dependency can delay a read.
- At joins with no incoming register, compare slot-to-slot copies with
  a reload and its pressure cost (`ab` and
  `test_join_does_not_reload_a_phi_spilled_on_every_predecessor`).
- Handle tied commutative constants before the result register is fixed
  without breaking joins.
- If revisiting low vector register reserves, target evictions costing
  a store or a chain. Try mask selects for perlin (doc/x86_isel.md).
- Revisit evicting first the values a loop entry drops (`_evict_register()`
  in regalloc/state.py) only on an AArch64 machine or within work on
  callee-saved registers. Placement hoists loop constants into the
  preheader; the walk evicts a callee-saved register's entry value for
  one, the loop entry then rematerializes the constant at each use, and
  the save stays without anything in the register. Ranking such constants
  as doomed takes no register for them: on x86 under PGO and ThinLTO,
  0.5% fewer stack accesses at 0.001% more instructions; on AArch64, no
  change. Not understood: the losses in a range decoder (`do_deari`) and
  sqlite3RunParser.
- A value the call room turns out at a loop entry is charged its store at
  the definition (weight 31 in GCC's `sched_analyze_insn`), yet the store
  runs once per set bit of the enclosing bit scan. Find out why deferred
  spill placement takes the edges there and not the definition.
- The call room of an outer loop's header turns out constants of the inner
  loop that save no store (test/aarch64/entry_call_room_asm.mi, five11's
  free loop: 5 and 13 rebuilt at the inner preheader, 256 in the outer
  loop, the word still stored around `malloc`). At the outer header the
  inner `malloc` counts as five registers short at the inner loop's
  weight, so each candidate is worth a store and reload there and every
  one goes; at the inner header, after those, it is short by one. Count
  the inner call's shortage as the inner header will see it, or leave
  recipes the inner loop reads to the inner header. Since zeros are
  recipes, the zero the inner list starts from is rebuilt at the inner
  preheader too, once per outer round, where it came from a slot whose
  reload a load pair took along for nothing; the allocator does not see
  that pairing, so the price of a reload there is too high.

### Stack-passed parameters

Resolve hot edge copies and repeated loop loads before enabling
`--x86-stack-argument-homes` or forwarding it from the driver. Check
fp80 separately and retain ordered loads if a tail call can write
the incoming area (doc/regalloc.md).

## Integer and vector selection

See doc/x86_isel.md and doc/x86_vectors.md.

- Lower vector PDEP and PEXT. For MULX, look at width-preserving
  volatile folds and motion across independent stores. Prefer a common
  RDX factor or allow allocation to commute the factors (`sc_montmul`).
- Use a narrow BZHI for a zero-extended mask. Remove the width guard
  when the count is known below 256.
- Try direct 32-bit unsigned remainder without a quotient use, using
  `mulhi64(low64(ceil(2^64/d) * x), d)`. For distinct vector divisors
  try per-lane reciprocals with high multiplies or blended shifts, and
  compare for unsigned divisors in the upper half of the range.
- Look for another hot case before implementing constant-stride masked
  stores. Investigate 64-byte copies where only a caller, callee or
  indirect access reveals the wide reader. Extend YMM graphs to mixed
  lane widths, remaining reductions, movemasks and wider conversions.

## Code placement: what is left

See doc/placement.md, doc/demand_placement.md and doc/regalloc.md.

- Choose a surviving register for invariant clones across partial class
  clobbers. Price callee saves, fixed registers and subclass limits.
  Account for the register needed in the next loop when keeping a
  dormant value (`ft` versus `lists`).
- Preserve rematerialization across joins of demand-placed copies.
  Consider separate placement for fixed and edge uses once allocation
  is less sensitive. Extend split placement to constant-pool reads and
  recognize an earlier copy still in a register (`memset_fill_constants`).
- Try moving SETCC or CMOV with its compare. Revisit scheduling loop
  constants after calls together with preheader restores and pool reads.
- Price address folding per consumer after placement (doc/x86_isel.md,
  "Addresses"). Compare base and index pressure with the computed
  address lifetime and load latency.
  Extend memory disambiguation to calls before folding through them
  (doc/memory_disambiguation.md).

## Comparisons: what is left

See doc/x86_flags.md and doc/x86_isel.md.

- Measure flag reuse with fusion and move elimination. Try using
  subtraction flags in `abs_asm.mi`, signed tests after `add nsw` and
  revisiting LEAs selected before their compare.
- Check remaining carry forms against `_isel_carry_arithmetic()` and
  its overflow rules, especially bit tests, conditional increments,
  shifted constants and immediate operands.
- Use demanded bits to narrow surrounding operations and constants and
  remove redundant masks (CRC32).
- Price the extra parity jump in layout and cost reports. Check for
  duplicate reads when CMOV and zero-extended SETCC share a folded
  compare (`sqlite3VdbeHalt`).

## Library calls LLVM's backend expands

- Consider repeated string operations for gaps in the store budget,
  minimum size and variable-size inline operations (doc/x86_isel.md).
- Avoid copying the second load pair into the result block registers
  in `memcmp_12` (test/x86/memory/memcmp_asm.mi, doc/isel.md).

## Scheduling and pressure search

See doc/scheduling.md, doc/register_pressure.md and
doc/vector_legalization.md.

- Prioritize independent loads in min-plus cells without changing alias
  or store order. Start independent divides earlier in flops-7 and
  check divider contention in pi. Retain the flops-6/8 pressure guards.
- Try moving the other reader before a tied overwrite in a finished
  schedule. Backtrack or use a beam at greedy dead ends. Weight call
  crossings earlier and scale search effort by frequency and excess.
- Compare predicted and allocated costs for cftmdl, rmatmult3,
  hypre_SMGResidual, eamForce, massive_count, decrypt and fp80 calls.
  Trace the RGB-to-gray scalar spills before retrying the shift/truncate
  shuffle (benchmark log, dadefc087).
- Factor remaining local functions in schedule and pressure search.
  Check whether adjacent scheduling can reuse liveness.
- Price fusion against load hoisting after allocation, repair split
  pairs where dependencies allow and refine CPU-specific pairing.
- Try reordering loops with a separate back-edge block once a
  latency-bound example turns up.
- Check strided word gathers in lencod, weighted mask conversion costs
  and masks built without compares or truncations. Investigate upper
  half loads (`single_high`), wide extracts and the residual SIBsim4
  gap. Check table-base residency and extraction copies in enc-3des.

## Carried sums with many accumulators

Compare recurrence latency with port demand on targets where FMA has
more throughput than add. Try distributing `x * (y + 1)` under contract
and ninf (doc/x86_isel.md).

## Branch probabilities and profiles

See doc/branch_probability.md, doc/bench_pgo.md and doc/cold_code.md.

- Compare MIR probabilities with llc after finalize-isel. Recheck static
  duplicate switch successor rounding and sqlite3BtreeRollbackStmt exits.
- Review frequency saturation and retune static thresholds with profiles
  for allocation, alignment, duplication, move hoisting, CMOV and demand
  placement. Include measured call frequencies in spill costs.
- Consider size optimization of cold blocks in warm functions, ordering
  hot functions by entry count, splitting cold blocks and laying out
  chains by measured edge counts.
- Account for unweighted selects and throughput-bound loops in CMOV
  conversion. Try peeling dominant profiled switch cases.
- Start any common-tail follow-up with a repeated cleanup and check
  successor code, operand homes and unwind states (doc/block_merging.md).

## Layout and control-flow edges

See doc/block_layout.md, doc/tail_duplication.md and doc/x86_emit.md.

- Sweep alignment thresholds and weight rotation entries by frequency.
  Investigate size-aware function alignment and hot return sites.
- Separate code size from placement in sqlite3. Consider original IR
  order to break branch ties, dispatch duplication and moving cold
  members out of compact loops.
- Try conditional tails before allocation with SSA repair and selecting
  hot predecessors. Check 8b10b with address sweeps and branch traces
  to separate predictor effects from fetch. Keep siod layout-sensitive.
- Address moves blocked by the other path's live registers, invokes,
  stateful reloads and flag writes. Check share estimates against
  profiles (`simple_ladder_defend`).
- A conditional whose edges reach one block only after block layout
  forwards an emptied block is dropped at emission, its compare not:
  four in 13,702 x86 functions, none on AArch64. If it grows, turn such
  a conditional into a jump after forwarding and remove what only it
  read, with `_remove_unread()` of scheduler/block_merging.py shared.
- A loop-carried copy left alone on a latch edge, because its target
  register is live into an exit, costs AArch64 one jump per round where
  layout does not rotate the loop (Shootout-hash's lookup; netbench-url
  `find_destination` without a profile, whose static weights send most
  header entries to a cold exit). Moving the copy to the header's top
  and delivering in its source register on the other edges removes the
  jump, but neither before layout, which already rotates most such
  loops, nor after it, where branch tail duplication copies the header
  into the rest (doc/benchmark_log.md, 2026-12-31). What is left needs
  the copy on the other entries in a block of its own, as in front of a
  branch that reads the target register.

## Benchmark configurations

See doc/bench.md.

- Define fixed-iteration opt-in commands for calibrated programs.
  Preserve file checks and distinguish exit-only smoke tests.
- Refresh whole-program MultiSource results with medium code size.
  Settle flake variant names and share inputs and references across
  compiler variants while keeping workload sizes separate.
- Attribute inlined code by source line across compilers. For GCC check
  consumer-typeset against
  [the source repair](https://github.com/llvm/llvm-test-suite/pull/405)
  or per-program loop flags, check header and runtime compatibility,
  and filter additional compiler-specific flags as needed. Account for
  startup and unlikely sections in placement controls.

## Vector and media investigations

Reproduce the cases with current IR before taking old counts as priorities.
See doc/x86_vectors.md, doc/vector_legalization.md and doc/x86_isel.md.

- Close the rest of lencod's distance to llc at `-march=znver4` in
  `SetupFastFullPelSearch` after the masked word loads widened: about 150
  more `movl`, spills and reloads than llc and different gathers
  (doc/benchmark_log.md, 2026-12-31). Reduce sparse index packing there
  and constant addresses in `calc_MAD`. Time wide-index gathers outside ZMM graphs.
  Isolate expansion and flow costs separately in `DoAssignIteration`.
- Avoid mask lane conversions for all-mask readers without DQ (pivco).
  Use instruction masks on shorter truncations. Check F-only compress
  and expand, VL permutes, multishift and truncating stores.
- Split wide shuffles into ZMM pieces (JPEG upsampling and transpose).
  Read low halves and quarters in place when allocation avoids a full
  register copy (`ary2`). Check EVEX forms with different opcode names.
- Minimize GSM's qword clamp to words. Look at saturation without
  SSE4.2, signed clamp and pack, duplicate halves, and provably safe
  widening of odd-sized accesses. Try direct qword-to-byte narrowing.
- Track scalar broadcasts and nonwrapping products in known bits while
  guarding select-to-LEA. Price narrowing distinct factors. Prove the
  lane and escape conditions for more word dot products. Try word
  multiplies and packing for byte overflow and high dword products for
  dword overflow (vector_overflow_asm.mi).
- Reduce two-vector shuffle chains and simplify constant SSE2 blends.
  Consider noninitial lane broadcasts, memory blends, AVX2 dword then
  byte permutes and joined YMM truncation. Compare wider unpacking in
  uuencode with the existing byte shuffles.
- Recheck narrow signed loads and packed conversion in `window_subband`,
  `fft_long` and `fft_short`, lane moves in beamformer and Bullet and
  the state and alignment barriers in Puzzle's `Place`.
- Establish allowed flags and error bounds before trying approximate
  reciprocal square root in HACC. Investigate conversion dependencies
  after calls that write upper registers (doc/false_dependencies.md).

## Cases to isolate before changing a policy

- Separate row-entry spills, guards, cold edge copies and jumps in AMGmk,
  miniGMG and HPCCG. Inspect Linpack's resume index and bounds. Check
  tied FMA temporary demand in flops-5/6/8 and invariants kept in memory
  from entry (doc/regalloc.md).
- Distinguish address selection, placement and rematerialization in
  enc-3des, PAQ8p, s452 and miniFE. Trace the fixed argument preference
  in 8b10b's `runTestbench`, carried conflicts in salsa20 and repeated
  reloads in rmatmult3, Perm, CrystalMk, anagram, dijkstra and g721
  (doc/x86_placement.md and doc/regalloc_ideas.md).
- Measure reassociation and reload folding in BLAKE2b. Check mask
  reloads and insert/extend chains in profiled AES. Price demand ahead
  for overfull SHA3 and BLAKE2b carries and repeated reads in `field_sqr`
  against the decoder losses. Check K512 pointer indexing.
- Prove bit disjointness for huffbench byte accumulation and reduce its
  decoder comparison separately from PAQ8p booleans (doc/x86_flags.md).
- Separate page walks and fill-buffer pressure from address costs in
  lu and ludcmp initialization (doc/scheduling.md).
- Reproduce anagram, whetstone, nussinov, Treesort, cdecl, spiff and
  five11 changes since `330b077` on identical IR before bisecting.
  Verify media count wins in cycles (doc/bench.md).

## TSVC

See doc/strength_reduction.md, doc/memory_disambiguation.md and
doc/regalloc.md.

- Compare `set2d` outer offsets, `check` global cost and the remaining
  s171 and s1232 formula differences with scripts/lsr_compare.py.
  Consider pointer offset argument coalescing with profitability guards.
- Inspect s279 join permutations and FMA ties, s128 float induction
  updates and extracts, s2710 control flow, s126 carries and s232 outer
  copies. Check s292 repeated reads after disjoint stores and s343
  rematerializations against the newer memory and placement rules.
- Investigate tail calls in the shared `check` routine.

## Other backend cases

- Try a full-register LEA for tied narrow adds with dead flags and a
  copied operand. Preserve upper-bit facts (doc/x86_isel.md).
- Try two-entry constant-pool loads for FP selects feeding arithmetic.
  Test PTEST carry for all-set masks and inverted compares
  (doc/x86_vectors.md).
- Check BOLT instrumentation gaps with jump-table bases outside the
  dispatch block. Consider clearing counters after fork and dumping
  before exec (doc/bench.md).
- Select MIR printers per target and represent subregister indices on
  edge operands without target dependencies in IR (doc/mir_syntax.md).

## Narrow copies, loop entry and frame layout

See doc/x86_isel.md, doc/regalloc_ideas.md and doc/x86_stack_coloring.md.

- Represent narrow ABI operands and returns as subregisters. Decide
  narrow reads across joins before late rewrites change upper-bit facts.
  Weigh smaller slots against lost memory folds and partial writes.
- Trace repeated table-base reloads in the zstd sequence and Huffman
  decoders. Use entry class demand for freed homes in `compress_block`.
  Price rare clobbers per path against per-read rebuilds or reloads in
  `matchpat_loop`, `compute_connection_distances` and sqrt_errno.
- Test freeing base registers held by outer-loop values in floyd-warshall
  against spill regressions. Check static slot weights in
  `sqlite3VdbeRecordCompare` and frame size in gobmk.
- Investigate separate push points with adjusted stack offsets on
  dominated paths. Avoid leaf frame padding where slot alignment permits.
- Extend stack coloring to proved nonescaping indirect accesses, partial
  lifetimes, boundary comparisons and regions open on return. Keep a
  complete scoped use proof. Measure merge interference and subrange
  packing before changing whole-object coloring (doc/stack_coloring.md).

## Global data and unwind information

- Cover Mach-O ifunc stubs, nonzero address spaces and target extension
  data. Handle large-model and x32 TLS with those targets (doc/x86_emit.md).
- Revisit which traps need TRAP_KEEP for unwinding versus debugging.
  Generalize register-or-known-slot operands when a second user appears.
  Exercise throwing paths in spirit, stepanov_container and reversefile
  (doc/x86_unwind.md).

## `poison` and `undef`: what is left

See doc/arbitrary_and_undef.md and doc/false_dependencies.md.

- Extend immediate freeze handling to all-immediate uses and addresses.
  Keep one choice when selection splits one read into multiple uses.
- Avoid committing unused aggregate limbs and preserve uncommitted
  instances when moving reads across blocks in CMOV conversion.
- Rematerialize operations independent of their arbitrary input bits.
  Choose untied sources with better clearance or use a zeroing idiom.

## LLVM IR parser and printer

See doc/llvm_parser.md.

- Extend the intrinsic table with return, parameter and overload
  descriptors. Validate signatures before applying attributes, infer
  undeclared names exactly and share the table with selection. Include
  argument attributes when needed.
- Investigate keeping memory-free, nonspeculatable intrinsics pinned
  to their block without ordering other memory accesses (doc/isel.md).

## Rewrite builders and guarded reads

- Turn `_fold_subtracted_constant_divisions` into a `RewriteRule` in
  `x86_rewrites()` and drop its separate scan (doc/passes.md).
- Let `sink_load_state()` pass the joined state to edge readers when a
  comparison load sinks past a disjoint store. Replace private gather
  and lowering builders where the shared ones fit (doc/isel.md).
- Price live address inputs, GOT reads, folding and frame setup before
  sinking dynamic guarded reads. Check ks, perimeter, sim and
  massive_count (doc/placement.md).

## Application follow-ups

See doc/regalloc.md, doc/scheduling.md and doc/block_layout.md.

- Reduce SciMark LU row pointers, bounds and remainder setup before
  changing load order. Isolate the sparse row alignment boundary with
  bounded padding, checking chomp, sieve and functionobjects.
- Evaluate dominating spill points after guards in quicksort and dbms
  query. Price newly covered paths and frame setup. Guard flops and
  reduce PAQ8p reconciliation separately. Track scalar lane demand
  across calls for dbms penalty.
- In lambda reduce early environment addresses and root reloads.
  Separate both-null pointer tests from root residency in equality,
  clones and deleting destructors.
- Check the fixed last use of the list deletion loop argument. Compare
  pushes with spill bytes in frontend-bound code. Test recursive base
  case fall-through only with corroboration beyond fib2.
- Reduce hexxagon's adjacent complemented loads to a single wider read
  if legal. Inspect mafft address deltas and URL search join copies.

## Integer and compression kernels

See doc/regalloc_ideas.md, doc/scheduling.md, doc/x86_isel.md and
doc/llvm_comparison.md. Recheck the old loops before tuning.

- Compare hot case tests with bit tests in `ggc_mark_rtx_children_1`.
  Check carry permutations in `mark_used_regs` and `bitmap_operation`
  and case-local rematerialization in `constrain_operands`. Check for
  lost nneg facts in `special_rescue_moves` and isolate the P7Viterbi
  gain seen only at 27d6c692.
- Try scheduling split lane loads near their tests in `quantum_toffoli`.
  In gobmk isolate cold-call arguments in approxlib, edge placement in
  matchpat_loop, stack traffic in order_moves and do_play_move and
  pointer updates in popgo.
- Account for future copies, fixed operands and high-byte pressure in
  the Huffman decoder. Check shared high-byte readers, parity, word
  shifts and Rijndael table bases.
- Price rebuilding hash multipliers against actual register demand in
  doubleFast, fast and row matchers. Follow chains of carried copies
  through intermediate updates in HUF. Check lazy matcher header
  permutations, HUF wrapper argument copies and ordering of table reads.
  Guard get_next_move_from_list and str_gsub.
- Check xz `lzma_mf_bt4_find`, zlib `longest_match` and zstd lazy2_row
  against placement and allocation changes. Try earlier independent
  loads in `R_DrawSpan` within pressure and alias limits. Time the shorter
  add chain in `R_DrawColumn`.
- Trace Lua dispatch stores, PC reconciliation, extensions and taken
  branches. Check table bases in DES, calls in spiff and anagram, ANDN
  subset tests in four-in-a-row, redundant comparisons in Treesort,
  fasta pointer induction and tail memmove in nbench.
- Price frame setup pulled above early exits by merging comparisons and
  arithmetic in Permute. Check Lua's empty-string path too. Preserve
  the frame-free paths in fib and tak.
- With profile use and ThinLTO check remaining dispatch stores against
  sinking to calls, recursive argument preservation in Ackermann,
  pathfinder and Doom's reversal by function (doc/bench_pgo.md).

## Floating point and C++ reductions

See doc/llvm_comparison.md, doc/x86_vectors.md and doc/x86_isel.md.

- Test immutable coefficient reads across calls in planetpv and later
  argument preparation in trace_line. Recheck ADI forwarding after
  affine normalization and measure spectral norm's extra multiplies.
- Check outer-loop copies in SciMark SOR and CrystalMk setup around
  calls. Try scalar predicates for vector selects in Olden power and
  preserve width through the McCat transpose. Check miniFE coordinate
  predicates and shared splat lifetimes.
- Isolate PAQ8p shift extensions, rounding and max setup and wide
  products, Bullet's short vectors and predicates, Minisat's repeated
  watch test, and tramp3d index extensions and boolean masks.
- Check demanded return bits in byte comparators, exception-only
  constants in Spirit and memory decrement across unlock with ordering
  intact. Prove the selector on single typed catches separately from
  cleanups and forced unwinding (doc/x86_unwind.md).
- Trace random-number back-edge copies through implicit multiply
  operands, Hexxagon boolean loads and redundant shift arithmetic,
  Obsequi spills, PENNANT FP predicate accumulation, ALAC coefficient
  spills and predicates, CLAMR cross-bank selects, Ocean call survivors
  and the mixed printer and switch costs in Kimwitu.

## Compile time

Wait for profiles of real inputs before optimizing the synthetic cases.
See doc/strength_reduction.md, doc/regalloc.md and doc/scheduling.md.

- Avoid describing every dominating test for each loop in
  `_remember_tested_invariants()`. Preserve term ranks and invalidate
  descriptions on rewrites. Prove cycle safety before retaining
  provisional descriptions past a phi.
- Avoid linear position searches and edits per operation in long blocks
  during insertion, reload folding and invalidation.
- Share flow summaries and distances across chains without events for a
  value. Check the cost of matching register pressure by constraints,
  clobbers and crossing operands before caching it.
- Preserve value numbering when sharing scheduler liveness. Check
  search budgets against code quality before lowering them.

## Strength reduction

- Reuse dominating program expressions beyond the local expansion
  window with a value map and poison proofs. Cover the outer recurrence
  in lsr_epilogue_resume.ll before adding preheaders systematically
  (doc/strength_reduction.md).
