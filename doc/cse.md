# Common subexpression elimination

CSE finds operations that compute the same thing and keeps one of each group.
The interface — `cse_function()`, the `CSEPolicy` protocol with its `key()`
and `merge()` hooks, and `StructuralCSE` — is documented at the top of
`ir_opt/cse.py`. This document covers the algorithm and why it is shaped this
way. A target's own policy, for instructions that differ but compute the same,
is described in `doc/<target>_cse.md`.

## Where it runs

Only inside code placement (`ir_opt/placement.py`), between hoisting and
sinking; there is no separate CSE pass. Placement takes the policy as an
argument, and the pipeline passes the target's. See `doc/placement.md` for why
that point finds every common subexpression.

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
operand only when it is `AnyState`, since every block has a state argument of
its own.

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
- Target policies have tests of their own, listed in their documents.
