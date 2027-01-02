"""Select integer functions from the return edge back to the entry arguments."""

from __future__ import annotations

from collections.abc import Callable

from ir.ir import Block, Operation, OperationName, OpOperand, Value
from ir_transform.placement import sink_definitions
from isel import matchers as g
from isel.calling_convention import StackBlock
from isel.carry_chain import CARRY_OPERATIONS
from isel.discarded_intrinsics import is_discarded_intrinsic, is_lifetime_marker
from isel.dynamic_stack import (
    has_dynamic_stack,
    is_dynamic_alloca,
    stack_intrinsic,
    thread_stack_pointer,
)
from isel.exceptions import function_exceptions
from isel.generic_ext_ops import (
    I_FMA,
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
from isel.generic_ops import (
    AllocaProperties,
    AtomicCmpXchgProperties,
    AtomicRMWProperties,
    BuiltinCallProperties,
    I_Alloca,
    I_AtomicCmpXchg,
    I_AtomicRMW,
    I_BitCast,
    I_Br,
    I_BSwap,
    I_BuiltinCall,
    I_Call,
    I_Constant,
    I_ExtractElement,
    I_ExtractValue,
    I_FAdd,
    I_FCmp,
    I_FConst,
    I_FDiv,
    I_Fence,
    I_FMul,
    I_FNeg,
    I_FPExt,
    I_FPToSI,
    I_FPToUI,
    I_FPTrunc,
    I_Freeze,
    I_FSub,
    I_Global,
    I_ICmp,
    I_IConst,
    I_IndirectBr,
    I_InlineAsmCall,
    I_InlineAsmCallBr,
    I_InsertElement,
    I_IntToPtr,
    I_Invoke,
    I_Load,
    I_Mul,
    I_PoisonValue,
    I_PtrToAddr,
    I_PtrToInt,
    I_Return,
    I_Select,
    I_SExt,
    I_ShuffleVector,
    I_SIToFP,
    I_Store,
    I_ThreadLocal,
    I_Trunc,
    I_UIToFP,
    I_UndefValue,
    I_Unreachable,
    I_VAArg,
    I_ZExt,
    IndicesProperties,
    MemoryAccessProperties,
    is_noreturn_call,
)
from isel.generic_print import type_text
from isel.generic_rewrite import GenericRewriteContext
from isel.inline_asm import pass_results
from isel.isel import (
    Forward,
    WorklistSSAValue,
    isel_begin_function,
    isel_block,
    isel_set_or_enqueue,
)
from isel.phases import GenericPhase
from isel.returns_twice import arrival_call
from isel.rewrite import Rewrites
from isel.wide_integers import MAX_WIDE_BITS
from llvm_ir.instructions import AtomicOrdering
from llvm_ir.types import FunctionType, IntegerType, PointerType, typ_double, typ_void
from mir.arbitrary import ARBITRARY, ARBITRARY_STATE, arbitrary_state, new_arbitrary
from mir.definition_order import definition_order
from mir.infinite_loops import LOOP_INFINITE
from mir.mifunction import (
    DYNAMIC_STACK,
    MIFunction,
    copy_successor_probabilities,
    is_landing_pad,
)
from mir.mioperation import (
    FixedRegisterResult,
    RegisterClassResult,
    add_mi_operand,
    new_mi_operation,
)
from mir.mistate import (
    STATE_JOIN,
    input_state,
    join_states,
    optional_input_state,
    state_result,
    type_state,
)
from mir.returns_twice import ABNORMAL_DISPATCH
from passes.refusal import RefusedInputError

from ..calls import SAVED_D, TRAP, UNREACHABLE
from ..gen import registers as r
from ..gen.instructions import (
    I_B,
    I_BR,
    I_FMOVDXr,
    I_FMOVWSr,
    I_FMOVXDr,
    I_SMULHrr,
    I_UMULHrr,
)
from ..instruction_lists import CRC32, LOADS
from ..policy import AArch64Policy
from ..thread_local import check_tls_calls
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
    _reverse,
    _select_link,
    _shift,
)
from .atomics import (
    atomic_bits,
    native_atomic_rmw,
)
from .calls import (
    _call,
    _frame_address,
    _get_rounding,
    _incoming,
    _is_return_address,
    _return,
    _save_link,
    _save_varargs,
    _tail_call,
    _thread_local,
    _tls_call,
    _trap,
    _va_arg,
    _va_copy,
    _va_start,
    clean_call_results,
    trap_immediate,
)
from .conditions import _boolean, _branch, _select, _wide_boolean
from .context import _SHIFT, Context, _inputs, _instruction, _materialize
from .dynamic_stack import stack_effect
from .floats import (
    float_binary,
    float_bitcast,
    float_constant,
    float_conversion,
    float_fused,
    float_intrinsic,
    float_negate,
    float_zero,
    is_copysign,
    is_float_bitcast,
    rounding_conversion,
    saturating_conversion,
)
from .inline_asm import constraints, select_asm, uses_vector_registers
from .lanes import element, shuffle, shuffle_mask
from .leaf import (
    CARRIERS,
    boundary,
    call_locations,
    call_result_registers,
    check_leaf_types,
    float_class,
    is_float_value,
    leaf_convention,
    only_without_code,
    prepare_vectors,
    value_class,
)
from .masks import blend, compare, lower_masks
from .matchers import _bits, _width, native_funnel
from .memory import (
    _alloca,
    _atomic_rmw,
    _cmpxchg,
    _discard_unused_lifetimes,
    _fence,
    _fixed_slot,
    _jump_table,
    _lifetime,
    _prefetch,
    _protect_arrays,
    _protect_stack,
    _q_bases,
    _transfer,
)
from .overflow import OVERFLOW_BIT
from .reductions import reduction
from .tail_calls import find_tail_calls
from .vector_fp import convert, select_vector
from .vector_legalize import (
    FLOAT_VECTOR_OPS,
    FP_CONVERSIONS,
    VECTOR_BINARY,
    lane_conversion,
    short_bits,
)
from .vectors import (
    binary,
    cast_lanes,
    float_arithmetic,
    funnel_width,
    native_cast,
    pool_vector,
    vector_builtin,
    vector_constant,
    vector_width,
)


def _bitcast(ctx: Context, op: Operation) -> Value | Forward:
    if is_float_bitcast(op):
        return float_bitcast(ctx, op)
    src = op.operands[0].value
    if is_float_value(src) or is_float_value(op.results[0]):
        return Forward(src)
    if not vector_width(src):
        if (
            g.matches(src, I_ZExt)
            and len(src.uses) == 1
            and g.value_type(narrow := g.data_inputs(g.operation(src))[0])
            == IntegerType(32)
        ):
            # FMOV of the W register clears the high half, as llc's: the
            # D register holds the value written to its S view.
            result = _instruction(ctx, I_FMOVWSr, narrow)
            typ = result.type
            assert isinstance(typ, RegisterClassResult)
            typ.register_class = r.CLS_FPR64
            typ.subregister_index = r.AArch64SubReg.ssub
            return result
        return _instruction(ctx, I_FMOVXDr, src)
    if not vector_width(op.results[0]):
        return _instruction(ctx, I_FMOVDXr, src)
    return Forward(src)


_RULES: dict[OperationName, Callable[[Context, Operation], Value | Forward]] = {
    I_BuiltinCall: _builtin,
    I_BSwap: lambda ctx, op: _reverse(ctx, op.operands[0].value, True),
    I_Alloca: _alloca,
    I_ICmp: _boolean,
    I_FCmp: _boolean,
    I_WideCompare: _wide_boolean,
    I_AddCarry: lambda ctx, op: _select_link(ctx, op)[0],
    I_SubBorrow: lambda ctx, op: _select_link(ctx, op)[0],
    I_Select: _select,
    I_IConst: _constant,
    I_FConst: float_constant,
    I_FAdd: float_binary,
    I_FSub: float_binary,
    I_FMul: float_binary,
    I_FDiv: float_binary,
    I_FNeg: float_negate,
    I_FMA: float_fused,
    **dict.fromkeys(
        (I_FPExt, I_FPTrunc, I_SIToFP, I_UIToFP, I_FPToSI, I_FPToUI),
        float_conversion,
    ),
    I_Global: _global,
    I_Constant: _block_address,
    I_BitCast: _bitcast,
    I_ExtractElement: element,
    I_InsertElement: element,
    I_ShuffleVector: shuffle,
    # The old value of a compare-exchange, which `_cmpxchg()` maps.
    I_ExtractValue: lambda _ctx, op: Forward(op.operands[0].value),
    I_PtrAdd: _binary,
    I_BitTest: _bit_test,
    ARBITRARY: lambda ctx, op: (
        float_zero(ctx, op.results[0])
        if is_float_value(op.results[0])
        else _materialize(ctx, 0, _width(op.results[0]))
    ),
    **dict.fromkeys(_REG, _binary),
    **dict.fromkeys(_SHIFT, _shift),
    I_Mul: _multiply,
    I_UMulHigh: lambda ctx, op: _instruction(ctx, I_UMULHrr, *g.data_inputs(op)),
    I_SMulHigh: lambda ctx, op: _instruction(ctx, I_SMULHrr, *g.data_inputs(op)),
    **dict.fromkeys(_DIVISION, _divide),
    I_Freeze: lambda _ctx, op: Forward(op.operands[0].value),
    I_PtrToAddr: _cast,
    I_PtrToInt: _cast,
    I_IntToPtr: _cast,
    I_Trunc: _cast,
    I_SExt: _cast,
    I_ZExt: _cast,
}


def _variadic(function: MIFunction) -> bool:
    decl = function.declaration
    return (
        decl is not None
        and isinstance(decl.value_type, FunctionType)
        and decl.value_type.variable_arguments
    )


def _check_leaf(function: MIFunction, *, before_legalization: bool) -> tuple[int, bool]:
    """Reject unsupported consumers before their address or global operands.
    Collect asm clobbers for the ABI while checking constraints. A
    standalone selection may have skipped the earlier check."""
    needs_fp = check_leaf_types(function, wide=before_legalization)
    order = definition_order(function.blocks)
    clobbers = 0
    for block in function.blocks[:-1]:
        for op in reversed(order[block]):
            if op.name in (I_InlineAsmCall, I_InlineAsmCallBr):
                clobbers |= constraints(op).clobbers
                needs_fp |= uses_vector_registers(op)
            else:
                _check_operation(function, op, before_legalization)
    return clobbers, needs_fp


def _check_operation(
    function: MIFunction, op: Operation, before_legalization: bool
) -> None:
    if op.name in (
        I_Return,
        I_ThreadLocal,
        I_Unreachable,
        I_Br,
        I_IndirectBr,
        I_JumpTable,
        STATE_JOIN,
        ARBITRARY_STATE,
        ABNORMAL_DISPATCH,
        LOOP_INFINITE,
    ):
        return
    if op.name in (I_Constant, I_UndefValue, I_PoisonValue) and vector_width(
        op.results[0]
    ):
        return
    if op.name in (I_PtrToAddr, I_PtrToInt, I_IntToPtr) and vector_width(op.results[0]):
        if vector_width(op.operands[0].value) != vector_width(op.results[0]):
            raise RefusedInputError(
                f"@{function.name}: unsupported AArch64 vector pointer width"
            )
        return
    if op.name is I_BitCast and not is_float_bitcast(op):
        src, dst = op.operands[0].value, op.results[0]
        if not (vector_width(src) or vector_width(dst)) or not all(
            vector_width(v) or g.value_type(v) in (IntegerType(64), typ_double)
            for v in (src, dst)
        ):
            raise RefusedInputError(f"@{function.name}: unsupported AArch64 bitcast")
    if op.name is I_Constant and shuffle_mask(op.results[0]):
        return
    if before_legalization and op.name in (I_UndefValue, I_PoisonValue):
        return
    if op.results and all(only_without_code(v) for v in op.results):
        return
    if op.name in (I_JoinIntegers, I_ExtractInteger) and (
        before_legalization or not op.results[0].uses
    ):
        # The parts of an i128 that arrives in registers, which wide integer
        # lowering passes to its users.
        return
    if op.name is I_VAArg:
        result = op.results[0]
        if not (
            is_float_value(result)
            or (
                isinstance(g.value_type(result), (IntegerType, PointerType))
                and _bits(result) <= 64
            )
        ):
            typ = g.value_type(op.results[0])
            raise RefusedInputError(
                f"@{function.name}: unsupported AArch64 va_arg {type_text(typ)}"
            )
        return
    if op.name in (I_Load, I_Store):
        access = op.props(MemoryAccessProperties)
        data = op.results[0] if op.name is I_Load else op.operands[0].value
        if vector_width(data) or short_bits(data):
            if access.ordering is not None:
                raise RefusedInputError(
                    f"@{function.name}: unsupported AArch64 atomic vector"
                )
            return
        if is_float_value(data):
            if access.ordering not in (
                None,
                AtomicOrdering.UNORDERED,
                AtomicOrdering.MONOTONIC,
            ):
                raise RefusedInputError(
                    f"@{function.name}: unsupported AArch64 atomic float {op.name.name}"
                )
            return
        bits = access.memory_bits or _bits(data)
        if access.ordering is not None and bits > 64:
            # llc pairs exclusive accesses (LDXP/STXP) or uses LDP/STP with
            # LSE2 and CASP; none is selected here yet.
            raise RefusedInputError(
                f"@{function.name}: unsupported AArch64 atomic {op.name.name} i{bits}"
            )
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
    if op.name is I_ExtractValue and g.matches(
        op.operands[0].value, I_InlineAsmCall, I_InlineAsmCallBr
    ):
        return
    if op.name is I_Fence:
        return
    if op.name in (I_AtomicRMW, I_AtomicCmpXchg):
        _check_lse(function, op)
        return
    if (
        op.name is I_ExtractValue
        and g.matches(op.operands[0].value, I_AtomicCmpXchg)
        and op.props(IndicesProperties).indices == (0,)
    ):
        return
    if op.name is I_BuiltinCall:
        name = op.props(BuiltinCallProperties).callee_name
        kind = name.split(".")[1] if name.startswith("llvm.") else ""
        if native_funnel(op) is not None or name.startswith(OVERFLOW_BIT):
            return
        if (
            vector_builtin(op) is not None
            or funnel_width(op)
            or reduction(op) is not None
        ):
            return
        if (
            float_intrinsic(op) is not None
            or is_copysign(op)
            or saturating_conversion(op) is not None
            or rounding_conversion(op) is not None
        ):
            return
        if name in CRC32:
            policy = function.policy
            assert isinstance(policy, AArch64Policy)
            props = g.call_properties(op)
            word = IntegerType(32)
            source = IntegerType(64) if name.endswith("x") else word
            if (
                "crc" in policy.features
                and props.function_type == FunctionType(word, (word, source), False)
                and not props.bundles
            ):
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
        if trap_immediate(op) is not None:
            return
        if name == "llvm.invariant.start.p0":
            args = g.call_arguments(op)
            if (
                len(args) == 2
                and g.pointer_address_space(args[1]) == 0
                and g.call_properties(op).function_type.return_type == PointerType(0)
                and not g.call_properties(op).bundles
            ):
                return
        if name == "llvm.get.rounding":
            props = g.call_properties(op)
            if (
                props.function_type == FunctionType(IntegerType(32), (), False)
                and not props.bundles
            ):
                return
        if name == "llvm.prefetch.p0":
            args = g.call_arguments(op)
            if (
                len(args) == 4
                and g.pointer_address_space(args[0]) == 0
                and g.int_constant(args[1]) in (0, 1)
                and g.int_constant(args[2]) in (0, 1, 2, 3)
                and g.int_constant(args[3]) in (0, 1)
                and not g.call_properties(op).bundles
            ):
                return
        if name == "llvm.stackprotector" and len(g.call_arguments(op)) == 2:
            return
        if name == "llvm.frameaddress.p0" or _is_return_address(name):
            props = g.call_properties(op)
            args = g.call_arguments(op)
            policy = function.policy
            assert isinstance(policy, AArch64Policy)
            if (
                props.function_type.return_type == PointerType(0)
                and not props.bundles
                and len(args) == 1
                and (depth := g.int_constant(args[0])) is not None
                and 0 <= depth <= 4096
                and (kind == "frameaddress" or "pauth" in policy.features)
            ):
                return
        if kind in ("va_start", "va_copy", "va_end", "stacksave", "stackrestore"):
            props = g.call_properties(op)
            args = g.call_arguments(op)
            result = PointerType(0) if kind == "stacksave" else typ_void
            count = {"stacksave": 0, "va_copy": 2}.get(kind, 1)
            if (
                name in (f"llvm.{kind}", f"llvm.{kind}.p0")
                and props.function_type.return_type == result
                and not props.function_type.variable_arguments
                and not props.bundles
                and len(args) == count
                and all(g.pointer_address_space(arg) == 0 for arg in args)
                and (kind != "va_start" or _variadic(function))
            ):
                return
        raise RefusedInputError(f"@{function.name}: unsupported AArch64 call @{name}")
    if op.name in (I_Call, I_Invoke):
        call_locations(function, op)
        return
    if op.name is I_Alloca:
        if not is_dynamic_alloca(op, function):
            _fixed_slot(function, op)
        elif (
            not op.props(AllocaProperties).dynamic_size_lowered
            or optional_input_state(op) is None
        ):
            raise RefusedInputError(
                f"@{function.name}: dynamic alloca requires lower_aarch64_allocas"
            )
        return
    if op.name is I_Constant and (before_legalization or _is_block_address(op)):
        return
    if (
        op.name in FP_CONVERSIONS
        and not lane_conversion(op)
        and not _selectable_conversion(op)
    ):
        types = " to ".join(
            type_text(g.value_type(v)) for v in (op.operands[0].value, op.results[0])
        )
        raise RefusedInputError(
            f"@{function.name}: unsupported AArch64 {op.name.name} {types}"
        )
    if op.name not in _RULES or op.name is I_Constant:
        raise RefusedInputError(
            f"@{function.name}: unsupported AArch64 operation {op.name.name}"
        )


def _selectable_conversion(op: Operation) -> bool:
    """A scalar conversion between float or double and an integer of at
    most 64 bits, or between float and double (`float_conversion()`)."""
    source, result = op.operands[0].value, op.results[0]
    if op.name in (I_FPExt, I_FPTrunc):
        return is_float_value(source) and is_float_value(result)
    number, integer = (
        (source, result)
        if op.name in (I_FPToSI, I_FPToUI)
        else (
            result,
            source,
        )
    )
    typ = g.value_type(integer)
    return is_float_value(number) and isinstance(typ, IntegerType) and typ.bits <= 64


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
    if op.name is I_AtomicRMW:
        props = op.props(AtomicRMWProperties)
        typ = g.value_type(op.results[0])
        what = f"atomicrmw {props.operation} {type_text(typ)}"
        native = native_atomic_rmw(props.operation, typ, True)
        align = props.align
    else:
        cmpxchg = op.props(AtomicCmpXchgProperties)
        typ = g.value_type(op.operands[1].value)
        what = f"cmpxchg {type_text(typ)}"
        native = atomic_bits(typ) is not None and all(
            isinstance(use, OpOperand) and use.owner.name is I_ExtractValue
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


def check_aarch64_leaf(
    function: MIFunction, after_split: Rewrites[GenericRewriteContext]
) -> None:
    GenericPhase.VECTOR_PIECES.enter(function)
    lower_masks(function)
    prepare_vectors(function, after_split)
    _, has_vectors = _check_leaf(function, before_legalization=True)
    if has_vectors:
        for block in function.blocks:
            for op in list(block.operations):
                if (
                    op.name is I_Constant
                    and not shuffle_mask(op.results[0])
                    and (size := vector_width(op.results[0]))
                ):
                    pool_vector(function, op, size)


def _effects(
    ctx: Context, entry: Block, order: list[Operation], states: dict[Value, Value]
) -> Value | None:
    """Map states in definition order and return the last call's state."""
    states[entry.arguments[0]] = ctx.block.arguments[0]
    if entry is ctx.source.entry() and ctx.after_saves is not None:
        states[entry.arguments[0]] = ctx.after_saves
    initial = previous_call = states[entry.arguments[0]]
    saved = False
    q_bases = None
    for op in order:
        if (
            op.name is I_Alloca and is_dynamic_alloca(op, ctx.source)
        ) or stack_intrinsic(op):
            if (
                op.name is I_Alloca
                and saved
                and entry is ctx.source.entry()
                and g.int_constant(op.operands[0].value) is not None
            ):
                raise RefusedInputError(
                    f"@{ctx.source.name}: over-aligned alloca after llvm.stacksave"
                )
            saved |= stack_intrinsic(op) == "stacksave"
            dependency = join_states(
                ctx.block, (states[input_state(op)], previous_call)
            )
            previous_call = state = stack_effect(ctx, op, dependency)
        elif op.name is I_BuiltinCall:
            # Intrinsics without code pass their state on; some have none
            # (isel/call_state.py).
            source = optional_input_state(op)
            if source is None or not any(v.type is type_state for v in op.results):
                continue
            state = states[source]
            callee = op.props(BuiltinCallProperties).callee_name
            if callee.split(".")[:2] == ["llvm", "va_start"]:
                state = _va_start(ctx, op, state)
            elif callee.split(".")[:2] == ["llvm", "va_copy"]:
                state = _va_copy(ctx, op, state)
            elif callee == "llvm.frameaddress.p0" or _is_return_address(callee):
                state = _frame_address(
                    ctx, op, state, return_address=_is_return_address(callee)
                )
            elif callee == "llvm.invariant.start.p0":
                # Only invariant.end can inspect the descriptor. It too
                # disappears, even if a block argument carries it there.
                ctx.value_map[op.results[0]] = new_arbitrary(ctx.block, r.CLS_GPR64)
            elif callee == "llvm.prefetch.p0":
                state = _prefetch(ctx, op, state)
            elif callee == "llvm.stackprotector":
                state = _protect_stack(ctx, op, state)
            elif is_lifetime_marker(callee):
                state = _lifetime(ctx, op, state)
            elif trap_immediate(op) is not None:
                state = _trap(ctx, op, state)
            elif callee == "llvm.get.rounding":
                state = _get_rounding(ctx, op, state)
        elif op.name in (I_InlineAsmCall, I_InlineAsmCallBr):
            dependency = join_states(
                ctx.block, (states[input_state(op)], previous_call)
            )
            previous_call = state = select_asm(ctx, op, dependency)
        elif op.name is I_ThreadLocal:
            previous_call = _thread_local(ctx, op, previous_call)
            continue
        elif op.name in (I_Call, I_Invoke):
            # Otherwise independent calls can reuse the same outgoing slots.
            source = optional_input_state(op)
            dependency = (
                previous_call
                if source is None
                else join_states(ctx.block, (states[source], previous_call))
            )
            if ctx.tail_calls.get(entry) is op:
                # Jumped to at the return (_tail_call()), where its state
                # ends the block.
                states[state_result(op)] = dependency
                continue
            previous_call = state = _call(ctx, op, dependency)
            if not any(v.type is type_state for v in op.results):
                continue
        elif op.name is STATE_JOIN:
            state = join_states(ctx.block, (states[o.value] for o in op.operands))
        elif op.name is ARBITRARY_STATE:
            state = arbitrary_state(ctx.function)
        elif op.name is I_VAArg:
            state = _va_arg(ctx, op, states[input_state(op)])
        elif op.name in (I_Load, I_Store):
            if q_bases is None:
                data = op.results[0] if op.name is I_Load else op.operands[0].value
                if vector_width(data) == 128:
                    q_bases = _q_bases(order)
            state = _transfer(
                ctx, op, states[input_state(op)], q_bases.get(op) if q_bases else None
            )
        elif op.name is I_Fence:
            state = _fence(ctx, op, states[input_state(op)])
        elif op.name is I_AtomicRMW:
            state = _atomic_rmw(ctx, op, states[input_state(op)])
        elif op.name is I_AtomicCmpXchg:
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
        call = arrival_call(source)
        for arg in source.arguments[1:]:
            if is_landing_pad(source):
                # The selector can be the only remaining argument.
                reg = r.R_X1 if _width(arg) == 32 else r.R_X0
                ctx.value_map[arg] = block.add_argument(boundary(ctx.source, arg, reg))
                continue
            incoming = None if call is None else g.incoming_value(arg, call.block)
            if incoming is not None and incoming.owner is call:
                data = [v for v in call.results if v.type is not type_state]
                reg = call_result_registers(call)[data.index(incoming)]
                ctx.value_map[arg] = block.add_argument(boundary(ctx.source, arg, reg))
                continue
            if is_float_value(arg):
                ctx.value_map[arg] = block.add_argument(
                    RegisterClassResult(float_class(arg))
                )
                continue
            if width := vector_width(arg):
                cls = r.CLS_FPR64 if width == 64 else r.CLS_FPR128
                ctx.value_map[arg] = block.add_argument(RegisterClassResult(cls))
                continue
            result = RegisterClassResult(r.CLS_GPR64)
            if _width(arg) == 32:
                result.subregister_index = r.AArch64SubReg.sub_32
            ctx.value_map[arg] = block.add_argument(result)
    # ARBITRARY_STATE lives in the entry block and can feed any block.
    states: dict[Value, Value] = {}
    order = definition_order(ctx.source.blocks)
    for source in blocks:
        # SP threading reads the same definition order as the state walk.
        if ctx.function.has_property(DYNAMIC_STACK):
            source.operations[:] = order[source]
        ctx.block = isel_block(ctx, source)
        last_call = _effects(ctx, source, order[source], states)
        term = source.terminator()
        loaded: Value | None = None
        if term.name is I_Return:
            state = states[source.outs[0].operands[0].value]
            # Even a call outside the memory chain overwrites LR.
            if last_call is not None:
                state = join_states(ctx.block, (state, last_call))
            if (call := ctx.tail_calls.get(source)) is not None:
                # The call's own state, if the block does not end in it.
                state = join_states(ctx.block, (state, states[state_result(call)]))
                _tail_call(ctx, source, call, state)
            else:
                _return(ctx, source, state)
            continue
        if term.name is I_Unreachable:
            dependency = input_state(term)
            producer = dependency.owner
            noreturn = isinstance(producer, Operation) and (
                is_noreturn_call(producer)
                or (
                    producer.name is I_BuiltinCall
                    and trap_immediate(producer) not in (None, 0xF000)
                )
            )
            policy = ctx.function.policy
            assert isinstance(policy, AArch64Policy)
            name = TRAP if policy.darwin and not noreturn else UNREACHABLE
            stop = new_mi_operation(name, ctx.block)
            add_mi_operand(stop, type_state, states[dependency])
            stop.add_result(type_state)
            continue
        if term.name is ABNORMAL_DISPATCH:
            new_mi_operation(ABNORMAL_DISPATCH, ctx.block)
        elif term.name is LOOP_INFINITE:
            new_mi_operation(LOOP_INFINITE, ctx.block)
        elif term.name in (I_Invoke, I_InlineAsmCallBr):
            # The call emitted by _effects already ends this block.
            pass
        elif term.name is I_IndirectBr:
            _inputs(ctx, new_mi_operation(I_BR, ctx.block), (term.operands[0].value,))
        elif term.name is I_JumpTable:
            outgoing = {states[old.operands[0].value] for old in source.outs}
            assert len(outgoing) == 1
            loaded = _jump_table(ctx, source, term, outgoing.pop())
        elif len(source.outs) == 1:
            new_mi_operation(I_B, ctx.block)
        else:
            _branch(ctx, term.operands[0].value, source)
        for old in source.outs:
            dest = isel_block(ctx, old.dest)
            state = loaded if loaded is not None else states[old.operands[0].value]
            edge = ctx.block.add_successor(dest, [state])
            for operand in old.operands[1:]:
                if (
                    term.name is ABNORMAL_DISPATCH or is_landing_pad(old.dest)
                ) and operand.value.owner.name is ARBITRARY:
                    edge.add_operand(new_arbitrary(ctx.block, r.CLS_GPR64))
                else:
                    isel_set_or_enqueue(ctx, edge.add_operand(), operand.value)
        copy_successor_probabilities(source, ctx.block)


def aarch64_select_instructions(
    source: MIFunction, policy: AArch64Policy
) -> MIFunction:
    """Preserve the incoming dependencies of ordinary integer transfers."""
    GenericPhase.SCALAR_CARRIERS.require(source, "aarch64_select_instructions")
    clobbers, needs_fp = _check_leaf(source, before_legalization=False)
    if source.data_layout.index_size_bits() != 64:
        raise RefusedInputError(
            f"@{source.name}: AArch64 addresses need 64-bit indices"
        )
    convention = leaf_convention(source)
    if needs_fp and not policy.fp_registers:
        raise RefusedInputError(f"@{source.name}: float values without FP registers")
    if needs_fp or clobbers & r.FP_UNITS:
        if "fp-armv8" not in policy.features:
            raise RefusedInputError(f"@{source.name}: FP clobber without fp-armv8")
        convention.callee_saves.extend(SAVED_D)
    ctx = isel_begin_function(Context, convention, source)
    ctx.function.policy = policy
    ctx.function.constant_pool = list(source.constant_pool)
    ctx.function.exceptions = function_exceptions(source)
    if ctx.function.exceptions is None and any(
        is_landing_pad(b) for b in source.blocks
    ):
        raise RefusedInputError(f"@{source.name}: unsupported landing pad personality")
    ctx.zero = ctx.entry.add_argument(FixedRegisterResult(r.R_XZR))
    arguments = iter(ctx.arguments)
    for arg, loc in zip(
        source.entry().arguments[1:],
        ctx.calling_convention.argument_locations,
        strict=True,
    ):
        if isinstance(loc, StackBlock):
            if arg.uses:
                ctx.value_map[arg] = _incoming(ctx, loc, value_class(arg))
            continue
        selected = next(arguments)
        assert isinstance(selected.type, FixedRegisterResult)
        selected.type = boundary(source, arg, selected.type.register)
        ctx.value_map[arg] = selected
    # Only generic addresses are still free to move. The resolver call
    # itself must be ordered with the local calls and the LR restore.
    resolvers = [
        op
        for block in source.blocks
        for op in block
        if op.name is I_ThreadLocal and _tls_call(op, policy)
    ]
    sink_definitions(source, resolvers)
    ctx.tail_calls = find_tail_calls(source, policy)
    jumps = set(ctx.tail_calls.values())
    if (
        resolvers
        or clobbers & r.R_LR.register_units
        or any(
            op.name in (I_Call, I_Invoke) and op not in jumps
            for b in source.blocks
            for op in b
        )
    ):
        _save_link(ctx)
    if (
        not policy.darwin
        and _variadic(source)
        and any(
            op.name is I_BuiltinCall
            and op.props(BuiltinCallProperties).callee_name.split(".")[:2]
            == ["llvm", "va_start"]
            for b in source.blocks
            for op in b
        )
    ):
        _save_varargs(ctx, policy)
    if has_dynamic_stack(source):
        ctx.function.add_property(DYNAMIC_STACK)
    _control_flow(ctx)
    thread_stack_pointer(ctx, ctx.stack_accesses, r.R_SP)
    while ctx.worklist:
        item = ctx.worklist.pop()
        assert isinstance(item, WorklistSSAValue)
        value = item.source_value
        result = ctx.value_map.get(value)
        if result is None:
            op = g.operation(value)
            ctx.block = isel_block(ctx, op.block)
            if op.name in (I_Constant, I_UndefValue, I_PoisonValue) and vector_width(
                value
            ):
                selected_value = vector_constant(ctx, value)
            elif op.name in FLOAT_VECTOR_OPS and vector_width(value):
                selected_value = float_arithmetic(ctx, op)
            elif op.name in VECTOR_BINARY and vector_width(value):
                fused = blend(ctx, op)
                selected_value = fused or binary(ctx, op)
            elif op.name in FP_CONVERSIONS and vector_width(value):
                selected_value = convert(ctx, op)
            elif op.name is I_Select and vector_width(value):
                selected_value = select_vector(ctx, op)
            elif native_cast(op):
                selected_value = cast_lanes(ctx, op)
            elif op.name is I_SExt and vector_width(value):
                selected_value = compare(ctx, op)
            elif op.name in CARRY_OPERATIONS:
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
    clean_call_results(ctx)
    assert source.module is not None
    for asm in ctx.asm_gotos:
        if len(asm.results) > 1:
            pass_results(asm.block, asm.results[1:])
    check_tls_calls(ctx.function)
    _discard_unused_lifetimes(ctx.function)
    _protect_arrays(ctx)
    source.module.replace(source, ctx.function)
    return ctx.function
