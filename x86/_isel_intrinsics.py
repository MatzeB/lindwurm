"""Select the intrinsics that are one or two instructions on x86-64, or a
libm call, for x86/isel.py.

Only the baseline ISA is used, as nothing here sees the subtarget features
yet: no LZCNT, TZCNT, POPCNT or ROUNDSD. The forms follow LLVM's:

- `ctlz` is BSR, which leaves its destination alone for a zero source (the
  tied `fallback` operand), then XOR with width-1 turns the bit index into the
  count. A fallback of 2*width-1 makes that 64 for a zero i64. An i8 is
  zero-extended and counted in 32 bits.
- `cttz` is BSF with the width as fallback. For i8 and i16, a bit set just
  above the width ends the search there instead.
- `bswap` is BSWAP, or for i16 a rotation by eight.
- `bitreverse` is `bswap`, then nibbles, pairs of bits and bits swapped with
  masks, shifts and OR, as LLVM expands it without GFNI.
- `{s,u}{add,sub,mul}.with.overflow` is the arithmetic instruction with SETO,
  or SETB for an unsigned sum or difference. The `{iN, i1}` result goes to
  `ISelContext.aggregate_parts` like any struct (`x86/_isel_eh.py`).
- `floor`, `ceil`, `trunc`, `rint`, `nearbyint`, `round` and the other
  functions of `_LIBM` call libm, whose functions have the same semantics.
- `trap` right before `unreachable` is left to the `ud2` of `unreachable`.
- `invariant.start` gives an unspecified pointer that only `invariant.end`
  reads, which is discarded (`_DISCARDED_INTRINSICS`).

Where zero is poison for `ctlz` or `cttz`, the fallback is an ARBITRARY value.
"""

from __future__ import annotations

from ir.ir import Block, Value
from isel import generic as g
from isel import generic_ops
from isel.isel import (
    Forward,
    isel_map_state,
    isel_map_value,
    isel_parent,
    isel_temporary_block,
)
from llvm_ir.constants import ConstantInt as LLVMConstantInt
from llvm_ir.function import Function as LLVMFunction
from llvm_ir.instructions import TailCallKind
from llvm_ir.linkage import Linkage
from llvm_ir.types import FunctionType, IntegerType, PointerType, StructType
from llvm_ir.types import Type as LLVMType
from mir.mioperation import MIOperationName, new_mi_operation

from . import isel
from .gen import instructions as insn
from .gen.registers import CLS_GR64
from .isel_context import X86ISel
from .operands import CCODE, add_reg_op, add_reg_res

# Intrinsics that are the libm function of the same name: `llvm.floor.f64`
# calls `floor`, `llvm.floor.f32` calls `floorf`.
_LIBM = frozenset(
    (
        "ceil",
        "cos",
        "exp",
        "exp2",
        "floor",
        "log",
        "log10",
        "log2",
        "nearbyint",
        "pow",
        "rint",
        "round",
        "sin",
        "tan",
        "trunc",
    )
)

_BSR = {16: insn.I_BSR16rr, 32: insn.I_BSR32rr, 64: insn.I_BSR64rr}
_BSF = {32: insn.I_BSF32rr, 64: insn.I_BSF64rr}

# The instruction and the condition of its overflow, by intrinsic and width.
_OVERFLOW: dict[str, tuple[dict[int, MIOperationName], CCODE]] = {
    "sadd": (
        {8: insn.I_ADD8rr, 16: insn.I_ADD16rr, 32: insn.I_ADD32rr, 64: insn.I_ADD64rr},
        CCODE.OVERFLOW,
    ),
    "uadd": (
        {8: insn.I_ADD8rr, 16: insn.I_ADD16rr, 32: insn.I_ADD32rr, 64: insn.I_ADD64rr},
        CCODE.BELOW,
    ),
    "ssub": (
        {8: insn.I_SUB8rr, 16: insn.I_SUB16rr, 32: insn.I_SUB32rr, 64: insn.I_SUB64rr},
        CCODE.OVERFLOW,
    ),
    "usub": (
        {8: insn.I_SUB8rr, 16: insn.I_SUB16rr, 32: insn.I_SUB32rr, 64: insn.I_SUB64rr},
        CCODE.BELOW,
    ),
    "smul": (
        {16: insn.I_IMUL16rr, 32: insn.I_IMUL32rr, 64: insn.I_IMUL64rr},
        CCODE.OVERFLOW,
    ),
    # MUL: the low half in RAX or EAX, OF set when the high half is not zero.
    "umul": ({32: insn.I_MUL32r, 64: insn.I_MUL64r}, CCODE.OVERFLOW),
}


def _integer_bits(source_type: LLVMType, name: str) -> int:
    if not isinstance(source_type, IntegerType) or source_type.bits not in (
        8,
        16,
        32,
        64,
    ):
        raise ValueError(f"Unsupported type in {name}: {source_type}")
    return source_type.bits


def _zero_is_poison(llvm_call: g.SourceValue, name: str) -> bool:
    flag = g.call_arguments(llvm_call)[1]
    if not isinstance(g.payload(flag), LLVMConstantInt):
        raise ValueError(f"Invalid {name}: the zero flag is not a constant")
    return g.attr(flag, "value") != 0


def _binary_immediate(
    op: MIOperationName, block: Block, value: Value, imm: int
) -> Value:
    operation = new_mi_operation(op, block, op.properties_type(src2=imm))
    add_reg_op(operation, op.OP_src1, value)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _bit_scan(
    ctx: X86ISel,
    op: MIOperationName,
    block: Block,
    source: g.SourceValue,
    fallback: int | None,
) -> Value:
    """BSR or BSF of `source`, giving `fallback` for zero: an ARBITRARY value
    when None."""
    operation = new_mi_operation(op, block)
    fallback_value = (
        isel.isel_undef_value(ctx, CLS_GR64)
        if fallback is None
        else isel._isel_constant(ctx, fallback, 32)
    )
    add_reg_op(operation, op.OP_fallback, fallback_value)
    if g.is_selected(source, ctx.function):
        add_reg_op(operation, op.OP_src, source)
    else:
        isel._isel_reg_op(ctx, operation, op.OP_src, source)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _ctlz(ctx: X86ISel, llvm_call: g.SourceValue, name: str) -> Value:
    bits = _integer_bits(g.value_type(llvm_call), name)
    fallback = None if _zero_is_poison(llvm_call, name) else 2 * bits - 1
    block = isel_parent(ctx, llvm_call)
    source: g.SourceValue = g.call_arguments(llvm_call)[0]
    if bits == 8:
        source = isel._isel_extended(ctx, block, source, 8, 32, signed=False)
    index = _bit_scan(ctx, _BSR[32 if bits == 8 else bits], block, source, fallback)
    xor = insn.I_XOR64ri32 if bits == 64 else insn.I_XOR32ri
    return _binary_immediate(xor, block, index, bits - 1)


def _cttz(ctx: X86ISel, llvm_call: g.SourceValue, name: str) -> Value:
    bits = _integer_bits(g.value_type(llvm_call), name)
    zero_is_poison = _zero_is_poison(llvm_call, name)
    block = isel_parent(ctx, llvm_call)
    source_value = g.call_arguments(llvm_call)[0]
    if bits >= 32:
        fallback = None if zero_is_poison else bits
        return _bit_scan(ctx, _BSF[bits], block, source_value, fallback)
    # Whatever the register holds above the width lies above the lowest set
    # bit of a value that is not zero.
    if zero_is_poison:
        return _bit_scan(ctx, _BSF[32], block, source_value, None)
    source = isel._isel_value_now(ctx, source_value)
    assert source is not None
    marked = _binary_immediate(insn.I_OR32ri, block, source, 1 << bits)
    return _bit_scan(ctx, _BSF[32], block, marked, None)


def _bswap(ctx: X86ISel, llvm_call: g.SourceValue, name: str) -> Value:
    bits = _integer_bits(g.value_type(llvm_call), name)
    block = isel_parent(ctx, llvm_call)
    (source_value,) = g.call_arguments(llvm_call)
    if bits == 16:
        op = insn.I_ROL16ri
        operation = new_mi_operation(op, block, op.properties_type(src2=8))
        isel._isel_reg_op(ctx, operation, op.OP_src1, source_value)
        result = add_reg_res(operation, op.RES_dst)
        add_reg_res(operation, op.RES_EFLAGS)
        return result
    if bits == 8:
        raise ValueError(f"Invalid {name}")
    op = insn.I_BSWAP64r if bits == 64 else insn.I_BSWAP32r
    operation = new_mi_operation(op, block)
    isel._isel_reg_op(ctx, operation, op.OP_src, source_value)
    return add_reg_res(operation, op.RES_dst)


def _combine(op: MIOperationName, block: Block, first: Value, second: Value) -> Value:
    operation = new_mi_operation(op, block)
    add_reg_op(operation, op.OP_src1, first)
    add_reg_op(operation, op.OP_src2, second)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _bitreverse(ctx: X86ISel, llvm_call: g.SourceValue, name: str) -> Value:
    bits = _integer_bits(g.value_type(llvm_call), name)
    block = isel_parent(ctx, llvm_call)
    (source_value,) = g.call_arguments(llvm_call)
    if bits == 8:
        value = isel._isel_value_now(ctx, source_value)
        assert value is not None
    else:
        value = _bswap(ctx, llvm_call, name)
    wide = bits == 64
    shl = insn.I_SHL64ri if wide else insn.I_SHL32ri
    shr = insn.I_SHR64ri if wide else insn.I_SHR32ri
    or_ = insn.I_OR64rr if wide else insn.I_OR32rr
    # Swap nibbles, then pairs of bits, then bits:
    # ((v & m) << s) | ((v >> s) & m). The masks keep what the register
    # holds above a narrow value out of it.
    for shift, pattern in ((4, 0x0F), (2, 0x33), (1, 0x55)):
        mask = int.from_bytes(bytes([pattern]) * (bits // 8), "little")
        if wide:
            mask_value = isel._isel_constant(ctx, mask, 64)
            low = _combine(insn.I_AND64rr, block, value, mask_value)
        else:
            low = _binary_immediate(insn.I_AND32ri, block, value, mask)
        low = _binary_immediate(shl, block, low, shift)
        high = _binary_immediate(shr, block, value, shift)
        if wide:
            high = _combine(insn.I_AND64rr, block, high, mask_value)
        else:
            high = _binary_immediate(insn.I_AND32ri, block, high, mask)
        value = _combine(or_, block, low, high)
    return value


def _with_overflow(
    ctx: X86ISel, llvm_call: g.SourceValue, name: str, kind: str
) -> tuple[Value, Value]:
    source_type = g.value_type(llvm_call)
    if not isinstance(source_type, StructType) or len(source_type.contained_types) != 2:
        raise ValueError(f"Invalid {name}")
    bits = _integer_bits(source_type.contained_types[0], name)
    forms, condition = _OVERFLOW[kind]
    op = forms.get(bits)
    if op is None:
        raise ValueError(f"Unsupported width in {name}")
    block = isel_parent(ctx, llvm_call)
    first, second = g.call_arguments(llvm_call)
    operation = new_mi_operation(op, block)
    if op is insn.I_MUL64r:
        isel._isel_reg_op(ctx, operation, op.OP_RAX, first)
        isel._isel_reg_op(ctx, operation, op.OP_src1, second)
        value = add_reg_res(operation, op.RES_RAX)
        add_reg_res(operation, op.RES_RDX)
    elif op is insn.I_MUL32r:
        isel._isel_reg_op(ctx, operation, op.OP_EAX, first)
        isel._isel_reg_op(ctx, operation, op.OP_src1, second)
        value = add_reg_res(operation, op.RES_EAX)
        add_reg_res(operation, op.RES_EDX)
    else:
        isel._isel_reg_op(ctx, operation, op.OP_src1, first)
        isel._isel_reg_op(ctx, operation, op.OP_src2, second)
        value = add_reg_res(operation, op.RES_dst)
    flags = add_reg_res(operation, op.RES_EFLAGS)
    return value, isel._setcc(ctx, block, flags, condition)


def _libm_call(
    ctx: X86ISel, llvm_call: g.SourceValue, function_name: str
) -> tuple[Value | Forward, Value]:
    block = isel_temporary_block(ctx, llvm_call)
    function_type = FunctionType(
        g.value_type(llvm_call),
        tuple(g.value_type(arg) for arg in g.call_arguments(llvm_call)),
        False,
    )
    function = LLVMFunction(
        type=PointerType(0),
        name=function_name,
        linkage=Linkage.EXTERNAL,
        value_type=function_type,
    )
    call = g.emit(
        block,
        generic_ops.I_Call,
        function_type.return_type,
        (function, *g.call_arguments(llvm_call)),
        function_type=function_type,
        num_arguments=len(g.call_arguments(llvm_call)),
        tail_kind=TailCallKind.NONE,
        argument_attributes=(),
        return_attributes=(),
        attributes=(),
        attribute_groups=(),
        calling_convention=0,
        bundles=[],
        forwards_variadic_arguments=False,
    )
    state, result = isel._isel_call(ctx, call, state_anchor=llvm_call)
    assert result is not None
    isel_map_state(ctx, llvm_call, state)
    return state, result


def _next_instruction(llvm_call: g.SourceValue) -> g.SourceValue:
    source_block = g.value_block(llvm_call)
    assert isinstance(source_block, Block)
    instructions = source_block.operations
    return instructions[instructions.index(g.operation(llvm_call)) + 1]


def select_intrinsic(
    ctx: X86ISel, llvm_call: g.SourceValue, name: str
) -> tuple[Value | Forward, Value | None] | None:
    """The state and value of the intrinsic `name`, or None when it is not
    one of this module's."""
    parts = name.split(".")
    base = parts[1] if len(parts) > 1 else ""
    if base in ("ctlz", "cttz", "bswap", "bitreverse"):
        select = {
            "ctlz": _ctlz,
            "cttz": _cttz,
            "bswap": _bswap,
            "bitreverse": _bitreverse,
        }[base]
        result = select(ctx, llvm_call, name)
    elif base in _OVERFLOW and parts[2:4] == ["with", "overflow"]:
        if g.result_value(llvm_call) not in ctx.aggregate_parts:
            ctx.aggregate_parts[g.result_value(llvm_call)] = _with_overflow(
                ctx, llvm_call, name, base
            )
        return isel._isel_builtin_state(ctx, llvm_call), None
    elif base in _LIBM and len(parts) == 3 and parts[2] in ("f32", "f64"):
        function_name = base + ("f" if parts[2] == "f32" else "")
        state, result = _libm_call(ctx, llvm_call, function_name)
        isel_map_value(ctx, llvm_call, result)
        return state, result
    elif base == "trap":
        if not g.matches(_next_instruction(llvm_call), generic_ops.I_Unreachable):
            raise ValueError("llvm.trap is only supported before unreachable")
        return isel._isel_builtin_state(ctx, llvm_call), None
    elif base == "invariant" and parts[2:3] == ["start"]:
        result = isel.isel_undef_value(ctx, CLS_GR64)
    else:
        return None
    isel_map_value(ctx, llvm_call, result)
    return isel._isel_builtin_state(ctx, llvm_call), result
