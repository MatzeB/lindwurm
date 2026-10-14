"""Expose conditional pure computations in unscheduled generic MIR.

Target policy selects profitable exclusive arm slices. Splitting follows SSA
users and unconditional suffix effects, forwards the state dependencies
crossing the split, and retains outgoing edges (including loop backedges)
on the merge.
Run before ABI materialization and scalar operation legalization.
"""

from __future__ import annotations

from collections import deque
from collections.abc import Callable
from dataclasses import dataclass, field

from ir.ir import Block, Operation, OperationName, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with, set_edge_source
from isel.generic_ops import GenericAttributes
from isel.rewrite import emit, set_attribute
from llvm_analysis.branch_probability import select_probabilities
from llvm_ir.instructions import Select
from llvm_ir.types import IntegerType, VectorType, typ_i1, typ_void
from mir.jump_table import block_jump_table, set_block_jump_table
from mir.mifunction import (
    MIFunction,
    has_no_edge_hoist,
    set_no_edge_hoist,
    set_successor_probabilities,
    set_value_name,
)
from mir.mistate import StateType, type_state
from mir.state_join import join_states
from mir.traits import NO_CODE, UNSCHEDULED

from . import generic_ops as ops
from . import matchers as g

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


def _emit(
    block: Block, name: OperationName, anchor: Operation, values: tuple[Value, ...]
) -> Operation:
    # The opcode determines which of the two shapes this pass emits.
    assert name is ops.I_Br or name is ops.I_Freeze
    operation = emit(block, name, typ_void if name is ops.I_Br else typ_i1, values)
    assert isinstance(operation.properties, GenericAttributes)
    operation.properties.source = anchor.properties
    return operation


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


def _dependent_operations(select: Operation) -> set[Operation]:
    """Move users and unconditional suffix effects behind the merge.

    An independent load following a select must still execute on both paths,
    but need not remain in the diamond prefix. Leaving it there can extend
    its result's lifetime and split the comparison/branch pair. Protect all
    inputs of the select, including forward references in unscheduled MIR.
    """
    required: set[Operation] = set()
    work = [select]
    while work:
        operation = work.pop()
        for operand in operation.operands:
            definition = operand.value.owner
            if (
                isinstance(definition, Operation)
                and definition.block is select.block
                and definition not in required
            ):
                required.add(definition)
                work.append(definition)
    selected = {select, select.block.terminator()}
    suffix = select.block.operations[select.block.operations.index(select) + 1 :]
    effects = [
        operation
        for operation in suffix
        if operation not in required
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
    selected.update(effects)
    pending = [select, *effects]
    while pending:
        operation = pending.pop()
        for result in operation.results:
            for use in result.uses:
                if (
                    isinstance(use, OpOperand)
                    and use.owner.block is select.block
                    and use.owner not in selected
                ):
                    selected.add(use.owner)
                    pending.append(use.owner)
    selected.remove(select)
    return selected


def _move(operation: Operation, block: Block) -> None:
    operation.block.operations.remove(operation)
    operation.block = block
    block.operations.append(operation)


def _lower(
    ctx: Context, select: Operation, slices: tuple[tuple[Operation, ...], ...]
) -> None:
    block = select.block
    moved = _dependent_operations(select)
    merge = _new_block(ctx, "end")
    result = merge.add_argument(select.results[0].type)
    for operation in tuple(block.operations):
        if operation in moved:
            _move(operation, merge)
    for edge in tuple(block.outs):
        set_edge_source(edge, merge)
    if (table := block_jump_table(block)) is not None:
        set_block_jump_table(block, None)
        set_block_jump_table(merge, table)
    # Consolidate state crossing the split. All remaining prefix effects stay
    # unconditional, and every suffix effect depends on the chosen arm's state.
    boundary_uses = [
        operand
        for operand in [
            *(operand for operation in merge for operand in operation.operands),
            *(operand for edge in merge.outs for operand in edge.operands),
        ]
        if isinstance(operand.value.type, StateType)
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
    for suffix, instructions, value in zip(
        ("true", "false"), slices, (true_value, false_value), strict=True
    ):
        if not instructions:
            destinations.append(merge)
            continue
        arm = _new_block(ctx, suffix)
        set_no_edge_hoist(arm)
        arms.append(arm)
        destinations.append(arm)
        for instruction in instructions:
            _move(instruction, arm)
        _emit(arm, ops.I_Br, select, ())
        arm.add_successor(merge, (arm.arguments[0], value))
    if not g.matches(condition, ops.I_Freeze):
        condition = _emit(block, ops.I_Freeze, select, (condition,)).results[0]
    branch = _emit(block, ops.I_Br, select, (condition,))
    set_attribute(
        branch,
        "metadata",
        [
            (key, node)
            for key, node in g.attr(select, "metadata")
            if key in ("dbg", "prof")
        ],
    )
    for destination, value in zip(destinations, (true_value, false_value), strict=True):
        block.add_successor(
            destination, (state, value) if destination is merge else (state,)
        )
    origin = g.llvm_origin(select)
    if isinstance(origin, Select):
        set_successor_probabilities(block, select_probabilities(origin))
    replace_uses_with(select.results[0], result)
    name = ctx.function.value_names.pop(select.results[0], None)
    if name is not None:
        ctx.function.value_names[result] = name
        if select.results[0] in ctx.function.numbered_values:
            ctx.function.numbered_values.add(result)
        else:
            ctx.function.numbered_values.discard(result)
    ctx.function.defined_values.discard(select.results[0])
    invalidate_operation(select)
    position = ctx.function.blocks.index(block) + 1
    ctx.function.blocks[position:position] = [*arms, merge]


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
    remaining = policy.max_diamonds - len(joins)
    if remaining <= 0:
        return False
    ctx = Context(function, set(function.value_names.values()))
    changed = False
    candidates = [op for block in function for op in block if op.name is ops.I_Select]
    for select in candidates:
        if not remaining:
            break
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
            or any(key == "unpredictable" for key, _ in g.attr(select, "metadata"))
        ):
            continue
        true_slice = _slice(select, 1, policy.max_slice_size)
        false_slice = _slice(select, 2, policy.max_slice_size)
        if (true_slice or false_slice) and policy.profitable(
            select, true_slice, false_slice
        ):
            _lower(ctx, select, (true_slice, false_slice))
            remaining -= 1
            changed = True
    return changed
