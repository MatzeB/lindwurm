"""Select integer functions from the return edge back to the entry arguments."""

from __future__ import annotations

from collections.abc import Callable

from ir.ir import Block, Operation, OperationName, OpOperand, Value
from ir.mutate import invalidate_operation as invalidate_operation
from ir.mutate import replace_uses_with as replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.alloca_lifetime import reachable_states as reachable_states
from isel.alloca_lifetime import scoped_lifetime as scoped_lifetime
from isel.call_signature import call_argument_attributes as call_argument_attributes
from isel.calling_convention import StackBlock
from isel.carrier_extensions import carrier_extensions as carrier_extensions
from isel.carry_chain import CARRY_OPERATIONS
from isel.carry_chain import chained_carry as chained_carry
from isel.discarded_intrinsics import is_discarded_intrinsic, is_lifetime_marker
from isel.extensions import Extension as Extension
from isel.extensions import ExtensionKind as ExtensionKind
from isel.generic_ext_ops import (
    I_AddCarry,
    I_BitTest,
    I_ExtractInteger,
    I_JoinIntegers,
    I_JumpTable,
    I_PtrAdd,
    I_SMulHigh,
    I_SubBorrow,
    I_UMulHigh,
    I_WideCompare,
)
from isel.generic_print import type_text
from isel.isel import (
    Forward,
    WorklistSSAValue,
    isel_begin_function,
    isel_block,
    isel_set_or_enqueue,
)
from isel.isel import (
    ISelContext as ISelContext,
)
from isel.legalize import known_extended as known_extended
from isel.mir_state import standing_states as standing_states
from isel.phases import GenericPhase
from isel.simplify.predicates import swapped as swapped
from isel.wide_integers import MAX_WIDE_BITS
from llvm_ir.constants import BlockAddress as BlockAddress
from llvm_ir.data_layout import LayoutError as LayoutError
from llvm_ir.function import Function as Function
from llvm_ir.gep import signed_index as signed_index
from llvm_ir.globals import GlobalValue as GlobalValue
from llvm_ir.globals import GlobalVariable as GlobalVariable
from llvm_ir.instructions import AtomicOrdering as AtomicOrdering
from llvm_ir.instructions import Predicate as Predicate
from llvm_ir.linkage import Linkage as Linkage
from llvm_ir.types import FunctionType, IntegerType, typ_void
from mir.arbitrary import ARBITRARY, ARBITRARY_STATE, arbitrary_state
from mir.block_address import (
    constant_block_address_symbol as constant_block_address_symbol,
)
from mir.definition_order import definition_order
from mir.jump_table import MIJumpTable as MIJumpTable
from mir.jump_table import block_jump_table as block_jump_table
from mir.jump_table import set_block_jump_table as set_block_jump_table
from mir.mifunction import (
    MIFunction,
    copy_successor_probabilities,
)
from mir.mifunction import (
    get_stack_object_name as get_stack_object_name,
)
from mir.mioperation import (
    FixedRegisterOperand as FixedRegisterOperand,
)
from mir.mioperation import (
    FixedRegisterResult,
    RegisterClassResult,
    add_mi_operand,
    new_mi_operation,
)
from mir.mioperation import (
    MIOperationName as MIOperationName,
)
from mir.mioperation import (
    ReadRegister as ReadRegister,
)
from mir.mioperation import (
    RegisterClassOperand as RegisterClassOperand,
)
from mir.mioperation import (
    WriteRegister as WriteRegister,
)
from mir.mistack import StackObject as StackObject
from mir.mistack import frame_setup as frame_setup
from mir.mistate import (
    STATE_JOIN,
    input_state,
    join_states,
    optional_input_state,
    state_result,
    type_state,
)
from mir.registers import RegisterClass as RegisterClass
from mir.registers import assigned_register as assigned_register
from mir.symbol import SymbolName as SymbolName
from passes.refusal import RefusedInputError

from .. import memory as memory
from ..calls import BL as BL
from ..calls import BLR as BLR
from ..calls import TRAP, UNREACHABLE
from ..calls import CallProperties as CallProperties
from ..constants import materialize as materialize
from ..gen import instructions as i
from ..gen import registers as r
from ..instruction_lists import LOADS
from ..instruction_lists import SIGNED_LOADS as SIGNED_LOADS
from ..instruction_lists import STORES as STORES
from ..moves import MOVaddr as MOVaddr
from ..moves import MOVi32imm as MOVi32imm
from ..moves import MOVi64imm as MOVi64imm
from ..operands import LogicalImmediateOperand as LogicalImmediateOperand
from ..operands import PageReference as PageReference
from ..operands import encode_logical as encode_logical
from ..policy import AArch64Policy
from ..stack import (
    LIFETIME_END as LIFETIME_END,
)
from ..stack import (
    LIFETIME_MARKERS as LIFETIME_MARKERS,
)
from ..stack import (
    LIFETIME_START as LIFETIME_START,
)
from ..stack import (
    STACK_ADDRESS as STACK_ADDRESS,
)
from ..stack import (
    STACK_LOAD as STACK_LOAD,
)
from ..stack import (
    STACK_STORE as STACK_STORE,
)
from ..stack import (
    StackProperties as StackProperties,
)
from ..stack import (
    make_spill_slot as make_spill_slot,
)
from .arithmetic import (
    _DIVISION,
    _REG,
    _UNARY,
    _binary,
    _bit_test,
    _block_address,
    _builtin,
    _carry_value,
    _cast,
    _constant,
    _divide,
    _global,
    _is_block_address,
    _multiply,
    _select_link,
    _shift,
)
from .atomics import (
    DMB_ISH as DMB_ISH,
)
from .atomics import (
    DMB_ISHLD as DMB_ISHLD,
)
from .atomics import (
    RMW_FAMILIES as RMW_FAMILIES,
)
from .atomics import (
    STLUR as STLUR,
)
from .atomics import (
    acquires as acquires,
)
from .atomics import (
    atomic_bits,
    native_atomic_rmw,
)
from .atomics import (
    atomic_opcode as atomic_opcode,
)
from .atomics import (
    releases as releases,
)
from .calls import (
    _call,
    _incoming,
    _return,
    _save_link,
    _save_varargs,
    _va_copy,
    _va_start,
)
from .conditions import _boolean, _branch, _select, _wide_boolean
from .context import _SHIFT, Context, _inputs, _instruction, _materialize
from .jump_tables import JUMP_TABLE_DEST32 as JUMP_TABLE_DEST32
from .jump_tables import JUMP_TABLE_DEST64 as JUMP_TABLE_DEST64
from .leaf import (
    ARGUMENT_REGISTERS as ARGUMENT_REGISTERS,
)
from .leaf import (
    CARRIERS,
    boundary,
    call_locations,
    check_leaf_types,
    leaf_convention,
    only_without_code,
)
from .leaf import (
    call_part_arguments as call_part_arguments,
)
from .matchers import _bits, _width, native_funnel
from .matchers import left_shift as left_shift
from .memory import (
    _alloca,
    _atomic_rmw,
    _cmpxchg,
    _discard_unused_lifetimes,
    _fence,
    _fixed_slot,
    _jump_table,
    _lifetime,
    _transfer,
)
from .overflow import OVERFLOW_BIT

_RULES: dict[OperationName, Callable[[Context, Operation], Value | Forward]] = {
    ops.I_BuiltinCall: _builtin,
    ops.I_Alloca: _alloca,
    ops.I_ICmp: _boolean,
    I_WideCompare: _wide_boolean,
    I_AddCarry: lambda ctx, op: _select_link(ctx, op)[0],
    I_SubBorrow: lambda ctx, op: _select_link(ctx, op)[0],
    ops.I_Select: _select,
    ops.I_IConst: _constant,
    ops.I_Global: _global,
    ops.I_Constant: _block_address,
    # The old value of a compare-exchange, which `_cmpxchg()` maps.
    ops.I_ExtractValue: lambda _ctx, op: Forward(op.operands[0].value),
    I_PtrAdd: _binary,
    I_BitTest: _bit_test,
    ARBITRARY: lambda ctx, op: _materialize(ctx, 0, _width(op.results[0])),
    **dict.fromkeys(_REG, _binary),
    **dict.fromkeys(_SHIFT, _shift),
    ops.I_Mul: _multiply,
    I_UMulHigh: lambda ctx, op: _instruction(ctx, i.I_UMULHrr, *g.data_inputs(op)),
    I_SMulHigh: lambda ctx, op: _instruction(ctx, i.I_SMULHrr, *g.data_inputs(op)),
    **dict.fromkeys(_DIVISION, _divide),
    ops.I_Freeze: lambda _ctx, op: Forward(op.operands[0].value),
    ops.I_PtrToInt: _cast,
    ops.I_IntToPtr: _cast,
    ops.I_Trunc: _cast,
    ops.I_SExt: _cast,
    ops.I_ZExt: _cast,
}


def _variadic(function: MIFunction) -> bool:
    decl = function.declaration
    return (
        decl is not None
        and isinstance(decl.value_type, FunctionType)
        and decl.value_type.variable_arguments
    )


def _check_leaf(function: MIFunction, *, before_legalization: bool) -> None:
    """Reject unsupported consumers before their address or global operands.
    A standalone selection may have skipped the earlier check."""
    check_leaf_types(function, wide=before_legalization)
    order = definition_order(function.blocks)
    for block in function.blocks[:-1]:
        for op in reversed(order[block]):
            _check_operation(function, op, before_legalization)


def _check_operation(
    function: MIFunction, op: Operation, before_legalization: bool
) -> None:
    if op.name in (
        ops.I_Return,
        ops.I_Unreachable,
        ops.I_Br,
        ops.I_IndirectBr,
        I_JumpTable,
        STATE_JOIN,
        ARBITRARY_STATE,
    ):
        return
    if before_legalization and op.name in (ops.I_UndefValue, ops.I_PoisonValue):
        return
    if op.results and all(only_without_code(v) for v in op.results):
        return
    if op.name in (I_JoinIntegers, I_ExtractInteger) and (
        before_legalization or not op.results[0].uses
    ):
        # The parts of an i128 that arrives in registers, which wide integer
        # lowering passes to its users.
        return
    if op.name in (ops.I_Load, ops.I_Store):
        access = op.props(ops.MemoryAccessProperties)
        data = op.results[0] if op.name is ops.I_Load else op.operands[0].value
        bits = access.memory_bits or _bits(data)
        width = CARRIERS.memory_bits(bits) if before_legalization else bits
        if before_legalization and 64 < bits <= MAX_WIDE_BITS:
            # Wide integer lowering splits it into words.
            width = 64
        if width is None or width not in LOADS:
            raise RefusedInputError(
                f"@{function.name}: unsupported AArch64 {op.name.name} i{bits}"
            )
        if access.ordering is not None:
            _check_atomic_alignment(function, op, access.align, bits)
        return
    if op.name is ops.I_Fence:
        return
    if op.name in (ops.I_AtomicRMW, ops.I_AtomicCmpXchg):
        _check_lse(function, op)
        return
    if (
        op.name is ops.I_ExtractValue
        and g.matches(op.operands[0].value, ops.I_AtomicCmpXchg)
        and op.props(ops.IndicesProperties).indices == (0,)
    ):
        return
    if op.name is ops.I_BuiltinCall:
        name = op.props(ops.BuiltinCallProperties).callee_name
        kind = name.split(".")[1] if name.startswith("llvm.") else ""
        if native_funnel(op) is not None or name.startswith(OVERFLOW_BIT):
            return
        if kind in _UNARY:
            props = g.call_properties(op)
            typ = props.function_type.return_type
            args = g.call_arguments(op)
            if (
                isinstance(typ, IntegerType)
                and name == f"llvm.{kind}.i{typ.bits}"
                and (kind != "bswap" or typ.bits % 16 == 0)
                and not props.bundles
                and len(args) == (1 if kind in ("bitreverse", "bswap") else 2)
                and g.value_type(args[0]) == typ
            ):
                return
        if is_discarded_intrinsic(name) or is_lifetime_marker(name):
            return
        if kind in ("va_start", "va_copy", "va_end"):
            props = g.call_properties(op)
            args = g.call_arguments(op)
            if (
                name in (f"llvm.{kind}", f"llvm.{kind}.p0")
                and props.function_type.return_type is typ_void
                and not props.function_type.variable_arguments
                and not props.bundles
                and len(args) == (2 if kind == "va_copy" else 1)
                and all(g.pointer_address_space(arg) == 0 for arg in args)
                and (kind != "va_start" or _variadic(function))
            ):
                return
        raise RefusedInputError(f"@{function.name}: unsupported AArch64 call @{name}")
    if op.name is ops.I_Call:
        call_locations(function, op)
        return
    if op.name is ops.I_Alloca:
        _fixed_slot(function, op)
        return
    if op.name is ops.I_Constant and (before_legalization or _is_block_address(op)):
        return
    if op.name not in _RULES or op.name is ops.I_Constant:
        raise RefusedInputError(
            f"@{function.name}: unsupported AArch64 operation {op.name.name}"
        )


def _check_atomic_alignment(
    function: MIFunction, op: Operation, align: int, bits: int
) -> None:
    """An atomic access is one instruction only at its natural alignment;
    LLVM calls the library otherwise."""
    if align < bits // 8:
        raise RefusedInputError(
            f"@{function.name}: unsupported AArch64 unaligned atomic {op.name.name}"
        )


def _check_lse(function: MIFunction, op: Operation) -> None:
    """One LSE instruction: llc makes loops of exclusive accesses or calls
    the library's helpers without LSE, which are not done here."""
    policy = function.policy
    assert isinstance(policy, AArch64Policy)
    if op.name is ops.I_AtomicRMW:
        props = op.props(ops.AtomicRMWProperties)
        typ = g.value_type(op.results[0])
        what = f"atomicrmw {props.operation} {type_text(typ)}"
        native = native_atomic_rmw(props.operation, typ, True)
        align = props.align
    else:
        cmpxchg = op.props(ops.AtomicCmpXchgProperties)
        typ = g.value_type(op.operands[1].value)
        what = f"cmpxchg {type_text(typ)}"
        native = atomic_bits(typ) is not None and all(
            isinstance(use, OpOperand) and use.owner.name is ops.I_ExtractValue
            for use in op.results[0].uses
        )
        align = cmpxchg.align
    if not native:
        raise RefusedInputError(f"@{function.name}: unsupported AArch64 {what}")
    if "lse" not in policy.features:
        raise RefusedInputError(f"@{function.name}: AArch64 {what} needs LSE")
    bits = atomic_bits(typ)
    assert bits is not None
    _check_atomic_alignment(function, op, align, bits)


def check_aarch64_leaf(function: MIFunction) -> None:
    GenericPhase.VECTOR_PIECES.enter(function)
    _check_leaf(function, before_legalization=True)


def _effects(
    ctx: Context, entry: Block, order: list[Operation], states: dict[Value, Value]
) -> Value | None:
    """Map states in definition order and return the last call's state."""
    states[entry.arguments[0]] = ctx.block.arguments[0]
    if entry is ctx.source.entry() and ctx.after_saves is not None:
        states[entry.arguments[0]] = ctx.after_saves
    initial = previous_call = states[entry.arguments[0]]
    for op in order:
        if op.name is ops.I_BuiltinCall:
            # Intrinsics without code pass their state on; some have none
            # (isel/call_state.py).
            source = optional_input_state(op)
            if source is None or not any(v.type is type_state for v in op.results):
                continue
            state = states[source]
            callee = op.props(ops.BuiltinCallProperties).callee_name
            if callee.split(".")[:2] == ["llvm", "va_start"]:
                state = _va_start(ctx, op, state)
            elif callee.split(".")[:2] == ["llvm", "va_copy"]:
                state = _va_copy(ctx, op, state)
            elif is_lifetime_marker(callee):
                state = _lifetime(ctx, op, state)
        elif op.name is ops.I_Call:
            # Otherwise independent calls can reuse the same outgoing slots.
            source = optional_input_state(op)
            dependency = (
                previous_call
                if source is None
                else join_states(ctx.block, (states[source], previous_call))
            )
            previous_call = state = _call(ctx, op, dependency)
            if not any(v.type is type_state for v in op.results):
                continue
        elif op.name is STATE_JOIN:
            state = join_states(ctx.block, (states[o.value] for o in op.operands))
        elif op.name is ARBITRARY_STATE:
            state = arbitrary_state(ctx.function)
        elif op.name in (ops.I_Load, ops.I_Store):
            state = _transfer(ctx, op, states[input_state(op)])
        elif op.name is ops.I_Fence:
            state = _fence(ctx, op, states[input_state(op)])
        elif op.name is ops.I_AtomicRMW:
            state = _atomic_rmw(ctx, op, states[input_state(op)])
        elif op.name is ops.I_AtomicCmpXchg:
            state = _cmpxchg(ctx, op, states[input_state(op)])
        elif op.name in _DIVISION and len(op.results) == 2:
            state = states[input_state(op)]
        else:
            continue
        states[state_result(op)] = state
    return None if previous_call is initial else previous_call


def _control_flow(ctx: Context) -> None:
    blocks = ctx.source.blocks[:-1]
    for source in blocks[1:]:
        block = isel_block(ctx, source)
        block.add_argument(type_state)
        for arg in source.arguments[1:]:
            result = RegisterClassResult(r.CLS_GPR64)
            if _width(arg) == 32:
                result.subregister_index = r.AArch64SubReg.sub_32
            ctx.value_map[arg] = block.add_argument(result)
    # ARBITRARY_STATE lives in the entry block and can feed any block.
    states: dict[Value, Value] = {}
    order = definition_order(ctx.source.blocks)
    for source in blocks:
        ctx.block = isel_block(ctx, source)
        last_call = _effects(ctx, source, order[source], states)
        term = source.terminator()
        if term.name is ops.I_Return:
            state = states[source.outs[0].operands[0].value]
            # Even a call outside the memory chain overwrites LR.
            if last_call is not None:
                state = join_states(ctx.block, (state, last_call))
            _return(ctx, source, state)
            continue
        if term.name is ops.I_Unreachable:
            dependency = input_state(term)
            producer = dependency.owner
            noreturn = isinstance(producer, Operation) and ops.is_noreturn_call(
                producer
            )
            policy = ctx.function.policy
            assert isinstance(policy, AArch64Policy)
            name = TRAP if policy.darwin and not noreturn else UNREACHABLE
            stop = new_mi_operation(name, ctx.block)
            add_mi_operand(stop, type_state, states[dependency])
            stop.add_result(type_state)
            continue
        if term.name is ops.I_IndirectBr:
            _inputs(ctx, new_mi_operation(i.I_BR, ctx.block), (term.operands[0].value,))
        elif term.name is I_JumpTable:
            _jump_table(ctx, source, term)
        elif len(source.outs) == 1:
            new_mi_operation(i.I_B, ctx.block)
        else:
            _branch(ctx, term.operands[0].value, source)
        for old in source.outs:
            dest = isel_block(ctx, old.dest)
            edge = ctx.block.add_successor(dest, [states[old.operands[0].value]])
            for operand in old.operands[1:]:
                isel_set_or_enqueue(ctx, edge.add_operand(), operand.value)
        copy_successor_probabilities(source, ctx.block)


def aarch64_select_instructions(
    source: MIFunction, policy: AArch64Policy
) -> MIFunction:
    """Preserve the incoming dependencies of ordinary integer transfers."""
    GenericPhase.SCALAR_CARRIERS.require(source, "aarch64_select_instructions")
    _check_leaf(source, before_legalization=False)
    if source.data_layout.index_size_bits() != 64:
        raise RefusedInputError(
            f"@{source.name}: AArch64 addresses need 64-bit indices"
        )
    ctx = isel_begin_function(Context, leaf_convention(source), source)
    ctx.function.policy = policy
    ctx.zero = ctx.entry.add_argument(FixedRegisterResult(r.R_XZR))
    arguments = iter(ctx.arguments)
    for arg, loc in zip(
        source.entry().arguments[1:],
        ctx.calling_convention.argument_locations,
        strict=True,
    ):
        if isinstance(loc, StackBlock):
            if arg.uses:
                ctx.value_map[arg] = _incoming(ctx, loc)
            continue
        selected = next(arguments)
        assert isinstance(selected.type, FixedRegisterResult)
        selected.type = boundary(source, arg, selected.type.register)
        ctx.value_map[arg] = selected
    if any(op.name is ops.I_Call for b in source.blocks for op in b):
        _save_link(ctx)
    if (
        not policy.darwin
        and _variadic(source)
        and any(
            op.name is ops.I_BuiltinCall
            and op.props(ops.BuiltinCallProperties).callee_name.split(".")[:2]
            == ["llvm", "va_start"]
            for b in source.blocks
            for op in b
        )
    ):
        _save_varargs(ctx, policy)
    _control_flow(ctx)
    while ctx.worklist:
        item = ctx.worklist.pop()
        assert isinstance(item, WorklistSSAValue)
        value = item.source_value
        result = ctx.value_map.get(value)
        if result is None:
            op = g.operation(value)
            ctx.block = isel_block(ctx, op.block)
            if op.name in CARRY_OPERATIONS:
                selected_value = _carry_value(ctx, value)
            else:
                selected_value = _RULES[op.name](ctx, op)
            if isinstance(selected_value, Forward):
                isel_set_or_enqueue(ctx, item.operand, selected_value.source_value)
                continue
            result = selected_value
            ctx.value_map[value] = result
        assert isinstance(result, Value)
        item.operand.set(result)
    assert source.module is not None
    _discard_unused_lifetimes(ctx.function)
    source.module.replace(source, ctx.function)
    return ctx.function
