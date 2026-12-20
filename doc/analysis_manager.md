# Sharing function analyses across passes

Proposal for review. A function pipeline owns an `AnalysisManager`. Each
pass asks it for results on demand and marks what survives the pass. Silence
drops everything. Light verification checks the IR after every MIR stage.
Full verification also checks global invariants and independently rebuilds
every surviving analysis. `--verify-each` makes every boundary full.

The first clients are dominance in the verifier and the loop, probability
and frequency computations shared by placement, allocation and later
passes. Solving one large irreducible component again can cost more than
the pass that asks for its frequencies. A CFG change, a probability change
and an instruction rewrite have different effects on this work.

## Interface

[MLIR's pass infrastructure](https://mlir.llvm.org/docs/PassManagement/)
gives the running pass analysis queries and preservation marks.
[LLVM's new pass manager](https://llvm.org/docs/NewPassManager.html)
uses `getResult` and `getCachedResult`, with a returned `PreservedAnalyses`
that can name individual analyses or sets like `CFGAnalyses`. Both allow
dependencies to affect invalidation. Use MLIR's convention here. Our passes
are functions, so the runner supplies the methods on a short-lived argument
to each call. This leaves change flags and the result of
`run_pass_transform` available to their existing callers.

An analysis is a module-level function. The `@analysis` decorator attaches
its preservation groups (empty by default) and comparison function and
returns the original callable. This is all the registration needed.
The comparator takes the IR function, cached result and rebuilt result
and returns the first difference as text or `None` for a match.

Proposed signatures for `passes/analysis.py`. The runner binds the IR
function of type `F`. The caller supplies any remaining positional arguments
`Args` and receives a result of type `R`.

```python
class AnalysisManager[F]:
    def get_analysis[R, *Args](
        self, build: Callable[[F, AnalysisManager[F], *Args], R], /, *args: *Args
    ) -> R: ...
    def get_cached_analysis[R, *Args](
        self, build: Callable[[F, AnalysisManager[F], *Args], R], /, *args: *Args
    ) -> R | None: ...
    def mark_all_analyses_preserved(self) -> None: ...
    def mark_cfg_analyses_preserved(self) -> None: ...
    def mark_analyses_preserved(self, *analyses: Callable[..., object]) -> None: ...
    def invalidate_all(self) -> None: ...
```

For example, the MIR adapters can use the existing graph algorithms.

```python
@analysis(preserved_by=(CFG,), compare=compare_dominators)
def dominators(
    function: MIFunction, am: AnalysisManager[MIFunction]
) -> DominatorTree[Block]:
    return compute_dominator_tree(
        function.entry(), predecessor_blocks, successor_blocks
    )

@analysis(compare=compare_frequencies)
def frequencies(
    function: MIFunction, am: AnalysisManager[MIFunction]
) -> BlockFrequencyInfo[Block]:
    return compute_block_frequencies(
        am.get_analysis(loops), am.get_analysis(branch_probabilities)
    )
```

Within one IR function the key is `(build, args)`. Python functions have
identity equality. Use qualified names for diagnostics only. Arguments
must be immutable and hashable, and equal arguments must be interchangeable
for that analysis. Give each option a single positional spelling. A named
preservation mark covers all cached argument tuples for that function.

### Discovering dependencies

On a miss, `get_analysis` pushes a construction frame for the key, calls
`build(function, am, *args)` and inserts the completed result with its
direct dependencies into a Python dict. Reserve `None` for a cache miss.
Reject a request to build an active key with a diagnostic showing the
cycle. Pop the frame even on failure and never publish partial results.
Use slotted dataclasses for frames and entries.

Every successful query made by a builder records the returned key in
the caller's frame, including hits on entries built by an earlier pass.
Record each key once in first-query order. `get_cached_analysis` records
a hit the same way and returns `None` without building on a miss.
A builder must route nested analyses through the manager. It may use a
cached result to save work only if the answer is independent of cache
availability. Builders read the IR and fixed configuration and may
neither change the IR nor mark preservation or invalidate results.

For example, if `loops` is already cached, building `frequencies` still
records its dependency on `loops`. Building `branch_probabilities` can
query `loops` again. Each consumer records its own direct dependencies.
A conditional query adds a dependency only on the path that used it.

A pass receives the manager bound to its input, for example,

```python
def rewrite(function: MIFunction, am: AnalysisManager[MIFunction]) -> None:
    tree = am.get_analysis(dominators)
    if not rewrite_instructions(function, tree):
        am.mark_all_analyses_preserved()
        return
    am.mark_cfg_analyses_preserved()
    am.mark_analyses_preserved(branch_probabilities, frequencies)
```

Here the rewrite changes only ordinary instructions and leaves all inputs
to branch estimation intact. Marks accumulate within this invocation only.
No result object or explicit return is required. An unmarked early return
costs the next lookup a rebuild. Remove the unused `PreservedKind` literal.

## What survives

| Analysis | Queries | What must stay the same |
| --- | --- | --- |
| `dominators` | none | Reachable ordered CFG from the entry |
| `loops` | none | Same graph and traversal order, including irreducible regions |
| `branch_probabilities` | `loops` | Successor slots, explicit probabilities, irreducible header weights and heuristic inputs |
| `frequencies` | `loops`, `branch_probabilities` | Same loop decomposition and branch information |
| Future SSA liveness | as required by its solver | Definitions, uses including edge arguments, and CFG, plus order for positional results |

Only the first two belong to the initial CFG group. Define the group
conservatively by unchanged entry, exit, block identities and order, and
each ordered sequence of successor destinations, including parallel edges.
Predecessors come from these edges. No analysis may rely on incidental
`Block.ins` order. Edge objects, operand contents and probabilities are
outside the group. An analysis that retains edge identities needs a
stronger guarantee. Changing just the probability tuple preserves CFG.
The fallback in `mir/branch_probability.py` also reads landing-pad and
returns-twice dispatch status and distinguishes dead ends from the exit.
Check those before marking probabilities. Keep allocator worklists and
mutable liveness updates private.

As in [MLIR's AnalysisManager](https://mlir.llvm.org/doxygen/AnalysisManager_8h_source.html),
insertion order puts dependencies before their consumers. A hit was
already present and a miss completes before its caller. Keep this order
on hits. MLIR lets an analysis check its dependencies in `isInvalidated`.
Here the manager already knows the dependencies from construction.

At the end of **each** invocation, even inside `merged(...)`, filter the
cache in one forward walk. A function is covered if the pass marked all,
named that function or marked any of its preservation groups.

```python
surviving = {}
for key, entry in cache.items():
    build, args = key
    if covered(build) and all(dep in surviving for dep in entry.dependencies):
        surviving[key] = entry
cache = surviving
```

Thus marking CFG and `frequencies` while dropping `branch_probabilities`
also drops `frequencies`. This handles transitive dependencies without
a reverse index or a separate sort. Compute no new results during
invalidation. The same rule covers analyses first requested inside the
pass. Use sets only for membership. Query and function order determine
walks and diagnostics.

Treat shared results as read-only, including their nested lists and maps.
A pass may query while its inputs are valid. Before querying after an edit
that can invalidate them, call `invalidate_all()`, which immediately clears
this function's entries and pending marks. Drop local references to invalid
results too. For example, once allocation has split edges, fetch fresh loop
and frequency information for subsequent decisions. A preservation mark
at return cannot fix a stale read inside the pass. Start with whole-cache
clearing for such edits. Passes that update private copies can continue
to do so.

## Ownership and boundaries

`PassRunContext` owns one cache per active IR function, with one result
per analysis and argument tuple. Both LLVM `Function` and
`MIFunction` hash by identity. Use them directly as cache owners.
Use `identity_key` for a future value-equal owner.
Names, stage numbers and addresses cannot identify a function. Keep the
cache outside the IR and out of captures. Release it in the function
driver's `finally`, including stops and errors, even if the module keeps
the function. A later pipeline starts cold.

Extend the three runners in `passes/run.py` and the custom stage adapters
in `x86/passes.py` together. Keep the callable name, occurrence and
invocation index as in [passes.md](passes.md).

1. Finish any required input verification before printing or stopping
   before a pass. A stop here never opens an invocation. Run before-hooks
   with read-only queries for the current function.
2. Give the pass a fresh manager view with empty marks over that cache.
   Close the view on return. On failure clear the cache and discard any
   pending report, propagate the exception and skip after-hooks.
3. Apply invalidation before the verifier or any other consumer sees the
   result. For a transform use object identity to distinguish an in-place
   result from replacement. Retire the input and start cold on replacement,
   including `llvm2mir` and capture reparsing. A result of `None` has no
   function cache. Put analysis-visible adapter edits inside the boundary,
   or clear affected entries before the next query. This includes ABI
   planning on a resumed input. Evict the old function before
   `_maybe_reparse` removes it.
4. Verify, finish reports and run remaining read-only after-hooks, then
   print and honor stop-after. Advance the index once even on exceptions.
   A stop-after carries the checked result. Emission uses the named runner.
   Its adapter prunes the constant pool, so do not assume it preserves all.

A function pass owns only its input. A driver or module pass creating a
function starts it cold, even for a clone. Evict a deleted function before
unlinking it and discard any outstanding views. A module edit that affects
other functions clears their caches before they can be queried again.
Clear all active caches when the affected functions are unknown. Schedule
new definitions in explicit module order. Defer cross-function analysis
dependencies until a module client needs them.

Function properties stay on `MIFunction`. Passes set and clear them as
today and verification reads the resulting state, including on parsed
MIR. A stage can declare required, established and cleared properties as
ordered tuples checked on entry and exit. Conditional changes remain
explicit in the pass. Clearing analyses never clears `SCHEDULED` or
`REGISTERS_ASSIGNED`. A change to one of these facts invalidates any
analysis relying on it unless the pass can prove the result unchanged.

## Two levels of MIR verification

### Light checks the graph

After every MIR pass, including each member of a merged group, check the
current function directly. Walk blocks and edges, even when the pass marked
CFG preserved. The verifier must be able to find a broken edge despite that
claim. Bound the normal path by the number of blocks and edges.

* Check for a nonempty function, property implications such as the ones
  for `FRAME_LOWERED`, a valid entry and empty exit, unique blocks with
  correct parents and valid block property records.
* For each ordinary block check that its list is nonempty and its last
  operation is a terminator owned by that block. Check successor counts,
  legal target kinds and explicit probability tuples. Use `branch_holds`
  for common shapes and the corresponding diagnostic checks for others.
* Match incoming and outgoing edge objects with their endpoints and check
  membership in the function, multiplicity and edge argument arity.
  Reuse the linear indexing in `function_links`, so a large switch needs
  no repeated predecessor searches. Check arity by length. Defer individual
  argument and operand checks.

This avoids the dominant cost of the current verifier, walking every
operation and its links. Calling only `mir/verify_quick.py` still pays
that cost and a false answer there means a diagnostic check is required.
Factor out the constant-time part of `check_block_structure`, leaving
its set of operations for full verification. Likewise leave `edges_hold`'s
per-value walk to full. A malformed shape can fall back to richer diagnostics
on the error path. Light never asks the analysis manager for results.

Start without dirty-block tracking. Passes can edit lists and properties
directly, and changing a definition can invalidate users in distant blocks.
A preservation mark says nothing about which operations changed. Narrow
the walk further only if mutation helpers can supply complete edit records,
including old and new endpoints of rewired edges.

### Full checks the entire function and its cache

Full includes light once and retains [all existing checks](mir_verify.md)
under their current property guards. Share the edge index within this call.
Run the complete block and operation walk including unique membership,
SSA links, typed properties, state, operand constraints, assignments,
ties, frame references, block addresses, jump tables and probes. Stop on
structural errors before building analyses. Then audit the cache as below
and check dominance including scheduled same-block order and edge uses.
Check dependency cycles before scheduling, unspillable lifetimes when
scheduled before allocation, and independent register lifetimes after
allocation. Keep the verifier independent of allocator internals.
Standalone callers of `check_function` default to full with an empty cache.

| Full boundary in the default pipeline | Reason |
| --- | --- |
| After `llvm2mir` or standalone MIR parsing | Establish a checked input |
| After `x86_select_instructions` | Check selected operations and register constraints |
| Immediately before `x86_schedule` | Catch cycles introduced by combines or placement while the graph is still unscheduled |
| After `x86_schedule` | Check definition order and unspillable lifetimes |
| After `x86_allocate_registers` | Validate assignments and lifetimes before subsequent edits |
| After `x86_prologue_epilogue` | Check the lowered frame |
| After `x86_align_hot_entry`, before emission | Check final code including final register classes |

On a sliced pipeline also require full before emission. Retain the final
register class requirement from `x86_use_evex_forms` through the final
check, including a stop immediately after that pass. Promote a boundary
to full for a print, capture, stop, reparse or end of an IR-producing
sequence. Reuse a completed full check at the same unchanged boundary.
With `--verify-each`, promote every stage, including every member of a
merged group. Preserve the existing verification enable switch and the
standalone parser's entry check. LLVM-only stages have no MIR checks.
If LLVM analyses are added, audit those at the last LLVM boundary before
transfer and with `--verify-each` after each LLVM pass.

Use explicit full-before and full-after flags on stages in place of the current
`Stage.verified` grouping decision. Keep the names and indexes since the
last full check for errors. Light failures name their own pass. An
invalid operand or cycle may now reach a later pass before detection.
Conversely, light may expose malformed intermediate CFGs previously
hidden in a merged group. Exercise those boundaries before enabling
the split. A stale result can be used before a full point or evicted
before one sees it. Run
`--verify-each` to localize such a claim to its producer.

### Full cache audit

After the structural checks succeed, enumerate the current function's live
entries in insertion order. Replay each query with its original arguments
in one initially empty scratch cache on the same IR and configuration.
Resolve nested queries through that cache, once per key. Compare each
result with the analysis function's `compare` callback. Abort on
the first mismatch, reporting function, stages since the last full point,
key, first differing field, block or successor slot and both values.
Never repair a mismatch silently. No separate debug switch is needed.

For dominance use the fresh tree for the full SSA walk. If the live cache
was cold for dominance, build it once for this walk and publish that tree
for following passes. If warm, the audit already built the independent
tree. Keep valid live entries together so that analyses referring to their
dependencies retain consistent objects. Discard the scratch cache after
the check. Full verification intentionally repeats even an expensive SCC
solve if frequencies are still cached. It never warms unrelated analyses.

Compare observable results on the **same IR**. Use block identity and
stable traversal order, with `get_value_name` for diagnostics. Compare
domains before looking up values, including missing and stale blocks.
Use function order for current blocks and stored traversal order for
removed ones. Do not compare freshly allocated wrapper objects by identity.

* For dominance compare root block, reachable domain, immediate dominator
  block (none at the root), depth, ordered children, preorder and each
  node's `pre` and `last`. The intervals implement dominance queries and
  child order can affect a pass. No quadratic all-pairs check is needed.
* For loops walk both trees iteratively in member order. Compare nesting,
  depth, parent links, headers and direct block identities. Check that
  `node2loop` assigns each block to the corresponding direct owner and
  preserves iteration order. This also covers irreducible loops.
* For probabilities compare successor identities by slot, probability
  tuples and the exact header-weight map, including absent entries. For
  frequencies compare the embedded branch information, ordered frequency
  map and `largest`. Compare raw binary64 bits, including signed zero and
  infinity. No tolerance, clamping or default zero for absent blocks.
  Check exposed mapping orders whenever clients can iterate them.

## Allocation reporting

Replace `before_regalloc`, `after_regalloc` and their shared mutable
context with an optional invocation-local measurement in the allocation
adapter. Let the runner invoke its prepare and finish methods inside the
normal boundaries, with state scoped to that call. After stop-before
and before allocation, request `frequencies` and save the immutable input
table and estimated input cost. After
invalidation and verification, estimate the output with **that same input
table**, print the comparison and release the snapshot even on failure.
This preserves today's weighting of new split blocks. The snapshot is
historical data and cannot answer a query about the current function.
Keep the separate `--check-regalloc` value-flow snapshot through edge
hoisting, as its check spans two passes.

## Rollout and acceptance

1. Add the runner protocol and a legacy stage adapter that calls the old
   signature and marks nothing. Use explicit opt-in during conversion.
   Keep the original callable for selectors and avoid retrying a pass on
   `TypeError`. Test cache hits and misses, transitive eviction, forgotten
   marks, two functions with the same name, replacements, errors and stops.
   Cover distinct arguments, conditional queries, nested cached hits and
   misses, cycle detection and unwinding after a failed build.
2. Add the dominance adapter and route the verifier and first consumers through
   it. Add full comparison before changing verification frequency. Test a
   falsely preserved tree after retargeting an edge, unreachable blocks,
   self-loops and a changed sibling order. Then enable the proposed light
   and full boundaries, checking merged stages and sliced pipelines.
   Test a broken edge at a light boundary, a bad interior operand at full,
   and a cycle caught before scheduling. Update `passes.md` and
   `mir_verify.md` with the new verification points when they land.
3. Add adapters for loops, probabilities and frequencies. Migrate placement,
   allocation and its report, edge moves, frame layout, `vzeroupper` and
   layout individually. Audit intervening passes for marks. Test changing
   only weights, parallel successors, split edges, closed cycles and an
   irreducible component. A deliberately stale result must fail at the
   next full point while resident and immediately with `--verify-each`.
4. Count builds, hits and scratch rebuilds separately per function.
   Count block, edge and operation visits by level. Compare repeated
   frequency solves and verifier time on large functions
   under both verification levels. Require unchanged assembly, captures,
   cost output and seeded determinism with sharing enabled or disabled.
   Run the full suite normally and with `LLPARSE_VERIFY_EACH=1`. Migrate
   further clients only with a comparator and clear input contract.
   Remove the legacy adapter once all stages take the manager.
