"""NEON choices for the shared fixed-vector legalizer.

Pieces use one D or Q register. Padding belongs only to the
register representation. The memory and ABI boundaries keep their own
widths. The caller checks the NEON feature and excludes scalable types
before asking the shared pass to split a graph.
"""

from __future__ import annotations

from ir.ir import Operation, OperationName, Value
from isel import matchers as g
from isel.generic_build import build_splat, build_value, function_of
from isel.generic_ext_ops import I_FMA
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    I_Add,
    I_And,
    I_AShr,
    I_BitCast,
    I_BuiltinCall,
    I_Call,
    I_Constant,
    I_ExtractElement,
    I_FAdd,
    I_FCmp,
    I_FDiv,
    I_FMul,
    I_FNeg,
    I_FPExt,
    I_FPToSI,
    I_FPToUI,
    I_FPTrunc,
    I_Freeze,
    I_FSub,
    I_ICmp,
    I_InsertElement,
    I_IntToPtr,
    I_Invoke,
    I_Load,
    I_LShr,
    I_Mul,
    I_Or,
    I_PtrToAddr,
    I_PtrToInt,
    I_SDiv,
    I_Select,
    I_SExt,
    I_Shl,
    I_ShuffleVector,
    I_SIToFP,
    I_SRem,
    I_Store,
    I_Sub,
    I_Trunc,
    I_UDiv,
    I_UIToFP,
    I_URem,
    I_Xor,
    I_ZExt,
    LLVMValueType,
)
from isel.rewrite_utils import replace_pure
from isel.vector_legalize import (
    OperationAction,
    TypeAction,
    VectorLegalizationPolicy,
)
from llvm_ir.constants import ConstantInt, ConstantVector
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType, PointerType, VectorType, typ_double, typ_float
from mir.mioperation import MIOperationName

VECTOR_BINARY: dict[OperationName, str] = {
    I_Add: "add",
    I_Sub: "sub",
    I_Mul: "mul",
    I_And: "and",
    I_Or: "orr",
    I_Xor: "eor",
    I_Shl: "shl",
    I_LShr: "ushr",
    I_AShr: "sshr",
}
FLOAT_VECTOR_OPS: dict[OperationName, str] = {
    I_FAdd: "fadd",
    I_FSub: "fsub",
    I_FDiv: "fdiv",
    I_FMul: "fmul",
    I_FNeg: "fneg",
    I_FMA: "fmla",
}
FP_CONVERSIONS: dict[OperationName, str] = {
    I_FPExt: "fcvtl",
    I_FPTrunc: "fcvtn",
    I_FPToSI: "fcvtzs",
    I_FPToUI: "fcvtzu",
    I_SIToFP: "scvtf",
    I_UIToFP: "ucvtf",
}


def lane_conversion(op: Operation) -> bool:
    """NEON converts S or D lanes. Keep i64 to float on the scalar
    path since an intermediate double could round twice."""
    if op.name not in FP_CONVERSIONS:
        return False
    src, dst = g.value_type(op.operands[0].value), g.value_type(op.results[0])
    if not isinstance(src, VectorType) or not isinstance(dst, VectorType):
        return False
    if src.num_elements == 1:
        return {src.element_type, dst.element_type} == {typ_double, IntegerType(64)}
    if op.name in (I_FPExt, I_FPTrunc):
        return bool(float_lane(src) and float_lane(dst))
    to_float = op.name in (I_SIToFP, I_UIToFP)
    number, integer = (dst, src) if to_float else (src, dst)
    lane = integer.element_type
    # An odd i64 result would leave one float in a sub-D piece.
    if (
        not to_float
        and lane == IntegerType(64)
        and float_lane(number) == 32
        and src.num_elements % 2
    ):
        return False
    return (
        isinstance(lane, IntegerType)
        and lane.bits in (32, 64)
        and float_lane(number) in (32, 64)
        and not (to_float and lane.bits > float_lane(number))
    )


VECTOR_TRANSFERS = frozenset(
    (
        I_BitCast,
        I_Freeze,
        I_Load,
        I_Store,
        I_ShuffleVector,
        I_InsertElement,
        I_ExtractElement,
        I_PtrToAddr,
        I_PtrToInt,
        I_IntToPtr,
    )
)


def native_integer_vector(typ: VectorType) -> bool:
    """One integer D or Q value, including the one-lane D view."""
    lane = typ.element_type
    return (
        not typ.scalable
        and isinstance(lane, IntegerType)
        and lane.bits in (8, 16, 32, 64)
        and lane.bits * typ.num_elements in (64, 128)
    )


def float_lane(typ: VectorType) -> int:
    if typ.element_type is typ_float:
        return 32
    if typ.element_type is typ_double:
        return 64
    return 0


def pointer_pair(typ: VectorType) -> bool:
    """Two integral addresses in a Q register, in address space zero."""
    return (
        not typ.scalable
        and typ.num_elements == 2
        and isinstance(typ.element_type, PointerType)
        and typ.element_type.address_space_id == 0
    )


def _short_bits(typ: VectorType) -> int:
    if (
        not typ.scalable
        and typ.num_elements in (2, 4)
        and isinstance(typ.element_type, IntegerType)
        and typ.element_type.bits in (8, 16)
    ):
        bits = typ.num_elements * typ.element_type.bits
        return bits if bits < 64 else 0
    return 0


def short_bits(value: Value) -> int:
    typ = value.type
    if isinstance(typ, LLVMValueType) and isinstance(typ.llvm_type, VectorType):
        return _short_bits(typ.llvm_type)
    return 0


def _whole_cast(src: VectorType, dst: VectorType, short: bool) -> bool:
    """Use whole registers, or their low H and S lanes for short casts."""
    a, b = src.element_type, dst.element_type
    return (
        isinstance(a, IntegerType)
        and a.bits in (8, 16, 32, 64)
        and isinstance(b, IntegerType)
        and b.bits in (8, 16, 32, 64)
        and (
            min(a.bits, b.bits) * src.num_elements % 64 == 0
            or (
                short
                and min(a.bits, b.bits) * src.num_elements in (16, 32)
                and src.num_elements in (2, 4)
            )
        )
    )


def doubleword_minmax(op: Operation) -> bool:
    if op.name is not I_BuiltinCall:
        return False
    name = op.props(BuiltinCallProperties).callee_name
    if not name.startswith(("llvm.smin.", "llvm.smax.", "llvm.umin.", "llvm.umax.")):
        return False
    props = g.call_properties(op)
    typ = props.function_type.return_type
    return (
        not props.bundles
        and isinstance(typ, VectorType)
        and not typ.scalable
        and typ.element_type == IntegerType(64)
    )


_DIVISIONS = frozenset((I_SDiv, I_UDiv, I_SRem, I_URem))


def _splat_divisor(value: Value) -> int | None:
    payload = g.payload(value) if g.matches(value, I_Constant) else None
    if isinstance(payload, ConstantVector):
        lanes = {
            c.value if isinstance(c, ConstantInt) else None for c in payload.operands
        }
        if len(lanes) == 1 and None not in lanes:
            return lanes.pop()
    return None


def divide_by_power_of_two(op: Operation) -> bool:
    """A division or remainder of integer lanes by a splat power of two as
    shifts, as LLVM's `BuildSDIVPow2` does: the sign's bias added below
    the shift for a signed one (`cmlt`, `usra`, `sshr`), the remainder
    what the shifted-out bits leave. Other divisors go lane by lane."""
    if op.name not in _DIVISIONS:
        return False
    typ = g.value_type(op.results[0])
    if not isinstance(typ, VectorType) or not native_integer_vector(typ):
        return False
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    bits = lane.bits
    divisor = _splat_divisor(op.operands[1].value)
    signed = op.name in (I_SDiv, I_SRem)
    if divisor is None:
        return False
    divisor &= (1 << bits) - 1
    if (
        divisor < 2
        or divisor & (divisor - 1)
        or (signed and divisor >= 1 << (bits - 1))
    ):
        return False
    shift = divisor.bit_length() - 1
    block = op.block
    function = function_of(block)
    x = op.operands[0].value
    if not signed:
        if op.name is I_UDiv:
            amount = build_splat(function, typ, shift)
            result = build_value(block, I_LShr, typ, [x, amount], BinOpProperties())
        else:
            mask = build_splat(function, typ, divisor - 1)
            result = build_value(block, I_And, typ, [x, mask], BinOpProperties())
        replace_pure(op, result)
        return True
    sign = build_value(
        block, I_AShr, typ, [x, build_splat(function, typ, bits - 1)], BinOpProperties()
    )
    bias = build_value(
        block,
        I_LShr,
        typ,
        [sign, build_splat(function, typ, bits - shift)],
        BinOpProperties(),
    )
    biased = build_value(block, I_Add, typ, [x, bias], BinOpProperties())
    if op.name is I_SDiv:
        result = build_value(
            block,
            I_AShr,
            typ,
            [biased, build_splat(function, typ, shift)],
            BinOpProperties(),
        )
    else:
        rounded = build_value(
            block,
            I_And,
            typ,
            [biased, build_splat(function, typ, -divisor)],
            BinOpProperties(),
        )
        result = build_value(block, I_Sub, typ, [x, rounded], BinOpProperties())
    replace_pure(op, result)
    return True


def variable_lane(op: Operation) -> bool:
    """A lane read or written at a variable index, which goes through a
    stack slot, as llc's lowering leaves it."""
    return (
        op.name in (I_ExtractElement, I_InsertElement)
        and g.int_constant(op.operands[-1].value) is None
    )


def must_unroll(op: Operation) -> bool:
    """Operations that need scalar lanes even at a legal register width:
    NEON has no integer division and no product of doublewords."""
    if op.name is I_Mul or op.name in _DIVISIONS:
        typ = g.value_type(op.results[0])
        return isinstance(typ, VectorType) and (
            op.name is not I_Mul or typ.element_type == IntegerType(64)
        )
    return _scalar_saturation(op)


def _scalar_saturation(op: Operation) -> bool:
    """Use the scalar saturating conversion for unequal lane widths.
    A plain truncation would wrap after saturating to the wider type."""
    if op.name is not I_BuiltinCall or not op.results:
        return False
    name = op.props(BuiltinCallProperties).callee_name
    if not name.startswith(("llvm.fptosi.sat.v", "llvm.fptoui.sat.v")):
        return False
    typ = g.value_type(op.results[0])
    args = g.call_arguments(op)
    if not isinstance(typ, VectorType) or typ.scalable or len(args) != 1:
        return False
    source = g.value_type(args[0])
    return (
        isinstance(source, VectorType)
        and float_lane(source) != 0
        and typ.element_type != IntegerType(float_lane(source))
    )


def _stage_narrow_conversion(op: Operation) -> None:
    """Make narrow int conversions through i32. The final truncation
    keeps every defined FP-to-int result. Extension to i32 is exact."""
    value = op.operands[0].value
    src, dst = g.value_type(value), g.value_type(op.results[0])
    if not isinstance(src, VectorType) or not isinstance(dst, VectorType):
        return
    to_float = op.name in (I_SIToFP, I_UIToFP)
    number, integer = (dst, src) if to_float else (src, dst)
    lane = integer.element_type
    if (
        not float_lane(number)
        or not isinstance(lane, IntegerType)
        or lane.bits not in (8, 16)
    ):
        return
    if to_float:
        extend = I_SExt if op.name is I_SIToFP else I_ZExt
        bits = lane.bits
        while bits < 32:
            bits *= 2
            typ = VectorType(IntegerType(bits), src.num_elements)
            value = build_value(op.block, extend, typ, [value], CastProperties())
        op.operands[0].set(value)
    else:
        assert isinstance(op.name, MIOperationName)
        typ = VectorType(IntegerType(32), src.num_elements)
        value = build_value(op.block, op.name, typ, [value], op.props(CastProperties))
        op.name = I_Trunc
        op.properties = CastProperties()
        op.operands[0].set(value)


def stage_cast(op: Operation) -> None:
    """Make one doubling or halving per cast. The shared splitter then
    takes a D half of each Q or joins two narrowed halves with a shuffle."""
    if op.name in (I_SIToFP, I_UIToFP, I_FPToSI, I_FPToUI):
        _stage_narrow_conversion(op)
    name = op.name
    if name not in (I_SExt, I_ZExt, I_Trunc):
        return
    assert isinstance(name, MIOperationName)
    value = op.operands[0].value
    src = g.value_type(value)
    dst = g.value_type(op.results[0])
    if (
        not isinstance(src, VectorType)
        or not isinstance(dst, VectorType)
        or not _whole_cast(src, dst, True)
    ):
        return
    assert isinstance(src.element_type, IntegerType) and isinstance(
        dst.element_type, IntegerType
    )
    bits, end = src.element_type.bits, dst.element_type.bits
    while max(bits, end) > 2 * min(bits, end):
        bits = bits // 2 if name is I_Trunc else bits * 2
        typ = VectorType(IntegerType(bits), src.num_elements)
        value = build_value(op.block, name, typ, [value], CastProperties())
    op.operands[0].set(value)


class NeonPolicy(VectorLegalizationPolicy):
    """Use independent Q pieces and the smallest register for a tail."""

    __slots__ = ("short",)

    def __init__(self, *, short: bool = False) -> None:
        self.short = short

    def for_component(
        self, component: list[Operation], arguments: list[Value], layout: DataLayout
    ) -> NeonPolicy:
        """Only loads, stores and casts understand the partial D view.
        Leave graphs with other short users to the normal lane legalizer."""
        if any(short_bits(arg) for arg in arguments):
            return self
        # Widening a different tail may create short temporaries of its
        # own. They need the normal legalization, even in a graph which
        # also contains a short cast.
        found = False
        for op in component:
            for value in (*op.results, *g.data_inputs(op)):
                if not short_bits(value):
                    typ = value.type
                    if (
                        isinstance(typ, LLVMValueType)
                        and isinstance(typ.llvm_type, VectorType)
                        and self.type_action(typ.llvm_type, layout) is TypeAction.WIDEN
                    ):
                        return self
                    continue
                found = True
                if value.owner.name not in (
                    I_Load,
                    I_ZExt,
                    I_SExt,
                    I_Trunc,
                ) or op.name not in (I_Load, I_Store, I_Trunc, I_SExt, I_ZExt):
                    return self
        return _SHORT if found else self

    def type_action(self, typ: VectorType, layout: DataLayout) -> TypeAction:
        if (
            (self.short and _short_bits(typ))
            or pointer_pair(typ)
            or (not typ.scalable and typ.element_type == IntegerType(1))
        ):
            return TypeAction.LEGAL
        if not typ.scalable and (bits := float_lane(typ)):
            if typ.num_elements == 1:
                return TypeAction.SCALARIZE
            width = typ.num_elements * bits
            if width in (64, 128):
                return TypeAction.LEGAL
            return TypeAction.SPLIT if width % 128 == 0 else TypeAction.WIDEN
        lane = typ.element_type
        if (
            typ.scalable
            or not isinstance(lane, IntegerType)
            or lane.bits not in (8, 16, 32, 64)
        ):
            return TypeAction.SCALARIZE
        if native_integer_vector(typ):
            return TypeAction.LEGAL
        if typ.num_elements * lane.bits % 64 == 0:
            return TypeAction.SPLIT
        return TypeAction.WIDEN

    def pieces(self, typ: VectorType, layout: DataLayout) -> tuple[VectorType, ...]:
        if self.type_action(typ, layout) is TypeAction.LEGAL:
            return (typ,)
        lane = typ.element_type
        bits = float_lane(typ)
        if not bits:
            assert isinstance(lane, IntegerType) and lane.bits in (8, 16, 32, 64)
            bits = lane.bits
        lanes = 128 // bits
        whole, rest = divmod(typ.num_elements, lanes)
        parts = (VectorType(lane, lanes),) * whole
        if rest:
            parts += (
                VectorType(
                    lane,
                    lanes // 2
                    if lane is not typ_double and rest <= lanes // 2
                    else lanes,
                ),
            )
        return parts

    def operation_action(
        self, operation: Operation, layout: DataLayout
    ) -> OperationAction:
        if operation.name in (I_SExt, I_ZExt, I_Trunc):
            src = g.value_type(operation.operands[0].value)
            dst = g.value_type(operation.results[0])
            if (
                isinstance(src, VectorType)
                and isinstance(dst, VectorType)
                and (
                    src.element_type == IntegerType(1)
                    or _whole_cast(src, dst, self.short)
                )
            ):
                return OperationAction.LEGAL
            return OperationAction.UNROLL
        if variable_lane(operation):
            return OperationAction.STACK
        if doubleword_minmax(operation):
            return OperationAction.EXPAND
        if must_unroll(operation):
            return OperationAction.UNROLL
        if lane_conversion(operation):
            return OperationAction.LEGAL
        if operation.name in FLOAT_VECTOR_OPS or operation.name in (
            I_ICmp,
            I_FCmp,
            I_Select,
            I_BuiltinCall,
        ):
            return OperationAction.LEGAL
        if operation.name in VECTOR_TRANSFERS or operation.name in VECTOR_BINARY:
            return OperationAction.LEGAL
        if operation.name in (I_Call, I_Invoke):
            # Its vectors are in D and Q registers (aarch64/isel/boundary.py).
            return OperationAction.LEGAL
        return OperationAction.UNROLL


NEON = NeonPolicy()
_SHORT = NeonPolicy(short=True)
