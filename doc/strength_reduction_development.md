# Strength-reduction development

Use this page for the current work queue and iteration procedure. Historical
results belong in [log.md](log.md); individual comparison findings belong in
[strength_reduction_differences.md](strength_reduction_differences.md).

## Completion criteria

| Area | State | Remaining work |
| --- | --- | --- |
| Native LLVM value graph | Textual API removal complete | Improve it when a concrete pass requires it |
| General strength-reduction pipeline | Implemented, with focused execution coverage | Identify unsupported preparation cases and document their intended scope |
| Correctness relative to Python | Tested cases pass; general equivalence unproven | Classify remaining differences and reduce any suspected semantic defects |
| Optimization choices | Different formulas, counter counts and instruction order remain | Separate harmless choices from missing transformations |
| Detailed x86 costs | Provisional by agreement | Defer until more of the backend is modeled |

Exact printed output and PHI counts help locate differences. They are not
correctness or performance criteria. Do not turn each count difference into
another mandatory optimization before classifying it.

Parity work has resumed under the [grouped parity plan](strength_reduction_parity_plan.md). The latest
saved broad comparison has 486 cases: 326 exact, 15 operand-order-only, and
145 other differences. The [case ledger](strength_reduction_cases.json) now has
77 open reviews after accounting for placement/layout, retained promises,
equal-inventory formulas, 15 dead-pure/reuse/empty-forwarder cases and five
negated-countdown cases, runTestbench's dominating extension reuse and the
showboard/new_Array2D_double pointer follow-ups and four string pointer phases.
The remaining 64 formula/cleanup cases have finite investigation groups in the
plan; three counter excesses and eight reductions
also remain open. The fourth extra-counter case, dbisect, now shares a safe
available increment and has the same counter count as Python; its other
formulas still need review. Crystal_Cholesky's eight redundant pointer PHIs
are also accounted for by exact recurrence sharing; its scalar/control formulas
remain open. The cast group and its pointer follow-ups are
accounted for. All 22 pointer leads were triaged; 10 remain open. S_skipword and
encode's loaded bases are accounted for using an exact dominating nonempty
access before initialization. Ordinary stable CSE still declines loaded pointer
origins. set_fderives is accounted for after one stable plain update moves to
the dominating header; full graphs and controlled grammar execution agree.
The fsm constructor's three field addresses also match after stable constant
offset folding. alabel's inverse phase also accounts for its loop and escaped
label pointer. The same rules add no other matches among all formerly open
cases. RESET_DEVICES now matches after compensating its shared global/index
origins and every equality bound; ordered/flagged/escaping uses are declined.
examboard and bmh_init now have complete graph matches with compensated pointer
views and stable indexed-base association. Their actual five-version executions
pass 5,940 calls and eight defined controls. This is diagnostic accounting;
production remains at 3a429368. sturm, fillrand and zeromatrix are now also
accounted for by complete graphs and 16,130 actual/source/projected calls with
14 defined controls. Fillrand regeneration uses explicitly enlarged backing:
the input corpus stores eight bytes into a four-byte global on that path.
Original-size storage is tested separately on defined cached-state paths.
test0 and list_print_n additionally combine reviewed graph simplifications
with original overflow promises retained by Rust. Fresh native identity/input/
dependency/use audits account for those flags; executable witnesses keep them.
The all-open check finds no other such cases. Crystal_pow now also matches
after a guarded byte/element counter-unit projection and static allocation
identity sharing. Positivity, divisibility and a no-wrap bound are proved from
dominating branch arms. Reduced and actual-function checks pass within their
recorded scopes. Next inspect the remaining 27 address-scale/width leads,
starting with Crystal_Cholesky's conditional countdown and two narrow-counter
representations. Its full matrix/vector execution checks now pass for ordinary
and larger allocated LLVM contexts, including overlapping RHS/output buffers;
the complete graph review remains open.
getmove/suicide retain other differences after their partial index rewrites.
Countdown sign/setup cost choices remain deferred with the detailed x86 cost
model. The current checks do not establish parity.

## Source reuse boundaries

| Layer | Responsibility |
| --- | --- |
| `lsr_expand/reuse.rs` | Capture plain source counters from the unmodified graph |
| `lsr_expand/tested.rs` | Capture consuming-branch witnesses and stable guarded sources |
| `lsr_expand/chain_definedness.rs` | Dependency analysis for definedness and stable choices |
| `lsr_expand/scheduler/sources.rs` | Decide whether a captured source satisfies this read's phase, placement and availability |
| `lsr_expand/scheduler/offsets.rs` | Prove a defined delta between compatible counter expressions, then query eligible sources |
| `lsr_expand/scheduler.rs` | Schedule dependencies, emit instructions, and roll back failed roots |

Capture-time eligibility does not authorize reuse at every insertion point.
Guarded values require a strictly dominating consuming branch at the actual
read position. Current-value witnesses cannot supply post-increment reads.
Plain exact reads can reconstruct an unavailable update; offset candidates
must already be available. These decisions are centralized in `sources.rs`.

Congruence cleanup also permits a current PHI to read a live integer counter's
available literal-step increment. It checks source definedness and every use's
dominance, rebuilding proofs after each edit. A focused late check runs after
retired source/LCSSA users are removed and increments are placed; those old
users can block otherwise valid reuse during initial cleanup. It preserves
instruction placement and leaves ordinary DCE to the caller.

The alias cache includes insertion point and expansion options. Keep those
dimensions when changing placement or reuse. Counter identity has its own
cache because it is independent of the read phase. Existing tests cover
query order, phase, guard bypasses, poison and rollback.

Do not collapse every safety proof into one universal predicate. Original
source reuse, newly emitted offset evaluation, and congruence cleanup have
different obligations. Share dependency primitives and explicit request
checks where their semantics actually agree.

## Iteration procedure

Enter `nix develop path:.` once. Use a consistent `CARGO_TARGET_DIR` for a
workstream; switching target directories rebuilds the same dependencies.
Set `LLVM_OPT` to the LLVM `opt` executable, with matching `lli` beside it.
Some integration helpers skip LLVM verification/execution when it is unset.

1. Start with one reduced case and a specific expected property. For a
   structural refactor, the expected property is unchanged behavior/output.
2. Run the affected test target, with a test-name filter during editing:

   ```sh
   cargo test --test llvm_lsr_tested_invariants guarded_enclosing_reads
   ```

3. Run the relevant neighboring tests when that case passes. Guard, phase or
   placement changes need expansion, application, chain and PHI-edge coverage.
   Avoid rerunning the full corpus after each small edit.
4. For a refactor, build the example once and replay saved Rust inputs/outputs:

   ```sh
   cargo build --example x86_strength_reduce
   python3 scripts/check_lsr_replay.py "$LSR_BASELINE" \
     --rust-binary "${CARGO_TARGET_DIR:-target}/debug/examples/x86_strength_reduce" \
     --output-dir "$LSR_REPLAY_OUTPUT" --llvm-opt "$LLVM_OPT" --jobs 4
   ```

   `LSR_BASELINE` is an existing `compare_x86_strength_reduce.py` output
   directory. `LSR_REPLAY_OUTPUT` must be empty. Add `--case case-00111` or
   `--function nodeListPrettyPrint` for selected cases. The replay preserves
   saved Rust arguments and uses saved inputs even if the corpus has moved.
   Exit zero means every selected output is byte-identical and, when requested,
   LLVM-verifies. Changed output, a crash or verifier failure returns nonzero.
   Outputs and diagnostics are retained; this check does not recompute Python
   results or prove semantics.
5. Run a fresh Python comparison at a behavior-changing milestone, a reference
   revision change, or when investigating an oracle discrepancy. Execute
   reduced original/Python/Rust cases for suspected semantic differences.
6. Format, lint, record the result, and commit the completed chunk.

The replay tool's failure/selection checks run without Rust or LLVM:

```sh
python3 scripts/test_check_lsr_replay.py
```

## Next bounded improvements

- [x] Centralize request-dependent source reuse checks.
- [x] Add saved-output replay for refactors without rerunning Python.
- [x] Generate conservative triage groups for every saved difference in the
  [case ledger](strength_reduction_cases.json). Reviewed dispositions remain open.
- [ ] Review and record an explicit disposition for each remaining difference:
  ordering/naming, equivalent formula choice, missing transformation, suspected
  semantic defect, unsupported input, or unclassified. Preserve the evidence
  and Python revision; never infer equivalence from counts alone.
- [ ] Measure slow cases and separate Rust pass time, Python work and LLVM
  verification before optimizing algorithms. No compiler hotspot is established
  by the current measurements.
- [ ] Extract further scheduler decisions only when a concrete change requires
  them. Avoid a broad rewrite while behavior and proof boundaries are stable.
