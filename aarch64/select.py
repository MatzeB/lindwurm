"""Select integer leaves from the return edge back to the entry arguments."""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field

from ir.ir import Operation, OperationName, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.isel import (
    ISelContext,
    WorklistSSAValue,
    isel_add_callee_save_return_operands,
    isel_begin_function,
    isel_set_or_enqueue,
)
from isel.phases import GenericPhase
from mir.arbitrary import ARBITRARY_STATE
from mir.definition_order import definition_order
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationName,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    add_mi_operand,
    new_mi_operation,
)
from mir.mistate import STATE_JOIN
from mir.registers import RegisterClass, assigned_register
from passes.refusal import RefusedInputError

from .gen import instructions as i
from .gen import registers as r
from .leaf import boundary, check_leaf_types, leaf_convention
from .policy import AArch64Policy


@dataclass(slots=True)
class Context(ISelContext):
    zero: Value = field(init=False, repr=False)


def _width(value: Value) -> int:
    return 32 if g.integer_bits(value) <= 32 else 64


def _container(cls: RegisterClass) -> RegisterClass:
    # Allocate whole X registers. A W operand or definition names the low
    # half, and the instruction writing W clears the other half.
    if cls is r.CLS_GPR32:
        return r.CLS_GPR64
    if cls is r.CLS_GPR32sp:
        return r.CLS_GPR64sp
    return cls


def _instruction(
    ctx: Context, name: MIOperationName, *inputs: Value | None, **fields: int
) -> Value:
    """Use the instruction's declared classes and tie. None denotes ZR.
    A source value queues its producer, a selected intermediate is ready."""
    op = new_mi_operation(name, ctx.entry, name.properties_type(**fields))
    rd = name.RES_Rd
    assert isinstance(rd, WriteRegister) and isinstance(rd.constraint, RegisterClass)
    for spec in name.operands_results:
        if not isinstance(spec, ReadRegister):
            continue
        cls = spec.constraint
        assert isinstance(cls, RegisterClass)
        value = inputs[spec.operand_index]
        if value is None:
            sub = r.AArch64SubReg.sub_32 if cls.size_bits == 32 else None
            add_mi_operand(op, FixedRegisterOperand(r.R_XZR, sub), ctx.zero)
            continue
        constraint = RegisterClassOperand(_container(cls))
        if cls.size_bits == 32:
            constraint.subregister_index = r.AArch64SubReg.sub_32
        if rd.tied_to == spec.operand_index:
            constraint.tied_to = rd.result_index
        if g.is_selected(value, ctx.function):
            add_mi_operand(op, constraint, value)
            continue
        isel_set_or_enqueue(ctx, add_mi_operand(op, constraint), value)
    result = RegisterClassResult(_container(rd.constraint), rd.tied_to)
    if rd.constraint.size_bits == 32:
        result.subregister_index = r.AArch64SubReg.sub_32
    return op.add_result(result)


def _add(ctx: Context, op: Operation) -> Value:
    lhs, rhs = g.data_inputs(op)
    name = i.I_ADDWrs if _width(lhs) == 32 else i.I_ADDXrs
    return _instruction(ctx, name, lhs, rhs, shift=0)


_RULES: dict[OperationName, Callable[[Context, Operation], Value]] = {ops.I_Add: _add}


def _check_leaf(function: MIFunction) -> None:
    """Reject unsupported consumers before their address or global operands.
    A standalone selection may have skipped the earlier check."""
    term = function.entry().terminator()
    if len(function.blocks) != 2 or term.name is not ops.I_Return:
        raise RefusedInputError(
            f"@{function.name}: unsupported AArch64 control flow at {term.name.name}"
        )

    for op in reversed(definition_order(function.blocks)[function.entry()]):
        if op.name in (ops.I_Return, STATE_JOIN, ARBITRARY_STATE):
            continue
        if op.name not in _RULES:
            raise RefusedInputError(
                f"@{function.name}: unsupported AArch64 operation {op.name.name}"
            )
    check_leaf_types(function)


def check_aarch64_leaf(function: MIFunction) -> None:
    GenericPhase.VECTOR_PIECES.enter(function)
    _check_leaf(function)


def _return(ctx: Context) -> None:
    """Read the incoming LR at RET and keep it through the callee-save edge."""
    lr = next(
        saved.entry
        for saved in ctx.callee_saves
        if assigned_register(saved.entry) is r.R_LR
    )
    ret = new_mi_operation(i.I_RET, ctx.entry)
    add_mi_operand(ret, FixedRegisterOperand(r.R_LR), lr)
    edge = ctx.entry.add_successor(ctx.exit, [ctx.entry_state])
    for operand in ctx.source.entry().outs[0].operands[1:]:
        source = operand.value
        isel_set_or_enqueue(ctx, edge.add_operand(), source)
    isel_add_callee_save_return_operands(ctx, edge)


def aarch64_select_instructions(
    source: MIFunction, policy: AArch64Policy
) -> MIFunction:
    """Only pure arithmetic may precede RET. No instruction consumes state."""
    GenericPhase.SCALAR_CARRIERS.require(source, "aarch64_select_instructions")
    _check_leaf(source)
    if policy.frame_pointer == "all":
        raise RefusedInputError(
            f"@{source.name}: unsupported AArch64 frame-pointer=all"
        )
    ctx = isel_begin_function(Context, leaf_convention(source), source)
    ctx.function.policy = policy
    ctx.zero = ctx.entry.add_argument(FixedRegisterResult(r.R_XZR))
    for arg, selected in zip(source.entry().arguments[1:], ctx.arguments, strict=True):
        assert isinstance(selected.type, FixedRegisterResult)
        selected.type = boundary(source, arg, selected.type.register)
        ctx.value_map[arg] = selected
    _return(ctx)
    while ctx.worklist:
        item = ctx.worklist.pop()
        assert isinstance(item, WorklistSSAValue)
        value = item.source_value
        result = ctx.value_map.get(value)
        if result is None:
            op = g.operation(value)
            result = _RULES[op.name](ctx, op)
            ctx.value_map[value] = result
        assert isinstance(result, Value)
        item.operand.set(result)
    assert source.module is not None
    source.module.replace(source, ctx.function)
    return ctx.function
