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

## Algorithm

The blocks are visited in preorder of the dominator tree and the operations of
each block with every definition before its uses there, so that an operation
is looked at only once its operands have been merged themselves. An
operation matches an earlier one of the same key if that one's block
dominates its own; anything else would leave a use without a dominating
definition.

That rule is what lets CSE run on a whole function. An operation that cannot
move only merges with one that dominates it. Operations that can move are
best merged after code placement hoisted them: each then sits in the block of
the deepest definition among its operands, so operations with equal operands
share a block wherever they came from, and every common subexpression of the
function is found. This is why `ir_opt/placement.py` runs CSE between its two
steps.
"""

from __future__ import annotations

from collections.abc import Hashable
from dataclasses import dataclass
from typing import Protocol

from graph.dominance import DominatorTree, compute_dominator_tree
from ir.ir import (
    KEEP,
    TERMINATOR,
    Block,
    Operation,
    Region,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import invalidate_operation, replace_uses_with
from mir.mifunction import get_value_name
from mir.traits import KEEP as MIR_KEEP
from scheduler.schedule import block_rpo

DEBUG = False


class CSEPolicy(Protocol):
    def key(self, operation: Operation) -> Hashable | None: ...

    def merge(self, existing: Operation, new: Operation) -> Operation | None: ...


def replace_operation_with(operation: Operation, replacement: Operation) -> None:
    """Let every use of a result of `operation` use the result of
    `replacement` in its place, and remove `operation`."""
    for operation_result, replacement_result in zip(
        operation.results, replacement.results, strict=True
    ):
        if DEBUG:
            print(
                f"CSE {get_value_name(operation_result)} := "
                f"{get_value_name(replacement_result)}"
            )
        replace_uses_with(operation_result, replacement_result)
    invalidate_operation(operation)


@dataclass(slots=True)
class StructuralCSE:
    """Operations with the same opcode, operand values and properties are the
    same; the one seen first stays."""

    def key(self, operation: Operation) -> Hashable | None:
        # A terminator is the end of its block and there is one per block;
        # what is kept on purpose is not for CSE to take away.
        if (
            operation.has_trait(TERMINATOR)
            or operation.has_trait(KEEP)
            or operation.has_trait(MIR_KEEP)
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
) -> None:
    """Merge the operations of `function` that `policy` finds equal; see the
    module documentation. `tree` is the dominator tree, if already at hand."""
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
            if operation._block is None:
                continue
            key = policy.key(operation)
            if key is None:
                continue
            candidates = table.setdefault(key, [])
            for index, existing in enumerate(candidates):
                if existing.block is not block and not tree.dominates(
                    existing.block, block
                ):
                    continue
                survivor = policy.merge(existing, operation)
                if survivor is not None:
                    candidates[index] = survivor
                    break
            else:
                candidates.append(operation)
