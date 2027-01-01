"""
Code placement: decide which block each operation belongs in.

Instruction selection leaves an operation in the block of the LLVM instruction
it came from, and constants and addresses in the entry block. Where an
operation may go is a matter of the values it reads and of who reads its own,
though: anywhere on the path of the dominator tree from the deepest definition
among its operands down to the nearest common dominator of its uses. This is
the global code motion of Click's "Global Code Motion / Global Value
Numbering": hoist everything as far as it goes, then sink it to the best block
that is still above all uses. A constant, an operation without operands, is
one definition for all its uses after CSE, however many it came as, and gets
a copy for each group of its uses instead, wherever one definition above
several groups would run on a path that needs none. When enabled, bounded
demand placement may make copies on exclusive paths of other operations too,
when this reduces estimated execution count.

`schedule_function()` orders the operations within their blocks afterwards.
The reasons, what is pinned and what is left to do are in doc/placement.md.
"""

from __future__ import annotations

from collections.abc import Callable, Hashable, Iterable, Iterator
from copy import copy
from dataclasses import dataclass, field
from functools import partial
from math import inf, isfinite, isnan

from analysis.block_frequency import BlockFrequencyInfo
from graph.demand_placement import DemandPlacementIndex, PlacementBudget
from graph.dominance import DominatorTree
from graph.loops import LoopInfo
from ir.ir import (
    INVALID_BLOCK,
    KEEP,
    TERMINATOR,
    Block,
    BlockEdgeOperand,
    Operand,
    Operation,
    OpOperand,
    Value,
    successor_blocks,
    value_block,
)
from ir.mutate import invalidate_operation
from ir.ssa_construction import (
    SSAConstruct,
    ssa_read,
    ssa_seal_predecessors,
    ssa_values,
    ssa_write,
)
from ir_transform.cse import CSEPolicy, StructuralCSE, cse_function
from mir import analyses
from mir.arbitrary import ARBITRARY, is_arbitrary
from mir.equal_arguments import merge_equal_arguments
from mir.mifunction import MIFunction, get_value_name, is_abnormal_entry, is_landing_pad
from mir.mioperation import (
    IS_CALL,
    MI_CLOBBERS,
    CloneProperties,
    FixedRegisterResult,
    MIOperationProperties,
    RegisterClassResult,
    add_mi_operand,
    clone_scalar_properties,
    is_mi_operation,
    operand_constraints,
)
from mir.mistack import is_frame_ready
from mir.mistate import AntiDependencyType, StateType
from mir.registers import Register
from mir.returns_twice import dispatch_block
from mir.traits import DISTINCT, UNSCHEDULED
from passes.analysis import AnalysisManager

DEBUG = False


def _is_unspillable(value_type: object, registers: frozenset[Register]) -> bool:
    return isinstance(value_type, FixedRegisterResult) and any(
        register.register_units & value_type.register.register_units
        for register in registers
    )


def _is_pinned(
    operation: Operation,
    registers: frozenset[Register],
    parked: frozenset[Operation] = frozenset(),
) -> bool:
    """Whether `operation` has to stay in the block it is in.

    Anything that takes part in the state chain does: every block has a state
    argument of its own, which confines the operation to its block as it is,
    and what orders against memory, may trap or has an effect must not run on
    paths it was not on. A state operand of ARBITRARY_STATE orders
    nothing, and a state result nobody reads orders nothing either: a load
    from the constant pool has both and is free to move. Neither does the
    frame-ready state of FrameSetup, which holds in every block: the address
    of a stack slot moves as freely. An operation
    reading an unspillable register stays because that value cannot follow
    it across a block boundary; its definition is brought to it instead, see
    _sink(). An UNSCHEDULED operation has no position to move, nor has an
    uncommitted ARBITRARY that `place_operations()` parked in the start block
    for the time being (`parked`).
    """
    if (
        not is_mi_operation(operation)
        or operation.has_trait(TERMINATOR)
        or operation.has_trait(UNSCHEDULED)
        or operation in parked
    ):
        return True
    for operand in operation.operands:
        value = operand.value
        if not isinstance(value, Value):
            return True
        if isinstance(value.type, (StateType, AntiDependencyType)):
            if not is_arbitrary(value) and not is_frame_ready(value):
                return True
        elif _is_unspillable(value.type, registers):
            return True
    return any(
        isinstance(result.type, (StateType, AntiDependencyType)) and result.uses
        for result in operation.results
    )


def _use_block(use: Operand) -> Block:
    if isinstance(use, BlockEdgeOperand):
        return use.owner.source
    assert isinstance(use, OpOperand)
    return use.owner.block


def _move(operation: Operation, block: Block) -> None:
    """Into `block`, in front of its terminator. The order within a block is
    the scheduler's business."""
    operation.block.operations.remove(operation)
    operations = block.operations
    index = len(operations)
    while index > 0 and operations[index - 1].has_trait(TERMINATOR):
        index -= 1
    operations.insert(index, operation)
    operation.block = block


def _describe(operation: Operation) -> str:
    names = ", ".join(str(result) for result in operation.results)
    return f"{names} = {operation.name.name}"


def _defining_operations(operation: Operation) -> Iterator[Operation]:
    for operand in operation.operands:
        value = operand.value
        if isinstance(value.owner, Operation):
            yield value.owner


def _using_operations(operation: Operation) -> Iterator[Operation]:
    # A list, because removing a user that is unused itself changes the uses.
    return iter(
        [
            use.owner
            for result in operation.results
            for use in result.uses
            if isinstance(use, OpOperand)
        ]
    )


def _hoist(
    function: MIFunction,
    tree: DominatorTree[Block],
    registers: frozenset[Register],
    parked: frozenset[Operation] = frozenset(),
) -> None:
    """Move every operation up to the deepest definition among its operands.

    The definitions of the operands all dominate the operation, so they lie on
    one path of the tree and one of them is below the others. An operation
    without operands goes to the entry.
    """
    entry = function.entry()
    visited: set[Operation] = set()
    for start_block in tree.preorder:
        for start in list(start_block.operations):
            if start in visited:
                continue
            visited.add(start)
            # Definitions first, since where they end up is what counts.
            stack = [(start, _defining_operations(start))]
            while stack:
                operation, definitions = stack[-1]
                definition = next(definitions, None)
                if definition is not None:
                    if definition not in visited:
                        visited.add(definition)
                        stack.append((definition, _defining_operations(definition)))
                    continue
                stack.pop()
                if not tree.is_reachable(operation.block):
                    continue
                if _is_pinned(operation, registers, parked):
                    continue
                early = entry
                for operand in operation.operands:
                    value = operand.value
                    assert isinstance(value, Value)  # _is_pinned() checked
                    block = value_block(value)
                    if tree.depth(block) > tree.depth(early):
                        early = block
                if early is not operation.block:
                    if DEBUG:
                        print(
                            f"Hoist {_describe(operation)}: "
                            f"{get_value_name(operation.block)} -> "
                            f"{get_value_name(early)}"
                        )
                    _move(operation, early)


def _use_blocks(operation: Operation, tree: DominatorTree[Block]) -> list[Block]:
    """The blocks the results of `operation` have to be available in. A value
    passed along an edge has to be there at the end of the edge's source."""
    blocks: list[Block] = []
    for result in operation.results:
        for use in result.uses:
            if isinstance(use, BlockEdgeOperand):
                block = use.owner.source
            else:
                assert isinstance(use, OpOperand)
                block = use.owner.block
            # Code the entry does not reach holds nothing in place.
            if tree.is_reachable(block):
                blocks.append(block)
    return blocks


def _common_dominator(uses: list[Block], tree: DominatorTree[Block]) -> Block:
    late = uses[0]
    for block in uses[1:]:
        late = tree.nearest_common_dominator(late, block)
    return late


@dataclass(slots=True)
class _DominatorPathMinimum:
    """Find the least frequent block on an inclusive dominator-tree path.

    Walk short paths. Once long walks have covered at least one tree's
    worth of blocks, cache power-of-two path segments in preorder arrays.
    Every segment keeps the minimum nearest its start, as the walk does.
    """

    tree: DominatorTree[Block]
    frequencies: BlockFrequencyInfo[Block]
    walk_budget: int = field(init=False)
    weights: list[float] = field(default_factory=list, init=False, repr=False)
    levels: list[tuple[list[int], list[int]]] | None = field(
        default=None, init=False, repr=False
    )
    # Per block, the nearest one above it in the tree that runs less often.
    rarer: dict[Block, Block | None] | None = field(
        default=None, init=False, repr=False
    )

    def __post_init__(self) -> None:
        self.walk_budget = len(self.tree.preorder)

    def _build_levels(self) -> list[tuple[list[int], list[int]]]:
        tree = self.tree
        self.weights = [self.frequencies.frequency(block) for block in tree.preorder]
        if any(isnan(weight) for weight in self.weights):
            return []
        nodes = [tree.nodes[block] for block in tree.preorder]
        # Root points to itself. A query never consumes a segment beyond it.
        parents = [node.pre if node.idom is None else node.idom.pre for node in nodes]
        levels = [(parents, list(range(len(nodes))))]
        depth = max(node.depth for node in nodes)
        weights = self.weights
        for _ in range((depth + 1).bit_length() - 1):
            up, minimum = levels[-1]
            wider = []
            for near, parent in zip(minimum, up, strict=True):
                far = minimum[parent]
                wider.append(far if weights[far] < weights[near] else near)
            levels.append(([up[parent] for parent in up], wider))
        return levels

    def sink_below(self, early: Block, late: Block, unspillable: bool) -> Block:
        first, last = self.tree.nodes[early], self.tree.nodes[late]
        assert first.dominates(last)
        # Unspillable results stay with their pinned users.
        steps = last.depth - first.depth
        if not steps or unspillable:
            return late
        if steps >= 32:
            if self.levels is None:
                self.walk_budget -= steps
                if self.walk_budget <= 0:
                    self.levels = self._build_levels()
            if self.levels:
                count, at, best = steps + 1, last.pre, last.pre
                level = 0
                while count:
                    if count & 1:
                        up, minimum = self.levels[level]
                        candidate = minimum[at]
                        if self.weights[candidate] < self.weights[best]:
                            best = candidate
                        at = up[at]
                    count >>= 1
                    level += 1
                return self.tree.preorder[best]
        best_block = late
        best_weight = self.frequencies.frequency(late)
        node = last
        while node is not first:
            parent = node.idom
            assert parent is not None
            node = parent
            weight = self.frequencies.frequency(node.node)
            if weight < best_weight:
                best_weight = weight
                best_block = node.node
        return best_block

    def _rarer_above(self) -> dict[Block, Block | None]:
        tree = self.tree
        frequency = self.frequencies.frequency
        rarer: dict[Block, Block | None] = {}
        for block in tree.preorder:
            own = frequency(block)
            above = tree.immediate_dominator(block)
            while above is not None and frequency(above) >= own:
                above = rarer[above]
            rarer[block] = above
        return rarer

    def climb(
        self, block: Block, top: Block, cost: float
    ) -> tuple[Block | None, float]:
        """Move definitions that cost `cost` together up from `block` towards
        `top`, both exclusive, along the one path between: each block that
        runs less often than what is below takes the definition. Return the
        last to do so, if any, and its frequency."""
        tree = self.tree
        frequency = self.frequencies.frequency
        if self.rarer is None:
            self.rarer = self._rarer_above()
        rarer = self.rarer
        last = tree.depth(top)
        site: Block | None = None
        above = tree.immediate_dominator(block)
        while above is not None and tree.depth(above) > last:
            own = frequency(above)
            if own < cost * (1.0 - _SITE_TOLERANCE):
                site = above
                cost = own
                above = tree.immediate_dominator(above)
            else:
                # Those between run at least as often as `above`.
                above = rarer[above]
        return site, cost


def _sink_before_calls(
    early: Block,
    late: Block,
    late_calls: bool,
    tree: DominatorTree[Block],
    frequencies: BlockFrequencyInfo[Block],
) -> Block:
    """Like `_sink_below()`, but of the blocks that tie for the lowest
    frequency the latest above the last block with a call before a use: a
    long latency chain that sinks below a call starts only when the call
    returns, where above it it overlaps with the call. Higher, it would be
    live across the calls before that one as well. The calls of `late`
    count if `late_calls`."""
    path = [late]
    while path[-1] is not early:
        dominator = tree.immediate_dominator(path[-1])
        assert dominator is not None
        path.append(dominator)
    path.reverse()
    lowest = min(frequencies.frequency(block) for block in path)
    ties = [i for i, block in enumerate(path) if frequencies.frequency(block) == lowest]
    # Within a block with a call the scheduler may put the chain after it,
    # so that block must lie below the chosen one. The chain may follow the
    # calls of the chosen block, which come before.
    calls = [i for i, block in enumerate(path[:-1]) if _calls(block)]
    if late_calls and _calls(late):
        calls.append(len(path) - 1)
    above = [tie for tie in ties if calls and tie < calls[-1]]
    return path[above[-1] if above else ties[-1]]


def _late_calls(
    operation: Operation,
    late: Block,
    placed: set[Operation],
    tree: DominatorTree[Block],
) -> bool:
    """Whether the calls of `late` may be the last before a use of
    `operation`. Not for a use by a chain operation in `late` that
    `_sink_before_calls()` already placed, which the chain stays with, nor
    for a use behind a call in a block between `late` and it, a call the
    chain overlaps with after those of `late`."""
    for result in operation.results:
        for use in result.uses:
            if isinstance(use, BlockEdgeOperand):
                # The edge's value is read after the calls of its source.
                block = use.owner.source
                if block is not late and _calls(block):
                    continue
            else:
                assert isinstance(use, OpOperand)
                block = use.owner.block
                if block is late and use.owner in placed:
                    continue
            if not tree.is_reachable(block):
                continue
            while block is not late:
                dominator = tree.immediate_dominator(block)
                assert dominator is not None
                block = dominator
                if block is not late and _calls(block):
                    break
            else:
                return True
    return False


def _calls(block: Block) -> bool:
    return any(operation.has_trait(IS_CALL) for operation in block.operations)


def _long_latency_chain(
    operation: Operation,
    long_latency: Callable[[Operation], bool],
    known: dict[Operation, bool],
    depth: int = 16,
) -> bool:
    """Whether `operation` is long-latency or computes from one, through
    at most `depth` operations."""
    result = known.get(operation)
    if result is not None:
        return result
    result = long_latency(operation)
    if not result and depth > 0:
        result = any(
            isinstance(operand.value.owner, Operation)
            and not isinstance(operand.value.type, StateType)
            and _long_latency_chain(operand.value.owner, long_latency, known, depth - 1)
            for operand in operation.operands
        )
    known[operation] = result
    return result


# Blocks the speculation checks of one placement may visit together. Beyond
# this, merges are priced by estimated frequencies alone.
SPECULATION_SEARCH_BUDGET = 1_000_000


def _speculates(
    merged: Block,
    separate: tuple[Block, Block],
    tree: DominatorTree[Block],
    budget: list[int],
) -> bool:
    """Whether a computation at `merged` can run on a path that reaches
    neither of the `separate` blocks before `merged` again or the function's
    end: whether merging would run it where neither computation runs, by
    whatever probabilities the branches have. False once `budget` is spent,
    leaving the merge to the frequency estimate.

    The separate blocks lie in the dominance region of `merged`, and a path
    that leaves the region can only come back through `merged`, so leaving
    it already decides."""
    seen = {merged, *separate}
    stack = [merged]
    while stack:
        block = stack.pop()
        successors = successor_blocks(block)
        if not successors:
            return True
        for successor in successors:
            if successor is merged or not tree.dominates(merged, successor):
                return True
            if successor in seen:
                continue
            budget[0] -= 1
            if budget[0] < 0:
                return False
            seen.add(successor)
            stack.append(successor)
    return False


@dataclass(slots=True)
class _SiblingDemands:
    """One class of unspillable demands in sibling blocks (doc/cse.md)."""

    early: Block
    parent: Block
    representatives: set[Operation] = field(default_factory=set)
    children: set[Block] = field(default_factory=set)
    maximum: float = 0.0

    def add(self, policy: _PlacementCSE, operation: Operation) -> bool:
        late = policy.blocks.get(operation)
        demand = policy.lates.get(operation)
        if (
            operation.block is not self.early
            or late is None
            or demand is None
            or demand[0] is not late
            or not demand[1]
            or policy.tree.immediate_dominator(late) is not self.parent
            or _is_constant(operation)
        ):
            return False
        cost = policy.frequencies.frequency(late)
        if not isfinite(cost):
            return False
        self.representatives.add(operation)
        self.children.add(late)
        self.maximum = max(self.maximum, cost)
        return True


@dataclass(slots=True)
class _PlacementCSE(CSEPolicy):
    """Price merges using a lazy preview of single-definition sinking.

    Predictions follow users to their eventual blocks, not their hoisted ones.
    A successful merge changes the placement of the survivor and potentially
    its operand definitions, so invalidate that part of the cached use graph.
    Target policies must preserve the combined live demands of the pair, as
    structural CSE and the target CMP/SUB policy do.
    """

    policy: CSEPolicy
    tree: DominatorTree[Block]
    frequencies: BlockFrequencyInfo[Block]
    registers: frozenset[Register]
    factor: float
    path_minimum: _DominatorPathMinimum
    parked: frozenset[Operation] = frozenset()
    loops: LoopInfo[Block] | None = field(default=None, repr=False)
    # Whether equal constants merge without the preview: `_sink()` chooses
    # their definitions for all their uses together (`_constant_sites()`),
    # which must not depend on how many definitions they came as.
    constants: bool = False
    blocks: dict[Operation, Block | None] = field(default_factory=dict, repr=False)
    # For each operation in `blocks` that sinks: the nearest common dominator
    # of its uses' blocks and whether a use needs an unspillable register.
    # Merging combines two of these instead of visiting every use again,
    # which made merging a constant with thousands of uses quadratic.
    lates: dict[Operation, tuple[Block, bool]] = field(default_factory=dict, repr=False)
    # Blocks `_speculates` may still visit, shared by all merges.
    search_budget: list[int] = field(
        default_factory=lambda: [SPECULATION_SEARCH_BUDGET], repr=False
    )
    # Which survivors `moved()` may offer to declined candidates again.
    reconsider: Callable[[Operation], bool] | None = None
    # Whether the last merge placed its survivor elsewhere than `existing`
    # was predicted to go (`moved()`).
    survivor_moved: bool = False
    siblings: _SiblingDemands | None = field(default=None, repr=False)

    def key(self, operation: Operation) -> Hashable | None:
        return self.policy.key(operation)

    def decline_all(self, candidates: list[Operation], new: Operation) -> bool:
        """Prove a frequency rejection for the entire list before any
        speculation search, target policy call or change to the survivor."""
        count = len(candidates)
        if count < 32:
            return False
        group = self.siblings
        if group is None or candidates[0] not in group.representatives:
            # Bound unsuccessful builds even when the list keeps growing.
            if count & (count - 1):
                return False
            first = self.blocks.get(candidates[0])
            if (
                first is None
                or (parent := self.tree.immediate_dominator(first)) is None
            ):
                return False
            group = _SiblingDemands(new.block, parent)
            for operation in candidates:
                if not group.add(self, operation):
                    return False
        # On a fallback the ordinary scan may replace or remove members.
        self.siblings = None
        if (
            count != len(group.representatives)
            or new.block is not group.early
            or _is_constant(new)
        ):
            return False
        # The first ordinary pair would make this prediction too.
        late = self._predict(new)
        if late is None or late in group.children:
            return False
        maximum = group.maximum
        if not group.add(self, new):
            return False
        frequency = self.frequencies.frequency
        bound = sum((maximum, frequency(late))) * self.factor * (1.0 + 1e-9)
        for block in (group.parent, group.early):
            cost = frequency(block)
            if not isfinite(cost) or not cost > bound:
                return False
        self.siblings = group
        return True

    def moved(self, survivor: Operation) -> bool:
        """Whether the last merge placed its survivor elsewhere than its
        `existing` operation would have gone, and `reconsider` accepts the
        survivor. Only then can merges declined with that operation succeed
        with the survivor (`cse_function()`)."""
        return (
            self.survivor_moved
            and self.reconsider is not None
            and self.reconsider(survivor)
        )

    def _demands(self, operation: Operation) -> tuple[list[Block], bool]:
        blocks: list[Block] = []
        unspillable = False
        for result in operation.results:
            for use in result.uses:
                if not self.tree.is_reachable(_use_block(use)):
                    continue
                if isinstance(use, BlockEdgeOperand):
                    block = use.owner.source
                else:
                    assert isinstance(use, OpOperand)
                    block = self.blocks[use.owner]
                if block is not None:
                    blocks.append(block)
                    unspillable |= _is_unspillable(result.type, self.registers)
        return blocks, unspillable

    def _predict(self, start: Operation) -> Block | None:
        # Iterative traversal also handles long computation chains without
        # depending on Python's recursion limit. Block arguments end the walk.
        stack = [(start, False)]
        while stack:
            operation, ready = stack.pop()
            if operation in self.blocks:
                continue
            if not self.tree.is_reachable(operation.block):
                self.blocks[operation] = None
            elif _is_pinned(operation, self.registers, self.parked):
                self.blocks[operation] = operation.block
            elif not ready:
                stack.append((operation, True))
                stack.extend((user, False) for user in _using_operations(operation))
            else:
                uses, unspillable = self._demands(operation)
                if uses:
                    late = _common_dominator(uses, self.tree)
                    self.lates[operation] = (late, unspillable)
                    self.blocks[operation] = self.path_minimum.sink_below(
                        operation.block, late, unspillable
                    )
                else:
                    self.blocks[operation] = None
        return self.blocks[start]

    def _invalidate(self, operations: list[Operation]) -> None:
        while operations:
            operation = operations.pop()
            if operation not in self.blocks:
                continue
            if self.siblings is not None and operation in self.siblings.representatives:
                self.siblings = None
            del self.blocks[operation]
            self.lates.pop(operation, None)
            # A cached movable definition has cached its users too, so reaching
            # an uncached operation ends this branch of invalidation.
            operations.extend(_defining_operations(operation))

    def _carries_past_reads(
        self, existing: Operation, new: Operation, merged_block: Block
    ) -> bool:
        """Whether merging into `merged_block` makes a loop-carried value
        overlap the block argument it replaces: the pair computes the next
        value of an argument it reads, `i + 1` passed back for `i`, and the
        argument is still read below `merged_block`. Separately, each
        computation sat after those reads on its own path, so the argument
        ended where its successor began and both could share a register; the
        merged one starts while the argument lives on, and the edge passing
        it back needs a copy on every iteration."""
        pair = (existing, new)
        carried: set[Value] = set()
        for operation in pair:
            for result in operation.results:
                for use in result.uses:
                    if isinstance(use, BlockEdgeOperand):
                        carried.add(use.owner.dest.arguments[use.number])
        for operand in existing.operands:
            argument = operand.value
            if argument not in carried:
                continue
            for use in argument.uses:
                if isinstance(use, BlockEdgeOperand):
                    block: Block | None = use.owner.source
                else:
                    assert isinstance(use, OpOperand)
                    if use.owner in pair:
                        continue
                    block = self._predict(use.owner)
                if (
                    block is not None
                    and block is not merged_block
                    and self.tree.dominates(merged_block, block)
                ):
                    return True
        return False

    def merge(self, existing: Operation, new: Operation) -> Operation | None:
        if self.constants and _is_constant(existing) and _is_constant(new):
            self.survivor_moved = False
            return self.policy.merge(existing, new)
        first, second = self._predict(existing), self._predict(new)
        if (
            first is not None
            and second is not None
            and self.loops is not None
            and self.policy.keep_apart(
                existing, new, (first, second), self.tree, self.loops
            )
        ):
            return None
        separate = sum(
            self.frequencies.frequency(block)
            for block in (first, second)
            if block is not None
        )
        if _is_pinned(existing, self.registers, self.parked) or _is_pinned(
            new, self.registers, self.parked
        ):
            merged_block: Block | None = existing.block
        else:
            demands = [
                self.lates[operation]
                for operation in (existing, new)
                if operation in self.lates
            ]
            if demands:
                late = demands[0][0]
                for block, _ in demands[1:]:
                    late = self.tree.nearest_common_dominator(late, block)
                merged_block = self.path_minimum.sink_below(
                    existing.block,
                    late,
                    any(unspillable for _, unspillable in demands),
                )
            else:
                merged_block = None
        merged = (
            0.0 if merged_block is None else self.frequencies.frequency(merged_block)
        )
        # Equality is profitable for size. A small relative tolerance avoids
        # rejecting it because branch probabilities were rounded differently.
        if merged > separate * self.factor * (1.0 + 1e-9):
            return None
        # Estimated probabilities make cold paths look likely: two assertion
        # failures of 0.6 each outweigh the entry. Without an allowance for
        # extra execution, the merged computation must not run on paths
        # where neither of the separate ones would. That needs looking only
        # when both separate blocks lie below the merged one: one at or
        # above it runs on every path through it.
        if (
            self.factor == 1.0
            and merged_block is not None
            and first is not None
            and second is not None
            and not self.tree.dominates(first, merged_block)
            and not self.tree.dominates(second, merged_block)
            and _speculates(
                merged_block, (first, second), self.tree, self.search_budget
            )
        ):
            return None
        if (
            self.factor == 1.0
            and merged_block is not None
            and first is not None
            and second is not None
            and not self.tree.dominates(first, merged_block)
            and not self.tree.dominates(second, merged_block)
            and self._carries_past_reads(existing, new, merged_block)
        ):
            return None
        # Save definitions before the policy removes either operation's inputs.
        definitions = list(_defining_operations(existing)) + list(
            _defining_operations(new)
        )
        survivor = self.policy.merge(existing, new)
        if survivor is not None:
            self._invalidate([existing, new, *definitions])
            self.survivor_moved = merged_block is not None and merged_block is not first
        return survivor


def _sink(
    tree: DominatorTree[Block],
    frequencies: BlockFrequencyInfo[Block],
    path_minimum: _DominatorPathMinimum,
    registers: frozenset[Register],
    demand_index: DemandPlacementIndex[Block] | None,
    budget: PlacementBudget,
    clone_properties: CloneProperties,
    split_constants: bool,
    parked: frozenset[Operation] = frozenset(),
    long_latency: Callable[[Operation], bool] | None = None,
    constant_cost: ConstantCost | None = None,
) -> None:
    """Move every operation down towards its uses, and out of loops.

    The lowest block an operation may be in is the nearest common dominator of
    its uses, and every block on the tree path from where it is now down to
    that one will do. It goes to the one that runs least often, and to the
    lowest of several that do. As late as possible would be the wrong aim by
    itself: it takes what a loop leaves unchanged into the loop. A constant
    gets a definition for each group of its uses that one definition above
    would not serve on every path, unless `constant_cost` says the copies on
    one path cost more (`_constant_sites()`).

    Where blocks tie, an operation that `long_latency` says is slow, or one
    computing from such an operation, does not sink past the last call
    before its use (`_sink_before_calls()`).

    An operation nothing uses is removed; whatever is not pinned has no effect
    but its results.
    """
    visited: set[Operation] = set()
    chains: dict[Operation, bool] = {}
    # Operations of long-latency chains, once placed.
    chain_placed: set[Operation] = set()
    site_budget = [SITE_SEARCH_BUDGET]
    for start_block in reversed(tree.preorder):
        for start in reversed(list(start_block.operations)):
            if start in visited:
                continue
            visited.add(start)
            # Users first, since where they end up is what counts.
            stack = [(start, _using_operations(start))]
            while stack:
                operation, users = stack[-1]
                user = next(users, None)
                if user is not None:
                    if user not in visited:
                        visited.add(user)
                        stack.append((user, _using_operations(user)))
                    continue
                stack.pop()
                if operation.block is INVALID_BLOCK:
                    continue
                if not tree.is_reachable(operation.block):
                    continue
                if _is_pinned(operation, registers, parked):
                    continue
                if not any(result.uses for result in operation.results):
                    if DEBUG:
                        print(f"Remove unused {_describe(operation)}")
                    invalidate_operation(operation)
                    continue
                use_blocks = _use_blocks(operation, tree)
                if not use_blocks:
                    continue
                early = operation.block
                late = _common_dominator(use_blocks, tree)
                unspillable = any(
                    result.uses and _is_unspillable(result.type, registers)
                    for result in operation.results
                )
                if (
                    long_latency is not None
                    and not unspillable
                    and _long_latency_chain(operation, long_latency, chains)
                ):
                    late_calls = _late_calls(operation, late, chain_placed, tree)
                    best = _sink_before_calls(
                        early, late, late_calls, tree, frequencies
                    )
                    chain_placed.add(operation)
                else:
                    best = path_minimum.sink_below(early, late, unspillable)
                if split_constants and not unspillable and _is_constant(operation):
                    price = constant_cost(operation) if constant_cost else 1
                    sites = _constant_sites(
                        operation, tree, path_minimum, site_budget, price
                    )
                    if len(sites) == 1:
                        best = sites[0][0]
                    elif sites:
                        copies = _copy_constant(operation, sites, clone_properties)
                        if copies is not None:
                            visited.update(copies)
                            continue
                if demand_index is not None:
                    copies = _place_demands(
                        operation,
                        use_blocks,
                        best,
                        tree,
                        frequencies,
                        demand_index,
                        budget,
                        clone_properties,
                    )
                    if copies is not None:
                        visited.update(copies)
                        continue
                if best is not early:
                    if DEBUG:
                        print(
                            f"Sink {_describe(operation)}: "
                            f"{get_value_name(early)} -> {get_value_name(best)}"
                        )
                    _move(operation, best)


type _Uses = list[Operand]
# What defining a constant costs, in instructions: None where the target
# does not say, which keeps every constant at one.
type ConstantCost = Callable[[Operation], int]

# How much less often than the definitions below it a block has to run to
# hold one definition for them: sums of estimated frequencies that describe
# the same paths differ by rounding.
_SITE_TOLERANCE = 1e-9

# Blocks the searches for a path without a definition may visit in one
# placement. Beyond this, the estimated frequencies decide alone.
SITE_SEARCH_BUDGET = 1_000_000


def _is_constant(operation: Operation) -> bool:
    """Whether `operation` computes its results from nothing, which the
    register allocator rematerializes wherever it would otherwise spill them,
    and whether copies of it may be made."""
    return (
        not operation.operands
        and not operation.has_trait(KEEP)
        and not operation.has_trait(DISTINCT)
        and not operation.has_trait(MI_CLOBBERS)
        and all(
            not result.uses or isinstance(result.type, RegisterClassResult)
            for result in operation.results
        )
    )


def _constant_sites(
    operation: Operation,
    tree: DominatorTree[Block],
    path_minimum: _DominatorPathMinimum,
    budget: list[int],
    price: int = 1,
) -> list[tuple[Block, _Uses]]:
    """The blocks to define constant `operation` in, each with the uses its
    definition serves, in preorder of the dominator tree; none if a use is
    unreachable.

    Below the block of `operation`, only the blocks on the dominator tree's
    paths to the uses matter. From the uses up, each either holds a
    definition for everything below it or leaves the definitions below where
    they are:

    - a block that uses the constant holds it;
    - a block with one path below it holds the definition if it runs less
      often, as any operation leaves a loop, and otherwise leaves it down;
    - a block where the paths to several definitions part holds one for all
      of them if it runs less often than they do together and no path from
      it avoids them all (`_avoidable()`): if every path needs the constant
      and some path would run two of the copies. A constant of `price`
      instructions is held there all the same where some path would run so
      many copies that they cost more than the definition and a register on
      the path that needs none (`_copies_outweigh()`).

    A definition then runs on no path that needs none, below the block where
    the paths part, whatever the branch probabilities: the rule CSE has for
    every other operation (`_speculates()`). `budget` bounds the searches.

    Only the blocks with uses and those where paths part are looked at one by
    one; `path_minimum` knows what matters on the paths between them.
    """
    early = operation.block
    own: dict[Block, _Uses] = {}
    for result in operation.results:
        for use in result.uses:
            block = _use_block(use)
            if not tree.is_reachable(block):
                return []
            own.setdefault(block, []).append(use)
    order, children = _joined_paths(early, own, tree)
    frequency = path_minimum.frequencies.frequency
    cost: dict[Block, float] = {}
    # The highest block with a definition on the path from each block up to
    # the next in `order`, itself included; none if its definitions are below.
    holder: dict[Block, Block | None] = {}
    for block, parent in reversed(order):
        below = children.get(block, [])
        copies = sum(cost[child] for child in below)
        held = block in own or (
            frequency(block) < copies * (1.0 - _SITE_TOLERANCE)
            and (
                len(below) == 1
                or _held_at_parting(block, children, holder, tree, budget, price)
            )
        )
        site = block if held else None
        total = frequency(block) if held else copies
        if parent is not None:
            higher, total = path_minimum.climb(block, parent, total)
            site = higher or site
        cost[block] = total
        holder[block] = site
    sites: list[tuple[Block, _Uses]] = []
    for block, _ in order:
        site = holder[block]
        # In preorder, what a site serves follows it directly.
        if sites and tree.dominates(sites[-1][0], block):
            sites[-1][1].extend(own.get(block, ()))
        elif site is not None:
            sites.append((site, list(own.get(block, ()))))
    return sites


def _joined_paths(
    top: Block, ends: Iterable[Block], tree: DominatorTree[Block]
) -> tuple[list[tuple[Block, Block | None]], dict[Block, list[Block]]]:
    """The dominator tree's paths from `top` down to `ends`, as a tree of
    `top`, the ends and the blocks where paths part: its blocks in preorder,
    each with the next one above, and their children, last in preorder
    first."""
    parents: dict[Block, Block | None] = {top: None}
    # The path down to the last end so far.
    path = [top]
    for block in sorted(ends, key=lambda end: tree.nodes[end].pre):
        if block is top:
            continue
        join = tree.nearest_common_dominator(path[-1], block)
        depth = tree.depth(join)
        below: Block | None = None
        while tree.depth(path[-1]) > depth:
            below = path.pop()
        if path[-1] is not join:
            assert below is not None
            parents[join] = path[-1]
            parents[below] = join
            path.append(join)
        parents[block] = join
        path.append(block)
    order = sorted(parents.items(), key=lambda item: tree.nodes[item[0]].pre)
    children: dict[Block, list[Block]] = {}
    for block, parent in reversed(order):
        if parent is not None:
            children.setdefault(parent, []).append(block)
    return order, children


def _sites_below(
    top: Block,
    children: dict[Block, list[Block]],
    holder: dict[Block, Block | None],
) -> list[Block]:
    """The highest blocks below `top` that hold a definition."""
    sites: list[Block] = []
    stack = list(children[top])
    while stack:
        block = stack.pop()
        site = holder[block]
        if site is not None:
            sites.append(site)
        else:
            stack.extend(children[block])
    return sites


# What holding a constant's register from a parting block on costs a path
# that needs none, in instructions: a copy or a recreation where the
# register is taken on the way.
_REGISTER_PRICE = 2


def _held_at_parting(
    block: Block,
    children: dict[Block, list[Block]],
    holder: dict[Block, Block | None],
    tree: DominatorTree[Block],
    budget: list[int],
    cost: int,
) -> bool:
    """Whether `block`, where paths to several definitions part and which
    runs less often than they do together, holds one definition for them."""
    sites = _sites_below(block, children, holder)
    if not _avoidable(block, sites, tree, budget):
        return True
    return _copies_outweigh(block, sites, tree, budget, cost)


def _copies_outweigh(
    top: Block,
    sites: list[Block],
    tree: DominatorTree[Block],
    budget: list[int],
    cost: int,
) -> bool:
    """Whether some path from `top` runs so many of the definitions at
    `sites` that all but one cost more than a definition at `top` costs the
    path that needs none: the definition and its register. This does not
    depend on branch probabilities: a switch whose cases fall through one
    into the next runs a constant of several instructions once per case
    left on one path, while its empty case pays one definition. False for
    a constant of one instruction, and once `budget` is spent."""
    if cost < 2:
        return False
    # (copies - 1) * cost >= cost + _REGISTER_PRICE
    need = 2 + (_REGISTER_PRICE + cost - 1) // cost
    return _most_on_a_path(top, frozenset(sites), tree, budget) >= need


def _most_on_a_path(
    top: Block,
    sites: frozenset[Block],
    tree: DominatorTree[Block],
    budget: list[int],
) -> int:
    """The most `sites` one path from `top` through its dominance region
    passes, loops left out; 0 once `budget` is spent, and 0 where a block
    of the region clobbers registers: across a call the one definition
    would hold a callee-saved register or be recreated after it, and the
    copies cost no more than that."""
    # Depth first, successors in their own order, to order the region
    # bottom up; an edge to a block still on the path closes a loop.
    if any(op.has_trait(MI_CLOBBERS) for op in top.operations):
        return 0
    order: list[Block] = []
    seen = {top}
    stack: list[tuple[Block, Iterator[Block]]] = [(top, iter(successor_blocks(top)))]
    while stack:
        block, successors = stack[-1]
        successor = next(successors, None)
        if successor is None:
            stack.pop()
            order.append(block)
            continue
        if successor in seen:
            continue
        if not tree.dominates(top, successor):
            continue
        budget[0] -= 1
        if budget[0] < 0:
            return 0
        if any(op.has_trait(MI_CLOBBERS) for op in successor.operations):
            return 0
        seen.add(successor)
        stack.append((successor, iter(successor_blocks(successor))))
    most: dict[Block, int] = {}
    for block in order:
        below = max(
            (
                most[successor]
                for successor in successor_blocks(block)
                if successor in most
            ),
            default=0,
        )
        most[block] = below + (block in sites)
    return most[top]


def _avoidable(
    top: Block, sites: list[Block], tree: DominatorTree[Block], budget: list[int]
) -> bool:
    """Whether a path from `top`, which dominates `sites`, reaches none of
    them before `top` again or the function's end: whether a definition at
    `top` would run where none of those at `sites` does. False once `budget`
    is spent.

    A path that leaves the dominance region of `top` can only come back
    through `top`, so leaving it already decides."""
    seen = {top, *sites}
    stack = [top]
    while stack:
        block = stack.pop()
        successors = successor_blocks(block)
        if not successors:
            return True
        for successor in successors:
            if successor is top or not tree.dominates(top, successor):
                return True
            if successor in seen:
                continue
            budget[0] -= 1
            if budget[0] < 0:
                return False
            seen.add(successor)
            stack.append(successor)
    return False


def _copy_constant(
    operation: Operation,
    sites: list[tuple[Block, _Uses]],
    clone_properties: CloneProperties,
) -> list[Operation] | None:
    """Move constant `operation` to the first of `sites`, several blocks
    with the uses to serve from each, and make a copy for each of the
    others; the copies, or None if the target declines to copy it.

    Copies need no block arguments, since each dominates its uses, and stay
    rematerializable for register allocation, which a join of copies would
    not.
    """
    properties_copies = [clone_properties(operation) for _ in sites[1:]]
    if any(properties is None for properties in properties_copies):
        return None
    if sites[0][0] is not operation.block:
        _move(operation, sites[0][0])
    copies: list[Operation] = []
    for (site, uses), properties in zip(sites[1:], properties_copies, strict=True):
        assert isinstance(properties, MIOperationProperties)
        clone = _clone(operation, site, properties)
        copies.append(clone)
        for use in uses:
            use.set(clone.results[use.value.number])
    if DEBUG:
        print(
            f"Split {_describe(operation)}: "
            + ", ".join(get_value_name(site) or "<unnamed>" for site, _ in sites)
        )
    return copies


def _clone(
    operation: Operation, block: Block, properties: MIOperationProperties
) -> Operation:
    """A copy of `operation` with `properties`, at the end of `block`."""
    properties.operand_constraints = []
    clone = Operation(name=operation.name, block=block, properties=properties)
    for operand, constraint in zip(
        operation.operands, operand_constraints(operation), strict=True
    ):
        assert constraint is not None
        add_mi_operand(clone, copy(constraint), operand.value)
    for result in operation.results:
        clone.add_result(copy(result.type))
    # Operation construction sets its block but does not insert it.
    block.operations.append(clone)
    _move(clone, block)
    return clone


def _place_demands(
    operation: Operation,
    demands: list[Block],
    baseline: Block,
    tree: DominatorTree[Block],
    frequencies: BlockFrequencyInfo[Block],
    index: DemandPlacementIndex[Block],
    budget: PlacementBudget,
    clone_properties: CloneProperties,
) -> list[Operation] | None:
    """Validate and cost a complete plan before mutating any IR.

    Movable computations with ordinary virtual-register results are eligible.
    Live fixed-register results, clobbers and KEEP operations remain with the
    baseline. An early definition inside a loop also uses the baseline: this
    implementation models a single function invocation, not iteration scopes.
    """
    if (
        budget.remaining <= 0
        or baseline in demands
        or index.component[operation.block] in index.cyclic
        or operation.has_trait(KEEP)
        or operation.has_trait(MI_CLOBBERS)
        or any(
            result.uses and not isinstance(result.type, RegisterClassResult)
            for result in operation.results
        )
    ):
        return None
    plan = index.plan(demands, budget)
    if plan is None:
        return None
    if any(not tree.dominates(operation.block, site) for site in plan.sites):
        return None
    old_cost = frequencies.frequency(baseline)
    new_cost = sum(frequencies.frequency(site) for site in plan.sites)
    # Strict benefit avoids duplicating work that already runs on every path,
    # and a tolerance makes that decision insensitive to floating-point noise.
    if not new_cost < old_cost * (1.0 - 1e-9):
        return None

    sites = set(plan.sites)
    # In plan order: SSA construction seals the blocks in turn.
    region = dict.fromkeys([*plan.covered, *plan.sites])
    # The index covers reachable edges only. Reject a region whose SSA reads
    # could escape through an unreachable predecessor with no definition.
    if any(
        edge.source not in region
        for block in plan.covered
        if block not in sites
        for edge in block.ins
    ):
        return None
    uses = [(result, list(result.uses)) for result in operation.results if result.uses]
    if any(
        _use_block(use) not in region for _, result_uses in uses for use in result_uses
    ):
        return None
    # Also bound materialization work. SSA simplification is separate from the
    # graph-query budget, but reserve for its region, inputs, results and uses.
    work = (
        sum(1 + len(block.ins) for block in region) * len(uses)
        + sum(len(result_uses) for _, result_uses in uses)
        + len(sites) * (1 + len(operation.operands) + len(operation.results))
    )
    if work > min(budget.remaining, budget.per_query):
        budget.remaining -= min(work, budget.remaining)
        return None
    budget.remaining -= work

    properties_copies = [clone_properties(operation) for _ in plan.sites]
    if any(properties is None for properties in properties_copies):
        return None

    construct = SSAConstruct()
    old_arguments = {block: len(block.arguments) for block in region}
    copies: list[Operation] = []
    for block, properties in zip(plan.sites, properties_copies, strict=True):
        assert isinstance(properties, MIOperationProperties)
        clone = _clone(operation, block, properties)
        copies.append(clone)
        values = ssa_values(construct, block)
        for variable, (result, _) in enumerate(uses):
            ssa_write(values, variable, clone.results[result.number])
    for block in region:
        ssa_seal_predecessors(ssa_values(construct, block))
    for variable, (result, result_uses) in enumerate(uses):
        assert isinstance(result.type, RegisterClassResult)
        for use in result_uses:
            block = _use_block(use)
            value = ssa_read(
                ssa_values(construct, block),
                variable,
                RegisterClassResult(result.type.register_class),
            )
            use.set(value)
    # SSA construction shares the supplied type while discovering arguments.
    # Register assignment later mutates each result type independently.
    for block, count in old_arguments.items():
        for argument in block.arguments[count:]:
            argument.type = copy(argument.type)
    if DEBUG:
        print(
            f"Demand place {_describe(operation)}: "
            + ", ".join(get_value_name(block) or "<unnamed>" for block in plan.sites)
        )
    invalidate_operation(operation)
    return copies


def _park_uncommitted(function: MIFunction) -> list[Operation]:
    """Move each uncommitted ARBITRARY with a reader to the start block, and
    pin it there: its reader may then move as if it read nothing, as it
    does (mir/arbitrary.py)."""
    entry = function.entry()
    parked: list[Operation] = []
    for block in function.blocks:
        for operation in list(block.operations):
            result = operation.results[0] if operation.results else None
            if (
                operation.name is ARBITRARY
                and result is not None
                and len(result.uses) == 1
                and is_arbitrary(result)
            ):
                parked.append(operation)
    for operation in parked:
        operation.block.operations.remove(operation)
        operation.block = entry
        entry.operations.insert(0, operation)
    return parked


def _unpark(parked: list[Operation]) -> None:
    """Move each parked ARBITRARY into the block of its reader, wherever
    placement put that, so that it stays uncommitted; one whose reader went
    goes as well. One that demand placement's copies of its reader all read
    stays in the start block, committed: the copies stand for one value."""
    for operation in parked:
        uses = operation.results[0].uses
        if not uses:
            invalidate_operation(operation)
        elif len(uses) == 1:
            _move(operation, _use_block(uses[0]))


def _restore_order(block: Block, original: list[Operation]) -> None:
    """Put what is in `block` as it was before back into the order it had.

    An operation that was hoisted and came back has been appended, and the
    scheduler goes by the order it finds where it has a choice. Placement
    should only show where it changed a block.
    """
    operations = block.operations
    arrived = set(operations).difference(original)
    terminators = [op for op in operations if op.has_trait(TERMINATOR)]
    stayed = [
        op for op in original if op.block is block and not op.has_trait(TERMINATOR)
    ]
    block.operations = stayed + [op for op in operations if op in arrived] + terminators
    assert len(block.operations) == len(operations)


# How often placement hoists and merges again after replacing equal block
# arguments.
_MERGE_ROUNDS = 4


def _may_merge_argument(exit_block: Block, argument: Value) -> bool:
    """Whether `argument` may be replaced by a value it always holds: not
    one of the function's results, which are the arguments of its exit, nor
    of a landing pad, which the unwinder enters, nor of a block entered by
    a second return (doc/returns_twice.md)."""
    block = argument.owner
    assert isinstance(block, Block)
    return (
        block is not exit_block
        and not is_landing_pad(block)
        and not is_abnormal_entry(block)
    )


def _placement_frequencies(
    function: MIFunction, am: AnalysisManager[MIFunction]
) -> BlockFrequencyInfo[Block]:
    frequencies = am.get_analysis(analyses.frequencies)
    dispatch = dispatch_block(function)
    if dispatch is not None:
        # Nothing is emitted for it, so it is never the place for code, as
        # rare as it is (doc/returns_twice.md).
        # Keep this local penalty out of other consumers' cached weights.
        frequencies = BlockFrequencyInfo(
            frequencies.branches, dict(frequencies.frequencies)
        )
        frequencies.frequencies[dispatch] = inf
    return frequencies


def sink_definitions(function: MIFunction, definitions: list[Operation]) -> None:
    """Sink operand-free definitions before selection pins them to the state.

    Use the same minimum-frequency dominator as ordinary placement. Visit
    in caller order. Starting from the defining block keeps local definitions
    inside their dominance region even if they occur in a landing pad.
    """
    if not definitions:
        return
    am = AnalysisManager(function)
    tree = am.get_analysis(analyses.dominators)
    paths = _DominatorPathMinimum(tree, _placement_frequencies(function, am))
    for operation in definitions:
        assert not operation.operands
        uses = _use_blocks(operation, tree)
        if uses:
            late = _common_dominator(uses, tree)
            best = paths.sink_below(operation.block, late, unspillable=False)
            if best is not operation.block:
                _move(operation, best)


def place_operations(
    function: MIFunction,
    unspillable_registers: frozenset[Register] = frozenset(),
    cse_policy: CSEPolicy | None = None,
    *,
    demand_placement: bool = False,
    cse_frequency_factor: float = 1.0,
    placement_budget: PlacementBudget | None = None,
    clone_properties: CloneProperties = clone_scalar_properties,
    reconsider: Callable[[Operation], bool] | None = None,
    split_constants: bool = True,
    merge_arguments: bool = False,
    long_latency: Callable[[Operation], bool] | None = None,
    constant_cost: ConstantCost | None = None,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    """Put every operation that is free to move into the block that suits it.

    Between the two steps is the moment for common subexpressions: operations
    of the same opcode, properties and operands have been hoisted into the same
    block, wherever they came from, so CSE finds them all. This is the only
    place CSE runs; `cse_policy` decides what is equal, see `ir_transform/cse.py`.
    CSE compares the predicted sunk frequency of the merged computation with
    the sum for the separate computations. `cse_frequency_factor` (finite,
    at least 1.0) permits that much extra execution to favor smaller code;
    without it, a merge must not run on paths that need neither computation.
    The default is single-definition sinking; `demand_placement=True` enables
    experimental splitting into copies on alternative paths.
    A caller may supply a shared `placement_budget` to cap additional work.
    `reconsider` says which operations CSE offers again to those it declined
    to merge with before, once a merge has moved them (doc/cse.md); without
    it, none. `split_constants=False` keeps a single definition of each
    constant too. `merge_arguments` replaces the block arguments that hold
    what another value holds once CSE has run, which is what makes most of
    them equal (mir/equal_arguments.py), and hoists and merges again what
    read them. `long_latency` says which operations take long enough that
    neither they nor what computes from them should sink past a call where
    frequencies tie; without it, every operation sinks to the latest tie.
    `constant_cost` says how many instructions a constant takes to define;
    without it, one each, and copies of a constant never outweigh its
    definition on a path that needs none (`_constant_sites()`).
    """
    if not isfinite(cse_frequency_factor) or cse_frequency_factor < 1.0:
        raise ValueError("cse_frequency_factor must be finite and at least 1.0")
    am = am or AnalysisManager(function)
    original = {block: list(block.operations) for block in function.blocks}
    # In function order: unparking appends to the readers' blocks.
    parked_order = _park_uncommitted(function)
    parked = frozenset(parked_order)
    tree = am.get_analysis(analyses.dominators)
    _hoist(function, tree, unspillable_registers, parked)
    loops = am.get_analysis(analyses.loops)
    frequencies = _placement_frequencies(function, am)
    path_minimum = _DominatorPathMinimum(tree, frequencies)
    policy = cse_policy if cse_policy is not None else StructuralCSE()
    rounds = 0
    while True:
        placement_cse = _PlacementCSE(
            policy,
            tree,
            frequencies,
            unspillable_registers,
            cse_frequency_factor,
            path_minimum,
            parked=parked,
            loops=loops,
            constants=split_constants,
            reconsider=reconsider,
        )
        cse_function(
            function,
            placement_cse,
            tree,
            placement_cse.moved if reconsider is not None else None,
            placement_cse.decline_all,
        )
        # Operations merged into one make the arguments they were passed
        # to equal, and an argument replaced by what it holds lets its
        # readers go further up and meet others: once more then, a few
        # times at most.
        if not merge_arguments or rounds == _MERGE_ROUNDS:
            break
        exit_block = function.exit()
        if not merge_equal_arguments(
            function,
            partial(_may_merge_argument, exit_block),
        ):
            break
        rounds += 1
        _hoist(function, tree, unspillable_registers, parked)
    index = (
        DemandPlacementIndex.build(loops, successor_blocks)
        if demand_placement
        else None
    )
    budget = placement_budget if placement_budget is not None else PlacementBudget()
    _sink(
        tree,
        frequencies,
        path_minimum,
        unspillable_registers,
        index,
        budget,
        clone_properties,
        split_constants,
        parked,
        long_latency,
        constant_cost,
    )
    _unpark(parked_order)
    for block, operations in original.items():
        _restore_order(block, operations)
