"""D and Q transfers. Materialize a repeated pattern with one instruction,
otherwise load an aligned, private constant before scalar legalization.
"""

from __future__ import annotations

from itertools import permutations

from ir.ir import Operation, OpOperand, Value
from isel import matchers as g
from isel.generic_build import build_constant
from isel.generic_ext_ops import I_FMA, FMAProperties
from isel.generic_ops import (
    BuiltinCallProperties,
    I_And,
    I_AShr,
    I_BuiltinCall,
    I_Constant,
    I_IConst,
    I_InsertElement,
    I_Load,
    I_LShr,
    I_Mul,
    I_PoisonValue,
    I_SExt,
    I_Shl,
    I_ShuffleVector,
    I_Store,
    I_Trunc,
    I_UndefValue,
    I_ZExt,
    IConstProperties,
    LLVMValueType,
    LoadProperties,
)
from isel.isel import Forward
from isel.pool_entries import vector_pool_entry
from isel.rewrite_utils import append_operation, replace_pure
from isel.vector_constants import (
    build_lanes,
    constant_number,
    expand_vector_constants,
    is_number_vector,
)
from llvm_ir.constant_pool import signed_integer
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantVector,
)
from llvm_ir.types import IntegerType, PointerType, VectorType
from mir.arbitrary import ARBITRARY_STATE, arbitrary_state
from mir.mifunction import MIFunction
from mir.mioperation import (
    MIOperationName,
    MIOperationProperties,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    add_mi_operand,
    new_mi_operation,
    operand_constraints,
)
from mir.mistate import type_state
from mir.symbol import SymbolName
from passes.refusal import RefusedInputError

from ..gen import registers as r
from ..gen.instructions import (
    I_ADRP,
    I_MOVID,
    I_FMOVDi,
    I_FMOVDr,
    I_FMOVSr,
    I_LDRDui,
    I_LDRQui,
)
from ..instruction_lists import (
    LANE_FORMS,
    LOW_CASTS,
    VECTOR_ALU,
    VECTOR_FORMS,
    VECTOR_MOVE,
)
from ..operands import PageReference, encode_fp_immediate
from .context import Context, _inputs, _instruction, _result
from .vector_legalize import (
    FLOAT_VECTOR_OPS,
    VECTOR_BINARY,
    float_lane,
    native_integer_vector,
    pointer_pair,
    short_bits,
)


def vector_width(value: Value) -> int:
    typ = value.type
    if isinstance(typ, LLVMValueType):
        vector = typ.llvm_type
        if not isinstance(vector, VectorType):
            return 0
        if pointer_pair(vector):
            return 128
        if not vector.scalable and (bits := float_lane(vector)):
            size = bits * vector.num_elements
            return size if size in (64, 128) else 0
        if native_integer_vector(vector):
            lane = vector.element_type
            assert isinstance(lane, IntegerType)
            return vector.num_elements * lane.bits
    return 0


def _bits(function: MIFunction, value: Value) -> int:
    if value.owner.name is not I_Constant:
        return 0  # Choose zero for undef and poison, including under freeze.
    literal = g.payload(value)
    if isinstance(literal, ConstantAggregateZero):
        return 0
    if isinstance(literal, ConstantVector):
        bits = 0
        layout = function.data_layout
        typ = g.value_type(value)
        assert isinstance(typ, VectorType)
        width = layout.size_in_bits(typ.element_type)
        for i, lane in enumerate(literal.operands):
            number = constant_number(lane, layout)
            if number is None:
                raise RefusedInputError(
                    f"@{function.name}: unsupported AArch64 symbolic vector lane"
                )
            bits |= number << (width * i)
        return bits
    raise RefusedInputError("unsupported AArch64 vector constant")


def expand_address_lanes(function: MIFunction) -> bool:
    """Make vector constants of addresses from scalar ones before address
    lowering: lanes that hold addresses are inserted into the vector of the
    numbers, a splat is one lane duplicated (`build_lanes()`). Masks and
    expressions on whole vectors come first (`expand_vector_constants()`)."""
    changed = expand_vector_constants(function)
    layout = function.data_layout
    for block in function:
        for op in list(block):
            if op.name is not I_Constant:
                continue
            typ = g.value_type(op.results[0])
            if not isinstance(typ, VectorType) or typ.scalable:
                continue
            constant = g.payload(op.results[0])
            assert isinstance(constant, Constant)
            if isinstance(constant, ConstantAggregateZero):
                continue
            # Addresses that are numbers become those numbers' vector,
            # converted, as splitting would leave scalar address constants.
            if isinstance(typ.element_type, PointerType) or not is_number_vector(
                constant, layout
            ):
                replace_pure(op, build_lanes(block, constant))
                changed = True
    return changed


def pack_short_store(function: MIFunction, op: Operation) -> None:
    """Keep one exact-width access for a short literal used only by stores.
    The low lane comes first on both little-endian targets. Replacing the
    literal in place keeps the store's state, alignment and alias metadata.
    """
    value = op.results[0]
    typ = g.value_type(value)
    if (
        not isinstance(typ, VectorType)
        or typ.scalable
        or not isinstance(typ.element_type, IntegerType)
        or typ.element_type.bits not in (8, 16)
        or (bits := typ.element_type.bits * typ.num_elements) not in (16, 32)
        or not all(
            isinstance(u, OpOperand) and u.owner.name is I_Store and u.number == 0
            for u in value.uses
        )
    ):
        return
    number = signed_integer(_bits(function, value), bits)
    op.name = I_IConst
    op.properties = IConstProperties(number)
    value.type = LLVMValueType(IntegerType(bits))


type Immediate = tuple[MIOperationName, int, int | None]


def _immediate(bits: int, size: int) -> Immediate | None:
    # Try narrower repeating patterns first. MVNI complements the lane
    # after LSL (zero low bits) or MSL (one low bits).
    for width, suffix in ((8, "b"), (16, "h"), (32, "s"), (64, "d")):
        mask = (1 << width) - 1
        lane = bits & mask
        if bits != lane * (((1 << size) - 1) // mask):
            continue
        shape = f"{size // width}{suffix}"
        if width == 8:
            return VECTOR_MOVE["movi", shape, ""], lane, None
        if width == 64:
            octets = lane.to_bytes(8, "little")
            if all(b in (0, 255) for b in octets):
                byte = sum((b & 1) << i for i, b in enumerate(octets))
                name = I_MOVID if size == 64 else VECTOR_MOVE["movi", shape, ""]
                return name, byte, None
        else:
            for mnemonic, n in (("movi", lane), ("mvni", lane ^ mask)):
                for shift in range(0, width, 8):
                    if n & ~(255 << shift) == 0:
                        return VECTOR_MOVE[mnemonic, shape, "lsl"], n >> shift, shift
                if width == 32:
                    for choice, shift in enumerate((8, 16)):
                        if n | (255 << shift) == (256 << shift) - 1:
                            return (
                                VECTOR_MOVE[mnemonic, shape, "msl"],
                                n >> shift,
                                choice,
                            )
        if width >= 32 and (fp := encode_fp_immediate(lane, width)) is not None:
            name = I_FMOVDi if shape == "1d" else VECTOR_MOVE["fmov", shape, ""]
            return name, fp, None
    return None


def _splat(raw: int, size: int, bits: int) -> int | None:
    mask = (1 << bits) - 1
    lane = raw & mask
    return lane if raw == lane * (((1 << size) - 1) // mask) else None


def uniform_constant(function: MIFunction, value: Value, bits: int) -> bool:
    """Whether `value` is a vector constant whose lanes of `bits` bits are
    all equal, undef and poison included: any of its lanes is every other."""
    if value.owner.name not in (I_Constant, I_UndefValue, I_PoisonValue):
        return False
    return _splat(_bits(function, value), vector_width(value), bits) is not None


def pool_vector(function: MIFunction, op: Operation, size: int) -> None:
    value = op.results[0]
    bits = _bits(function, value)
    if _immediate(bits, size) is not None:
        return
    # A repeated 64-bit shift count need not be a MOVI immediate.
    # The reader encodes it directly, even for SHL by 63.
    if (
        size == 128
        and g.value_type(value) == VectorType(IntegerType(64), 2)
        and _splat(bits, 128, 64) is not None
        and all(
            isinstance(u, OpOperand)
            and (
                (u.number == 1 and u.owner.name in (I_Shl, I_AShr, I_LShr))
                or (u.number == 2 and funnel_width(u.owner))
            )
            for u in value.uses
        )
    ):
        return
    entry = vector_pool_entry(function, bits, size)
    pointer = build_constant(function, entry)
    arbitrary = Operation(ARBITRARY_STATE, op.block, MIOperationProperties())
    state = arbitrary.add_result(type_state)
    append_operation(op.block, arbitrary)
    op.name = I_Load
    op.properties = LoadProperties(align=entry.alignment)
    op.add_operand(pointer)
    op.add_operand(state)
    op.add_result(type_state)


def vector_constant(ctx: Context, value: Value) -> Value:
    return literal(ctx, _bits(ctx.source, value), vector_width(value))


def literal(ctx: Context, bits: int, size: int) -> Value:
    """Late simplification can fold a shuffle of two immediate vectors
    to a non-immediate. Load it like a pool entry from legalization."""
    form = _immediate(bits, size)
    if form is None:
        entry = vector_pool_entry(ctx.function, bits, size)
        ref = PageReference(SymbolName(entry.name), private=True)
        base = _instruction(ctx, I_ADRP, label=ref)
        load = I_LDRQui if size == 128 else I_LDRDui
        props = load.properties_type(offset=ref, align=size // 8, volatile=False)
        op = new_mi_operation(load, ctx.block, props)
        _inputs(ctx, op, (base,))
        add_mi_operand(op, type_state, arbitrary_state(ctx.function))
        assert isinstance(load.RES_Rt, WriteRegister)
        result = _result(op, load.RES_Rt)
        op.add_result(type_state)
        return result
    name, byte, shift = form
    if name is I_FMOVDi:
        return _instruction(ctx, name, imm=byte)
    if shift is None:
        return _instruction(ctx, name, imm8=byte)
    return _instruction(ctx, name, imm8=byte, shift=shift)


def binary(ctx: Context, op: Operation) -> Value | Forward:
    result = op.results[0]
    typ = g.value_type(result)
    assert isinstance(typ, VectorType) and isinstance(typ.element_type, IntegerType)
    lhs, rhs = g.data_inputs(op)
    size = vector_width(result)
    bits = typ.element_type.bits
    mnemonic = VECTOR_BINARY[op.name]
    if mnemonic in ("and", "orr", "eor"):
        bits = 8
    if mnemonic == "eor":
        # An inversion is NOT (MVN), as llc selects it.
        for value, other in ((lhs, rhs), (rhs, lhs)):
            if (
                other.owner.name is I_Constant
                and _bits(ctx.source, other) == (1 << size) - 1
            ):
                return _instruction(ctx, VECTOR_ALU["not", size, 8], value)
    elif mnemonic in ("shl", "ushr", "sshr"):
        if rhs.owner.name is I_Constant:
            raw = _bits(ctx.source, rhs)
            if (count := _splat(raw, size, bits)) is not None:
                if count == 0 or count >= bits:
                    return Forward(lhs)
                if size != bits:
                    return _instruction(
                        ctx,
                        VECTOR_ALU[mnemonic, size, bits],
                        lhs,
                        imm=count - (mnemonic != "shl"),
                    )
        # Variable NEON shifts read a signed byte from each lane. Defined
        # LLVM counts are below 64, so negation gives a right shift.
        if mnemonic != "shl":
            rhs = _instruction(ctx, VECTOR_ALU["neg", size, bits], rhs)
        mnemonic = "sshl" if mnemonic == "sshr" else "ushl"
    if mnemonic in ("add", "sub") and size == 128:
        # A long product added in or subtracted is SMLAL or UMLAL.
        for acc, product in ((lhs, rhs), (rhs, lhs))[: 2 if mnemonic == "add" else 1]:
            if (
                folded := accumulated_product(ctx, acc, product, mnemonic == "sub")
            ) is not None:
                return folded
    if mnemonic in ("add", "sub") and size != bits and bits != 64:
        # A product added in or subtracted is MLA or MLS, as llc folds it.
        for acc, product in ((lhs, rhs), (rhs, lhs))[: 2 if mnemonic == "add" else 1]:
            if product.owner.name is I_Mul and len(product.uses) == 1:
                a, b = g.data_inputs(g.operation(product))
                form = "mla" if mnemonic == "add" else "mls"
                return _instruction(ctx, VECTOR_ALU[form, size, bits], acc, a, b)
    if mnemonic == "add" and size != bits:
        # A right shift added in is USRA or SSRA, as llc folds it.
        for acc, shifted in ((lhs, rhs), (rhs, lhs)):
            if shifted.owner.name not in (I_LShr, I_AShr) or len(shifted.uses) != 1:
                continue
            source, amount = g.data_inputs(g.operation(shifted))
            if amount.owner.name is not I_Constant:
                continue
            count = _splat(_bits(ctx.source, amount), size, bits)
            if count is not None and 0 < count < bits:
                form = "usra" if shifted.owner.name is I_LShr else "ssra"
                return _instruction(
                    ctx, VECTOR_ALU[form, size, bits], acc, source, imm=count - 1
                )
    elif mnemonic == "mul" and bits == 64:
        raise RefusedInputError("unsupported AArch64 multiply of 64-bit lanes")
    return _instruction(ctx, VECTOR_ALU[mnemonic, size, bits], lhs, rhs)


def low_lane(
    ctx: Context, value: Value, size: int, bits: int, *, extract: bool
) -> Value:
    """The low S/D view is a copy only if allocation separates the registers."""
    cls = r.CLS_FPR64 if size == 64 else r.CLS_FPR128
    sub = r.AArch64SubReg.ssub if bits == 32 else r.AArch64SubReg.dsub
    result = _instruction(ctx, I_FMOVSr if bits == 32 else I_FMOVDr, value)
    if extract:
        read = RegisterClassOperand(cls)
        read.subregister_index = sub
        operand_constraints(g.operation(result))[0] = read
    else:
        typ = result.type
        assert isinstance(typ, RegisterClassResult)
        typ.register_class = cls
        typ.subregister_index = sub
    return result


def float_splat(ctx: Context, value: Value, bits: int) -> tuple[Value, int, int] | None:
    """Return the register, register width and lane for DUP or an indexed factor."""
    if not g.matches(value, I_ShuffleVector):
        return None
    mask = g.vector_mask(value)
    if mask is None:
        return None
    lane = next((k for k in mask if k is not None), 0)
    if any(k is not None and k != lane for k in mask):
        return None
    width = vector_width(g.input_value(value, 0))
    side, index = divmod(lane, width // bits)
    source = g.input_value(value, side)
    if (
        g.matches(source, I_InsertElement)
        and g.int_constant(g.input_value(source, 2)) == index
    ):
        scalar = g.input_value(source, 1)
        low = scalar if bits == 64 else low_lane(ctx, scalar, 64, bits, extract=False)
        return low, 64, 0
    return source, width, index


def float_arithmetic(ctx: Context, op: Operation) -> Value:
    """FMLA and FMLS read and overwrite the accumulator. The instruction's
    tie lets allocation preserve the addend when another reader needs it."""
    value = op.results[0]
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    size, bits = vector_width(value), float_lane(typ)
    if bits == size:
        raise RefusedInputError("unsupported AArch64 one-lane float arithmetic")
    form = FLOAT_VECTOR_OPS[op.name]
    inputs = g.data_inputs(op)
    if op.name is I_FMA:
        a, b, c = inputs
        props = op.props(FMAProperties)
        if props.negate_addend:
            c = _instruction(ctx, VECTOR_ALU["fneg", size, bits], c)
        form = "fmls" if props.negate_product else "fmla"
        inputs = [c, a, b]
    if form in ("fmul", "fmla", "fmls"):
        left, right = inputs[-2:]
        for factor, splat in ((left, right), (right, left)):
            if broadcast := float_splat(ctx, splat, bits):
                source, width, lane = broadcast
                name = LANE_FORMS[form, size, bits, width]
                return _instruction(ctx, name, *inputs[:-2], factor, source, idx=lane)
    return _instruction(ctx, VECTOR_ALU[form, size, bits], *inputs)


def funnel_width(op: Operation) -> int:
    """Integer lane width of a native vector funnel, or zero."""
    if op.name is not I_BuiltinCall or not op.results:
        return 0
    typ = g.value_type(op.results[0])
    if not isinstance(typ, VectorType) or not native_integer_vector(typ):
        return 0
    assert isinstance(typ.element_type, IntegerType)
    bits = typ.element_type.bits
    name = op.props(BuiltinCallProperties).callee_name
    suffix = f"v{typ.num_elements}i{bits}"
    if (
        name not in (f"llvm.fshl.{suffix}", f"llvm.fshr.{suffix}")
        or g.call_properties(op).bundles
    ):
        return 0
    args = g.call_arguments(op)
    return bits if len(args) == 3 and all(g.value_type(a) == typ for a in args) else 0


def vector_funnel(ctx: Context, op: Operation, bits: int) -> Value | Forward:
    """USHL takes signed counts and gives zero at either full-width shift.
    In particular a zero count takes just the high input of a left funnel
    or the low input of a right funnel."""
    high, low, count = g.call_arguments(op)
    left = op.props(BuiltinCallProperties).callee_name.startswith("llvm.fshl.")
    size = vector_width(high)
    if count.owner.name is I_Constant and size != bits:
        amount = _splat(_bits(ctx.source, count), size, bits)
        if amount is not None:
            n = amount % bits
            if not n:
                return Forward(high if left else low)
            right = bits - n if left else n
            upper = _instruction(
                ctx, VECTOR_ALU["shl", size, bits], high, imm=bits - right
            )
            return _instruction(
                ctx, VECTOR_ALU["sri", size, bits], upper, low, imm=right - 1
            )
    ones = ((1 << size) - 1) // ((1 << bits) - 1)
    mask = literal(ctx, ones * (bits - 1), size)
    distance = _instruction(ctx, VECTOR_ALU["and", size, 8], count, mask)
    width = literal(ctx, ones * bits, size)
    if left:
        up = distance
        down = _instruction(ctx, VECTOR_ALU["sub", size, bits], distance, width)
    else:
        up = _instruction(ctx, VECTOR_ALU["sub", size, bits], width, distance)
        down = _instruction(ctx, VECTOR_ALU["neg", size, bits], distance)
    shift = VECTOR_ALU["ushl", size, bits]
    upper = _instruction(ctx, shift, high, up)
    lower = _instruction(ctx, shift, low, down)
    return _instruction(ctx, VECTOR_ALU["orr", size, 8], upper, lower)


# The stem and form of the instruction per intrinsic, and its operand count.
FLOAT_INTRINSICS: dict[str, tuple[str, str, int]] = {
    "fabs": ("FABS", "r", 1),
    "sqrt": ("FSQRT", "r", 1),
    **{
        stem: (f"FRINT{mode}", "r", 1)
        for stem, mode in (
            ("floor", "M"),
            ("ceil", "P"),
            ("trunc", "Z"),
            ("round", "A"),
            ("rint", "X"),
            ("nearbyint", "I"),
            ("roundeven", "N"),
        )
    },
    **{
        stem: (op, "rr", 2)
        for stem, op in (
            ("minnum", "FMINNM"),
            ("maxnum", "FMAXNM"),
            ("minimum", "FMIN"),
            ("maximum", "FMAX"),
        )
    },
}


def vector_builtin(op: Operation) -> MIOperationName | None:
    """A single instruction on native lanes."""
    if op.name is not I_BuiltinCall or not op.results:
        return None
    result = op.results[0]
    size = vector_width(result)
    if not size or g.call_properties(op).bundles:
        return None
    typ = g.value_type(result)
    assert isinstance(typ, VectorType)
    name = op.props(BuiltinCallProperties).callee_name
    if lane := float_lane(typ):
        parts = name.split(".")
        if (
            len(parts) == 3
            and parts[0] == "llvm"
            and parts[2] == f"v{typ.num_elements}f{lane}"
            and (form := FLOAT_INTRINSICS.get(parts[1]))
            and len(g.call_arguments(op)) == form[2]
        ):
            return VECTOR_ALU.get((form[0].lower(), size, lane))
        return None
    if not isinstance(typ.element_type, IntegerType):
        return None
    bits = typ.element_type.bits
    if bits in (32, 64) and name.startswith(("llvm.fptosi.sat.", "llvm.fptoui.sat.")):
        lanes = typ.num_elements
        for kind, mnemonic in (("fptosi", "fcvtzs"), ("fptoui", "fcvtzu")):
            if name == f"llvm.{kind}.sat.v{lanes}i{bits}.v{lanes}f{bits}":
                return VECTOR_ALU[mnemonic, size, bits]
    if ".sat." in name:
        kind = name.split(".")[1]
        if (
            kind in ("sadd", "ssub", "uadd", "usub")
            and name == f"llvm.{kind}.sat.v{typ.num_elements}i{bits}"
        ):
            return VECTOR_ALU[kind[0] + "q" + kind[1:], size, bits]
    if name == "llvm.aarch64.neon.addp.v16i8" and size == 128 and bits == 8:
        return VECTOR_ALU["addp", 128, 8]
    if name.startswith(f"llvm.aarch64.neon.uaddlp.v{typ.num_elements}i{bits}."):
        return VECTOR_ALU.get(("uaddlp", size, bits))
    for kind in ("sshl", "ushl"):
        if name == f"llvm.aarch64.neon.{kind}.v{typ.num_elements}i{bits}":
            return VECTOR_ALU[kind, size, bits]
    for kind in ("smull", "umull"):
        if name == f"llvm.aarch64.neon.{kind}.v{typ.num_elements}i{bits}":
            return VECTOR_ALU.get((kind, 64, bits // 2))
    kind = name.split(".")[1] if name.startswith("llvm.") else ""
    if name != f"llvm.{kind}.v{typ.num_elements}i{bits}":
        return None
    if kind == "bswap":
        return VECTOR_ALU.get((f"rev{bits}", size, 8))
    if kind in ("ctlz", "cttz"):
        # cttz reverses the lanes' bits first (`reversed_lanes()`).
        return VECTOR_ALU.get(("clz", size, bits))
    if kind == "ctpop" and bits == 8:
        return VECTOR_ALU["cnt", size, 8]
    if kind == "bitreverse":
        # RBIT reverses the bits of each byte; wider lanes reverse their
        # bytes as well (`lane_byte_order()`).
        return VECTOR_ALU["rbit", size, 8]
    if kind in ("abs", "smin", "smax", "umin", "umax"):
        return VECTOR_ALU.get((kind, size, bits))
    return None


def _half_of_q(value: Value) -> tuple[Value, bool] | None:
    """The Q register a shuffle takes the low or high half of, and whether
    it is the high one."""
    if not g.matches(value, I_ShuffleVector):
        return None
    whole = g.input_value(value, 0)
    mask = g.vector_mask(value)
    if vector_width(whole) != 128 or mask is None:
        return None
    n = len(mask)
    if mask == tuple(range(n)):
        return whole, False
    if mask == tuple(range(n, 2 * n)):
        return whole, True
    return None


def _long_shape(args: list[Value]) -> bool | None:
    """Whether a long multiply of two D vectors takes the high halves of Q
    registers (True) or the low ones (False), where every operand is such
    a half or a constant; None otherwise."""
    kinds = set()
    for arg in args:
        if arg.owner.name is I_Constant:
            continue
        half = _half_of_q(arg)
        if half is None:
            return None
        kinds.add(half[1])
    return kinds.pop() if len(kinds) == 1 else None


def _long_operands(
    ctx: Context, args: list[Value]
) -> tuple[bool, list[Value], list[int]]:
    """The operands of a long multiply of two D vectors: whether it takes the
    high halves of Q registers (SMULL2 and friends), its inputs, and which of
    them it reads as the D subregister of a Q register, as llc folds halves.
    A constant pairs with either half; for the high one it is materialized
    as a Q register of the same lanes repeated."""
    high = _long_shape(args)
    if high is None:
        return False, list(args), []
    inputs: list[Value] = []
    low_reads: list[int] = []
    for index, arg in enumerate(args):
        half = None if arg.owner.name is I_Constant else _half_of_q(arg)
        if half is not None:
            inputs.append(half[0])
            if not high:
                low_reads.append(index)
        elif high:
            raw = _bits(ctx.source, arg)
            inputs.append(literal(ctx, raw | raw << 64, 128))
        else:
            inputs.append(arg)
    return high, inputs, low_reads


def _long_instruction(
    ctx: Context, form: str, bits: int, args: list[Value], acc: Value | None
) -> Value:
    high, inputs, low_reads = _long_operands(ctx, args)
    name = VECTOR_ALU[form, 128 if high else 64, bits]
    leading = [] if acc is None else [acc]
    result = _instruction(ctx, name, *leading, *inputs)
    constraints = operand_constraints(g.operation(result))
    for index in low_reads:
        read = RegisterClassOperand(r.CLS_FPR128)
        read.subregister_index = r.AArch64SubReg.dsub
        constraints[index + len(leading)] = read
    return result


def widening_product(
    ctx: Context, op: Operation, instruction: MIOperationName
) -> Value | None:
    """SMULL or UMULL of the halves of two Q registers, reading the low ones
    as their D subregisters and the high ones with SMULL2 or UMULL2, as
    llc folds the halves; None where an operand is no such half."""
    mnemonic, _, bits = VECTOR_FORMS[instruction]
    if mnemonic not in ("smull", "umull"):
        return None
    args = list(g.call_arguments(op))
    if _long_shape(args) is None:
        return None
    return _long_instruction(ctx, mnemonic, bits, args, None)


def accumulated_product(
    ctx: Context, acc: Value, product: Value, subtract: bool
) -> Value | None:
    """SMLAL or UMLAL (SMLSL or UMLSL to subtract) for an SMULL or UMULL
    builtin that only this sum reads, reading halves of Q registers as
    `widening_product()` does, as llc. An accumulator with other readers
    would need copies around the tied operand, where SMULL and ADD cost
    two instructions as well."""
    if len(acc.uses) != 1:
        return None
    if len(product.uses) != 1 or not g.matches(product, I_BuiltinCall):
        return None
    call = g.operation(product)
    name = call.props(BuiltinCallProperties).callee_name
    if not name.startswith("llvm.aarch64.neon."):
        return None
    kind = name.removeprefix("llvm.aarch64.neon.").split(".")[0]
    if kind not in ("smull", "umull"):
        return None
    args = list(g.call_arguments(call))
    typ = g.value_type(args[0])
    if not isinstance(typ, VectorType) or vector_width(args[0]) != 64:
        return None
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    form = kind[0] + ("mlsl" if subtract else "mlal")
    return _long_instruction(ctx, form, lane.bits, args, acc)


def lane_byte_order(op: Operation) -> MIOperationName | None:
    """REV of the bytes of each lane after RBIT, for a `bitreverse` of lanes
    wider than a byte, as llc selects it."""
    name = op.props(BuiltinCallProperties).callee_name
    typ = g.value_type(op.results[0])
    if not name.startswith("llvm.bitreverse.") or not isinstance(typ, VectorType):
        return None
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    if lane.bits == 8:
        return None
    return VECTOR_ALU[f"rev{lane.bits}", vector_width(op.results[0]), 8]


def reversed_lanes(op: Operation) -> tuple[MIOperationName, ...]:
    """What reverses the bits of each lane before CLZ, for a `cttz` of lanes
    of up to 32 bits: REV16 or REV32 for wider lanes, then RBIT, as llc."""
    name = op.props(BuiltinCallProperties).callee_name
    typ = g.value_type(op.results[0])
    if not name.startswith("llvm.cttz.") or not isinstance(typ, VectorType):
        return ()
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    size = vector_width(op.results[0])
    rbit = VECTOR_ALU["rbit", size, 8]
    if lane.bits == 8:
        return (rbit,)
    return (VECTOR_ALU[f"rev{lane.bits}", size, 8], rbit)


def narrowing_shift(ctx: Context, source: Value, bits: int) -> tuple[Value, int] | None:
    """The input and count of a right shift by a constant of at most the
    narrow width `bits`, which a truncation to `bits` reads alone: SHRN
    keeps the same bits of a logical and an arithmetic shift."""
    if len(source.uses) != 1 or source.owner.name not in (I_LShr, I_AShr):
        return None
    value, amount = g.data_inputs(g.operation(source))
    if amount.owner.name is not I_Constant:
        return None
    count = _splat(_bits(ctx.source, amount), 128, 2 * bits)
    if count is None or not 1 <= count <= bits:
        return None
    return value, count


def narrowing_mask(ctx: Context, source: Value, bits: int) -> Value | None:
    """The input of an AND whose mask keeps every bit a truncation to `bits`
    keeps, and which that truncation reads alone."""
    if len(source.uses) != 1 or source.owner.name is not I_And:
        return None
    for value, mask in permutations(g.data_inputs(g.operation(source))):
        if mask.owner.name is not I_Constant:
            continue
        lanes = _splat(_bits(ctx.source, mask), 128, 2 * bits)
        low = (1 << bits) - 1
        if lanes is not None and lanes & low == low:
            return value
    return None


def narrowed_low(ctx: Context, value: Value, count: int, bits: int) -> Value:
    """SHRN into the low half of a Q register, which SHRN2 can complete."""
    result = _instruction(ctx, VECTOR_ALU["shrn", 64, bits], value, imm=count - 1)
    typ = result.type
    assert isinstance(typ, RegisterClassResult)
    typ.register_class = r.CLS_FPR128
    typ.subregister_index = r.AArch64SubReg.dsub
    return result


def _narrowed(ctx: Context, source: Value, bits: int) -> Value | None:
    """SHRN for the truncation of a right shift by a constant of at most
    the narrow width, and XTN of the input of an AND whose mask keeps every
    narrow bit, as llc; only for a shift or AND nothing else reads."""
    if shifted := narrowing_shift(ctx, source, bits):
        value, count = shifted
        return _instruction(ctx, VECTOR_ALU["shrn", 64, bits], value, imm=count - 1)
    if (value := narrowing_mask(ctx, source, bits)) is not None:
        return _instruction(ctx, VECTOR_ALU["xtn", 64, bits], value)
    return None


def native_cast(op: Operation) -> bool:
    if op.name not in (I_SExt, I_ZExt, I_Trunc):
        return False
    src = op.operands[0].value
    dst = op.results[0]
    narrow, wide = (dst, src) if op.name is I_Trunc else (src, dst)
    n = vector_width(narrow) or short_bits(narrow)
    return bool(n and (vector_width(wide) or short_bits(wide)) == 2 * n)


def cast_lanes(ctx: Context, op: Operation) -> Value:
    source = op.operands[0].value
    narrow = op.results[0] if op.name is I_Trunc else source
    typ = g.value_type(narrow)
    assert isinstance(typ, VectorType) and isinstance(typ.element_type, IntegerType)
    bits = typ.element_type.bits
    if op.name is I_Trunc:
        if not short_bits(narrow) and (narrowed := _narrowed(ctx, source, bits)):
            return narrowed
        name = VECTOR_ALU["xtn", 64, bits]
        return _instruction(
            ctx, LOW_CASTS[name] if short_bits(narrow) else name, source
        )
    form = "sshll" if op.name is I_SExt else "ushll"
    if short_bits(narrow):
        return _instruction(ctx, LOW_CASTS[VECTOR_ALU[form, 64, bits]], source, imm=0)
    if g.matches(source, I_ShuffleVector):
        whole = g.input_value(source, 0)
        mask = g.vector_mask(source)
        if vector_width(whole) == 128 and mask is not None:
            n = len(mask)
            if mask == tuple(range(n, 2 * n)):
                return _instruction(ctx, VECTOR_ALU[form, 128, bits], whole, imm=0)
            if mask == tuple(range(n)):
                result = _instruction(ctx, VECTOR_ALU[form, 64, bits], whole, imm=0)
                read = RegisterClassOperand(r.CLS_FPR128)
                read.subregister_index = r.AArch64SubReg.dsub
                operand_constraints(g.operation(result))[0] = read
                return result
    return _instruction(ctx, VECTOR_ALU[form, 64, bits], source, imm=0)
