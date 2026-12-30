# Switch lowering: planner and backend design

`isel/switch.py` implements a pure helper that takes a generic MIR `I_Switch` terminator and
returns a strategy: nested decisions,
jump tables, bit tests, and computations replacing cases with constant results.
Targets choose costs and legal operations and materialize the resulting plan.
Constant-result recognition is part of this planner at every subtree, not a
whole-switch optimization that must succeed before control-flow lowering starts.
It consumes shared continuations represented by MIR block arguments. The
planner and its semantic tests are implemented. `isel/lower_switch.py`
materializes comparison, mask, scalar-result and jump-table plans as generic MIR.
X86 supplies its policy in `x86/isel/lower_switch.py`; see `doc/x86_isel.md`.
AArch64 supplies its policy in `aarch64/passes.py`; see `doc/aarch64_isel.md`.
Memory result tables remain future work.

```python
from isel.switch import SwitchLoweringPolicy, format_switch_plan, plan_switch

plan = plan_switch(switch, SwitchLoweringPolicy(), layout=data_layout)
print(format_switch_plan(plan), end="")
```

The policy defaults enable the planner's strategies for experimentation; a
target must disable strategies it cannot materialize. The switch must belong
to a MIR function. Table stride and alignment use the caller-supplied `DataLayout`; consumers must respect its byte order when serializing entries.
Plans borrow IR objects and must be discarded when the inspected IR or layout
changes. The helper describes strategies; target materializers enable only the
ones their backend supports.

## What LLVM does

Source snapshot: LLVM `main` at
[`f91a3b1bcd7b`](https://github.com/llvm/llvm-project/commit/f91a3b1bcd7bb69634bc40da1f599daab2aea67c),
inspected on 2026-09-24. These are implementation choices, not LLVM IR guarantees.

**Case clustering.** `SwitchLoweringUtils` sorts cases by signed value and
coalesces adjacent values with the same destination. It tries a whole-switch
jump table, then uses dynamic programming to partition cases into dense regions.
Target hooks judge suitability. A proposed jump table can be declined in favor
of bit tests. A subsequent partitioning pass finds bit-test regions fitting a
machine word, with at most three destinations. Each destination gets a mask;
these masks select control-flow destinations, rather than result values.
This machinery is shared with GlobalISel.
[Source: SwitchLoweringUtils.cpp](https://github.com/llvm/llvm-project/blob/f91a3b1bcd7bb69634bc40da1f599daab2aea67c/llvm/lib/CodeGen/SwitchLoweringUtils.cpp)

**Decision trees.** SelectionDAG can peel a dominant case before clustering.
It then constructs trees balancing branch probabilities, with small groups
lowered as comparison chains. Bounds carried down the tree can remove some
comparisons. Table headers subtract the lowest case value and use an unsigned
comparison to reject out-of-range indices. The final cluster can omit this
check when its actual fallback starts with `unreachable`; jump tables retain
it under branch-target enforcement. The source still has a TODO for removing
table checks using tree-pivot bounds. Thus, an unreachable original default
does not make every table in a multi-cluster switch unchecked.
[Source: SelectionDAGBuilder.cpp, switch lowering](https://github.com/llvm/llvm-project/blob/f91a3b1bcd7bb69634bc40da1f599daab2aea67c/llvm/lib/CodeGen/SelectionDAG/SelectionDAGBuilder.cpp#L12492)

**Constant results.** SimplifyCFG handles this before SelectionDAG: it recognizes
cases feeding constant values to phis at a common destination, including some
constant-foldable computations. Its replacements include a single constant,
an affine mapping, packed integer values extracted by shifting, and an array
lookup. It also handles table holes and default results.
[Source: SimplifyCFG.cpp, getCaseResults and SwitchReplacement](https://github.com/llvm/llvm-project/blob/f91a3b1bcd7bb69634bc40da1f599daab2aea67c/llvm/lib/Transforms/Utils/SimplifyCFG.cpp#L6641)

**Target policy.** LLVM exposes jump-table legality, size, density and minimum
case thresholds. Generic defaults in this snapshot include four minimum
entries and densities of 10% normally or 40% when optimizing for size; targets
can specialize policy. We should expose policy rather than treat these numbers
as universally good defaults.
[Source: TargetLoweringBase.cpp](https://github.com/llvm/llvm-project/blob/f91a3b1bcd7bb69634bc40da1f599daab2aea67c/llvm/lib/CodeGen/TargetLoweringBase.cpp#L72)

### Bit-test comparison with LLVM

Rechecked against the local LLVM source at `f7e8e3d0bf7c` on 2026-10-05:

- Both planners sort signed case values and merge adjacent equivalent
  transfers. LLVM can identify these by destination block because repeated
  LLVM phi predecessors must have equal inputs. Our MIR also allows different
  inputs on repeated edges, so destination identity alone is insufficient.
  Early constant CSE preserves this distinction without splitting a destination
  just because equal constants were separately materialized.
- LLVM's suitability metric counts a singleton cluster as one comparison and
  a range as two. At least one destination must reach the target's minimum
  comparison count (two for x86), and one, two or three destinations need at
  least three, five or six comparisons respectively. Our `prefers_bit_tests`
  uses this rule to reserve suitable regions from jump tables, and where
  it holds for the cases of a subproblem, bit tests are taken without
  weighing them against comparisons (`suited_bit_tests()`), as LLVM's
  `findBitTestClusters()` forms them before any chain or tree. The
  estimated time weighs a comparison by how often it runs, not by how
  well it predicts: for folly's `find_first_not_of(" \r\n\t")` the cases
  are the scanning loop's continue edge, the comparisons the hot side, and
  the chain of three data-dependent branches looked cheaper than a range
  check and a `bt`, yet mispredicted on every mixed input. Where the rule
  does not hold, bit tests compete with comparisons by estimated cost, but
  only the first part of the rule is a condition for a candidate
  (`min_bit_test_comparisons`): a mask of one value tests what an equality
  comparison tests, and needs the index and the mask in a register besides.
  x86 prices a bit test like a comparison, so without this condition masks
  of single values won any tie the comparisons did not break. For
  `ZSTD_compressBlock_lazy2_row`'s dispatch on its search method,
  `{4, 5, 6}` with an unreachable default, they had become
  `mov $1, %r; bt %idx, %r; jb` where LLVM compares the selector with
  constants.
- LLVM partitions range clusters into the fewest word-sized regions with at
  most three destinations, after jump-table partitioning. Our bounded search
  instead considers the median and large gaps, reevaluating strategies in each
  subtree. It need not find every region LLVM's dynamic programming finds.
- Both order destination masks by descending summed case weight. LLVM breaks
  ties by descending population count, then ascending mask; our stable ties
  follow the first signed case, a remaining cost refinement. Both zero-base
  a positive cluster fitting a word to avoid the subtraction, adding default
  holes below its first case, where the range check is needed anyway; the
  check then compares the value itself (`cmpb $32; ja; bt`).
- Both guard reachable out-of-range inputs and omit a final mask test only
  when the remaining input domain is exhausted. Our path bounds and exclusions
  can additionally prove checks redundant, and undefined holes may contribute
  to an exhaustive domain. An unreachable original default never justifies
  discarding another cluster's defined cases. The disjoint-island, hole and
  full-domain tests cover these obligations.

For `{0,1}->A`, `{3}->B`, `{2,4,5,6,7}->C`, the sorted clusters are
`0..1:A`, `2:C`, `3:B`, `4..7:C`: three destinations and six comparisons.
With equal constant bindings on A's edges, this yields masks 244, 3 and 8,
with the last action unconditional after a range check and two mask tests.

## Public boundary

The public API lives in `isel/switch.py`, independently of x86 instructions and
MIR construction. X86 policy lives in `x86/isel/lower_switch.py`; generic MIR
materialization lives in `isel/lower_switch.py`.

```python
def plan_switch(
    switch: Operation,
    policy: SwitchLoweringPolicy,
    *,
    facts: SwitchFacts | None = None,
    layout: DataLayout,
) -> SwitchPlan:
    ...
```

The planner reads the switch and relevant case blocks but does not mutate MIR, create blocks, allocate symbols, or emit tables. The result describes
the chosen operations and their semantic requirements, not assembly. All
decisions are deterministic; targets consume the plan without repeating its
heuristics. Plans are valid only while their inspected IR remains unchanged.

`SwitchFacts` supplies optional known input ranges and profile weights. During
planning, each subtree also tracks bounds and values excluded by earlier tests.
Without external facts, assume the full input domain and use deterministic
balancing. Recognizing simple constant outcomes and a trivial unreachable
default needs no analysis manager; a future manager can supply and invalidate
richer facts.

`SwitchLoweringPolicy` separates legality from profitability: integer result
widths, bit-test word width, table storage types, maximum table bytes, enabled
strategies, and estimates for branches, constant materialization, shifts, loads
and table dispatch. `keep_range_checks` retains bounds checks even when omission
is semantically legal. Disabling optimizations leaves a comparison fallback.
The planner accepts arbitrary positive selector widths; a target must separately
check that it can materialize comparisons at the requested width.

## Plan representation

Use immutable records with explicit integer widths and short representations.
Keep control decisions separate from expressions that compute result values.

| Record | Meaning |
| --- | --- |
| `If(test, yes, no)` | Nested control decision: equality, signed split or unsigned interval membership |
| `Transfer(destination, predecessor, incoming)` | Continue at an original block with the original edge's phi values |
| `Unreachable` | No defined execution reaches this outcome |
| `JumpTable(index, entries, miss, range_check)` | Dispatch through destinations indexed by a normalized selector |
| `BitTests(index, masks, miss, range_check, exhaustive=False)` | Ordered destination masks; an exhaustive node uses its last action as an unconditional fallback after the range check |
| `ComputeValues(index, destination, phis, expressions, miss, range_check, valid_mask=None)` | Produce one value per phi for the common destination, after the range and optional membership checks |

Result expressions comprise `ConstantResult`, `AffineResult`, `PackedLookup`,
`SelectResult` (a mask choosing two integer constants), and `TableLookup`.
This is a small strategy language, not another general IR.
An `If` arm can contain any strategy. `ComputeValues` explicitly names the
destination and the ordered phis its expressions supply, so a value lookup cannot
be confused with a table of code addresses.

`Transfer` retains original LLVM predecessor provenance. A synthesized MIR
block is not the predecessor from which an existing LLVM phi obtains its value.
Only merge cases whose complete action agrees: destination and incoming values,
or computed results and continuation. Constant equality must be structural;
constants are not uniqued in our LLVM model.

## Case normalization and strategy selection

1. Validate the integer selector and case types, canonicalize case bit patterns,
   reject duplicates, and sort deterministically. Use signed ordering initially,
   matching LLVM, but distinguish ordering from switch equality semantics.
   Remove cases whose first non-phi instruction is `unreachable` and mark their
   selector values excluded: they are undefined holes, not default inputs.
   Handle no cases and a constant selector directly.
2. Build complete case actions and coalesce adjacent equivalent actions into
   ranges. Recognize simple constant-result groups with the same continuation;
   other cases retain their ordinary transfers.
3. For each subproblem, consider peeling one or two exceptional cases to expose
   a constant-result group. This can be profitable without profile information:
   compare the tests plus the remaining lookup against ordinary dispatch.
   Also consider peeling a dominant case when profile data justifies it.
   Preserve a valid default path; missing weights are not zero weights.
4. Generate candidates for contiguous slices of the remaining ordered clusters:
   comparison ranges, jump tables, destination bit tests and constant-result
   computations. Include default holes when evaluating legality and cost.
   Compare a long single-destination range against one range test, not one
   comparison per original case.
5. A whole switch of at most three clusters (`max_chain_clusters`) is no
   split: its clusters are compared one after another, the heaviest first,
   an equality for a single value and a range check for a run, as
   `SelectionDAGBuilder::visitSwitch` lowers such a work item. When the
   default is unreachable, the last cluster takes what is left without a
   comparison, as `lowerWorkItem()` folds it (`FallthroughUnreachable`);
   counting that comparison made the chain look dearer than it is. Tables
   still compete; bit tests win where `isSuitableForBitTests()` holds, as
   above. Parts of a larger switch keep the search below,
   since LLVM forms its table clusters before that rule applies.
6. Use memoized, bounded recursive search to compare splitting these regions
   against indexed strategies and the peeling alternatives from step 3.
   Score estimated execution cost plus policy-weighted code/data size and
   dispatch overhead. A jump table counts only its dispatch instructions:
   like LLVM, which takes any table that is legal and dense enough, we do not
   weigh its entries against comparisons. LLVM's rules decide instead:
   - at least four clusters (runs of consecutive values sharing an action),
     of which at least 10% of the range consists, 40% when optimizing for
     size (`getMinimumJumpTableDensity()`) and in a function that a profile
     calls cold (doc/cold_code.md), within the table limits;
   - not when bit tests suit the range, which LLVM's `buildJumpTable()`
     leaves to them: it fits a word, and one destination has at least three
     comparisons, two have five or three have six, a single value counting
     one and a range two (`isSuitableForBitTests()`);
   - not when the cases' results can be computed from the index: SimplifyCFG
     (`switchToLookupTable()`) replaces such a switch before LLVM's
     instruction selection sees it.

   We follow these rather than tune them until benchmarks back a change.
   Keep a comparison-only baseline. Limit candidate spans,
   table bytes and planning work before allocating table entries; sparse i64
   cases must never cause allocation proportional to their numerical range.
   Cache equivalent subproblems including their path facts. Limit exceptional
   peeling to a small candidate set identified from compatible result groups;
   do not enumerate arbitrary subsets or all pairs of cases. This is a
   heuristic partition cost, not a claim of global optimality.
6. Consider the median case boundary and a bounded number of largest gaps as
   split points. Profiles weight branch costs and can expose a dominant case
   for peeling; they do not yet select probability-balanced split points.
   Reconsider constant-result strategies inside each arm after its bounds and
   exclusions are known. Reuse per-case outcome summaries instead of rescanning
   LLVM blocks. The representation allows a miss to continue into another
   strategy; generated indexed nodes currently use the original default action.
7. Annotate each table or bit-test node with its range-check requirement,
   simplify decisions using path facts, and re-evaluate local choices if the
   resulting costs favor the comparison baseline. Stable tie-breaking makes
   dumps and tests reproducible.
8. Where the search ends before it has seen the whole switch
   (`max_search_states`), partition first: cut the clusters into the fewest
   parts that are each dense enough for a jump table, by the dynamic
   program of LLVM's `findJumpTables()` (`table_parts()`), build a balanced
   tree of comparisons over the tables and the stretches between them, and
   search each of those by itself with a fresh budget. The better of this
   plan and the one the search had is taken. The search runs depth first,
   so what it does not reach is everything but its first arm; that used to
   be a comparison per case, and a switch over a thousand scattered values
   in dense groups got a tree of two thousand branches where LLVM emits a
   few dozen tables. The baseline itself also takes a table or bit tests
   for a subtree that is dense enough, so a stretch the second search gives
   up on does not fall back to comparisons alone.

This borrows LLVM's decomposition but evaluates value-producing alternatives
alongside control-flow regions. Even the initial heuristic must support
splitting off exceptions before choosing a value-producing strategy; a one-time
whole-switch lookup test would miss the motivating optimization. Exact optimal
search and tuned profile costs can follow without changing the plan API.

For example, cases `0..15` might return irregular constants except that `3` and
`11` execute arbitrary code. With `special3`, `special11` and `default_action`
holding their original `Transfer` actions, a candidate for i32 inputs/results is:

```python
lookup = TableLookup(
    result_type=IntegerType(32), storage_type=IntegerType(32),
    stride=4, alignment=4, entries=tuple(results),
)
If(Equal(3), special3,
   If(Equal(11), special11,
      ComputeValues(
          index=Index(bits=32, base=0, size=16),
          destination=return_join, phis=(result_phi,), expressions=(lookup,),
          miss=default_action, range_check=RangeCheck.REQUIRED,
      )))
```

Here `results` holds 16 entries, `result_phi` is the original LLVM phi in
`return_join`, and the module's layout gives i32 a four-byte stride/alignment.
The `ComputeValues` node owns the range check; no separate `Continue` record
or outer range-test node is needed.

At the lookup, indices 3 and 11 are impossible because of the preceding tests.
Their entries can contain arbitrary filler. They are neither reachable default
holes nor undefined original cases: the specialized branches already handle
them. The planner should also compare a packed constant or an affine expression
for the remaining results, and a balanced tree or jump table for the whole
subproblem. Profitability includes both peeled comparisons and the lookup.

For example, a switch with distinct destinations for `0..7`, distinct
destinations for `1000..1007`, and an unreachable default could have:

```python
If(LessThan(1000),
   JumpTable(Index(32, 0, 8), tuple(actions_a), Unreachable(),
             RangeCheck.UNREACHABLE_MISS),
   JumpTable(Index(32, 1000, 8), tuple(actions_b), Unreachable(),
             RangeCheck.UNREACHABLE_MISS))
```

The split remains necessary: both groups contain defined inputs. With a
reachable default, each table generally still needs its own bounds check.

## Range checks are local proof obligations

For an N-bit selector and an inclusive case interval `[low, high]`, define:

```text
index = (selector - low) mod 2**N
in_range = unsigned(index) <= high - low
```

Perform the check at the selector's width before narrowing the index for an
address or shift. Use host arbitrary-precision integers to compute spans;
normalize emitted arithmetic to N bits and add no overflow promises. Full-domain
coverage needs no comparison and must not encode `2**N` as an N-bit length.
Explicitly reinterpret the sign bit when sorting, including our special i1
constant representation.

Each indexed node reports `requires_range_check` and an omission reason:

- `PATH_BOUNDS`: preceding decisions or trusted range facts prove the index fits.
- `FULL_DOMAIN`: the table covers every possible selector value.
- `UNREACHABLE_MISS`: every out-of-range execution reaching this node is undefined.
- Otherwise the check is required, and its miss strategy is explicit.

In particular, `default_unreachable` alone is not a per-table proof. The planner
must establish that no remaining defined case outside this table can reach it.
A conservative proof combines path bounds with the set of still-unhandled
cases. Empty defined domains become `Unreachable`, not empty tables.

Initially recognize an unreachable default only when its first executable,
non-phi instruction is `Unreachable`. A block ending in `unreachable` after a
call is insufficient: a non-returning call can be a defined, observable action.
Do not infer this fact from profiling or from a block's name. Targets may retain
a semantically redundant check according to their policy.

Range checks and hole handling are separate. A jump-table hole goes to the
original default action; a lookup-table hole holds the default result only
when that result is known. Otherwise it needs a membership test followed by
the original default path. Holes excluded by ancestor tests need no membership
check and may use arbitrary filler, as may undefined holes. Keep the distinction
in the plan's proof information, and avoid retaining references to blocks that
will be removed.

The same discipline applies to bit tests and packed results. An x86 shift or
register `bt` masks its index; that hardware behavior must not turn out-of-range
defined inputs into matches. Guard the operation, or prove the index fits.
Do not speculatively perform an out-of-bounds table load on a reachable default
path and select away its result afterward.
Choose the `bt` operand width from the full cluster index range, not from the
highest set bit of each destination mask. A mask with only bit zero set still
needs BT64 when index 32 is reachable; BT32 would wrap it onto bit zero.

When all defined inputs inside a bit-test node's range match a destination
mask, `exhaustive` is true. After the preceding masks fail, take the last
action without testing its mask. This does not remove the range check: defined
inputs outside the indexed range must still take `miss`. Undefined and
ancestor-excluded holes do not prevent exhaustive masks; reachable default
holes do. The cost estimate omits that final test and branch.

## Constant-result recognition

Represent a recognized case outcome as a common successor plus an ordered tuple
of `(phi, incoming_value)` bindings. Record all bindings so later phases can
choose several result expressions sharing one index and guard. Initially fold
only groups for which every required phi value has a supported constant
representation; never omit an unhandled live phi.

Match direct switch edges to a common continuation, or blocks consisting only
of an unconditional branch to it, with constant phi inputs. For a direct edge,
read the phi input from the switch's block; for a forwarding block, read its
outgoing phi input. The current matcher requires exactly one branch instruction
in a forwarding block; even debug intrinsics retain ordinary dispatch for now.
Do not treat arbitrary side-effect-free instructions as empty.
Forwarding through a block's own phis requires composing their incoming values;
leave that extension for a later matcher. Match the paths from this switch,
not all uses of a shared destination. Retain shared
blocks for other predecessors and verify that bypassed definitions have no
unhandled external uses. Never bypass calls, stores, volatile/atomic operations,
or other observable work merely because a block eventually returns a constant.

For each compatible group, compare these representations:

1. One constant when all outcomes agree.
2. An affine expression `a * index + b`, with result-width modular arithmetic.
3. A packed constant: extract `element_bits` with a shift and mask. Boolean
   results reduce to one bit; two arbitrary result constants can use a bit
   membership test followed by a select. Account for constant materialization.
4. An immutable array load, with explicit result/storage types, stride and
   alignment. `storage_types` lists legal table-entry types. Integer entries can
   use a narrower type followed by zero extension, or a wider type followed by
   truncation for odd-width results. Floating-point entries retain their type
   and exact encoding, including signed zeros and NaN payloads; no floating
   arithmetic or integer-pattern folding is applied to them. The default policy
   supports i8/i16/i32/i64 storage and float/double tables. `result_widths`
   controls integer result legality independently of storage. Pointer tables
   remain future work: preserve symbolic addresses, address spaces and
   relocation requirements until emission instead of treating every pointer
   as an already-known integer.

A group can be one subtree of a mixed switch. Cases with side effects or
different continuations remain ordinary branches. Multiple constant phis can
share the normalized index and guards while using different result encodings.
Reject unsupported constants, including poison/undef results initially, and
keep their original control flow. Later constant folding should have its own
clearly stated legality rules.

## Selector extension

`isel/lower_switch.py` extends a selector narrower than its 32 or 64-bit
register before testing it. A plan that orders no values (no `LessThan`)
and has no range or table running from negative to non-negative values
works on the zero-extended selector, as SelectionDAG's range checks and
jump tables do; equality constants and index bases are then the unsigned
values of the cases (`_case_value()`). A loaded selector then extends as
the load does by itself, `movzwl`. Otherwise the selector is
sign-extended, which the ordered comparisons of a split need.

The planner orders cases as signed values, so a switch on an `i8` or `i16`
whose cases lie on both sides of the sign boundary, such as sqlite's
opcodes 1 to 125 and 138 to 142 (-118 to -114 as `i8`), would span almost
the whole signed range and get a table twice the size it needs. Before
planning, a selector narrower than 32 bits whose case values lie closer
together as unsigned values than as signed ones is replaced by its zero
extension to 32 bits, and the cases by their unsigned values
(`_zero_extend_selector()`); the planner learns that the selector lies from
0 to the largest unsigned value. This is CodeGenPrepare's
`optimizeSwitchType`, which LLVM applies to every narrow selector unless it
is a `signext` argument; ours keeps the signed order where it is no worse,
so ordered splits of switches around zero stay as they were.

## Integration with our selector and MIR

`lower_x86_switches()` runs before generic expansion, ABI planning and scalar
legalization. It supplies target costs to `isel/lower_switch.py:lower_switches()`.
The pass gives the planner an explicit data layout, so it needs no ABI plan.
Each chosen strategy immediately becomes operations and blocks in the generic
MIR function. Plans borrow the current graph only until materialization finishes.

Internal decision edges carry state; final edges carry original or computed
block arguments. The original switch's outgoing state feeds the first decision,
and each new decision block has a leading state argument. The selector value
is extended once and dominates the decision blocks. Result arithmetic, casts
and FP constants are ordinary operations processed by later legalization.

A switch plan reads block-argument inputs from each specific outgoing edge.
Several edges may target the same block while carrying different SSA values;
case transfers retain those differences, including cases targeting the default
block. Only a transfer identical to the default can be omitted. The pipeline
runs `isel.cse.cse_constants()` before switch lowering so equal scalar constants
have one dominating SSA definition. This lets their edges share range clusters
and destination masks without changing the planner's SSA identity comparisons.
Standalone planner callers may run that pass too; correctness does not depend
on it. Equal LLVM constants need not share objects.
Bounds analysis likewise considers every incoming edge separately.

After all switches are lowered, unreachable blocks and their edge uses are
removed. A bypassed case block survives if another reachable edge needs it.
Closed loops remain reachable even when the ABI exit block has no incoming
edges. Selection uses the actual `Block.ins` lists; no alternate CFG or plan
map survives in `ISelContext`.

Two operations preserve useful selection information. `I_BitTest` returns i1
from a word and an index modulo the word width; x86 consumes its flags directly
where possible. `I_JumpTable` dispatches a bounds-checked i64 index through its
block's table and explicit successors. It carries the `JUMP_TABLE_DISPATCH`
trait, allowing generic MIR verification to check table ownership and edge
slots before machine opcodes exist. The x86 selector emits the table access and
indirect branch without introducing CFG blocks.

Jump-table MIR uses `ControlFlowShape.INDIRECT`: a finite, nonempty set of
ordinary CFG edges, with no fallthrough. Every possible target participates in
liveness, dominance and allocation, including default holes. Repeated table
entries can select the same outgoing edge and its phi/state operands.

`MIBlockProperties.jump_table` owns an `MIJumpTable` whose `entries` tuple
indexes that block's `outs`. The table has identity but no parent or destination
block references. Address properties reference the object itself. Targets may
subclass it with encoding metadata while preserving identity semantics; generic
passes preserve the concrete object. There is no separate function registry.
`jump_tables()` discovers ownership from the CFG, and `jump_table_users()`
collects current references through the `ReferencesJumpTables` property protocol.
Property replacement and instruction cloning need no incremental use-list updates.
Removing a block removes its table from enumeration; surviving references to
that table are errors, not silently discarded data.

Critical-edge splitting replaces an outgoing slot with an edge to the split
block, and forwarding updates the destination of that slot. Neither requires
a table rewrite. Reordering or deleting slots requires
`remap_jump_table_edges()` with an old-to-new mapping; referenced slots cannot
be deleted. Moving a dispatch terminator to another block requires transferring
its table as well. Cloning a dispatch requires a fresh table and retargeting its
address references. The verifier rejects missing or duplicate ownership,
non-indirect owners, invalid slots and incomplete successor coverage. A valid
but semantically incorrect slot permutation cannot be detected by verification.

MIR serialization assigns temporary IDs and writes a `jump_tables` section
mapping each ID to its owning block and entries; parsing attaches the table to
that block. Printing and emission recompute numbering, so block reordering never
requires reference updates. Emission resolves slots after CFG transformations
and places data outside executable fallthrough paths. Indirect branches always
emit a jump, and all their targets need labels, including the next laid-out block.

Table reads remain pinned to their dispatch block through the state chain.
Immutable data cannot justify moving an indexed read above its bounds check.
Only address arithmetic may move freely. Target encoding and the x86 dispatch
sequence are described in `doc/x86_emit.md` and `doc/x86_isel.md`.

The pure planner preserves all IR properties. Materialization builds new MIR
before scheduling and allocation. Any later in-place CFG transformation must
invalidate affected CFG analyses and scheduling/layout properties through the
planned analysis-manager/pass-result interface. That future infrastructure is
not a prerequisite for implementing switch support.

## Remaining backend implementation and acceptance checks

The planner already covers the strategy forms below, bounded recursive search,
exception peeling, local bounds proofs, several constant phis and typed tables.
Its tests interpret plans independently and exhaustively compare small integer
domains against the original switch, including mixed strategies. Search stops
after `max_search_states` unique explored subproblems; the switch is then cut
into table-sized parts first and each is searched alone (step 8 above), and a
part that is still too large falls back to balanced comparisons over dense
subtrees. This bounds optimization work, not parsing and baseline construction.
Table spans and bytes have separate limits. Costs are deliberately estimates
rather than a claim of globally optimal partitioning.

1. **Planner and comparisons: implemented.** Records, width semantics, case
   actions, an evaluator and readable dumps; x86 selection for equality, range
   checks and decision trees. Phi/state semantics, self-loops and no-exit regions
   are covered by execution and verifier tests.
2. **Masks and scalar results: implemented.** Destination masks, common-phi
   constants, affine maps, packed values and mask-selected constants. Several
   phi results can share one guarded index. Exceptional-case peeling and the
   materialized CFG preserve observable work and shared forwarding blocks.
3. **Immutable result tables.** Add function-local data ownership, load selection,
   guarded placement, MIR roundtrips and assembly emission. Test default holes
   both with a known constant and with an observable default path.
4. **Jump tables: implemented.** Block-owned edge-slot mappings, indirect
   dispatch and relative-offset emission. Tables are enabled by default; the
   target policy can disable them. Execution coverage includes repeated targets,
   critical edges, phis, self-loops, disjoint dense islands, signed boundaries,
   holes and PIC linking. MIR roundtrips cover selection through block layout.
5. **Mixed strategy tuning.** Refine bounded partition search, profile-guided
   splitting/peeling and target cost tuning. Compare generated code, execution
   time, code/data bytes and compilation time; instruction count alone misses
   table size and indirect-branch costs.

For planner tests, exhaustively evaluate small selectors against switch
semantics, and sample wider types at signed boundaries, extrema, case values,
holes and range endpoints. Check each unchecked indexed operation stays in
bounds on every defined input. Include two disjoint dense islands with an
unreachable default to catch accidental deletion of their separating decision.
Also test one or two side-effecting cases inside an otherwise constant-result
range: they must execute their original code, while the residual subtree can
use a lookup with excluded holes. Test the same cases without profile metadata.
Verify that direct common-successor edges and equivalent forwarding-block
shapes receive equivalent plans. Include several live phis and reject a value
fold when any required binding cannot be represented. Separate return cases
must still compile through ordinary switch dispatch.

For backend tests, assemble, link and execute strategies against a reference
implementation. Exercise negative cases, i1 and odd integer widths, repeated
destinations, phis, loops, side effects before the switch, shared case blocks,
reachable defaults containing calls, multiple tables/functions and PIC linking.
Inspect all intermediate MIR with the existing verifier. Test disabled-table
policies and huge sparse ranges for correct fallback and bounded planning work.

x86 materializes selectors through i128. Above 64 bits the planner
uses comparison trees, which wide integer lowering turns into limb
comparisons. Wider selectors still fail before planning.

## Current design

The pure `isel/switch.py` planner feeds an early generic MIR rewrite with
block-owned tables, typed constant-result folding through the common-successor
pattern, and conservative costs with bounded search. Constant-result
alternatives belong in the same recursive planning process as comparisons,
bit tests and jump tables. Materialize the chosen strategy directly in the
generic CFG, while keeping case analysis independent of the MIR builder.

## Small command dispatch regression

The x86 cost policy may choose direct comparisons for a compact switch even
when its density permits a jump table. `range_command_switch.mi` protects
that decision on an original five-command state-update shape with opaque
callees. It checks the lowering pass itself, before later layout or call
selection can hide the dispatch. The runtime checker covers every command
and invalid negative and positive selectors. This is a regression guard for
the existing cost policy, not a blanket prohibition on jump tables.
