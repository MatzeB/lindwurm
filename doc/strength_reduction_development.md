# Strength-reduction development

Use this page for the current work queue and iteration procedure. Historical
results belong in [log.md](log.md); individual comparison findings belong in
[strength_reduction_differences.md](strength_reduction_differences.md).

## State on 2026-11-24

Strength reduction is a port of Python's `llvm_transform/strength_reduction.py` that follows
it step by step (`src/llvm_transform/strength_reduction.rs`: `prepare`, `Instance::plan`,
`Instance::implement`). Against the pinned Python (eeb7f74b):

- The IR after `x86.strength_reduction.x86_strength_reduce` equals Python's on all 400 corpus
  files of seeds 2026-2033 and on 664 of the 668 test inputs. The four that differ do so in
  the print or in GEP lowering: `uselistorder` directives, an empty phi, a
  `getelementptr ..., 0` constant Python keeps.
- `LLPARSE_LSR_DEBUG=1 cg_test` prints the plan of each loop in the format of
  `scripts/lsr_debug_python.py`; the two differ on two corpus files, in the order of a sum's
  terms (one of them varies from run to run in Python itself, see `TODO_PYTHON.md`).

Where the Rust code is built differently from Python's is listed in the module documentation
of `src/llvm_transform/strength_reduction.rs`. The sections below and the
[case ledger](strength_reduction_cases.json) describe the earlier, independent implementation
and its comparison against Python at an older revision; they are kept for their history.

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

Parity work follows the [grouped parity plan](strength_reduction_parity_plan.md).
The saved broad comparison has 486 cases: 326 exact, 15 operand-order-only,
and 145 other differences. All raw Rust outputs verify. The
[case ledger](strength_reduction_cases.json) has **40 open reviews**: three
counter excesses, six counter reductions, dbisect's remaining formulas and
30 formula/cleanup leads. The latest production change is dominating plain
integer arithmetic reuse at `573c8ac2`. Later commits account for alternative
outputs without changing production or target costs.

Prioritize a concrete correctness/support gap or the first divergent stage of
a missing transformation. For alternative formulas, check every affected
observation and exit using shared local rules and complete graph pairing.
Validate each rule with representative reduced execution and guard tests.
A separate actual-function harness is useful when a specific unresolved risk
requires one; it is not mandatory for every corpus copy of an already proved
local identity. Keep flags/effects in executable witnesses and separately audit
any differing original promises. The native auditor reports strict original
dependencies separately from dependencies after the driver's scalar-GEP
preparation. The latter still requires original instruction identity,
properties, direct inputs and consuming use sites; later dependency changes
remain rejected. A separate exit-PHI transport proof allows new single-use
plain PHI/branch collectors only when original incoming values and edges agree;
strict dependency/use metrics remain separate. Do not count a graph similarity or a passing
bounded execution alone as equivalence.

Current rule coverage includes affine current/update views, compensated pointer
origins and widths, bounded units/tests, stable sharing, private test-counter
phases, fixed first-exit congruences and inverse integer offsets. The opt-in
`--integer-counters` profile additionally checks private unit-stride equality
tests, stable literal-step update placement, and a single-store phase rule
that preserves the complete stored stream. Local arithmetic sharing after an
explicit noundef call consumption proves only the same current PHI instances
in the direct successor. Other escaping counters remain outside those rules.
`--scalar-affine-views` additionally uses independent iterations at each scalar
width and preserves every current/update observation, with plain EQ/NE tests
represented as a full modular difference. Zero coefficients retain strict
opaque dependencies; even factors are never divided. The older profiles stay
separate because plain/promised recurrence boundaries need different views.
The integer-phase leads are accounted for; address-scale/width, counter choices
and remaining pointer phases are next. Single-use plain byte-GEP association
also combines stable offsets while preserving the one opaque base read and
all outer observers. It never makes an opaque pointer globally stable.
Explicit call-site/direct-callee noundef return contracts now make each returned
instance stable, enabling mkmatrix's existing affine address views. Calls stay
effectful and separate, with their arguments and contracts intact. Nonnull,
noalias, argument-only noundef and string attributes do not prove defined returns.
pcmp is accounted for by a private load phase and bounded setup arithmetic.
The opt-in `--range-views` profile saves separate executable and model files:
executables retain promises; the model discharges only independently proved
Add/Mul/Shl overflow bits. Bounds never assume the bits being proved. Literal
shift/multiply views keep the exact promise domain, excluding nsw sign-bit
factors. A private initializer may keep its one opaque read through an exact
pointer-load phase translation, without granting general stable-value reuse.
Next inspect counter selection/expansion stages directly for the remaining
counter-excess/reduction families and prioritize a concrete transformation gap.
The Viterbi extra destination PHI is traced: Python generates the native
alternatives, then winner-register complexity pruning removes the destination
choices before solving. Its own scorer rates the native set at 6 instructions
versus the chosen 8, with 9 symbolic registers in each. This count difference
is not evidence of a missing rewrite; the full case remains open for its other
formulas/observations. Keep costs unchanged and avoid forcing this PHI count.
Exact spellings and PHI counts remain
diagnostics. Detailed target costs stay deferred. Historical counts, execution
scopes and Python findings are recorded in the log, differences and bug notes.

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

Enter `nix develop` once. Use a consistent `CARGO_TARGET_DIR` for a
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
