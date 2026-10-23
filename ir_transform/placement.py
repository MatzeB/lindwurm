"""
Code placement: decide which block each operation belongs in.

Instruction selection leaves an operation in the block of the LLVM instruction
it came from, and constants and addresses in the entry block. Where an
operation may go is a matter of the values it reads and of who reads its own,
though: anywhere on the path of the dominator tree from the deepest definition
among its operands down to the nearest common dominator of its uses. This is
the global code motion of Click's "Global Code Motion / Global Value
Numbering": hoist everything as far as it goes, then sink it to the best block
that is still above all uses. When enabled, bounded demand placement may instead
make copies on exclusive paths, when this reduces estimated execution count.

`schedule_function()` orders the operations within their blocks afterwards.
The reasons, what is pinned and what is left to do are in doc/placement.md.
"""

from __future__ import annotations

from collections.abc import Callable, Hashable, Iterator
from copy import copy
from dataclasses import dataclass, field, fields
from enum import Enum
from math import isfinite

from analysis.block_frequency import (
    BlockFrequencyInfo,
    compute_block_frequencies,
)
from graph.demand_placement import DemandPlacementIndex, PlacementBudget
from graph.dominance import DominatorTree, compute_dominator_tree
from graph.loops import compute_loopinfo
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
    predecessor_blocks,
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
from mir.arbitrary import is_arbitrary
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import MIFunction, get_value_name
from mir.mioperation import (
    MI_CLOBBERS,
    FixedRegisterResult,
    MIOperationProperties,
    RegisterClassResult,
    add_mi_operand,
    is_mi_operation,
    operand_constraints,
)
from mir.mistack import is_frame_ready
from mir.mistate import AntiDependencyType, StateType
from mir.register import Register
from mir.traits import UNSCHEDULED

DEBUG = False

type CloneProperties = Callable[[Operation], MIOperationProperties | None]


def clone_scalar_properties(operation: Operation) -> MIOperationProperties | None:
    """Copy scalar properties; targets supply a hook for richer properties.

    Returning None declines duplication. The hook must not mutate the original;
    the caller replaces operand_constraints with independent copies afterwards.
    """
    properties = operation.properties
    if not isinstance(properties, MIOperationProperties):
        return None
    if any(
        field.name != "operand_constraints"
        and not isinstance(
            getattr(properties, field.name), (int, float, str, bool, Enum, type(None))
        )
        for field in fields(properties)
    ):
        return None
    return copy(properties)


def _is_unspillable(value_type: object, registers: frozenset[Register]) -> bool:
    return isinstance(value_type, FixedRegisterResult) and any(
        register.register_units & value_type.register.register_units
        for register in registers
    )


def _is_pinned(operation: Operation, registers: frozenset[Register]) -> bool:
    """Whether `operation` has to stay in the block it is in.

    Anything that takes part in the state chain does: every block has a state
    argument of its own, which confines the operation to its block as it is,
    and what orders against memory, may trap or has an effect must not run on
    paths it was not on. A state operand of the ARBITRARY value orders
    nothing, and a state result nobody reads orders nothing either: a load
    from the constant pool has both and is free to move. Neither does the
    frame-ready state of FrameSetup, which holds in every block: the address
    of a stack slot moves as freely. An operation
    reading an unspillable register stays because that value cannot follow
    it across a block boundary; its definition is brought to it instead, see
    _sink(). An UNSCHEDULED operation has no position to move: ARBITRARY,
    which is never live, stays in the start block.
    """
    if (
        not is_mi_operation(operation)
        or operation.has_trait(TERMINATOR)
        or operation.has_trait(UNSCHEDULED)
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
                if _is_pinned(operation, registers):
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


def _sink_block(
    early: Block,
    uses: list[Block],
    unspillable: bool,
    tree: DominatorTree[Block],
    frequencies: BlockFrequencyInfo[Block],
) -> Block:
    """Choose the least frequent legal block, preferring the latest on a tie."""
    return _sink_below(
        early, _common_dominator(uses, tree), unspillable, tree, frequencies
    )


def _common_dominator(uses: list[Block], tree: DominatorTree[Block]) -> Block:
    late = uses[0]
    for block in uses[1:]:
        late = tree.nearest_common_dominator(late, block)
    return late


def _sink_below(
    early: Block,
    late: Block,
    unspillable: bool,
    tree: DominatorTree[Block],
    frequencies: BlockFrequencyInfo[Block],
) -> Block:
    """The least frequent block from `early` down to `late`, which it
    dominates, preferring the latest on a tie."""
    assert tree.dominates(early, late)
    best = late
    # Unspillable results stay with their pinned users. Multiple user blocks
    # require scheduler repair rather than hoisting to a cheaper ancestor.
    if not unspillable:
        block = late
        while block is not early:
            dominator = tree.immediate_dominator(block)
            assert dominator is not None
            block = dominator
            if frequencies.frequency(block) < frequencies.frequency(best):
                best = block
    return best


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
class _PlacementCSE:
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

    def key(self, operation: Operation) -> Hashable | None:
        return self.policy.key(operation)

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
            elif _is_pinned(operation, self.registers):
                self.blocks[operation] = operation.block
            elif not ready:
                stack.append((operation, True))
                stack.extend((user, False) for user in _using_operations(operation))
            else:
                uses, unspillable = self._demands(operation)
                if uses:
                    late = _common_dominator(uses, self.tree)
                    self.lates[operation] = (late, unspillable)
                    self.blocks[operation] = _sink_below(
                        operation.block, late, unspillable, self.tree, self.frequencies
                    )
                else:
                    self.blocks[operation] = None
        return self.blocks[start]

    def _invalidate(self, operations: list[Operation]) -> None:
        while operations:
            operation = operations.pop()
            if operation not in self.blocks:
                continue
            del self.blocks[operation]
            self.lates.pop(operation, None)
            # A cached movable definition has cached its users too, so reaching
            # an uncached operation ends this branch of invalidation.
            operations.extend(_defining_operations(operation))

    def merge(self, existing: Operation, new: Operation) -> Operation | None:
        first, second = self._predict(existing), self._predict(new)
        separate = sum(
            self.frequencies.frequency(block)
            for block in (first, second)
            if block is not None
        )
        if _is_pinned(existing, self.registers) or _is_pinned(new, self.registers):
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
                merged_block = _sink_below(
                    existing.block,
                    late,
                    any(unspillable for _, unspillable in demands),
                    self.tree,
                    self.frequencies,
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
    registers: frozenset[Register],
    demand_index: DemandPlacementIndex[Block] | None,
    budget: PlacementBudget,
    clone_properties: CloneProperties,
) -> None:
    """Move every operation down towards its uses, and out of loops.

    The lowest block an operation may be in is the nearest common dominator of
    its uses, and every block on the tree path from where it is now down to
    that one will do. It goes to the one that runs least often, and to the
    lowest of several that do. As late as possible would be the wrong aim by
    itself: it takes what a loop leaves unchanged into the loop.

    An operation nothing uses is removed; whatever is not pinned has no effect
    but its results.
    """
    visited: set[Operation] = set()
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
                if _is_pinned(operation, registers):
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
                best = _sink_block(
                    early,
                    use_blocks,
                    any(
                        result.uses and _is_unspillable(result.type, registers)
                        for result in operation.results
                    ),
                    tree,
                    frequencies,
                )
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
    region = set(plan.covered) | sites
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
    it, none.
    """
    if not isfinite(cse_frequency_factor) or cse_frequency_factor < 1.0:
        raise ValueError("cse_frequency_factor must be finite and at least 1.0")
    entry = function.entry()
    original = {block: list(block.operations) for block in function.blocks}
    tree = compute_dominator_tree(entry, predecessor_blocks, successor_blocks)
    _hoist(function, tree, unspillable_registers)
    loops = compute_loopinfo(entry, predecessor_blocks, successor_blocks)
    probabilities = mir_branch_probabilities(loops)
    frequencies = compute_block_frequencies(loops, probabilities)
    placement_cse = _PlacementCSE(
        cse_policy if cse_policy is not None else StructuralCSE(),
        tree,
        frequencies,
        unspillable_registers,
        cse_frequency_factor,
        reconsider=reconsider,
    )
    cse_function(
        function,
        placement_cse,
        tree,
        placement_cse.moved if reconsider is not None else None,
    )
    index = (
        DemandPlacementIndex.build(loops, successor_blocks)
        if demand_placement
        else None
    )
    budget = placement_budget if placement_budget is not None else PlacementBudget()
    _sink(tree, frequencies, unspillable_registers, index, budget, clone_properties)
    for block, operations in original.items():
        _restore_order(block, operations)
