# TODO

## Excluded: what not to do

Strict FP, constrained intrinsics, returns-twice and IR upgrades stay excluded.

## External-codegen options

- Support block sections (all and list), address maps and unique block
  section names, static data partitioning, function splitting and call
  graph sections (doc/external_backend.md).

## Pseudo probes

- Test keeping frequently executed copies with distinct block probes
  apart in tail merging. Compare speed, size and counts after profiling
  and rebuilding the changed binary (doc/pseudo_probes.md).

## Benchmark harness: stable external PGO training keys

- Pin original profiles for frozen campaigns and stop on an IR or profile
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
  (doc/regalloc_ideas.md, "Dispatch latch").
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

## Backend coverage and next steps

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

- Support direct memory values and folded indirect addresses, x87 outputs,
  other vector widths, stack alignment and unwinding, plus flag and
  register-move outputs on asm goto. Cover vector masks, EGPR operands
  and upper XMM/YMM outputs (doc/x86_isel.md, "Inline assembly").

## Symbol addresses as immediates: what is left

- Select memory adds with symbol immediates and byte compares where
  `!absolute_symbol` permits them. Model and emit `@ABS8` for sign-extended
  fields (doc/x86_isel.md).

## Hardening attributes: what is left

- Order vulnerable arrays and address-taken locals next to the stack
  guard. Extend register clearing to x87 and mask registers.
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
- Price address folding per consumer after placement. Compare base and
  index pressure with the computed address lifetime and load latency.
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

## Benchmark configurations

See doc/bench.md.

- Refresh whole-program MultiSource results with medium code size.
  Settle flake variant names and share inputs and references across
  compiler variants while keeping workload sizes separate.
- Attribute inlined code by source line across compilers. For GCC check
  consumer-typeset against [the source repair](https://github.com/llvm/llvm-test-suite/pull/405)
  or per-program loop flags, check header and runtime compatibility,
  and filter additional compiler-specific flags as needed. Account for
  startup and unlikely sections in placement controls.

## Vector and media investigations

Reproduce the cases with current IR before taking old counts as priorities.
See doc/x86_vectors.md, doc/vector_legalization.md and doc/x86_isel.md.

- Reduce sparse index packing in `SetupFastFullPelSearch` and constant
  addresses in `calc_MAD`. Time wide-index gathers outside ZMM graphs.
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
2. **Register allocation, about 25% (constant).** `compute_flow()` was the
   largest part (about 12% of all time). Since 2026-12-21 its worklist
   carries only the values that changed and its summaries hold positions, so
   nothing is shifted per event (doc/regalloc.md, "Lookahead before
   mutation"); most of what is left builds one `Summary` per event and
   changed exit. Register pressure of loop blocks remains about 6% on
   loop-heavy units, most of it `_match_count()`'s bipartite matching and
   `instruction_pressure()` per instruction; their results depend only on
   the instruction's constraints, clobbers and which operands cross, so they
   can be cached by that signature.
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
- **Allocator summaries.** `compute_flow()` of `regalloc/flow.py` and the
  liveness sets touch every live value in every block at least once: values
  times blocks where many values live through a long function. In a block
  without an event for the value the entry and exit summary are one object;
  going further means passing over such blocks, with one summary for a chain
  of them and the distance to its end.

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
