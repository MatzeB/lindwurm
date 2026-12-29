# Sharing function analyses across passes

Each IR function has its own cache. Every pass invocation gets a fresh
view of it through `AnalysisManager` in `passes/analysis.py`. The pass
asks for results on demand and marks what survives. Silence drops
everything. Light verification checks the IR after every MIR stage.
Full verification also checks global invariants and independently rebuilds
every surviving analysis. `--verify-each` makes every boundary full.

The verifier, scheduling and allocation share dominance information.
Placement, allocation, edge moves, frame layout, `vzeroupper` insertion
and block layout can share loop, probability and frequency information.
Solving a large irreducible component again can cost more than the
pass asking for its frequencies. A CFG change, a probability change and
an instruction rewrite have different effects on this work.

## Interface

[MLIR's pass infrastructure](https://mlir.llvm.org/docs/PassManagement/)
gives the running pass analysis queries and preservation marks.
[LLVM's new pass manager](https://llvm.org/docs/NewPassManager.html)
uses `getResult` and `getCachedResult`, with a returned `PreservedAnalyses`
that can name individual analyses or sets like `CFGAnalyses`. Both allow
dependencies to affect invalidation. We use MLIR's convention. Our passes
are functions, so the runner supplies the methods on a short-lived argument
to each call. This leaves change flags and the result of
`run_pass_transform` available to their existing callers.

An analysis is a module-level function. The `@analysis` decorator attaches
its preservation groups (empty by default) and comparison function and
returns the original callable. This is all the registration needed.
The comparator takes the IR function, cached result and rebuilt result
and returns the first difference as text or `None` for a match.

The public methods below omit the runner machinery. The runner binds the IR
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
for that analysis. Use a single positional spelling for each option. A named
preservation mark covers all cached argument tuples for that function.

### Discovering dependencies

On a miss, `get_analysis` pushes a construction frame for the key, calls
`build(function, am, *args)` and inserts the completed result with its
direct dependencies into a Python dict. Reserve `None` for a cache miss.
Reject a request to build an active key with a diagnostic showing the
cycle. Pop the frame even on failure and never publish partial results.
The active keys and their ordered dependency dictionaries form the stack.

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

A pass that needs results or marks preservation uses `@managed_pass`.
The runner supplies the manager by keyword. A pass that also has direct
callers can default `am` to `None` and create a local manager on demand.

```python
@managed_pass
def rewrite(
    function: MIFunction, *, am: AnalysisManager[MIFunction] | None = None
) -> None:
    am = am or AnalysisManager(function)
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
costs the next lookup a rebuild. The same conservative rule applies to
passes without the decorator.

## What survives

| Analysis | Queries | What must stay the same |
| --- | --- | --- |
| `dominators` | none | Reachable ordered CFG from the entry |
| `loops` | none | Same graph and traversal order, including irreducible regions |
| `branch_probabilities` | `loops` | Successor slots, explicit probabilities, irreducible header weights and heuristic inputs |
| `frequencies` | `loops`, `branch_probabilities` | Same loop decomposition and branch information |

Only the first two belong to the CFG group. A CFG mark promises unchanged
entry, exit, block identities and order, and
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

At the end of each invocation the manager filters the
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
pass. Sets serve only for membership. Query and function order determine
walks and diagnostics.

Treat shared results as read-only, including their nested lists and maps.
A pass may query while its inputs are valid. Before querying after an edit
that can invalidate them, call `invalidate_all()`, which immediately clears
this function's entries and pending marks. Drop local references to invalid
results too. For example, once allocation has split edges, fetch fresh loop
and frequency information for subsequent decisions. A preservation mark
at return cannot fix a stale read inside the pass.

The allocation cost report holds a historical snapshot across
this invalidation. Placement makes a private frequency table when it
penalizes the dispatch block. Layout invalidates after substituting
estimates for zero back edges. `mir.analyses.preserve_flow` marks the
CFG, branch probabilities and frequencies together for rewrites that
leave all these inputs intact.

## Ownership and boundaries

`PassRunContext` owns one cache per active IR function, with one result
per analysis and argument tuple. Both LLVM `Function` and
`MIFunction` hash by identity. The generic runner uses `identity_key` so
it can also run on unhashable and value-equal inputs.
Names, stage numbers and addresses cannot identify a function. Keep the
cache outside the IR and out of captures. Release it in the function
driver's `finally`, including stops and errors, even if the module keeps
the function. A later pipeline starts cold.

The three runners in `passes/run.py` and the adapters in `x86/passes.py`
keep the callable name, occurrence and invocation index described in
[passes.md](passes.md).

1. The driver completes input verification before printing or stopping.
   A stop-before runs neither the before-hooks nor the measurement.
2. Before-hooks and measurement preparation see the input. A fresh
   manager starts with empty marks. On return, `finish()` closes this
   view and filters the cache before any after-hook runs. On failure
   the runner clears the caches and propagates the exception.
3. A transform returning a different object retires the old cache and
   starts cold. This includes `llvm2mir`. A result of `None` has no
   function cache. Capture reparsing evicts the old function before
   removing it and verifies the reconstructed one with its own cache.
4. The verifier runs first among the after-hooks. The runner then
   finishes the optional measurement before printing or stopping.
   The index advances once even on exceptions. The emission adapter
   prunes the constant pool, so it drops analyses by default.

A new function, including a clone, starts cold. Call
`PassRunContext.forget(function)` before unlinking a function, and
`clear_analyses()` for module edits whose effects cannot be localized.
There are no cross-function dependencies. The driver processes one
function at a time and clears caches on the way out.

Properties such as `SCHEDULED` and `REGISTERS_ASSIGNED` stay on
`MIFunction`. Passes set and clear them directly. Verification reads
the resulting state, including on parsed MIR. A cache flush leaves
properties alone. Preserve an analysis relying on a changed property
only when the result demonstrably stays valid.

## Two levels of MIR verification

### Light checks the graph

The verifier checks blocks and edges after every MIR pass, including
those that mark CFG preserved. The ordinary path is linear in blocks and
edges. Special terminators such as dispatch can require additional checks
on instructions in the affected block.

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
Light calls `check_block_structure` with
`check_duplicates=False`, leaving its set of operations and
`edges_hold`'s per-value walk for full verification.
Light never asks the analysis manager for results.

Light checks every block. Passes can edit lists and properties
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

`Stage.full_before` and `Stage.full_after` select full points. Slicing
the pipeline keeps the check before emission. From `x86_use_evex_forms`
onward the verifier checks final register classes at full points. The
driver promotes a boundary to full for a print, capture, stop, reparse
or end of an IR-producing sequence. It reuses an already completed full
check at the same boundary. LLVM-only stages have no MIR checks.
Before selection, if no full check has just run, the driver checks only
the generic legalization guarantees (doc/mir_verify.md).

A light error names its stage. A full failure names the stages since the
last full check. An invalid operand or cycle can reach a later pass before
detection. A stale result may be used or evicted before the next full check.
Use `--verify-each` to check every result, including emission, and catch
a broken preservation claim immediately.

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
Walk ordered mappings and traversals, including stale blocks. Compare
freshly allocated wrappers by their contents.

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

When `--regalloc-cost` is enabled, `measure_allocation` of `x86/driver.py`
runs after the before-hooks. It queries the input frequencies and returns a
callable holding that snapshot and the estimated input cost. The runner calls
it once after verification and before printing or stopping.
The output cost uses the same input table. As before,
`estimate_function_cost` rejects a comparison if allocation changed a
successor, for example by splitting an edge. The snapshot lives only in
this invocation and never answers a
query about the new CFG. The separate `--check-regalloc` value-flow
snapshot lasts through edge hoisting.

## Remaining work

SSA liveness has several clients with different register exclusions and
private updates. Share a read-only result only once its parameters, mutation
rules and comparison are defined. Within allocation, pressure, invariant selection and
flow share an allocator-owned snapshot refreshed after edits by invariant
carrying; allocation adds no blocks (doc/regalloc.md). The verifier
computes its own lifetime information.
