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
