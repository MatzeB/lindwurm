"""Expose conditional pure computations in unscheduled generic MIR.

Target policy selects profitable exclusive arm slices. Splitting follows SSA
users and the effects ordered with neither the select nor its users,
forwards the state dependencies crossing the split, but not reads of the
arbitrary state, which order nothing, and retains outgoing edges (including
loop backedges) on the merge.

A select whose own `!prof` weights make one side all but certain becomes a
branch whatever its arms compute, as CodeGenPrepare makes one
(`isFormingBranchFromSelectProfitable()`): a predicted branch takes the
selected value off the path of the condition and of the other arm, which
a conditional move keeps waiting for both.

Where the policy asks for it (`load_arms`), a select whose arm is a load
that only it reads becomes a branch too, the load moved into that arm, as
LLVM's X86CmovConverter does with every CMOV that folded a load: the move
would wait for the load on both paths, and the load runs on paths that do
not need its value. The load must be neither volatile nor atomic, and
nothing in front of the branch may be ordered after it. A select that
reads or feeds another select keeps its move: a chain of them, such as a
scalarized reduction, would become a branch per lane.

Where the policy accepts them (`siblings`), the block's other selects on
the same condition go along with a diamond as further arguments of its
merge (`_siblings()`): the branch has resolved their condition already.

Run before ABI materialization and scalar operation legalization.
"""

from __future__ import annotations

from collections import deque
from collections.abc import Callable, Iterable
from dataclasses import dataclass, field

from ir.ir import Block, BlockEdgeOperand, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with, set_edge_source
from isel.generic_build import build, build_value
from isel.generic_ops import BranchProperties
from isel.rewrite_utils import move_operation
from llvm_ir.types import IntegerType, VectorType, typ_i1
from mir.arbitrary import is_arbitrary
from mir.definition_order import sort_into_definition_order
from mir.jump_table import block_jump_table, set_block_jump_table
from mir.mifunction import (
    MIFunction,
    has_no_edge_hoist,
    move_successor_probabilities,
    set_no_edge_hoist,
    set_successor_probabilities,
    set_value_name,
)
from mir.mioperation import MIOperationProperties
from mir.mistate import (
    STATE_JOIN,
    StateType,
    join_states,
    state_operand,
    state_result,
    type_state,
)
from mir.traits import NO_CODE, UNSCHEDULED

from . import generic_ops as ops
from . import matchers as g
from .unread_loads import unordered_load

_SINKABLE = frozenset(
    (
        ops.I_FAdd,
        ops.I_FSub,
        ops.I_FMul,
        ops.I_FDiv,
        ops.I_FNeg,
        ops.I_FPExt,
        ops.I_FPTrunc,
        ops.I_Add,
        ops.I_Sub,
        ops.I_Mul,
        ops.I_And,
        ops.I_Or,
        ops.I_Xor,
        ops.I_Shl,
        ops.I_LShr,
        ops.I_AShr,
        ops.I_SExt,
        ops.I_ZExt,
        ops.I_Trunc,
        ops.I_BitCast,
    )
)


@dataclass(slots=True, frozen=True)
class SelectLoweringPolicy:
    profitable: Callable[
        [Operation, tuple[Operation, ...], tuple[Operation, ...]], bool
    ]
    max_diamonds: int = 32
    max_slice_size: int = 32
    # The share of its profile's weights, in percent, that one side of a
    # select has to exceed for a branch, LLVM's
    # `-predictable-branch-threshold`; None keeps profiled selects.
    predictable_percent: int | None = None
    max_predictable: int = 256
    # Whether a select whose arm is a load only it reads becomes a branch
    # with the load in that arm.
    load_arms: bool = False
    # Which other selects of the block on the same condition a diamond
    # takes along as arguments of its merge (`_siblings()`); None for none.
    siblings: Callable[[Operation], bool] | None = None


@dataclass(slots=True)
class Context:
    function: MIFunction = field(repr=False)
    names: set[str]


def _new_block(ctx: Context, suffix: str) -> Block:
    stem = f"select.{suffix}"
    name = stem
    index = 0
    while name in ctx.names:
        index += 1
        name = f"{stem}.{index}"
    ctx.names.add(name)
    block = Block(parent=ctx.function)
    set_value_name(block, name)
    block.add_argument(type_state)
    return block


def _slice(select: Operation, arm: int, limit: int) -> tuple[Operation, ...]:
    selected: set[Operation] = set()
    result: list[Operation] = []
    pending = deque([select.operands[arm].value])
    while pending and len(result) < limit:
        value = pending.popleft()
        if not isinstance(value.owner, Operation):
            continue
        operation = value.owner
        if operation in selected or operation.block is not select.block:
            continue
        if operation.name not in _SINKABLE or len(operation.results) != 1:
            continue
        if any(
            not isinstance(use, OpOperand)
            or (
                use.owner not in selected
                and not (use.owner is select and use.number == arm)
            )
            for use in value.uses
        ):
            continue
        selected.add(operation)
        result.append(operation)
        pending.extend(operand.value for operand in operation.operands)
    return tuple(reversed(result))


def _read_in_block(roots: Iterable[Operation], block: Block) -> set[Operation]:
    """The operations of `block` that `roots` read, directly or through
    others of the block, states included."""
    read: set[Operation] = set()
    work = list(roots)
    while work:
        operation = work.pop()
        for operand in operation.operands:
            definition = operand.value.owner
            if (
                isinstance(definition, Operation)
                and definition.block is block
                and definition not in read
            ):
                read.add(definition)
                work.append(definition)
    return read


def _add_readers(selected: set[Operation], roots: Iterable[Operation]) -> None:
    """Add to `selected` what reads `roots` in their block, directly or
    through others of it."""
    pending = list(roots)
    while pending:
        operation = pending.pop()
        for result in operation.results:
            for use in result.uses:
                if (
                    isinstance(use, OpOperand)
                    and use.owner.block is operation.block
                    and use.owner not in selected
                ):
                    selected.add(use.owner)
                    pending.append(use.owner)


def _dependent_operations(
    select: Operation, siblings: tuple[Operation, ...] = ()
) -> set[Operation]:
    """What goes behind the merge: the readers of the select, and the
    effects of its block that are ordered with neither side.

    What the select reads stays in front of the branch, states included,
    and so does what its readers are ordered behind: a call in front of a
    store of the selected value. An effect that neither the select nor its
    readers wait for, such as an independent load, must still execute on
    both paths but need not remain in the diamond prefix, where it can
    extend its result's lifetime and split the comparison/branch pair. The
    lists say nothing about which side such an effect stood on.
    """
    block = select.block
    roots = (select, *siblings)
    required = _read_in_block(roots, block)
    readers: set[Operation] = set()
    _add_readers(readers, roots)
    awaited = _read_in_block(readers, block)
    terminator = block.terminator()
    effects = [
        operation
        for operation in block.operations
        if operation is not select
        and operation is not terminator
        and operation not in required
        and operation not in readers
        and operation not in awaited
        and not operation.has_trait(NO_CODE)
        and not operation.has_trait(UNSCHEDULED)
        and any(
            isinstance(value.type, StateType)
            for value in (
                *operation.results,
                *(operand.value for operand in operation.operands),
            )
        )
    ]
    selected = {terminator, *readers, *effects}
    _add_readers(selected, effects)
    selected.difference_update(roots)
    return selected


def _in_select_chain(select: Operation) -> bool:
    """Whether `select` reads or feeds another select, as one lane of a
    scalarized reduction does: a branch per lane would mispredict where the
    moves only wait."""
    return any(
        g.matches(operand.value, ops.I_Select) for operand in select.operands[1:]
    ) or any(
        isinstance(use, OpOperand) and use.owner.name is ops.I_Select
        for use in select.results[0].uses
    )


def _siblings(
    select: Operation,
    slices: tuple[tuple[Operation, ...], ...],
    accept: Callable[[Operation], bool] | None,
    load_arms: bool = False,
) -> tuple[Operation, ...]:
    """The other selects of `select`'s block on the same condition that its
    diamond can take along as merge arguments. Their arm values stay in
    front of the branch, as what the slices compute has no other reader,
    and no select may read another, directly or through operations of the
    block. With `load_arms`, a select with an arm that is a load only it
    reads stays for a branch of its own, which moves the load into its arm:
    taken along, the load would run in front of the branch on every path."""
    if accept is None:
        return ()
    block = select.block
    condition = select.operands[0].value
    found: list[Operation] = []
    for operation in block.operations:
        if (
            operation is select
            or operation.name is not ops.I_Select
            or operation.operands[0].value is not condition
            or not operation.results[0].uses
            or operation.props(ops.SelectProperties).unpredictable
            or isinstance(g.value_type(operation.results[0]), VectorType)
            or _in_select_chain(operation)
            or not accept(operation)
            or (
                load_arms
                and any(_arm_load(operation, arm) is not None for arm in (1, 2))
            )
        ):
            continue
        found.append(operation)
    if not found:
        return ()
    # No select reads another, nor what the slices compute from it.
    roots = (select, *found)
    read = _read_in_block(roots, block)
    for instructions in slices:
        read |= _read_in_block(instructions, block)
    return tuple(
        sibling
        for sibling in found
        if sibling not in read and select not in _read_in_block((sibling,), block)
    )


def _arm_load(select: Operation, arm: int) -> Operation | None:
    """The load that `select`'s `arm` is, if only the select reads it, in
    the select's block, and it is neither volatile nor atomic."""
    value = select.operands[arm].value
    load = value.owner
    if (
        not isinstance(load, Operation)
        or load.block is not select.block
        or not unordered_load(load)
        or len(value.uses) != 1
    ):
        return None
    return load


def _goes_into_arm(load: Operation, moved: set[Operation]) -> bool:
    """Whether the state of `load` is passed on only to what goes behind the
    merge (`moved`), directly, through state joins of the block or over its
    edges."""
    block = load.block
    pending = [state_result(load)]
    while pending:
        for use in pending.pop().uses:
            if isinstance(use, BlockEdgeOperand):
                if use.owner.source is not block:
                    return False
                continue
            assert isinstance(use, OpOperand)
            user = use.owner
            if user.block is block and user.name is STATE_JOIN:
                pending.append(user.results[0])
            elif user not in moved:
                return False
    return True


def _predictable(select: Operation, percent: int | None) -> int | None:
    """The arm a profile all but never takes, 1 or 2, where the select's
    own weights give the other one more than `percent` of them."""
    properties = select.props(ops.SelectProperties)
    probabilities = properties.probabilities
    if percent is None or not properties.profiled or probabilities is None:
        return None
    total = sum(probabilities)
    if max(probabilities) * 100 <= percent * total:
        return None
    return 1 if probabilities[0] < probabilities[1] else 2


def _lower(
    ctx: Context,
    select: Operation,
    slices: tuple[tuple[Operation, ...], ...],
    moved: set[Operation],
    rare: int | None = None,
    loads: tuple[Operation, ...] = (),
    siblings: tuple[Operation, ...] = (),
) -> None:
    """Make the diamond of `select`, an arm for each nonempty slice. With
    two empty ones the arm `rare` gets an empty block, so that the two
    edges do not join the same blocks. `moved` goes behind the merge
    (`_dependent_operations()`). `loads` are loads of the slices
    (`_load_arms()`): each reads its arm's state and passes on its own.
    `siblings` become further arguments of the merge (`_siblings()`)."""
    block = select.block
    for load in loads:
        # Only the arm runs it: in front of the branch, and behind the merge
        # on the other path, nothing waits for it.
        replace_uses_with(state_result(load), state_operand(load).value)
    merge = _new_block(ctx, "end")
    result = merge.add_argument(select.results[0].type)
    sibling_results = [
        merge.add_argument(sibling.results[0].type) for sibling in siblings
    ]
    # All at once: taking one after the other out of a long list searches it
    # for each. The terminator stays last.
    merge.operations[:] = [op for op in block.operations if op in moved]
    block.operations[:] = [op for op in block.operations if op not in moved]
    for operation in merge.operations:
        operation.block = merge
    move_successor_probabilities(block, merge)
    for edge in tuple(block.outs):
        set_edge_source(edge, merge)
    if (table := block_jump_table(block)) is not None:
        set_block_jump_table(block, None)
        set_block_jump_table(merge, table)
    # Consolidate state crossing the split. All remaining prefix effects stay
    # unconditional, and every suffix effect depends on the chosen arm's state.
    # What reads the arbitrary state is ordered after nothing and stays so:
    # a division by a constant writes no state, so must read no real one.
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
        block, (operand.value for operand in boundary_uses), fallback=block.arguments[0]
    )
    for use in boundary_uses:
        use.set(merge.arguments[0])
    condition, true_value, false_value = g.data_inputs(select)
    destinations: list[Block] = []
    arms: list[Block] = []
    empty = not slices[0] and not slices[1]
    for number, suffix, instructions, value in zip(
        (1, 2), ("true", "false"), slices, (true_value, false_value), strict=True
    ):
        if not instructions and not (empty and number == rare):
            destinations.append(merge)
            continue
        arm = _new_block(ctx, suffix)
        if instructions:
            # What the arm computes stays conditional; the copies of an
            # empty one may go in front of the branch where that pays.
            set_no_edge_hoist(arm)
        arms.append(arm)
        destinations.append(arm)
        for instruction in instructions:
            move_operation(instruction, arm)
        build(arm, ops.I_Br, (), BranchProperties())
        arm_state = arm.arguments[0]
        for load in loads:
            if load.block is arm:
                # After everything in front of the branch, which it was
                # either ordered after or independent of.
                state_operand(load).set(arm_state)
                arm_state = state_result(load)
        arm.add_successor(
            merge,
            (
                arm_state,
                value,
                *(sibling.operands[number].value for sibling in siblings),
            ),
        )
    if not g.matches(condition, ops.I_Freeze):
        condition = build_value(
            block,
            ops.I_Freeze,
            typ_i1,
            (condition,),
            MIOperationProperties(),
        )
    build(block, ops.I_Br, (condition,), BranchProperties())
    for number, destination, value in zip(
        (1, 2), destinations, (true_value, false_value), strict=True
    ):
        block.add_successor(
            destination,
            (
                state,
                value,
                *(sibling.operands[number].value for sibling in siblings),
            )
            if destination is merge
            else (state,),
        )
    # What llvm2mir found for a branch on the select's condition.
    probabilities = g.select_probabilities(select)
    set_successor_probabilities(
        block,
        probabilities,
        probabilities is not None and select.props(ops.SelectProperties).profiled,
    )
    replace_uses_with(select.results[0], result)
    _carry_name(ctx, select.results[0], result)
    invalidate_operation(select)
    for sibling, sibling_result in zip(siblings, sibling_results, strict=True):
        replace_uses_with(sibling.results[0], sibling_result)
        _carry_name(ctx, sibling.results[0], sibling_result)
        invalidate_operation(sibling)
    position = ctx.function.blocks.index(block) + 1
    ctx.function.blocks[position:position] = [*arms, merge]


def _carry_name(ctx: Context, old: Value, new: Value) -> None:
    name = ctx.function.value_names.pop(old, None)
    if name is not None:
        ctx.function.value_names[new] = name
        if old in ctx.function.numbered_values:
            ctx.function.numbered_values.add(new)
        else:
            ctx.function.numbered_values.discard(new)


def _load_arms(
    select: Operation,
) -> tuple[tuple[Operation | None, ...], set[Operation]] | None:
    """For each arm of `select` the load that can go into it, or None, and
    what then goes behind the merge; None where neither arm is such a load.
    Finding what moves reads the whole block, so it is left to the selects
    that have a load to move."""
    loads = [_arm_load(select, arm) for arm in (1, 2)]
    if not any(loads) or _in_select_chain(select):
        return None
    moved = _dependent_operations(select)
    loads = [
        load if load is not None and _goes_into_arm(load, moved) else None
        for load in loads
    ]
    return (tuple(loads), moved) if any(loads) else None


def lower_selects(function: MIFunction, policy: SelectLoweringPolicy) -> bool:
    """Make bounded, profitable diamonds while retaining SSA and explicit state."""
    if policy.max_diamonds <= 0 or policy.max_slice_size <= 0:
        return False
    joins = {
        edge.dest
        for block in function
        if has_no_edge_hoist(block)
        for edge in block.outs
    }
    remaining = max(policy.max_diamonds - len(joins), 0)
    predictable = (
        policy.max_predictable if policy.predictable_percent or policy.load_arms else 0
    )
    if remaining <= 0 and predictable <= 0:
        return False
    if not any(op.name is ops.I_Select for block in function for op in block):
        return False
    # The selects are taken while the budget lasts, and what stands behind
    # one goes behind its diamond: both follow the definition order.
    sort_into_definition_order(function.blocks)
    ctx = Context(function, set(function.value_names.values()))
    changed = False
    candidates = [op for block in function for op in block if op.name is ops.I_Select]
    taken: set[Operation] = set()
    for select in candidates:
        if not remaining and not predictable:
            break
        if select in taken:
            continue
        assert len(select.operands) == 3 and len(select.results) == 1
        condition, true_value, false_value = g.data_inputs(select)
        if (
            not select.results[0].uses
            or g.value_type(condition) != IntegerType(1)
            or g.matches(
                condition,
                ops.I_Constant,
                ops.I_IConst,
                ops.I_UndefValue,
                ops.I_PoisonValue,
            )
            or isinstance(g.value_type(select.results[0]), VectorType)
            or true_value is false_value
            or select.props(ops.SelectProperties).unpredictable
        ):
            continue
        true_slice = _slice(select, 1, policy.max_slice_size)
        false_slice = _slice(select, 2, policy.max_slice_size)
        rare = _predictable(select, policy.predictable_percent)
        found = (
            _load_arms(select)
            if policy.load_arms
            and predictable
            and g.value_type(select.results[0]) != IntegerType(1)
            else None
        )
        if found is not None:
            loads, moved = found
            slices = tuple((load,) if load is not None else () for load in loads)
            siblings = _siblings(select, slices, policy.siblings, policy.load_arms)
            if siblings:
                # What a sibling reads stays in front of the branch, and an
                # effect it waits for with it: a load that goes into an arm
                # must still be ordered with nothing that stays.
                with_siblings = _dependent_operations(select, siblings)
                if all(
                    _goes_into_arm(load, with_siblings)
                    for load in loads
                    if load is not None
                ):
                    moved = with_siblings
                else:
                    siblings = ()
            taken.update(siblings)
            _lower(
                ctx,
                select,
                (slices[0], slices[1]),
                moved,
                loads=tuple(load for load in loads if load is not None),
                siblings=siblings,
            )
            predictable -= 1
            changed = True
        elif (
            rare is not None
            and predictable
            and g.value_type(select.results[0]) != IntegerType(1)
        ):
            siblings = _siblings(
                select, (true_slice, false_slice), policy.siblings, policy.load_arms
            )
            taken.update(siblings)
            _lower(
                ctx,
                select,
                (true_slice, false_slice),
                _dependent_operations(select, siblings),
                rare,
                siblings=siblings,
            )
            predictable -= 1
            changed = True
        elif (
            remaining
            and (true_slice or false_slice)
            and policy.profitable(select, true_slice, false_slice)
        ):
            siblings = _siblings(
                select, (true_slice, false_slice), policy.siblings, policy.load_arms
            )
            taken.update(siblings)
            _lower(
                ctx,
                select,
                (true_slice, false_slice),
                _dependent_operations(select, siblings),
                siblings=siblings,
            )
            remaining -= 1
            changed = True
    return changed
