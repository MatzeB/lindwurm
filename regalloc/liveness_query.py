"""On-demand SSA liveness and interference, without enumerating live sets.

Cache only CFG structure: dominance, reachability without DFS backedges, and
the backedge targets reachable in that reduced graph. Queries inspect current
uses and instruction order, so inserting, deleting or moving instructions and
rewriting edge operands needs no invalidation as long as SSA remains valid.
Rebuild after changing blocks or CFG edges. See doc/regalloc.md.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from graph.dominance import DominatorTree, compute_dominator_tree
from ir.ir import (
    Block,
    BlockArgument,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    OpResult,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction
from mir.mioperation import FixedRegisterOperand
from target.registers import Register


def _definition(value: Value) -> Block | None:
    if isinstance(value, BlockArgument):
        return value.owner
    if isinstance(value, OpResult):
        return value.owner.block
    return None


@dataclass(slots=True)
class SSALivenessQuery:
    """Queries over valid SSA; instruction-point queries require a schedule.

    live_in is before block arguments; live_out includes edge operands after
    terminator results. Interference includes definition writes, even unused
    ones, but not physical-register clobbers, ties or early-clobber constraints.
    Distinct results of one operation and arguments of one block interfere.
    """

    function: MIFunction = field(repr=False)
    exclude: frozenset[Register] = frozenset()
    _number: dict[Block, int] = field(init=False, repr=False)
    _successors: list[list[int]] = field(init=False, repr=False)
    _reduced: list[int] = field(init=False, repr=False)
    _back_targets: list[int] = field(init=False, repr=False)
    _dom: DominatorTree[Block] | None = field(init=False, repr=False)

    def __post_init__(self) -> None:
        self.exclude = frozenset(self.exclude)
        blocks = self.function.blocks
        self._dom = (
            compute_dominator_tree(blocks[0], predecessor_blocks, successor_blocks)
            if blocks
            else None
        )
        # Dominator subtrees become contiguous ranges in our integer bitsets.
        ordered = list(self._dom.preorder) if self._dom is not None else []
        seen = set(ordered)
        ordered.extend(block for block in blocks if block not in seen)
        self._number = {block: i for i, block in enumerate(ordered)}
        self._successors = [
            [self._number[edge.dest] for edge in block.outs] for block in ordered
        ]
        count = len(ordered)
        self._reduced = [0] * count
        self._back_targets = [0] * count
        colors = [0] * count
        reduced_edges: list[list[int]] = [[] for _ in ordered]
        # Iterative DFS forest, including disconnected and irreducible cycles.
        for root in range(count):
            if colors[root]:
                continue
            colors[root] = 1
            stack = [(root, iter(self._successors[root]))]
            while stack:
                node, successors = stack[-1]
                successor = next(successors, None)
                if successor is None:
                    reach = 1 << node
                    targets = self._back_targets[node]
                    for child in reduced_edges[node]:
                        reach |= self._reduced[child]
                        targets |= self._back_targets[child]
                    self._reduced[node] = reach
                    self._back_targets[node] = targets
                    colors[node] = 2
                    stack.pop()
                elif colors[successor] == 1:
                    self._back_targets[node] |= 1 << successor
                else:
                    reduced_edges[node].append(successor)
                    if colors[successor] == 0:
                        colors[successor] = 1
                        stack.append((successor, iter(self._successors[successor])))

    def _uses(self, value: Value) -> list[tuple[Block, Operation | None]]:
        """None marks an edge use, after every instruction in its source."""
        if is_arbitrary(value):
            return []
        ignore_instructions = (
            isinstance(value.type, FixedRegisterOperand)
            and value.type.expected_register in self.exclude
        )
        result = []
        for use in value.uses:
            if isinstance(use, BlockEdgeOperand):
                result.append((use.owner.source, None))
            elif isinstance(use, OpOperand) and not ignore_instructions:
                result.append((use.owner.block, use.owner))
        return result

    def _reaches(
        self, value: Value, starts: int, uses: list[tuple[Block, Operation | None]]
    ) -> bool:
        used = 0
        for block, _ in uses:
            used |= 1 << self._number[block]
        if not used or not starts:
            return False
        definition = _definition(value)
        allowed = (1 << len(self._number)) - 1
        if definition is not None:
            dom = self._dom
            if (
                dom is not None
                and dom.is_reachable(definition)
                and starts.bit_length() <= len(dom.nodes)
            ):
                info = dom.nodes[definition]
                # An old SSA instance cannot survive passing its definition
                # again. Search only its strict dominance subtree. Reduced
                # paths cannot leave and reenter this subtree without crossing
                # the definition, which would require a removed backedge.
                allowed = ((1 << (info.last + 1)) - 1) ^ ((1 << (info.pre + 1)) - 1)
            else:
                # Dominance is undefined for entry-unreachable components.
                # Exact graph search still works: stop at the definition.
                return self._reaches_without(starts, used, self._number[definition])
        starts &= allowed
        visited = 0
        while starts:
            bit = starts & -starts
            starts ^= bit
            index = bit.bit_length() - 1
            reach = self._reduced[index] & allowed
            if reach & used:
                return True
            visited |= reach
            starts = (starts | self._back_targets[index]) & allowed & ~visited
        return False

    def _reaches_without(self, starts: int, used: int, stop: int) -> bool:
        visited = 1 << stop
        starts &= ~visited
        while starts:
            bit = starts & -starts
            starts ^= bit
            if bit & used:
                return True
            visited |= bit
            for successor in self._successors[bit.bit_length() - 1]:
                starts |= (1 << successor) & ~visited
        return False

    def live_in(self, value: Value, block: Block) -> bool:
        """Is value needed before block's arguments are defined?"""
        return self._reaches(value, 1 << self._number[block], self._uses(value))

    def _live_out(
        self, value: Value, block: Block, uses: list[tuple[Block, Operation | None]]
    ) -> bool:
        index = self._number[block]
        if any(user is block and operation is None for user, operation in uses):
            return True
        starts = 0
        for successor in self._successors[index]:
            starts |= 1 << successor
        return self._reaches(value, starts, uses)

    def live_out(self, value: Value, block: Block) -> bool:
        """Is value needed after the terminator, including by edge operands?"""
        return self._live_out(value, block, self._uses(value))

    def _live_at(self, value: Value, operation: Operation, after: bool) -> bool:
        block = operation.block
        position = block.operations.index(operation)
        if isinstance(value, OpResult) and value.owner.block is block:
            defined = block.operations.index(value.owner)
            if defined > position or (defined == position and not after):
                return False
        uses = self._uses(value)
        for user, instruction in uses:
            if user is block and instruction is not None:
                used = block.operations.index(instruction)
                if used > position or (used == position and not after):
                    return True
        return self._live_out(value, block, uses)

    def live_before(self, value: Value, operation: Operation) -> bool:
        return self._live_at(value, operation, False)

    def live_after(self, value: Value, operation: Operation) -> bool:
        return self._live_at(value, operation, True)

    def interferes(self, first: Value, second: Value) -> bool:
        """Would sharing storage let a definition overwrite the other value?

        Requires real SSA definitions (results or block arguments). Equal
        values and ARBITRARY values do not interfere. Two definitions at the
        same point conflict, including otherwise unused results/arguments.
        """
        if first is second or is_arbitrary(first) or is_arbitrary(second):
            return False
        if not isinstance(first, (BlockArgument, OpResult)) or not isinstance(
            second, (BlockArgument, OpResult)
        ):
            raise TypeError("Interference requires SSA definitions")
        if first.owner is second.owner:
            return True
        return self._live_at_definition(first, second) or self._live_at_definition(
            second, first
        )

    def _live_at_definition(
        self, value: Value, definition: BlockArgument | OpResult
    ) -> bool:
        if isinstance(definition, BlockArgument):
            return self.live_in(value, definition.owner)
        return self.live_after(value, definition.owner)
