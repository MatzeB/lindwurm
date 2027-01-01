"""
Common subexpression elimination over a whole function.

## Interface

`cse_function()` finds operations that compute the same thing and keeps one of
each such group. What counts as the same, and what merging two operations
means, is up to a `CSEPolicy`:

- `key(operation)` names the class an operation belongs to. Operations whose
  keys are equal are candidates for merging; `None` keeps an operation out of
  CSE altogether. The key is the equivalence itself, not just a hash of it,
  so a policy cannot merge two operations by accident of a hash collision.
- `merge(existing, new)` makes one operation stand for both: it redirects the
  uses of the other one and removes it, and returns the survivor. It may also
  decline, returning `None`, and then both stay. `existing` was seen first
  and lies in a block that dominates the block of `new`, or in the same one.
  Only in the same block may `new` survive, since only there does it dominate
  every use of `existing`.

`StructuralCSE` is the policy of a target that needs nothing more: equal
opcodes, operand values and properties make equal operations, and the one
seen first survives. A target refines it where different instructions do the
same work, such as x86, where `cmp a, b` sets the flags `sub a, b` does.

Blocks are visited dominators first, and an operation only merges with an
earlier one whose block dominates its own; placement runs CSE after hoisting,
where operations with equal operands share a block. The algorithm and the
reasons for its shape are in doc/cse.md, a target's rules in
doc/<target>_cse.md.
"""

from __future__ import annotations

from collections.abc import Callable, Hashable
from dataclasses import dataclass
from typing import Protocol

from graph.dominance import DominatorTree, compute_dominator_tree
from graph.loops import LoopInfo
from ir.ir import (
    INVALID_BLOCK,
    KEEP,
    TERMINATOR,
    Block,
    Operation,
    Region,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import invalidate_operation, replace_uses_with
from mir.traits import DISTINCT
from scheduler.schedule import block_rpo

DEBUG = False


class CSEPolicy(Protocol):
    def key(self, operation: Operation) -> Hashable | None: ...

    def merge(self, existing: Operation, new: Operation) -> Operation | None: ...

    def keep_apart(
        self,
        existing: Operation,
        new: Operation,
        blocks: tuple[Block, Block],
        tree: DominatorTree[Block],
        loops: LoopInfo[Block],
    ) -> bool:
        """Whether placement CSE (ir_transform/placement.py) leaves two equal
        operations apart, given the blocks they would sink to: where
        recomputing is cheaper than what sharing costs the allocator. A
        policy that does not know says no."""
        return False


def replace_operation_with(operation: Operation, replacement: Operation) -> None:
    """Let every use of a result of `operation` use the result of
    `replacement` in its place, and remove `operation`."""
    for operation_result, replacement_result in zip(
        operation.results, replacement.results, strict=True
    ):
        if DEBUG:
            print(f"CSE {operation_result} := {replacement_result}")
        replace_uses_with(operation_result, replacement_result)
    invalidate_operation(operation)


@dataclass(slots=True)
class StructuralCSE(CSEPolicy):
    """Operations with the same opcode, operand values and properties are the
    same; the one seen first stays."""

    def key(self, operation: Operation) -> Hashable | None:
        # A terminator is the end of its block and there is one per block;
        # what is kept on purpose is not for CSE to take away.
        if (
            operation.has_trait(TERMINATOR)
            or operation.has_trait(KEEP)
            or operation.has_trait(DISTINCT)
        ):
            return None
        return (
            operation.name,
            tuple(operand.value for operand in operation.operands),
            operation.properties,
        )

    def merge(self, existing: Operation, new: Operation) -> Operation | None:
        replace_operation_with(new, existing)
        return existing


def cse_function(
    function: Region,
    policy: CSEPolicy | None = None,
    tree: DominatorTree[Block] | None = None,
    reconsider: Callable[[Operation], bool] | None = None,
    decline_all: Callable[[list[Operation], Operation], bool] | None = None,
) -> None:
    """Merge the operations of `function` that `policy` finds equal; see the
    module documentation. `tree` is the dominator tree, if already at hand.
    `reconsider(survivor)` says whether a merge has changed its survivor
    enough to offer it to the operations `policy` declined before.
    `decline_all` may prove that the whole ordered scan would decline
    without side effects. Reoffers always use the original scan."""
    if policy is None:
        policy = StructuralCSE()
    if tree is None:
        tree = compute_dominator_tree(
            function.blocks[0], predecessor_blocks, successor_blocks
        )
    table: dict[Hashable, list[Operation]] = {}
    for block in tree.preorder:
        for operation in block_rpo(list(block.operations)):
            # A merge may have removed it after the order was taken.
            if operation.block is INVALID_BLOCK:
                continue
            key = policy.key(operation)
            if key is None:
                continue
            candidates = table.setdefault(key, [])
            if (
                candidates
                and decline_all is not None
                and decline_all(candidates, operation)
            ):
                candidates.append(operation)
                continue
            for index, existing in enumerate(candidates):
                if existing.block is not block and not tree.dominates(
                    existing.block, block
                ):
                    continue
                survivor = policy.merge(existing, operation)
                if survivor is not None:
                    candidates[index] = survivor
                    if reconsider is not None and reconsider(survivor):
                        _merge_declined(policy, tree, candidates, index)
                    break
            else:
                candidates.append(operation)


def _merge_declined(
    policy: CSEPolicy,
    tree: DominatorTree[Block],
    candidates: list[Operation],
    index: int,
) -> None:
    """Offer the survivor at `index` of a merge to the other candidates of its
    class, which the policy declined to merge before: where the survivor goes
    now can make it a partner to them. A sign extension that the entry block
    needs absorbs those that branches need only once the entry's turns up;
    two branches' extensions merged would run on paths needing neither.
    The candidates stay in the order they were seen, and each is offered
    once."""
    position = 0
    while position < len(candidates):
        survivor = candidates[index]
        other = candidates[position]
        if position == index:
            position += 1
            continue
        first, second = (other, survivor) if position < index else (survivor, other)
        if first.block is not second.block and not tree.dominates(
            first.block, second.block
        ):
            position += 1
            continue
        merged = policy.merge(first, second)
        if merged is None:
            position += 1
            continue
        low, high = min(position, index), max(position, index)
        candidates[low] = merged
        del candidates[high]
        index = low
