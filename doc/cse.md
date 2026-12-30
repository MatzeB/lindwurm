# Common subexpression elimination

CSE finds operations that compute the same thing and keeps one of each group.
The interface — `cse_function()`, the `CSEPolicy` protocol with its `key()`
and `merge()` hooks, and `StructuralCSE` — is documented at the top of
`ir_transform/cse.py`. This document covers the algorithm and why it is shaped this
way. A target's own policy, for instructions that differ but compute the same,
is described in `doc/<target>_cse.md`.

## Where it runs

Machine CSE runs inside code placement (`ir_transform/placement.py`), between hoisting
and sinking. Placement takes the policy as an
argument, and the pipeline passes the target's. See `doc/placement.md` for why
that point finds every common subexpression.

An earlier `isel.cse.cse_constants()` pass uses the same dominance-aware walker
with a conservative generic MIR policy during lowering.
LLVM-to-MIR transfer creates separate definitions for separately encountered
constants. Sharing them before lowering lets passes compare SSA operands by
identity, including switch edges carrying equal constants to a block argument.
Waiting for machine placement CSE would miss those early decisions.

The policy keys scalar integers and floating-point constants by opcode, full MIR
result type and exact representation. This preserves floating-point signed zero
and NaN payloads, and native integer carrier bits after legalization. Null
pointers compare by type; globals by symbol identity and result type. Constants
with unsupported payloads, undef and poison remain separate.

With `local_selects`, identical selects in the same block can also merge.
The key includes the full result type, the same SSA condition and both
arms in order, fast-math flags, probabilities and branch hints. This
makes equal values visible to later block argument elimination before
selection can give identical selects different flag definitions.
Other nonconstant operations remain separate. Generic LLVM provenance
does not establish equivalence for arithmetic, calls or memory
operations. This policy leaves definitions in place and preserves
the state chain.

## The algorithm

The blocks are visited in preorder of the dominator tree, and the operations
of each block with every definition before its uses there (`block_rpo()` over
the same-block uses). So an operation is looked at only after its operands
have been merged themselves, and the merge of two operations can make their
users equal in turn.

A table maps each key to the operations seen with it. A new operation is
offered to `merge()` together with an earlier one of the same key whose block
dominates its own, or is its own. Anything else would leave a use without a
dominating definition. Since blocks are visited dominators first, the earlier
operation can only dominate the new one, never the other way round.

`merge()` decides which of the two survives and rewires the other's uses, or
declines, in which case both stay in the table. The new operation may survive
only when both are in the same block; only then does it dominate every use
of the one it replaces.

A declined pair can become mergeable once one of them has merged with a
third: placement declines to merge computations on two separate cold paths
(below), and once one of them has merged with one the entry block needs,
the survivor is in the entry anyway and costs the other nothing. A merge
whose survivor goes elsewhere than its `existing` operation would have
gone (`cse_function()`'s `reconsider`, which placement answers) therefore
offers the survivor to the other operations of its key again, each once,
in the order they were seen (`_merge_declined()`). Visiting order alone
would otherwise decide it. A merge that leaves the survivor's block as it
was cannot change an earlier answer, and offering after every merge made
placement of TSVC's `init`, whose constants merge thousands of times,
twice as slow. In gobmk's `fastlib`, the generic rewrite gives every
neighbour's square its own extension of the position, and the entry's
turned up after most of the neighbours' copies had declined each other:
most of them stayed, where one serves all.

Placement offers again only the operations its caller's `reconsider`
accepts, none by default. The frequency comparison does not see that the
survivor now lives from the entry to its last use: a merged copy, constant
or address that each branch used to compute for itself takes a register
across everything between, and where that is a hot loop, the allocator
spills for it. The target names the operations whose recomputation costs
more than that (doc/x86_placement.md).

## Placement profitability

Hoisting makes equivalent operations meet, but merging them can increase
execution. Two computations needed on separate cold paths may each sink into
those paths; their merged definition may have to stay at a much hotter common
dominator. Placement wraps the target policy with `_PlacementCSE` to check
this before allowing `merge()` to mutate the IR:

```
frequency(merged placement)
    <= cse_frequency_factor * (frequency(first placement)
                               + frequency(second placement))
```

`place_operations()` accepts `cse_frequency_factor`, default 1.0. Equal cost
allows CSE to save code size; larger finite factors permit extra execution
when a caller favors size. Equal constants, operations without operands,
merge without this check: a constant is copied again when it sinks, to
the definitions that suit all its uses, and how many definitions it had
before must not decide that ([placement](placement.md#constants)).
Factors below 1.0 are rejected. A relative tolerance
of 1e-9 handles rounding at equality. Frequencies come from the same CFG
analysis used for sinking, computed once before CSE. It currently predicts
branch probabilities; the comparison can also consume measured frequencies
when the analysis supports them.

The estimate alone trusts the static branch probabilities, and those make
error paths look likely. In gobmk's `fastlib`, two assertion blocks in a row
call `abortgo` with the position divided by 20. The zero heuristic gives the
first 0.625, the second gets 0.5, and the division merged into the entry
(1.0) looks cheaper than in both (1.125), though the assertions never fail.
LLVM never makes such a merge: its CSE needs one computation to dominate
the other. Without an allowance (factor 1.0), a merge is therefore also
rejected when it speculates: when its block can run on a path that reaches
neither separate block before itself again or the function's end
(`_speculates()`). On every path the merged computation then runs at most
as often as the two did, whatever the probabilities. The search is only
needed when both separate blocks lie below the merged one; one at or above
it runs on every path through it. A path that leaves the merged block's
dominance region can only return through it, so the search stays inside
that region. A budget shared by the whole placement bounds it; once spent,
the estimate decides alone. A merge of two sides of one branch, or of a
computation with one that always follows it, does not speculate.

Neither check sees what a merge does to the registers of a loop. In
lemon's `SetUnion`, inlined into `lemon_main`, an inner scan loop passes
`i + 1` back for `i` from its latch, and the outer loop, entered again
after a marked byte, restarts it at `i + 1` computed on that path. Both
paths need the increment, so the merged one sits in the inner header at
no extra execution, but above the exit test and the reads of `i` on the
marking path. Separately, each increment came after the last read of `i`
on its path and could take `i`'s register (`incq`); merged, `i + 1` lives
beside `i`, and the back edge copies it every iteration. Without an
allowance, a merge is therefore rejected when the pair computes the value
an edge passes back for a block argument the pair reads, the merged block
lies above both separate blocks, and the argument is read below the
merged block (`_carries_past_reads()`). LLVM's CSE keeps such pairs apart
by its dominance rule.

The preview follows users first, through movable computation chains, until it
reaches pinned operations or edge uses. Looking at users' hoisted locations
would overestimate the separate costs and accept precisely the cold-path
merges this check should reject. The preview and real sinking share the
choice of cheapest legal dominator, the latest-block tie break, and the rule
that live unspillable results stay at the common dominator of their users.
Dead movable chains contribute no demands. Pinned operations keep their block.
For target merges such as CMP/SUB, all live demands of both operations count,
including results present on only one operation.

Predicted blocks are cached, and with each the nearest common dominator of
the operation's use blocks and whether a use needs an unspillable register.
A merge's preview combines the pair's two dominators instead of visiting
every use of both again: a constant used in hundreds of loops was otherwise
rescanned on every one of its merge attempts, which made placement of
TSVC's `init` take over a third of its compile time. An accepted merge invalidates the pair and their
transitive operand definitions: their use sets or predicted use locations may
have changed. Users' predictions remain valid because the merge redirects
inputs without moving their demands. The target policy must preserve the
combined live demands of the pair; policies that introduce computations or
change other operations' demands would need a richer preview interface.
A rejected pair stays available as separate representatives, allowing later
profitable merges within either cold region. Standalone `cse_function()` keeps
its target-neutral behavior; this cost policy belongs to placement.

### Declining a whole class

After a switch, each arm may compare the same argument with the same
immediate. Hoisting brings all comparisons together. Their flags have to
stay with their individual branches, and merging any two would execute the
comparison above both arms. Trying every pair takes quadratic time.

Placement supplies an optional `decline_all` hook to the ordinary scan.
It keeps one summary for a large class whose representatives share an
early block. Each must have both a cached prediction and a cached live
unspillable demand at that predicted block. All those blocks must have
the same immediate dominator. Constants are excluded by the same test as
in the merge policy. Building the summary makes no new predictions.

For a new nonconstant in the same early block, the first pair would predict
the new operation anyway. If its unspillable demand is in another child
of that parent, its nearest common dominator with **every** old demand is
the parent. The combined demand is unspillable, so sinking selects that
parent directly. A pinned pair would select the early block instead.
The largest separate cost is bounded by the maximum old frequency plus
the new one. Use the same sum, factor and rounding tolerance as the
pairwise test. Only if both the parent and the early block cost strictly
more can the whole scan be skipped. Nonfinite frequencies disable the
shortcut. Each skipped pair would have returned before spending any
speculation budget, calling the target policy or changing the motion flag.

On success the new representative extends the summary and joins the list
in the usual order. Otherwise the original scan chooses the first accepted
representative. A fallback for the tracked list discards its summary, and
reoffers after motion always use the original loop. Invalidating a tracked
prediction also discards the summary, even when a merge in another class
changed a transitive user's demands. Each placement round starts afresh.
To limit the cost of unsuccessful builds on growing lists, try building
only at powers of two starting at 32. Once built, the summary uses sets
only for membership and takes constant time per additional sibling.

### Cost of the preview

The cache uses linear space in operations. Between invalidations the preview
visits each demanded operation and use once, plus dominator-path searches.
Repeated successful merges can revisit operand chains, producing quadratic
traversal work in the worst case, plus the dominator searches. Searching many
representatives after declined merges can also take quadratic work: TSVC's
`init`, a sequence of hundreds of loops sharing constants, tries 450,000
merges for 14,000 that succeed, each climbing the dominator path between the
two blocks. The sibling shortcut covers only the case above. Changing the
order of representatives could change the first accepted merge. The
preview is iterative and does not consume Python recursion depth.

This is a greedy comparison of the candidate instruction's execution count,
not a global optimization of its operand tree, register pressure, or spill
cost. The estimate uses single-definition sinking even when experimental
demand splitting is enabled; splitting may subsequently reduce the cost.
Future CSE decisions can also change users' placements, so an accepted check
is a prediction at that point, not a bound on the final function's runtime.

### Why the key is the equivalence and not a hash

The key a policy returns is compared for equality by the table, so two
operations meet only if their keys are equal. With an integer hash instead,
collisions would be legitimate, and every `merge()` would have to start with a
full equality check of its own — duplicating the key in every policy and
making it easy to merge two operations by accident. The default key is a tuple
of opcode, operand values (which compare by identity) and properties, which is
complete on its own; a target's key only has to make different instructions
that do the same work equal, and its `merge()` handles the rest.

### What stays out

`StructuralCSE.key()` returns `None` for terminators and operations with the
`KEEP` trait. Operations that cannot move are still merged, but only with one
that dominates them: two loads of the same address with the same state operand
read the same memory. Across blocks two stateful operations share a state
operand only when it is the ARBITRARY or the frame-ready state, since every
block has a state argument of its own.

## Recomputing instead of repeating

An unspillable register, such as a flags register, cannot cross a block
boundary, and its lifetime cannot overlap another definition in the same
block. A backward scheduler scan repairs both cases
(`_repair_unspillable_registers()`), sharing one restored definition among
compatible consumers. A copy of the whole definition may be
more than needed — it may compute other results nobody wants there — so
`schedule_function()` takes a `RecomputeUnspillable` hook through which the
target can offer something cheaper, or cover a definition that cannot be
repeated at all, such as one that reads memory. It is the natural inverse of a
target's CSE merges: what a merge let one instruction provide for two, the
hook takes apart again where the two end up in different blocks.

If cheaper recomputation is unavailable, `PrepareRematerialization` can
normalize the original producer into a repeatable computation while keeping
its side effects ordered. The scheduler then moves or clones the pure
producer and redirects only the affected consumer group. It checks operand
availability and the final physical flag lifetimes. See
[`scheduler/flag_repair_design.md`](../scheduler/flag_repair_design.md).

## History

CSE used to be a block-local pass right after instruction selection, with one
fixed notion of equality, and placement ran it a second time after hoisting.
Making it function-wide, driven by a policy and run only inside placement
replaced both, and let target rules take over work that instruction
selection and a combine pass used to do.

## Tests

- `test/unit/test_cse.py`: dominance, siblings, cascading merges, a policy
  that lets the new operation survive or declines.
- `test/unit/test_placement_cse.py`: cold computation chains, equal-frequency
  merges, the size allowance, accumulated demands, local CSE after rejection,
  and loop preheader costs.
- `test/x86/loops/placement_speculation.mi`: assertion paths one after the
  other keep their own divisions; two sides of one branch share one.
- `test/x86/loops/carried_increment_cse_asm.mi` (from
  `carried_increment_cse.ll`): the two increments of a scan loop and its
  outer restart stay apart, each an `incq` with no copy.
- Target policies have tests of their own, listed in their documents.
- `test/unit/test_generic_cse.py`: constant representations, dominance, globals
  and excluded operations. Switch planner tests cover repeated phi constants.
