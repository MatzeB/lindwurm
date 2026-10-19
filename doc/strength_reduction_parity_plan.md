# Strength-reduction parity plan

## Goal and scope

Match Python's supported strength-reduction transformations and preserve
defined program behavior. Exact printing is a diagnostic, not the completion
criterion. Detailed x86 cost modeling remains deferred by agreement.
The production path continues to use the native typed value graph.

Reference: Python `af583f584cd339bab94fe36ddfd19d3b73b85670`.
Starting Rust revision: `549b8446`. The saved comparison has 486 cases:
326 exact, 15 operand-order-only, 145 other. All saved Rust outputs verify;
execution checks cover the documented reduced cases, not all 486 functions.

## Groups and priority

| Priority / group | What belongs here | Required evidence to close |
| --- | --- | --- |
| P0: correctness and support | Crashes, invalid IR, wrong observable results, newly introduced poison, supported Python inputs declined by Rust | Reduced failing-before regression; original/Python/Rust execution or an explicit semantic argument; relevant neighboring tests |
| P1: missing transformations | A supported Python transformation is absent independently of detailed target costs | Identify the first divergent stage, reduce it, implement the missing behavior, and check results and affected use/phase cases |
| P2: alternative formulas | Different counter origins, phases, signs, casts or address formulas | Account for all affected uses and exits; execute a representative reduced case; identify whether any optimization is missing |
| P3: cleanup and representation | Dead arithmetic, independent instruction placement, PHI/equality operand order, retained original promises | Narrow structural evidence or a reviewed semantic explanation; never erase flags or side effects to declare equality |
| Deferred: target quality | Choices requiring accurate x86 costs/register modeling | Demonstrate a cost-policy difference and record the deferred dependency |
| Unclassified | A difference whose cause is not established | Keep open until assigned with evidence; count similarity alone is insufficient |

Every nonidentical case gets a stable case ID, function/source identity, output
hashes, an initial triage group and a review state. Automatic triage may identify
promise-only graphs or counter-count differences; it cannot declare semantic
equivalence or a missing transformation from those features alone.

## Work sequence

1. **Build the inventory.** Reuse saved outputs to classify all 160 raw
   differences. Keep exact and operand-order counts unchanged. Produce a
   machine-readable ledger and group summary; preserve unclassified cases.
2. **Review simple families.** Check promise-only differences, then independent
   placement/dead cleanup. Record the exact rule and its limits. Reuse reduced
   execution evidence already recorded for the nine inline differences.
3. **Investigate substantive families.** Start with counter excesses and changed
   live effects/exits. Locate the first divergent analysis/candidate/selection/
   expansion/cleanup stage. Give correctness findings priority over quality.
   A recurring cause becomes one work item with its affected cases.
4. **Implement one cause at a time.** Reduced regression first, then fix and
   neighboring tests. Commit completed chunks. Update the ledger with evidence
   rather than treating each corpus function as a separate feature request.
5. **Validate the milestone.** Batch a fresh pinned Python comparison, LLVM
   verification and the relevant execution checks. Use saved Rust-only replay
   during refactors. Document remaining unsupported inputs and accepted or
   deferred differences explicitly.

## Completion gate

- [ ] Every sampled difference has a reviewed disposition and evidence.
- [ ] No known correctness regression, invalid IR or unexplained failure.
- [ ] Supported transformation gaps are fixed or explicitly agreed out of scope.
- [ ] Alternative formulas account for current/post reads, exits and effects.
- [ ] Remaining target-dependent quality differences are listed as deferred.
- [ ] Pinned broad and inline comparisons, relevant tests and execution checks
  pass their stated criteria on the final revision.

Passing this gate establishes parity for the documented support and testing
scope. It is not a proof of arbitrary LLVM program equivalence.

## Current inventory

The [case ledger](strength_reduction_cases.json) records all 160 raw differences
with source/function identities, output hashes and graph inventories. Current
reviewed groups are:

| Triage group | Cases | Review status |
| --- | ---: | --- |
| PHI/equality operand ordering only | 15 | Structurally accounted by the tested narrow normalizer |
| Retained input promises | 14 | Accounted by native identity/dependency/use audit |
| Constant phase and original promises | 1 | PASS2: complete projected graphs; retained original properties, equivalent constant inputs and no new consuming uses |
| More scalar PHIs in Rust | 3 | Open: address/exit counter choices still need review |
| Remaining formulas after reuse fix | 1 | dbisect's extra counter is fixed; other formulas remain open |
| Fewer scalar PHIs in Rust | 6 | Open: account for affected phases/uses |
| Affine counter/address views | 5 | Cholesky, ParseInputFile, PSEUDO_BYTE, simulator main and strncmpic: complete graphs and scoped actual-function observer checks |
| Pure block-local placement | 5 | Structurally accounted; effects/flags/CFG preserved |
| Block/PHI layout | 3 | Structurally accounted by CFG/value bijection |
| Reviewed alternative formula | 1 | gnugo: exact address/order execution and equal outside-loop graph |
| Combined placement/retained promises | 1 | Accounted by graph pairing and native provenance |
| Combined projections/retained promises | 3 | test0/list_print_n/wc: complete graph pairing, unchanged original overflow promises and flags retained in witnesses |
| Byte-GEP association / pointer phase | 3 | Accounted by scoped full-graph rules and actual-function execution |
| Pointer increment read phase | 4 | Four string routines: full graphs and actual-function oracles; Rust already shares the update |
| Previously consumed pointer phase | 2 | S_skipword/encode: exact loaded pointer has a dominating direct access; full graphs and execution |
| Pointer update placement | 1 | set_fderives: both phases, one cross-block plain update; full graphs and controlled grammar execution |
| Stable constant pointer offsets | 1 | fsm constructor: three compensated field addresses; full graphs and all transition cells checked |
| Inverse pointer phase | 1 | alabel: current reads and escaped printf label match after shifting the origin; full graphs and actual output |
| Shared global/index origins | 1 | RESET_DEVICES: every address and EQ/NE bound compensated; full graphs, device effects and modular checks |
| Stable pointer views / indexed bases | 5 | examboard/bmh_init/sturm/fillrand/zeromatrix: full graphs and actual-function oracles; execution scopes recorded |
| Bounded counter units | 1 | Crystal_pow: complete graphs after guarded scaling; reduced and actual-function execution |
| Combined pointer origins / fixed trips | 1 | showboard: every address and three constant trip predicates checked |
| Dead pure cleanup | 10 | Full graphs match after guarded dead cleanup |
| Stable pure reuse | 4 | Full graphs match after exact same-block sharing with stable operands |
| Dominating integer-cast reuse | 1 | runTestbench: two stable extensions shared; full graphs match |
| Empty forwarding blocks | 1 | ReadDict: full graphs match after checked branch/PHI rewiring |
| Negated countdowns | 5 | Eight recurrences: full graphs, promise audit/range proof and execution checks |
| Private comparison-counter phases | 6 | Complete graphs, original-promise audits (strict or after GEP preparation) and reduced family execution |
| Inverse integer offsets | 4 | basicmath main, NumberOfBitsNeeded, internet_checksum and assembler main: complete graphs and modular cancellation |
| Fixed iteration exit tests | 7 | Complete graphs after exact first-positive modular solutions; reduced family execution |
| Integer counter test/placement views | 2 | TreeCCParse/nodeListPrettyPrint: complete graphs, strict promises and reduced family execution |
| Stored counter phase | 1 | yylex: identical stored stream, strict promise audit and reduced aliasing execution |
| Local defined arithmetic / exit-PHI transport | 1 | G_do_miller: complete graphs, explicit noundef instances and exact original edge/value transport |
| Scalar affine phases/equalities | 4 | Q_do_exact/count/suicide/update_crc: complete graphs, exact-width observations, strict promise audit where needed and reduced execution |
| Single-use byte-address association | 4 | BubbleSort and three benchmark mains: complete graphs and exact pointer geometry without globally stabilizing opaque bases |
| Defined return/address views | 1 | mkmatrix: explicit malloc noundef return contract, existing exact address views and complete graph match |
| Bounded address/range model | 1 | pcmp: unconditional setup bounds, exact shift domains and private load phase; separate model/executable witnesses |
| Remaining formula/cleanup families | 30 | Open: grouped below |

There are **40 cases still open**. No automatic grouping claims that
promise removal, equal instruction counts or fewer counters prove equivalence.
Regenerate into a new file to preserve subsequent review annotations:

```sh
python3 scripts/classify_lsr_differences.py \
  --comparison-dir "$LSR_BASELINE" --rust-revision 549b8446 \
  --output /tmp/lsr-cases.json
python3 scripts/check_lsr_difference_groups.py
```

### Remaining formula/cleanup families

These 30 cases are leads based on graph inventories after guarded cleanup,
not confirmed causes or missing transformations. Memory and external-call
inventories agree; this does not establish that their operands agree. The
two intrinsic cases differ in unused min/max bound calculations and still
have other formula differences after their removal.

| Lead | Cases | Next question |
| --- | ---: | --- |
| Pointer phase or sharing | 5 | Shared pointer origins and remaining observed pointer phases still need review |
| Address scale or width | 17 | Which scale/cast difference is selected, and is any reuse missing? |
| Scale or mask | 4 | Is this an alternative formula or a missing transform? |
| Intrinsic bound formula | 2 | Which bound choice explains the remaining live formulas? |
| CFG preparation | 2 | Why do P_file_parse and initEamPot still differ after empty-edge cleanup? |

Reproduce from saved outputs without rerunning the pass:

```sh
python3 scripts/review_lsr_cleanup.py \
  --comparison-dir "$LSR_BASELINE" --output /tmp/lsr-formula-review.json \
  --output-dir /tmp/lsr-cleanup-witnesses --llvm-opt "$LLVM_OPT"
python3 scripts/check_lsr_cleanup_review.py
```

### Deferred target choices

The five reviewed countdown cases use equal numbers of counters and updates,
with opposite signs and identical zero tests. Rust emits an extra setup
negation for each of their eight variable counters. Their behavior is accounted
for; choosing the cheaper sign/setup with accurate x86 costs remains deferred
under the agreed cost-model scope. This is not an exact-output match.

RESET_DEVICES uses one counter/update on both sides, with different shared
global/index origins and exit constants. Its complete addresses and predicates
are accounted for. Choosing between these target-dependent origin/setup choices
remains deferred; the checks do not establish equal machine costs.

## Current work

- All promise-only and equal-inventory cases are accounted for under the
  documented rules. The next 15 cleanup cases are also accounted for through
  complete graph checks; all 30 projected modules LLVM-verify. Five countdown
  cases are now also accounted for with graph, promise and execution evidence.
  Dominating-cast sharing also accounts for runTestbench. There are 40 open
  cases: three counter excesses, six counter reductions, dbisect's
  remaining formulas and 30 cases in the families above.
- Fixed dbisect's missed current-read reuse with a native constant-step and
  dominance proof, repeated after old source/LCSSA uses retire. Rust removes
  one PHI and two adds; its 23 scalar PHIs now agree with Python. Keep the
  function's other formulas open. A 486-case replay changes only dbisect;
  every output LLVM-verifies. Fresh pinned Python results for all four reviewed
  functions are unchanged. Raw comparison counts remain 326/15/145.
- The other three extra-counter functions carry separate address/exit values
  or memcpy destinations. Their final shapes expose arithmetic/register
  tradeoffs; candidate selection and complete semantics still need review.
- The cast-width group and its pointer follow-ups are accounted for. showboard
  additionally required three fixed-trip predicates, global-base/index origins
  and stable sharing; new_Array2D_double moves a private initial offset to each
  backward load. Full modules match after the checked projections, with all
  flags retained. Actual/source/projected executions and six controls pass.
- Triaged all 22 pointer-phase/sharing leads. Four string routines are accounted
  for by shifting a stable private pointer recurrence and reusing its increment
  for latch reads. Whole graphs match, all eight witnesses LLVM-verify, and
  12,165 actual/source/projected calls plus eight defined controls pass.
  S_skipword and encode additionally have a direct, dominating, nonempty access
  through the exact loaded pointer before initialization. That local witness
  accounts for their phases without broadening ordinary CSE. Both full graphs
  match, and 4,165 actual/source/projected calls plus four defined controls pass.
  set_fderives also matches after placing one stable plain update in the
  dominating header. Its 565 actual/source/projected grammar calls and four
  defined controls pass. All six earlier functions pass 16,330 calls and twelve
  controls against the changed witnesses. The fsm constructor is also accounted
  for after two private phases and three stable nested constant field offsets;
  1,185 actual/source/projected calls and four controls pass. Twelve pointer
  graphs remain open; the seven earlier witness pairs are unchanged by this rule.
- alabel's inverse phase now accounts for every loop read and its escaped printf
  label. Full graphs match; 4,640 actual/source/projected calls and four defined
  controls pass. Its new rule leaves all eight earlier witness pairs unchanged.
  Applying the current rules to all 87 formerly open cases finds no other full
  matches; those failures remain unreviewed rather than inferred bugs.
- RESET_DEVICES is accounted for by shared global association and an i64 index
  origin shift with every EQ/NE bound compensated. Both full graphs match;
  720 actual/source/projected and 1,008 reduced modular calls plus six controls
  pass. Nine earlier family witness pairs and both follow-up pairs are unchanged.
  Applying the rules to all 86 formerly open cases finds no other full match.
- examboard and bmh_init match after preserving every observed pointer as a
  compensated recurrence view and associating stable indexed bases. All 5,940
  actual/source/projected calls and eight defined controls pass. Eight earlier
  family witness pairs are unchanged; the changed TreeCCHashString/fsm witnesses
  pass their execution suites. All 85 previously open cases were checked: sturm,
  fillrand and zeromatrix also have full graph matches, pending execution review.
- sturm, fillrand and zeromatrix now pass 16,130 actual/source/projected calls
  and fourteen defined controls. Check ordered Sturm counts (including zero
  pivots and NaN/Inf), random bytes/all persistent state across sequential calls,
  and complete matrix/table footprints with reversed/shared rows. The corpus
  fillrand input writes i64 into a four-byte global; test original storage on
  defined cached-state paths and regeneration with explicit eight-byte backing.
  This input defect is shared by all versions, with no new Python bug.
- test0 and list_print_n combine reviewed base/cleanup projections with one
  original nuw/nsw add each that Rust retains and Python weakens. Fresh native
  identity/property/input/dependency/use audits pass; four executable witnesses
  retain their flags and verify. Only these two cases qualify among all 80
  previously open cases. This is combined structural/provenance evidence,
  without a new actual-function execution claim. The shared promise helper
  reproduces all ten earlier countdown witness hashes unchanged.
- Crystal_pow's unit choice is accounted for by scaling a private counter only
  after proving a positive aligned bound and no wrap before its first exit.
  All observed shifted values stay identical. Ordinary constant-count AS0
  allocation identities are stable leaves; allocation effects are retained.
  Full graphs match with flags intact. Reduced checks pass 3,134 calls and two
  controls, plus 1,800 actual calls/four controls for n=4..12 (the initialized
  fixed-array range tested). The 12 earlier family pairs keep their
  hashes; changed sturm/zeromatrix tail witnesses pass their execution suites.
  All 78 formerly open cases checked; other partial unit matches stay open.
- Crystal_Cholesky's eight duplicate pointer recurrences now share exact
  initial values, edges and steps after compensation. Shared/dominating
  initializers get fresh views while existing observers stay intact. Both
  projected functions verify and have 82 total PHIs/57 counter PHIs, but their
  full graphs still differ. All five bodies pass 1,680 calls/four defined
  controls against an independent matrix/vector oracle, including overlapping
  RHS/output buffers and explicitly larger LLVM allocations. Cases remain open.
  sgesl also loses one duplicate pointer PHI with four counter gaps remaining.
- Cholesky's conditional countdown entry is accounted for by plain negation
  before the entry branch and checked removal of a private initializer block.
  Its two constant i3 recurrences equal the low bits of existing plain i64
  recurrences on every iteration, including wrap. Preserve observed updates;
  normalize plain trunc/zext views to masks and share only dominating masks.
  Both projected CFGs now have 68 blocks; Python has 80 total/55 counter PHIs
  versus Rust's 82/57. Full graphs still differ. All 1,680 actual/source/projected
  Cholesky calls and four controls pass again. The 77 open-case total is unchanged.
- Native cleanup now hoists an already proven, plain literal-step integer
  update when needed to supply a shifted current PHI. Keep canonical phase/
  definedness checks, verify insertion/uses, and decline new motion for debug/
  metadata users or attached/promised updates. Cholesky drops three raw PHIs
  (57->54 counters); PASS2 drops one (13->12). Only those two outputs change
  beyond the earlier dbisect fix in the 486-case replay; all outputs verify.
- PASS2's updated whole graph is accounted for by a constant next-value view
  and its original overflow promise. Operand handles/dependencies have changed;
  use a separate native constant-phase input proof, the original instruction/
  properties/block and a subset of original result use sites. Keep every flag
  in executable witnesses. This is structural/provenance evidence; no new
  whole-assembler execution claim. The other fourteen promise-only cases stay
  in their unchanged-dependency category.
- Current Cholesky projections have Python 53 versus Rust 54 counter PHIs
  (78/79 total). Fresh current Rust and both projections pass all 1,680 calls
  and four controls again, while the full graph stays open. Frozen baseline
  inventories/hashes remain historical; current-output reviews bind the saved
  verified Rust replay, and the ledger lists superseded baseline outputs.
- Native cleanup also shares a private integer recurrence when every read
  passes through plain arithmetic into a plain truncation. Prove seed/step
  congruence at the widest observed width and identical stable strict seed
  dependencies, including dependencies that cancel algebraically. Keep full
  source observations and reject wider escapes or promises before truncation.
  Cholesky loses one more PHI and three other instructions: raw/projected Rust
  counter PHIs are now 53, total PHIs 78, matching the projected Python counts.
  Its complete graphs still differ by scalar setup and pointer/index phases.
  All 486 outputs verify; only Cholesky changes since 9fc952b5. All 88 related
  tests and the 1,680 Cholesky calls/four controls pass. Open count stays 77.
- Native expansion now reuses exact plain scalar arithmetic from a dominating
  instruction using native operand uses and the actual hoisted insertion point.
  Stable operands prevent correlating independent choices; flags and attachments
  block this new reuse. Eighteen current outputs change, losing 117 instructions
  and one Jacobi PHI. Cholesky raw instructions drop 853->838. Both projections
  now have identical inventories (709 instructions, 53 counter/78 total PHIs),
  while complete graph pairing still fails. All 486 raw outputs verify and
  104 related tests pass. Current Cholesky, Crystal_pow and allocation execution
  checks pass within their documented scopes. Four previously accounted changed
  cases retain full graph matches; twelve earlier pointer pairs keep their hashes.
- The word-count benchmark is accounted for by dominating duplicate-Add sharing,
  checked forwarding-block removal and a native audit of one retained original
  overflow promise. Full graph pairing preserves calls/effects and flags; this
  adds combined structural/provenance evidence without a whole C++ runtime claim.
  All 77 formerly open cases were checked; only this one is newly accounted for.
  Open count is now 76. Raw comparison counts remain 326/15/145.
- Cholesky is now accounted for through complete module graph pairing under
  opt-in affine recurrence/address views. A defined local iteration supplies
  every plain i64/integral byte-pointer current and update observation, with
  stable invariant seeds and strict poison dependencies retained. Bounded
  scaled EQ/NE tests require a positive invariant bound and a first exit before
  wrap. Executable witnesses retain flags; the two original Add promises use
  the existing native constant-input/subset-of-consuming-sites proof. Their
  strict unchanged-input/dependency audits decline and are not claimed.
  All 1,680 actual/source/projected memory/FP calls and four controls pass;
  37 verified fixtures, 7,124 reduced calls/three controls and modular laws
  check the general rules. Native output stays at 573c8ac2. Open count is 75.
- Applying the affine rules to all 76 formerly open cases finds four additional
  complete graph matches: ParseInputFile (case-00186), PSEUDO_BYTE (case-00265),
  simulator main (case-00316) and strncmpic (case-00326). These remain open
  pending execution/observer review; ten projected witnesses, including
  Cholesky's pair, LLVM-verify. Earlier default projection rules remain intact.
- Those four leads now pass 207,925 actual/source/projected calls and twelve
  defined controls. Check strncmpic's signed-byte/bound/alias behavior and full
  input storage; ParseInputFile's real file IO and complete global state;
  PSEUDO_BYTE's actual corpus helpers, output bytes and location/input state;
  simulator main's real stdout plus controlled backend call/argument/global
  effects. Execution boundaries, padded inputs, helper ABI bridge and excluded
  undefined source paths are recorded per case. All four are accounted for;
  the open count is 71. Production and default projection rules are unchanged.
- Private test-phase and inverse integer offsets now account for seven more
  cases, 71->64 open. Four ADPCM loops observe the same modular decrement
  value in opposite private counter phases; basicmath main, NumberOfBitsNeeded
  and internet_checksum differ by cancelling plain offsets. Full graph checks
  and strict native original-promise audits cover all affected uses/effects.
  Thirty LLVM fixtures and 164,352 reduced executions with two wrong-phase
  controls check the shared rules. No new whole-application execution claim,
  native transformation or cost change. The previous five affine witness pairs
  retain their hashes. Use family proofs and representative reduced execution
  for these local alternatives; add bespoke corpus harnesses only to resolve
  a concrete remaining risk.
- Fixed first-exit predicates account for init, getmove, two copies of
  glibc_compat_srand, initialize, new_Random_seed and new_Random. Solve the
  complete plain comparison modulo its width on a canonical I=[1,I+1];
  choose its first positive solution, preserving all other observations.
  All seven complete graphs match strictly and fourteen witnesses verify.
  Twenty-four fixtures, 86,870 exhaustive congruences and 672 reduced calls
  with two defined controls check self loops, separate latches and early exits.
  All twelve earlier affine witness pairs retain their hashes. Native output
  and costs stay unchanged; open count 64->57.
- Single-read opaque seeds and bit-preserving samesign comparisons account
  for sphereflake and qbsort main; a single-read inverse offset accounts for
  assembler main. Three original Add nsw instructions keep their original
  properties, direct inputs and uses. Strict original dependency checks remain
  false; separate native post-GEP-preparation checks pass. Require that explicit
  audit boundary, not just retained root identities. Thirty-nine rule fixtures,
  172,544 reduced phase/inverse calls and controls pass; ten native audit tests
  and Clippy pass. Nineteen earlier affine pairs remain accounted; eighteen keep
  witness hashes, while Cholesky loses four empty forwarders per witness and
  passes its existing 1,680 calls/four controls again. Open count 57->54.
- An opt-in --integer-counters profile accounts for TreeCCParse's update
  placement and nodeListPrettyPrint's private count-up/count-down equality.
  Require stable choices and literal-step pure Add/Sub for motion; preserve
  flags/consumers and leave speculative bypass poison unused. Unit comparisons
  require invariant stable seeds/bounds and no escaping counter observations.
  All four witnesses verify; both original overflow promises pass strict
  native audits. Twenty-eight fixtures, 65,536 private-unit calls and 288
  promised-update bypass calls/two controls pass. Fix EQ/NE ready-key ordering;
  reject ordered swaps and changed flags. All 22 default witness pairs keep
  their hashes. Native/costs unchanged; open count 54->52.
- Next bounded review: resume remaining counter/address families, starting
  with the first divergent analysis/expansion/cleanup stage for a repeated gap.
  Retain suicide's partial index rewrites as open until its complete pointer
  phases are accounted for.
  Prove source choices and affected reads before broadening the guard.
  Keep detailed target costs deferred.
  Any correctness/support finding takes priority over quality work.
- Full corpus reruns are reserved for milestones and concrete regression risks.
