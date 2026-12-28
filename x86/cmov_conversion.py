"""Turn cmov groups in innermost loops into branches where that pays.

A port of LLVM's X86CmovConversion to SSA x86 MIR with block arguments; see
doc/x86_cmov_conversion.md for the algorithm and its differences. Run after
placement, whose CSE gives CMOVs of one comparison one EFLAGS value, and
before scheduling: a block's operations are ordered by their operands only.
Critical edges must be split already; the pass keeps them so.
`x86_convert_cmovs()` returns whether it changed anything.

A group is every CMOV of a block that reads one EFLAGS value, all with the
same condition or its negation, when nothing else reads those flags. The
group becomes a branch on that condition, through an empty block on either
side, to a new block whose arguments replace the CMOV results. Everything in
the block that depends on a CMOV result moves behind the branch, with the
terminator and the pure operations only they read, and state crossing the
split is joined first, as select diamonds do (isel/lower_selects.py).
Pure operations whose values only one side passes on move into that side.

A CMOV's select hints (`SelectHintProperties`) give the branch its
probabilities, and where they are the select's own weights, the decision
weighs the sides and the mispredictions by them. A group with a CMOV of an
`!unpredictable` select stays as it is.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field, fields
from typing import cast

from graph.dominance import DominatorTree
from graph.loops import Loop
from ir.ir import (
    TERMINATOR,
    Block,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
)
from ir.mutate import invalidate_operation, replace_uses_with, set_edge_source
from mir import analyses
from mir.arbitrary import is_arbitrary
from mir.jump_table import block_jump_table, set_block_jump_table
from mir.mifunction import (
    MIFunction,
    get_value_name,
    move_successor_probabilities,
    set_successor_probabilities,
    set_value_name,
)
from mir.mioperation import (
    FixedRegisterOperand,
    MIOperandSpec,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    new_mi_operation,
    operand_constraints,
)
from mir.mistate import StateType, join_states, type_state
from passes.analysis import AnalysisManager
from passes.run import managed_pass

from .cmov_memory_carry import memory_carries
from .gen.instructions import (
    I_JCC_1,
    I_JMP_1,
    I_CMOV16rr,
    I_CMOV32rr,
    I_CMOV64rr,
    I_MOV32rm,
    I_MOV64rm,
)
from .gen.registers import R_EFLAGS, X86SubReg
from .latency import MISPREDICTION_PENALTY, instruction_latency
from .operands import (
    CCODE,
    AddressProperties,
    ConditionProperties,
    add_reg_op,
    select_hints,
)
from .traits import MAY_LOAD

_CMOVS = (I_CMOV16rr, I_CMOV32rr, I_CMOV64rr)


def _operand_index(spec: MIOperandSpec) -> int:
    assert isinstance(spec, ReadRegister)
    return spec.operand_index


_FLAGS = _operand_index(I_CMOV64rr.OP_EFLAGS)
_FALSE = _operand_index(I_CMOV64rr.OP_src1)
_TRUE = _operand_index(I_CMOV64rr.OP_src2)
assert all(
    tuple(_operand_index(spec) for spec in (cmov.OP_EFLAGS, cmov.OP_src1, cmov.OP_src2))
    == (_FLAGS, _FALSE, _TRUE)
    for cmov in _CMOVS
)

# LLVM's x86-cmov-converter-threshold: the least gain, in cycles, over two
# iterations of the loop.
GAIN_CYCLE_THRESHOLD = 4
# Iterations of the loop whose critical path is estimated.
_ITERATIONS = 2
# What a load whose address a CMOV of the loop chose adds to the critical
# path while the CMOV stays: an L2 hit instead of an L1 one.
CHASED_LOAD_LATENCY = 9


def _condition(cmov: Operation) -> CCODE:
    condition = cast(ConditionProperties, cmov.properties).cond
    assert isinstance(condition, CCODE)
    return condition


def _negated(condition: CCODE) -> CCODE:
    return CCODE(condition.value ^ CCODE.NEGATED.value)


@dataclass(slots=True)
class _Group:
    block: Block = field(repr=False)
    flags: Value = field(repr=False)
    # In an order where a CMOV comes after the CMOVs of the group it reads.
    cmovs: list[Operation] = field(repr=False)
    # The share of executions in which the branch on the first member's
    # condition is taken, from the select's own `!prof` weights; None
    # without them.
    taken: float | None = None


def _block_order(operations: list[Operation]) -> list[Operation]:
    """`operations` with each after the ones of the list it reads."""
    members = set(operations)
    order: list[Operation] = []
    done: set[Operation] = set()
    for root in operations:
        if root in done:
            continue
        stack: list[tuple[Operation, bool]] = [(root, False)]
        while stack:
            operation, expanded = stack.pop()
            if expanded:
                order.append(operation)
                continue
            if operation in done:
                continue
            done.add(operation)
            stack.append((operation, True))
            for operand in operation.operands:
                value = operand.value
                if (
                    isinstance(value.owner, Operation)
                    and value.owner in members
                    and value.owner not in done
                ):
                    stack.append((value.owner, False))
    return order


def _reads_upper_bits(value: Value) -> bool:
    """Whether a use of 32-bit `value` reads the whole register, relying on
    the CMOV having zero-extended it."""
    for use in value.uses:
        if isinstance(use, BlockEdgeOperand):
            return True
        assert isinstance(use, OpOperand)
        constraint = operand_constraints(use.owner)[use.number]
        if (
            isinstance(constraint, (RegisterClassOperand, FixedRegisterOperand))
            and constraint.subregister_index is None
        ):
            return True
    return False


def _zero_extended(value: Value) -> bool:
    """Whether `value` was written as a 32-bit register, clearing the rest."""
    return (
        isinstance(value.owner, Operation)
        and isinstance(value.type, RegisterClassResult)
        and value.type.subregister_index is X86SubReg.sub_32bit
    )


def _unpredictable(cmov: Operation) -> bool:
    hints = select_hints(cmov.properties)
    return hints is not None and hints.unpredictable


def _group_supported(flags: Value, cmovs: list[Operation]) -> bool:
    if any(_unpredictable(cmov) for cmov in cmovs):
        # The source said the condition follows no pattern: a branch on it
        # would be mispredicted half the time (LLVM skips these too).
        return False
    first = _condition(cmovs[0])
    if any(_condition(cmov) not in (first, _negated(first)) for cmov in cmovs):
        return False
    members = set(cmovs)
    if any(
        not isinstance(use, OpOperand) or use.owner not in members for use in flags.uses
    ):
        # Other readers would keep the flags live across the new branch.
        return False
    for cmov in cmovs:
        if cmov.name is I_CMOV16rr:
            # The upper bits come from the tied first source; a branch would
            # take them from whichever source it picks.
            return False
        if (
            cmov.name is I_CMOV32rr
            and _reads_upper_bits(cmov.results[0])
            and not all(
                _zero_extended(cmov.operands[index].value) for index in (_FALSE, _TRUE)
            )
        ):
            # LLVM declines these too (SUBREG_TO_REG users).
            return False
    return True


def _collect_groups(blocks: list[Block]) -> list[_Group]:
    groups: list[_Group] = []
    for block in blocks:
        by_flags: dict[Value, list[Operation]] = {}
        for operation in block.operations:
            if operation.name in _CMOVS:
                flags = operation.operands[_FLAGS].value
                by_flags.setdefault(flags, []).append(operation)
        for flags, cmovs in by_flags.items():
            if _group_supported(flags, cmovs):
                group = _Group(block, flags, _block_order(cmovs))
                found = _group_probabilities(group)
                if found is not None and found[1]:
                    taken, not_taken = found[0]
                    group.taken = taken / (taken + not_taken)
                moved = _dependent_operations(group)
                if any(
                    cmov.operands[index].value.owner in moved
                    for cmov in cmovs
                    for index in (_FALSE, _TRUE)
                ):
                    # Direct CMOV chains resolve to the inputs on each side.
                    # An intervening operation instead needs the merged result,
                    # so its value cannot be passed into that same merge.
                    continue
                groups.append(group)
    return groups


def _optimized_cmov_depth(
    true_depth: int, false_depth: int, true_share: float | None = None
) -> int:
    """A converted CMOV's input depth: without a profile, one side predicted
    75% of the time, the other 25%, whichever way round gives more; with
    one, the sides weighed by how often each is taken (`true_share` for the
    second source, the one moved in)."""
    if true_share is not None:
        return math.ceil(true_share * true_depth + (1 - true_share) * false_depth)
    return max(
        -(-(true_depth * 3 + false_depth) // 4),
        -(-(false_depth * 3 + true_depth) // 4),
    )


def _true_share(group: _Group, cmov: Operation) -> float | None:
    """How often `cmov` of `group` moves in its second source, by the
    group's profile; None without one."""
    if group.taken is None:
        return None
    if _condition(cmov) is _condition(group.cmovs[0]):
        return group.taken
    return 1 - group.taken


def _misprediction_share(group: _Group) -> float:
    """The share of executions the branch is assumed mispredicted: a quarter
    without a profile, as LLVM assumes; with one, those that go the rarer
    way, what a predictor that only learned the bias would miss. A
    well-predicted branch costs less, a 50/50 one more."""
    if group.taken is None:
        return 0.25
    return min(group.taken, 1 - group.taken)


@dataclass(slots=True)
class _Depths:
    """Critical path depths, as is and with the candidate groups converted."""

    loop_blocks: set[Block] = field(repr=False)
    operations: dict[Operation, tuple[int, int]] = field(
        default_factory=dict, repr=False
    )
    arguments: dict[Value, tuple[int, int]] = field(default_factory=dict, repr=False)
    # The values that depend on a candidate CMOV's result, of this
    # iteration or the one before.
    chosen: set[Value] = field(default_factory=set, repr=False)

    def value(self, value: Value) -> tuple[int, int]:
        if isinstance(value.type, StateType):
            # Memory order is not a latency.
            return 0, 0
        if isinstance(value.owner, Operation):
            return self.operations.get(value.owner, (0, 0))
        if isinstance(value.owner, Block):
            return self.arguments.get(value, (0, 0))
        return 0, 0


def _loop_block_order(loop: Loop[Block]) -> list[Block] | None:
    """The loop's blocks in an order where every edge inside the loop goes
    forward, but those back to the header; None for an irreducible loop."""
    blocks = [member for member in loop.members if isinstance(member, Block)]
    header = blocks[0]
    members = set(blocks)
    pending = {
        block: sum(
            1 for edge in block.ins if edge.source in members and block is not header
        )
        for block in blocks
    }
    order: list[Block] = []
    ready = [header]
    while ready:
        block = ready.pop()
        order.append(block)
        for edge in block.outs:
            successor = edge.dest
            if successor in members and successor is not header:
                pending[successor] -= 1
                if pending[successor] == 0:
                    ready.append(successor)
    return order if len(order) == len(blocks) else None


def _address_operands(operation: Operation) -> list[int]:
    """The operand indices of `operation`'s memory addresses."""
    properties = operation.properties
    return [
        index
        for item in fields(properties)  # ty: ignore[invalid-argument-type]
        if isinstance(address := getattr(properties, item.name), AddressProperties)
        for index in address.operand_indices()
        if index >= 0
    ]


def _chases(operation: Operation, chosen: set[Value]) -> bool:
    """Whether `operation` loads from an address a CMOV chose."""
    return operation.has_trait(MAY_LOAD) and any(
        operation.operands[index].value in chosen
        for index in _address_operands(operation)
    )


def _compute_depths(
    order: list[Block],
    groups: list[_Group],
    chased_latency: int,
    carries: dict[Operation, Operation],
) -> tuple[list[_Depths], list[tuple[int, int]]]:
    """Depths of every operation over `_ITERATIONS` iterations: each
    iteration's header arguments arriving over a back edge see the previous
    iteration's values, and so do the loads of `carries` the store of the
    previous iteration they read (`memory_carries()`). Also returns the loop depth, as
    is and optimized, after each iteration. A load whose address a
    candidate CMOV chose adds `chased_latency` to the depth as is."""
    header = order[0]
    loop_blocks = set(order)
    cmovs = {cmov: group for group in groups for cmov in group.cmovs}
    per_iteration: list[_Depths] = []
    loop_depths: list[tuple[int, int]] = []
    previous: _Depths | None = None
    for _ in range(_ITERATIONS):
        depths = _Depths(loop_blocks)
        maximum = (0, 0)
        for block in order:
            for argument in block.arguments:
                if isinstance(argument.type, StateType):
                    continue
                depth, optimized = 0, 0
                for edge in block.ins:
                    if edge.source not in loop_blocks:
                        continue
                    incoming = edge.operands[argument.number].value
                    if block is header:
                        source = previous.value(incoming) if previous else (0, 0)
                        chosen = previous is not None and incoming in previous.chosen
                    else:
                        source = depths.value(incoming)
                        chosen = incoming in depths.chosen
                    depth = max(depth, source[0])
                    optimized = max(optimized, source[1])
                    if chosen:
                        depths.chosen.add(argument)
                depths.arguments[argument] = (depth, optimized)
            for operation in _block_order(list(block.operations)):
                depth, optimized = 0, 0
                for operand in operation.operands:
                    source = depths.value(operand.value)
                    depth = max(depth, source[0])
                    if operation not in cmovs:
                        optimized = max(optimized, source[1])
                store = carries.get(operation)
                if store is not None and previous is not None:
                    source = previous.operations.get(store, (0, 0))
                    depth = max(depth, source[0])
                    optimized = max(optimized, source[1])
                    if any(result in previous.chosen for result in store.results):
                        depths.chosen.update(operation.results)
                if operation in cmovs:
                    optimized = _optimized_cmov_depth(
                        depths.value(operation.operands[_TRUE].value)[1],
                        depths.value(operation.operands[_FALSE].value)[1],
                        _true_share(cmovs[operation], operation),
                    )
                latency = instruction_latency(operation)
                chased = chased_latency if _chases(operation, depths.chosen) else 0
                if operation in cmovs or any(
                    operand.value in depths.chosen
                    and not isinstance(operand.value.type, StateType)
                    for operand in operation.operands
                ):
                    depths.chosen.update(operation.results)
                depths.operations[operation] = (
                    depth + latency + chased,
                    optimized + latency,
                )
                maximum = (
                    max(maximum[0], depth + latency + chased),
                    max(maximum[1], optimized + latency),
                )
        per_iteration.append(depths)
        loop_depths.append(maximum)
        previous = depths
    return per_iteration, loop_depths


def _worth_converting_loop(loop_depths: list[tuple[int, int]]) -> bool:
    """LLVM's test where the critical path carries over from one iteration
    to the next: the gain over two iterations reaches the threshold, takes an
    eighth of the loop's depth and grows by half as much as the depth does.
    A loop whose gain stays the same from one iteration to the next is left
    alone, unlike in LLVM: its iterations do not wait for each other, so the
    processor overlaps them, and a shorter path inside one gains nothing to
    pay for the mispredictions with (doc/x86_cmov_conversion.md)."""
    (depth0, optimized0), (depth1, optimized1) = loop_depths
    diff0, diff1 = depth0 - optimized0, depth1 - optimized1
    if diff1 < GAIN_CYCLE_THRESHOLD or diff1 <= diff0:
        return False
    return (diff1 - diff0) * 2 >= depth1 - depth0 and diff1 * 8 >= depth1


def _feeds_load_address(cmov: Operation) -> bool:
    """A result only loaded from, as a tree search's next node: LLVM's guard
    against branches that follow an unpredictable data structure."""
    uses = cmov.results[0].uses
    return (
        len(uses) == 1
        and isinstance(uses[0], OpOperand)
        and uses[0].owner.name in (I_MOV64rm, I_MOV32rm)
    )


def _worth_converting_group(group: _Group, depths: _Depths) -> bool:
    """Each CMOV must gain what the branch's mispredictions cost, a quarter
    of the penalty without a profile: its condition must be that much
    deeper than the value a branch would wait for."""
    misses = _misprediction_share(group) * MISPREDICTION_PENALTY
    for cmov in group.cmovs:
        if _feeds_load_address(cmov):
            return False
        condition = depths.value(cmov.operands[_FLAGS].value)[0]
        value = _optimized_cmov_depth(
            depths.value(cmov.operands[_TRUE].value)[0],
            depths.value(cmov.operands[_FALSE].value)[0],
            _true_share(group, cmov),
        )
        if value > condition or condition - value < misses:
            return False
    return True


def _profitable_groups(
    loop: Loop[Block], groups: list[_Group], dominators: DominatorTree[Block]
) -> list[_Group]:
    order = _loop_block_order(loop)
    if order is None:
        return []
    carries = memory_carries(order, dominators)
    _, loop_depths = _compute_depths(order, groups, CHASED_LOAD_LATENCY, carries)
    if not _worth_converting_loop(loop_depths):
        return []
    # Whether a group pays for its mispredictions is judged on L1 latencies:
    # where the chase decided, the loop test has said so already, and a
    # comparison that goes either way at random should keep its CMOV.
    per_iteration, _ = _compute_depths(order, groups, 0, carries)
    return [
        group for group in groups if _worth_converting_group(group, per_iteration[-1])
    ]


def _still_convertible(group: _Group, split: set[Block]) -> bool:
    """Whether `group` can still be converted after earlier conversions:
    its CMOVs and their flags must be in one block that has not been split
    already. A later group of a split block would move the earlier branch
    behind its own and keep that branch's flags live across it. A group
    whose CMOVs depended on an earlier one moved behind that branch, with
    its flags if only they read them, and converts there."""
    block = group.cmovs[0].block
    flags = group.flags
    if (
        block in split
        or any(cmov.block is not block for cmov in group.cmovs)
        or not isinstance(flags.owner, Operation)
        or flags.owner.block is not block
    ):
        return False
    group.block = block
    return True


def _dependent_operations(group: _Group) -> set[Operation]:
    """The block's operations that read a CMOV result, directly or not, and
    its terminator: they move behind the branch."""
    block = group.block
    terminator = block.terminator()
    moved = {terminator}
    pending = list(group.cmovs)
    members = set(group.cmovs)
    while pending:
        operation = pending.pop()
        for result in operation.results:
            for use in result.uses:
                if not isinstance(use, OpOperand):
                    continue
                user = use.owner
                if user.block is block and user not in moved and user not in members:
                    moved.add(user)
                    pending.append(user)
    return moved


def _new_block(function: MIFunction, name: str, *, arguments: bool) -> Block:
    block = Block(parent=function)
    set_value_name(block, name)
    if arguments:
        block.add_argument(type_state)
    return block


def _sink_operands(block: Block, merge: Block, keep: set[Operation]) -> None:
    """Move pure operations that only the moved part reads behind the branch
    too, such as the comparison of the terminator: its flags would otherwise
    have to live across the new branch."""
    changed = True
    while changed:
        changed = False
        for operation in reversed(tuple(block.operations)):
            if (
                operation in keep
                or operation.has_trait(TERMINATOR)
                or not operation.results
                or any(
                    isinstance(value.type, StateType)
                    for value in (
                        *operation.results,
                        *(operand.value for operand in operation.operands),
                    )
                )
                or any(
                    isinstance(use, OpOperand) and use.owner.block is block
                    for result in operation.results
                    for use in result.uses
                )
                or any(
                    isinstance(use, BlockEdgeOperand) and use.owner.source is block
                    for result in operation.results
                    for use in result.uses
                )
                or not any(result.uses for result in operation.results)
            ):
                continue
            block.operations.remove(operation)
            operation.block = merge
            merge.operations.insert(0, operation)
            changed = True


def _sinkable(operation: Operation) -> bool:
    """Whether `operation` computes values only, with no terminator and no
    state, and reads no flags, which would have to live across the branch."""
    constraints = operand_constraints(operation)
    return (
        not operation.has_trait(TERMINATOR)
        and bool(operation.results)
        and not any(
            isinstance(value.type, StateType)
            for value in (
                *operation.results,
                *(operand.value for operand in operation.operands),
            )
        )
        and not any(
            isinstance(constraint, FixedRegisterOperand)
            and constraint.expected_register is R_EFLAGS
            for constraint in constraints
        )
    )


def _sink_into_side(block: Block, side: Block) -> None:
    """Move the pure operations of `block` that only `side` reads, for what
    it passes on, into `side`: the work of one way of the branch, such as
    the next bounds of a binary search, done only when it goes that way.
    LLVM's MachineSink moves them after the conversion."""
    changed = True
    while changed:
        changed = False
        for operation in reversed(tuple(block.operations)):
            uses = [use for result in operation.results for use in result.uses]
            if not uses or not _sinkable(operation):
                continue
            if not all(
                (isinstance(use, BlockEdgeOperand) and use.owner.source is side)
                or (isinstance(use, OpOperand) and use.owner.block is side)
                for use in uses
            ):
                continue
            block.operations.remove(operation)
            operation.block = side
            side.operations.insert(0, operation)
            changed = True


def _convert(function: MIFunction, group: _Group) -> None:
    block = group.block
    cmovs = group.cmovs
    condition = _condition(cmovs[0])
    moved = _dependent_operations(group)
    name = get_value_name(block) or "bb"
    # Placement split the critical edges already: both sides get a block.
    true_block = _new_block(function, f"{name}.cmov.true", arguments=False)
    false_block = _new_block(function, f"{name}.cmov.false", arguments=False)
    merge = _new_block(function, f"{name}.cmov.end", arguments=True)
    results: list[Value] = []
    for cmov in cmovs:
        constraint = cmov.results[0].type
        assert isinstance(constraint, RegisterClassResult)
        results.append(
            merge.add_argument(RegisterClassResult(constraint.register_class))
        )
    for operation in tuple(block.operations):
        if operation in moved:
            block.operations.remove(operation)
            operation.block = merge
            merge.operations.append(operation)
    move_successor_probabilities(block, merge)
    for edge in tuple(block.outs):
        set_edge_source(edge, merge)
    if (table := block_jump_table(block)) is not None:
        set_block_jump_table(block, None)
        set_block_jump_table(merge, table)
    _sink_operands(block, merge, set(cmovs))

    # State that crosses the split: what stays in the block happens before
    # the branch, so the moved part continues from all of it. A read of the
    # arbitrary state is ordered after nothing and stays so.
    boundary_uses = [
        operand
        for operand in [
            *(operand for operation in merge for operand in operation.operands),
            *(operand for edge in merge.outs for operand in edge.operands),
        ]
        if isinstance(operand.value.type, StateType)
        and not is_arbitrary(operand.value)
        and not (
            isinstance(operand.value.owner, Operation) and operand.value.owner in moved
        )
    ]
    state = join_states(
        block,
        (operand.value for operand in boundary_uses),
        fallback=block.arguments[0],
    )
    for use in boundary_uses:
        use.set(merge.arguments[0])

    # Taking the branch on `condition` picks what a CMOV on `condition`
    # moves in. A CMOV of the group reading another one's result reads that
    # one's input on the same side.
    taken: list[Value] = []
    fallthrough: list[Value] = []
    sides: dict[Value, tuple[Value, Value]] = {}
    for cmov in cmovs:
        true_value = cmov.operands[_TRUE].value
        false_value = cmov.operands[_FALSE].value
        if _condition(cmov) is not condition:
            true_value, false_value = false_value, true_value
        true_value = sides.get(true_value, (true_value, true_value))[0]
        false_value = sides.get(false_value, (false_value, false_value))[1]
        sides[cmov.results[0]] = (true_value, false_value)
        taken.append(true_value)
        fallthrough.append(false_value)

    branch = new_mi_operation(I_JCC_1, block, I_JCC_1.properties_type(cond=condition))
    add_reg_op(branch, I_JCC_1.OP_EFLAGS, group.flags)
    block.add_successor(true_block)
    block.add_successor(false_block)
    if (probabilities := _group_probabilities(group)) is not None:
        set_successor_probabilities(block, *probabilities)
    new_mi_operation(I_JMP_1, true_block)
    true_block.add_successor(merge, (state, *taken))
    new_mi_operation(I_JMP_1, false_block)
    false_block.add_successor(merge, (state, *fallthrough))

    for cmov, result in zip(cmovs, results, strict=True):
        replace_uses_with(cmov.results[0], result)
        name_of = function.value_names.pop(cmov.results[0], None)
        if name_of is not None:
            function.value_names[result] = name_of
            if cmov.results[0] in function.numbered_values:
                function.numbered_values.add(result)
            else:
                function.numbered_values.discard(result)
    for cmov in reversed(cmovs):
        invalidate_operation(cmov)
    _sink_into_side(block, true_block)
    _sink_into_side(block, false_block)
    position = function.blocks.index(block) + 1
    function.blocks[position:position] = [true_block, false_block, merge]


def _group_probabilities(group: _Group) -> tuple[tuple[int, ...], bool] | None:
    """The probabilities of the branch on the group's condition, taken
    first, from the select hints of its CMOVs: the first member with the
    select's own weights, else the first with an estimate; whether they are
    weights; None where no member has either."""
    condition = _condition(group.cmovs[0])
    found: tuple[tuple[int, ...], bool] | None = None
    for cmov in group.cmovs:
        hints = select_hints(cmov.properties)
        if hints is None or hints.probabilities is None:
            continue
        probabilities = hints.probabilities
        if _condition(cmov) is not condition:
            probabilities = probabilities[::-1]
        if hints.profiled:
            return probabilities, True
        if found is None:
            found = probabilities, False
    return found


def _dependence_order(groups: list[_Group]) -> list[_Group]:
    """`groups` with those of a block in the order of their operands: a
    group that reads another one's results comes after it, so the earlier
    one's branch moves it behind itself, where it converts in turn. The
    other way round, the earlier one would stay in the split block."""
    position: dict[Operation, int] = {}
    for block in {group.block: None for group in groups}:
        for index, operation in enumerate(_block_order(list(block.operations))):
            position[operation] = index
    return sorted(groups, key=lambda group: position[group.cmovs[0]])


def _innermost_loops(am: AnalysisManager[MIFunction]) -> list[Loop[Block]]:
    info = am.get_analysis(analyses.loops)
    loops: list[Loop[Block]] = []
    pending = [info.root]
    while pending:
        loop = pending.pop()
        inner = [member for member in loop.members if isinstance(member, Loop)]
        if loop.depth > 0 and not inner:
            loops.append(loop)
        pending.extend(inner)
    return loops


@managed_pass
def x86_convert_cmovs(
    function: MIFunction,
    enabled: bool = True,
    *,
    am: AnalysisManager[MIFunction] | None = None,
) -> bool:
    """Convert profitable CMOV groups of innermost loops into branches."""
    am = am or AnalysisManager(function)
    if not enabled:
        am.mark_all_analyses_preserved()
        return False
    candidates: list[tuple[Loop[Block], list[_Group]]] = []
    for loop in _innermost_loops(am):
        blocks = [member for member in loop.members if isinstance(member, Block)]
        groups = _collect_groups(blocks)
        if groups:
            candidates.append((loop, groups))
    # Decide everything before changing the CFG that loop info describes.
    chosen = [
        group
        for loop, groups in candidates
        for group in _profitable_groups(
            loop, groups, am.get_analysis(analyses.dominators)
        )
    ]
    split: set[Block] = set()
    for group in _dependence_order(chosen):
        if _still_convertible(group, split):
            split.add(group.block)
            _convert(function, group)
    if not split:
        analyses.preserve_flow(am)
    return bool(split)
