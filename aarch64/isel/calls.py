"""AArch64 selection of calls, returns and variadic arguments: outgoing
and incoming stack arguments, the link register, return values."""

from __future__ import annotations

from ir.ir import (
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
    value_block,
)
from isel import matchers as g
from isel.call_signature import call_argument_attributes
from isel.calling_convention import StackBlock
from isel.dynamic_stack import saves_stack_before
from isel.generic_build import function_of
from isel.generic_ops import BuiltinCallProperties, I_BuiltinCall, I_Invoke
from isel.isel import (
    isel_set_or_enqueue,
)
from isel.thread_local import tls_model
from llvm_ir.function import Function
from llvm_ir.globals import GlobalVariable
from llvm_ir.linkage import Linkage
from llvm_ir.thread_local import ThreadLocalMode
from mir.mifunction import (
    DYNAMIC_STACK,
    get_stack_object_name,
)
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    add_mi_operand,
    new_mi_operation,
    operand_constraints,
)
from mir.mistack import StackObject, frame_setup
from mir.mistate import (
    type_state,
)
from mir.registers import Register, RegisterClass, assigned_register
from mir.symbol import SymbolName
from passes.refusal import RefusedInputError

from ..calls import (
    BL,
    BL_INVOKE,
    BLR,
    BLR_INVOKE,
    BRK,
    READ_FPCR,
    BreakProperties,
    CallProperties,
    TCRETURNdi,
    TCRETURNri,
)
from ..gen import registers as r
from ..gen.instructions import (
    I_RET,
    I_XPACI,
    ANDXriProperties,
    I_ADDWri,
    I_ADDXri,
    I_ADDXrs,
    I_ANDXri,
    I_FCVTHDr,
    I_FCVTSDr,
    I_ORRWrs,
    I_SBFMXri,
    I_UBFMWri,
    I_UBFMXri,
    SBFMXriProperties,
    UBFMXriProperties,
)
from ..instruction_lists import FLOAT_LOADS, FLOAT_STORES, FP_SPILLS, LOADS, STORES
from ..operands import PageReference, decode_logical
from ..policy import AArch64Policy
from ..stack import (
    READ_FP,
    READ_LR,
    STACK_ADDRESS,
    STACK_LOAD,
    STACK_STORE,
    StackProperties,
    make_spill_slot,
)
from ..thread_local import THREAD_POINTER, TLS_IE, TLS_LE, TLSDESC_CALLSEQ, TLV_CALL
from .context import (
    Context,
    _call_extension,
    _extend,
    _holds_extension,
    _inputs,
    _instruction,
    _materialize,
    _result,
)
from .dynamic_stack import adjust_call, argument_bytes
from .leaf import (
    ARGUMENT_REGISTERS,
    FLOAT_ARGUMENT_INDEX,
    FLOAT_ARGUMENT_REGISTERS,
    Q_ARGUMENT_REGISTERS,
    boundary,
    call_locations,
    call_part_arguments,
    call_result_registers,
    in_vector_register,
    is_float_value,
    value_class,
)
from .matchers import _bits, _width, data_bits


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


def _incoming(ctx: Context, loc: StackBlock, cls: RegisterClass) -> Value:
    name = FP_SPILLS[cls][0] if cls in FP_SPILLS else STACK_LOAD
    load = new_mi_operation(name, ctx.entry, _argument_slot(ctx, loc, incoming=True))
    add_mi_operand(load, type_state, frame_setup(ctx.function))
    typ = RegisterClassResult(cls)
    value = load.add_result(typ)
    load.add_result(type_state)
    return value


def _outgoing(ctx: Context, arg: Value, loc: StackBlock, state: Value) -> Value:
    cls = value_class(arg)
    name = FP_SPILLS[cls][1] if cls in FP_SPILLS else STACK_STORE
    store = new_mi_operation(name, ctx.block, _argument_slot(ctx, loc, incoming=False))
    read = RegisterClassOperand(cls)
    operand = add_mi_operand(store, read)
    if g.is_selected(arg, ctx.function):
        operand.set(arg)
    else:
        isel_set_or_enqueue(ctx, operand, arg)
    add_mi_operand(store, type_state, state)
    return store.add_result(type_state)


def _arguments(
    ctx: Context,
    call: Operation,
    op: Operation,
    regs: list[Register | StackBlock],
    state: Value,
    base: Value | None,
) -> Value:
    """The arguments of the source call `op` as fixed register operands of
    `call`, or stored to their stack slots, extended where `signext`,
    `zeroext` or an i1 requires it; the state after the stores."""
    for index, arg, reg in zip(
        call_part_arguments(ctx.source, op), g.call_arguments(op), regs, strict=True
    ):
        if in_vector_register(arg):
            if not isinstance(reg, StackBlock):
                isel_set_or_enqueue(
                    ctx, add_mi_operand(call, FixedRegisterOperand(reg)), arg
                )
            elif base is None:
                state = _outgoing(ctx, arg, reg, state)
            else:
                state = _store_at(ctx, state, base, reg.offset, arg, reg.size)
            continue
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
        # AAPCS64 represents a boolean in a whole byte, even for a
        # plain i1. Explicit signext still takes precedence.
        if bits == 1 and ext is None:
            ext = "zeroext"
        if isinstance(reg, StackBlock):
            # Extend over the actual bytes the callee can load, irrespective
            # of the distance between neighboring argument slots.
            if bits < reg.size * 8 and ext:
                # A W definition already clears the upper half of X.
                if ext == "signext":
                    width = max(width, reg.size * 8)
                arg = _extend(ctx, arg, bits, width, ext == "signext")
            if base is None:
                state = _outgoing(ctx, arg, reg, state)
            else:
                state = _store_at(ctx, state, base, reg.offset, arg, reg.size)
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
    return state


def _call(ctx: Context, op: Operation, state: Value) -> Value:
    invoke = op.name is I_Invoke
    regs = call_locations(ctx.source, op)
    size = argument_bytes(regs) if ctx.function.has_property(DYNAMIC_STACK) else 0
    base = None
    if size:
        if invoke and not saves_stack_before(op):
            raise RefusedInputError(
                f"@{ctx.source.name}: dynamic invoke lacks llvm.stacksave"
            )
        base, state = adjust_call(ctx, op, state, -size)
    target = op.operands[0].value
    symbol = g.payload(target)
    if isinstance(symbol, Function):
        call = new_mi_operation(
            BL_INVOKE if invoke else BL,
            ctx.block,
            CallProperties(SymbolName(symbol.name), symbol.linkage is Linkage.PRIVATE),
        )
    else:
        call = new_mi_operation(BLR_INVOKE if invoke else BLR, ctx.block)
    dependency = add_mi_operand(call, type_state, state)
    if call.name in (BLR, BLR_INVOKE):
        isel_set_or_enqueue(
            ctx, add_mi_operand(call, RegisterClassOperand(r.CLS_GPR64)), target
        )
    state = _arguments(ctx, call, op, regs, state, base)
    dependency.set(state)
    after = call.add_result(type_state)
    call.add_result(FixedRegisterResult(r.R_LR))
    data = [result for result in op.results if result.type is not type_state]
    for result, reg in zip(data, call_result_registers(op), strict=True):
        selected = call.add_result(boundary(ctx.source, result, reg))
        ctx.value_map[result] = selected
        if (
            not invoke
            and not in_vector_register(result)
            and _bits(result) < 32
            and _call_extension(op, result) is not None
        ):
            ctx.trusted_results.append(selected)
    # Invokes restore the saved SP on both successor paths.
    if size and not invoke:
        _, after = adjust_call(ctx, op, after, size)
    return after


def _tls_call(op: Operation, policy: AArch64Policy) -> bool:
    variable = g.thread_local_variable(op.results[0])
    assert variable is not None
    return policy.darwin or tls_model(variable, policy.shared_library) in (
        ThreadLocalMode.GENERAL_DYNAMIC,
        ThreadLocalMode.LOCAL_DYNAMIC,
    )


def _thread_local(ctx: Context, op: Operation, state: Value) -> Value:
    """Only resolvers join the call chain. ELF adds the TP to the result,
    while the Darwin thunk returns the final address."""
    policy = ctx.function.policy
    assert isinstance(policy, AArch64Policy)
    result = op.results[0]
    var = g.thread_local_variable(result)
    assert var is not None
    if var.linkage is Linkage.EXTERNAL_WEAK:
        raise RefusedInputError(f"@{var.name}: unsupported extern_weak TLS address")
    if isinstance(var, GlobalVariable) and var.code_model not in (None, "small"):
        raise RefusedInputError(
            f"@{var.name}: unsupported AArch64 code model {var.code_model}"
        )
    ref = PageReference(SymbolName(var.name), private=var.linkage is Linkage.PRIVATE)
    if _tls_call(op, policy):
        name = TLV_CALL if policy.darwin else TLSDESC_CALLSEQ
        call = new_mi_operation(name, ctx.block, name.properties_type(label=ref))
        add_mi_operand(call, type_state, state)
        state = call.add_result(type_state)
        call.add_result(FixedRegisterResult(r.R_LR))
        offset = call.add_result(FixedRegisterResult(r.R_X0))
        if policy.darwin:
            ctx.value_map[result] = offset
            return state
    elif tls_model(var, policy.shared_library) is ThreadLocalMode.INITIAL_EXEC:
        offset = _instruction(ctx, TLS_IE, label=ref)
    else:
        ctx.value_map[result] = _instruction(
            ctx, TLS_LE, _instruction(ctx, THREAD_POINTER), label=ref
        )
        return state
    ctx.value_map[result] = _instruction(
        ctx, I_ADDXrs, _instruction(ctx, THREAD_POINTER), offset, shift=0
    )
    return state


def _is_return_address(name: str) -> bool:
    return name in ("llvm.returnaddress", "llvm.returnaddress.p0")


def _incoming_lr(ctx: Context) -> Value:
    return next(
        s.entry for s in ctx.callee_saves if assigned_register(s.entry) is r.R_LR
    )


def _frame_address(
    ctx: Context, op: Operation, state: Value, *, return_address: bool
) -> Value:
    """Walk the frame chain, except that this call's return PC enters in LR."""
    depth = g.int_constant(g.call_arguments(op)[0])
    assert depth is not None
    if return_address and depth == 0:
        address = ctx.saved_lr or _incoming_lr(ctx)
    else:
        read = new_mi_operation(READ_FP, ctx.block)
        add_mi_operand(read, type_state, state)
        address = read.add_result(RegisterClassResult(r.CLS_GPR64))
        state = read.add_result(type_state)
        for _ in range(depth):
            address, state = _load_at(ctx, state, address, 0, 64)
        if return_address:
            address, state = _load_at(ctx, state, address, 8, 64)
    if return_address:
        address = _instruction(ctx, I_XPACI, address)
    ctx.value_map[op.results[0]] = address
    return state


def _save_link(ctx: Context) -> None:
    """Make the reserved LR lifetime explicit before the allocator sees calls."""
    lr = _incoming_lr(ctx)
    props = StackProperties()
    ctx.link = props.slot = make_spill_slot(lr)
    get_stack_object_name(ctx.function, props.slot)
    store = new_mi_operation(STACK_STORE, ctx.entry, props)
    add_mi_operand(store, FixedRegisterOperand(r.R_LR), lr)
    add_mi_operand(store, type_state, frame_setup(ctx.function))
    ctx.after_saves = store.add_result(type_state)
    # LR is reserved. Its save is later folded into the frame record,
    # so a returnaddress user needs a separate value before any call.
    if any(
        op.name is I_BuiltinCall
        and _is_return_address(op.props(BuiltinCallProperties).callee_name)
        and g.int_constant(g.call_arguments(op)[0]) == 0
        for block in ctx.source.blocks
        for op in block
    ):
        read = new_mi_operation(READ_LR, ctx.entry)
        add_mi_operand(read, FixedRegisterOperand(r.R_LR), lr)
        add_mi_operand(read, type_state, ctx.after_saves)
        ctx.saved_lr = read.add_result(RegisterClassResult(r.CLS_GPR64))
        ctx.after_saves = read.add_result(type_state)


def _va_address(ctx: Context, props: StackProperties) -> Value:
    address = new_mi_operation(STACK_ADDRESS, ctx.entry, props)
    add_mi_operand(address, type_state, frame_setup(ctx.function))
    return address.add_result(RegisterClassResult(r.CLS_GPR64))


def _store_at(
    ctx: Context,
    state: Value,
    base: Value,
    offset: int,
    value: Value | None,
    size: int = 8,
) -> Value:
    """A va_list field or an argument below a dynamic allocation: STUR
    where the offset is no multiple of the size, as a Q vector of an
    unnamed block on Darwin at an offset of 56."""
    if offset >= size * 4096:
        base = _instruction(ctx, I_ADDXri, base, imm=offset >> 12, shift=12)
        offset &= 4095
    if offset % size and offset > 255:
        base = _instruction(ctx, I_ADDXri, base, imm=offset & ~255, shift=0)
        offset &= 255
    # A Q register stores with STRQ, which is among the ordinary forms.
    table = (
        FLOAT_STORES
        if value is not None and in_vector_register(value) and size < 16
        else STORES
    )
    forms = table[size * 8]
    name = forms.unscaled if offset % size else forms.scaled
    store = new_mi_operation(
        name, ctx.block, name.properties_type(offset=offset, align=size)
    )
    _inputs(ctx, store, (value, base))
    add_mi_operand(store, type_state, state)
    return store.add_result(type_state)


def _va_area(ctx: Context, size: int, align: int) -> Value:
    # The address escapes through va_list. Keep ordinary uncolored locals.
    props = StackProperties()
    props.slot = StackObject(size, align)
    get_stack_object_name(ctx.function, props.slot)
    return _va_address(ctx, props)


def _save_varargs(ctx: Context, policy: AArch64Policy) -> None:
    """Save the unnamed registers once, before even a speculatable call."""
    ctx.block = ctx.entry
    cc = ctx.calling_convention
    # The first unnamed X and V registers: after the last named one, none
    # once a named argument of the bank went to the stack.
    first = vector = 0
    for arg, loc in zip(
        ctx.source.entry().arguments[1:], cc.argument_locations, strict=True
    ):
        floating = in_vector_register(arg)
        if isinstance(loc, StackBlock):
            if floating:
                vector = len(FLOAT_ARGUMENT_REGISTERS)
            else:
                first = len(ARGUMENT_REGISTERS)
        elif floating:
            assert isinstance(loc, Register)
            vector = max(vector, FLOAT_ARGUMENT_INDEX[loc] + 1)
        elif loc is not r.R_X8:  # The result pointer is outside the bank.
            first = max(first, ARGUMENT_REGISTERS.index(loc) + 1)
    registers = ARGUMENT_REGISTERS[first:]
    state = ctx.after_saves or frame_setup(ctx.function)
    gp_size = 8 * len(registers)
    gp_top = fp_top = None
    if gp_size:
        base = _va_area(ctx, gp_size, 8)
        for index, reg in enumerate(registers):
            arg = ctx.entry.add_argument(FixedRegisterResult(reg))
            state = _store_at(ctx, state, base, index * 8, arg)
        gp_top = _instruction(ctx, I_ADDXri, base, imm=gp_size, shift=0)
    fp_size = 16 * (len(Q_ARGUMENT_REGISTERS) - vector)
    if "fp-armv8" not in policy.features:
        fp_size = 0
    if fp_size:
        # Each unnamed Q register is an argument of the entry, as the X
        # registers are, so that nothing takes it before it is saved.
        base = _va_area(ctx, fp_size, 16)
        for index, reg in enumerate(Q_ARGUMENT_REGISTERS[vector:]):
            arg = ctx.entry.add_argument(FixedRegisterResult(reg))
            state = _store_at(ctx, state, base, index * 16, arg, size=16)
        fp_top = _instruction(ctx, I_ADDXri, base, imm=fp_size, shift=0)
    # va_arg starts after the named registers, at the bottom of the area.
    fp_offset = -fp_size
    ctx.varargs = ((gp_top, -gp_size), (fp_top, fp_offset))
    ctx.after_saves = state


_TRAPS = {"llvm.trap": 0x1, "llvm.debugtrap": 0xF000, "llvm.ubsantrap": 0x5500}


def trap_immediate(op: Operation) -> int | None:
    """The BRK immediate of a call of llvm.trap, llvm.debugtrap or
    llvm.ubsantrap, as llc gives it, or None for another call. A trap that
    should call a function instead (`trap-func-name`) is refused."""
    name = op.props(BuiltinCallProperties).callee_name
    if name not in _TRAPS:
        return None
    properties = g.call_properties(op)
    if any(a.name == "trap-func-name" for a in properties.attributes):
        raise RefusedInputError(
            f"@{function_of(op).name}: unsupported AArch64 trap-func-name on @{name}"
        )
    immediate = _TRAPS[name]
    if name == "llvm.ubsantrap":
        (kind,) = g.call_arguments(op)
        number = g.int_constant(kind)
        if number is None:
            raise RefusedInputError(
                f"@{function_of(op).name}: llvm.ubsantrap without a constant kind"
            )
        immediate |= number & 0xFF
    return immediate


def _trap(ctx: Context, op: Operation, state: Value) -> Value:
    immediate = trap_immediate(op)
    assert immediate is not None
    trap = new_mi_operation(BRK, ctx.block, BreakProperties(immediate))
    add_mi_operand(trap, type_state, state)
    return trap.add_result(type_state)


def _get_rounding(ctx: Context, op: Operation, state: Value) -> Value:
    """llvm.get.rounding as llc: FPCR's rounding mode (bits 22 and 23) plus
    one, modulo four, takes to nearest, up, down and toward zero to
    FLT_ROUNDS' 1, 2, 3 and 0."""
    read = new_mi_operation(READ_FPCR, ctx.block)
    add_mi_operand(read, type_state, state)
    fpcr = read.add_result(RegisterClassResult(r.CLS_GPR64))
    state = read.add_result(type_state)
    plus_one = _instruction(ctx, I_ADDWri, fpcr, imm=1024, shift=12)
    mode = _instruction(ctx, I_UBFMWri, plus_one, immr=22, imms=23)
    (result,) = (value for value in op.results if value.type is not type_state)
    ctx.value_map[result] = mode
    return state


def _va_start(ctx: Context, op: Operation, state: Value) -> Value:
    # Darwin has just the pointer to the first unnamed stack argument.
    loc = StackBlock(ctx.calling_convention.stack_end(), 8, 8)
    first = _va_address(ctx, _argument_slot(ctx, loc, incoming=True))
    dest = op.operands[0].value
    state = _store_at(ctx, state, dest, 0, first)
    for index, (top, _) in enumerate(ctx.varargs):
        if top is not None:
            state = _store_at(ctx, state, dest, 8 + 8 * index, top)
    for index, (_, offset) in enumerate(ctx.varargs):
        value = _materialize(ctx, offset, 32) if offset else None
        state = _store_at(ctx, state, dest, 24 + 4 * index, value, size=4)
    return state


def _load_at(
    ctx: Context,
    state: Value,
    base: Value,
    offset: int,
    width: int,
    *,
    float_register: bool = False,
) -> tuple[Value, Value]:
    name = (FLOAT_LOADS if float_register else LOADS)[width].scaled
    load = new_mi_operation(
        name, ctx.block, name.properties_type(offset=offset, align=8)
    )
    _inputs(ctx, load, (base,))
    add_mi_operand(load, type_state, state)
    rt = name.RES_Rt
    assert isinstance(rt, WriteRegister)
    return _result(load, rt), load.add_result(type_state)


def _va_arg(ctx: Context, op: Operation, state: Value) -> Value:
    """The stack slot `__stack` points at, as llc reads it on Darwin and
    on Linux, where it is the first field of the va_list and Clang expands
    va_arg itself: advance the cursor before reading the old slot.
    Narrow integer arguments are promoted to at least a word. A half,
    float or double is the double of its slot, a half or float rounded
    from it as in llc (C passes both as a double)."""
    dest = op.operands[0].value
    cursor, state = _load_at(ctx, state, dest, 0, 64)
    after = _instruction(ctx, I_ADDXri, cursor, imm=8, shift=0)
    state = _store_at(ctx, state, dest, 0, after)
    value = op.results[0]
    if is_float_value(value):
        slot, state = _load_at(ctx, state, cursor, 0, 64, float_register=True)
        bits = data_bits(value)
        ctx.value_map[value] = (
            slot
            if bits == 64
            else _instruction(ctx, I_FCVTSDr if bits == 32 else I_FCVTHDr, slot)
        )
        return state
    ctx.value_map[value], state = _load_at(ctx, state, cursor, 0, _width(value))
    return state


def _va_copy(ctx: Context, op: Operation, state: Value) -> Value:
    """Copy the cursor. Both lists refer to the same register save areas."""
    policy = ctx.function.policy
    assert isinstance(policy, AArch64Policy)
    dest, source = g.call_arguments(op)
    words = []
    for offset in range(0, 8 if policy.darwin else 32, 8):
        word, state = _load_at(ctx, state, source, offset, 64)
        words.append(word)
    for index, word in enumerate(words):
        state = _store_at(ctx, state, dest, index * 8, word)
    return state


def _link(ctx: Context, state: Value) -> tuple[Value, Value]:
    """The incoming LR at a return, reloaded from its slot in a function
    with calls, and the state after."""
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
    return lr, state


def _keep_saves(ctx: Context, edge: BlockEdge, lr: Value) -> None:
    for saved in ctx.callee_saves:
        edge.add_operand(
            lr if assigned_register(saved.entry) is r.R_LR else saved.entry
        )


def _tail_call(ctx: Context, source_block: Block, op: Operation, state: Value) -> None:
    """B or BR to the callee of `op` in place of the call and its return
    (aarch64/isel/tail_calls.py): its arguments as for BL, LR as for RET,
    and the callee's results, which it writes after the jump, on the exit
    edge."""
    lr, state = _link(ctx, state)
    target = op.operands[0].value
    symbol = g.payload(target)
    if isinstance(symbol, Function):
        jump = new_mi_operation(
            TCRETURNdi,
            ctx.block,
            CallProperties(SymbolName(symbol.name), symbol.linkage is Linkage.PRIVATE),
        )
        add_mi_operand(jump, FixedRegisterOperand(r.R_LR), lr)
    else:
        jump = new_mi_operation(TCRETURNri, ctx.block, CallProperties())
        add_mi_operand(jump, FixedRegisterOperand(r.R_LR), lr)
        isel_set_or_enqueue(
            ctx, add_mi_operand(jump, RegisterClassOperand(r.CLS_tcGPR64)), target
        )
    state = _arguments(ctx, jump, op, call_locations(ctx.source, op), state, None)
    edge = ctx.block.add_successor(ctx.exit, [state])
    # The results the function returns, outputs of the jump on its own
    # edge: the callee writes them. A void function drops the others.
    returned = len(source_block.outs[0].operands) - 1
    data = [result for result in op.results if result.type is not type_state]
    for result, reg in zip(data[:returned], call_result_registers(op), strict=False):
        edge.add_operand(jump.add_result(boundary(ctx.source, result, reg)))
    _keep_saves(ctx, edge, lr)


def _return(ctx: Context, source_block: Block, state: Value) -> None:
    """Read the incoming LR at RET and keep it through the callee-save edge."""
    lr, state = _link(ctx, state)
    ret = new_mi_operation(I_RET, ctx.block)
    add_mi_operand(ret, FixedRegisterOperand(r.R_LR), lr)
    edge = ctx.block.add_successor(ctx.exit, [state])
    for operand in source_block.outs[0].operands[1:]:
        source = operand.value
        decl = ctx.source.declaration
        if in_vector_register(source):
            isel_set_or_enqueue(ctx, edge.add_operand(), source)
            continue
        bits = _bits(source)
        if bits < _width(source):
            extension = next(
                (
                    a.name
                    for a in (decl.return_attributes if decl is not None else ())
                    if a.name in ("signext", "zeroext")
                ),
                None,
            )
            signed = extension == "signext"
            if (bits == 1 or extension is not None) and not _holds_extension(
                ctx, source, bits, _width(source), signed
            ):
                edge.add_operand(_extend(ctx, source, bits, _width(source), signed))
                continue
        isel_set_or_enqueue(ctx, edge.add_operand(), source)
    _keep_saves(ctx, edge, lr)


def _upper_half_readers(value: Value, found: dict[Value, None]) -> None:
    """Add to `found` `value` and the W block arguments it reaches whose
    selected readers take all of X; an X block argument counts as such a
    reader of the value passed to it."""
    pending = [value]
    seen = {value}
    while pending:
        current = pending.pop()
        for use in current.uses:
            if isinstance(use, BlockEdgeOperand):
                argument = use.owner.dest.arguments[use.number]
                if getattr(argument.type, "subregister_index", None) is None:
                    found[current] = None
                elif argument not in seen:
                    seen.add(argument)
                    pending.append(argument)
                continue
            assert isinstance(use, OpOperand)
            constraint = operand_constraints(use.owner)[use.number]
            if (
                isinstance(constraint, (RegisterClassOperand, FixedRegisterOperand))
                and constraint.subregister_index is None
                and not _reads_low_half(use.owner)
            ):
                found[current] = None


def _reads_low_half(reader: Operation) -> bool:
    """Whether an X instruction reads no bit of its source above 31: a
    bitfield move whose field ends below bit 32, either form, or an AND
    whose mask lies below bit 32."""
    if reader.name is I_SBFMXri:
        return reader.props(SBFMXriProperties).imms <= 31
    if reader.name is I_UBFMXri:
        return reader.props(UBFMXriProperties).imms <= 31
    if reader.name is I_ANDXri:
        mask = decode_logical(reader.props(ANDXriProperties).imm, 64)
        return mask is not None and mask >> 32 == 0
    return False


def clean_call_results(ctx: Context) -> None:
    """Clear the upper half of trusted narrow call results where a selected
    read needs all of X. Selection forwards such a result as a W value
    through extensions, truncations and block arguments, so the question is
    asked of the selected readers, once selection is complete: one W move
    clears the result after the call, or the W block argument at the join it
    reaches, for all readers there."""
    found: dict[Value, None] = {}
    for value in ctx.trusted_results:
        _upper_half_readers(value, found)
    for value in found:
        uses = list(value.uses)
        owner = value.owner
        ctx.block = owner if isinstance(owner, Block) else value_block(value)
        clean = _instruction(ctx, I_ORRWrs, None, value, shift=0)
        for use in uses:
            use.set(clean)
