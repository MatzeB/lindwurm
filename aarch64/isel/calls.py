"""AArch64 selection of calls, returns and variadic arguments: outgoing
and incoming stack arguments, the link register, return values."""

from __future__ import annotations

from ir.ir import Block, Operation, Value
from isel import matchers as g
from isel.call_signature import call_argument_attributes
from isel.calling_convention import StackBlock
from isel.isel import (
    isel_set_or_enqueue,
)
from llvm_ir.function import Function
from llvm_ir.linkage import Linkage
from mir.mifunction import (
    get_stack_object_name,
)
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    new_mi_operation,
)
from mir.mistack import StackObject, frame_setup
from mir.mistate import (
    type_state,
)
from mir.registers import assigned_register
from mir.symbol import SymbolName

from ..calls import BL, BLR, CallProperties
from ..gen import instructions as i
from ..gen import registers as r
from ..stack import (
    STACK_ADDRESS,
    STACK_LOAD,
    STACK_STORE,
    StackProperties,
    make_spill_slot,
)
from .context import Context, _extend, _holds_extension, _inputs
from .leaf import (
    ARGUMENT_REGISTERS,
    boundary,
    call_locations,
    call_part_arguments,
)
from .matchers import _bits, _width


def _argument_slot(ctx: Context, loc: StackBlock, *, incoming: bool) -> StackProperties:
    props = StackProperties()
    slot = StackObject(loc.size, loc.align)
    if incoming:
        slot.incoming_offset = loc.offset
    else:
        slot.outgoing_offset = loc.offset
    get_stack_object_name(ctx.function, slot)
    props.slot = slot
    return props


def _incoming(ctx: Context, loc: StackBlock) -> Value:
    load = new_mi_operation(
        STACK_LOAD, ctx.entry, _argument_slot(ctx, loc, incoming=True)
    )
    add_mi_operand(load, type_state, frame_setup(ctx.function))
    typ = RegisterClassResult(r.CLS_GPR64)
    value = load.add_result(typ)
    load.add_result(type_state)
    return value


def _outgoing(ctx: Context, arg: Value, loc: StackBlock, state: Value) -> Value:
    store = new_mi_operation(
        STACK_STORE, ctx.block, _argument_slot(ctx, loc, incoming=False)
    )
    read = RegisterClassOperand(r.CLS_GPR64)
    operand = add_mi_operand(store, read)
    if g.is_selected(arg, ctx.function):
        operand.set(arg)
    else:
        isel_set_or_enqueue(ctx, operand, arg)
    add_mi_operand(store, type_state, state)
    return store.add_result(type_state)


def _call(ctx: Context, op: Operation, state: Value) -> Value:
    regs = call_locations(ctx.source, op)
    target = op.operands[0].value
    symbol = g.payload(target)
    if isinstance(symbol, Function):
        call = new_mi_operation(
            BL,
            ctx.block,
            CallProperties(SymbolName(symbol.name), symbol.linkage is Linkage.PRIVATE),
        )
    else:
        call = new_mi_operation(BLR, ctx.block)
    dependency = add_mi_operand(call, type_state, state)
    if call.name is BLR:
        isel_set_or_enqueue(
            ctx, add_mi_operand(call, RegisterClassOperand(r.CLS_GPR64)), target
        )
    for index, arg, reg in zip(
        call_part_arguments(ctx.source, op), g.call_arguments(op), regs, strict=True
    ):
        ext = next(
            (
                a.name
                for a in (() if index is None else call_argument_attributes(op, index))
                if a.name in ("signext", "zeroext")
            ),
            None,
        )
        bits = _bits(arg)
        width = _width(arg)
        if isinstance(reg, StackBlock):
            # Extend over the actual bytes the callee can load, irrespective
            # of the distance between neighboring argument slots.
            if bits < reg.size * 8 and (ext or bits == 1):
                arg = _extend(ctx, arg, bits, width, ext == "signext")
            state = _outgoing(ctx, arg, reg, state)
            continue
        constraint = boundary(ctx.source, arg, reg)
        operand = add_mi_operand(
            call, FixedRegisterOperand(reg, constraint.subregister_index)
        )
        if (
            bits < width
            and ext
            and not _holds_extension(ctx, arg, bits, width, ext == "signext")
        ):
            operand.set(_extend(ctx, arg, bits, width, ext == "signext"))
        else:
            isel_set_or_enqueue(ctx, operand, arg)
    dependency.set(state)
    after = call.add_result(type_state)
    call.add_result(FixedRegisterResult(r.R_LR))
    data = [result for result in op.results if result.type is not type_state]
    for result, reg in zip(data, ARGUMENT_REGISTERS, strict=False):
        ctx.value_map[result] = call.add_result(boundary(ctx.source, result, reg))
    return after


def _save_link(ctx: Context) -> None:
    """Make the reserved LR lifetime explicit before the allocator sees calls."""
    lr = next(s.entry for s in ctx.callee_saves if assigned_register(s.entry) is r.R_LR)
    props = StackProperties()
    ctx.link = props.slot = make_spill_slot(lr)
    get_stack_object_name(ctx.function, props.slot)
    store = new_mi_operation(STACK_STORE, ctx.entry, props)
    add_mi_operand(store, FixedRegisterOperand(r.R_LR), lr)
    add_mi_operand(store, type_state, frame_setup(ctx.function))
    ctx.saved_link = store.add_result(type_state)


def _va_start(ctx: Context, op: Operation, state: Value) -> Value:
    # Darwin va_list is a pointer to the first unnamed stack argument.
    loc = StackBlock(ctx.calling_convention.stack_end(), 8, 8)
    address = new_mi_operation(
        STACK_ADDRESS, ctx.entry, _argument_slot(ctx, loc, incoming=True)
    )
    add_mi_operand(address, type_state, frame_setup(ctx.function))
    first = address.add_result(RegisterClassResult(r.CLS_GPR64))
    store = new_mi_operation(i.I_STRXui, ctx.block, i.STRXuiProperties(0, align=8))
    _inputs(ctx, store, (first, op.operands[0].value))
    add_mi_operand(store, type_state, state)
    return store.add_result(type_state)


def _return(ctx: Context, source_block: Block, state: Value) -> None:
    """Read the incoming LR at RET and keep it through the callee-save edge."""
    lr = next(
        saved.entry
        for saved in ctx.callee_saves
        if assigned_register(saved.entry) is r.R_LR
    )
    if ctx.link is not None:
        props = StackProperties()
        props.slot = ctx.link
        load = new_mi_operation(STACK_LOAD, ctx.block, props)
        add_mi_operand(load, type_state, state)
        lr = load.add_result(FixedRegisterResult(r.R_LR))
        state = load.add_result(type_state)
    ret = new_mi_operation(i.I_RET, ctx.block)
    add_mi_operand(ret, FixedRegisterOperand(r.R_LR), lr)
    edge = ctx.block.add_successor(ctx.exit, [state])
    for operand in source_block.outs[0].operands[1:]:
        source = operand.value
        decl = ctx.source.declaration
        bits = _bits(source)
        if bits < _width(source) and decl is not None:
            extension = next(
                (
                    a.name
                    for a in decl.return_attributes
                    if a.name in ("signext", "zeroext")
                ),
                None,
            )
            signed = extension == "signext"
            if extension is not None and not _holds_extension(
                ctx, source, bits, _width(source), signed
            ):
                edge.add_operand(_extend(ctx, source, bits, _width(source), signed))
                continue
        isel_set_or_enqueue(ctx, edge.add_operand(), source)
    for saved in ctx.callee_saves:
        edge.add_operand(
            lr if assigned_register(saved.entry) is r.R_LR else saved.entry
        )
