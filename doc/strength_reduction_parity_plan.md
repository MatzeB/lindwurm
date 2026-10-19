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
with source/function identities, output hashes and graph inventories. The first
pass assigns these investigation groups:

| Triage group | Cases | Review status |
| --- | ---: | --- |
| PHI/equality operand ordering only | 15 | Structurally accounted by the tested narrow normalizer |
| Retained input promises | 15 | Accounted by native identity/dependency/use audit |
| More scalar PHIs in Rust | 4 | Open: distinguish missing sharing from stronger transformation |
| Fewer scalar PHIs in Rust | 9 | Open: account for affected phases/uses |
| Pure block-local placement | 5 | Structurally accounted; effects/flags/CFG preserved |
| Block/PHI layout | 3 | Structurally accounted by CFG/value bijection |
| Reviewed alternative formula | 1 | gnugo: exact address/order execution and equal outside-loop graph |
| Combined placement/retained promises | 1 | Accounted by graph pairing and native provenance |
| Byte-GEP association / pointer phase | 2 | Accounted by scoped full-graph rules and actual-function execution |
| Other formula/cleanup differences | 105 | Open: group recurring causes and inspect live effects |

After reviewing placement, gnugo and retained promises, **118 cases remain open**. No automatic grouping claims that
promise removal, equal instruction counts or fewer counters prove equivalence.
Regenerate into a new file to preserve subsequent review annotations:

```sh
python3 scripts/classify_lsr_differences.py \
  --comparison-dir "$LSR_BASELINE" --rust-revision 549b8446 \
  --output /tmp/lsr-cases.json
python3 scripts/check_lsr_difference_groups.py
```

## Current work

- All promise-only and equal-inventory cases are accounted for under the
  documented rules. There are 118 open cases: four counter excesses, nine
  counter reductions and 105 other formula/cleanup differences.
- Next: group the 105 formula/cleanup cases by concrete recurring causes and
  changed observable operations, with correctness/support findings taking
  priority. Treat counter counts as leads, not proof of a missing transform.
- Investigate the four remaining
  extra-counter functions (`dec_viterbi_F`, `dbisect`, `L__align11`,
  `genG__align11`). These are investigation leads, not established bugs.
- Full corpus reruns are reserved for milestones and concrete regression risks.
