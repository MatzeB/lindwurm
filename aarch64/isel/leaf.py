"""Check the integer subset and assign AAPCS64 boundaries."""

from __future__ import annotations

from dataclasses import replace

from ir.ir import Operation, OperationName, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import matchers as g
from isel.call_signature import call_argument_attributes
from isel.calling_convention import CallingConvention, StackBlock
from isel.discarded_intrinsics import is_discarded_intrinsic
from isel.extensions import ExtensionKind
from isel.generic_build import build_values
from isel.generic_ops import (
    NONTERMINATING_CALLS,
    BuiltinCallProperties,
    I_AtomicCmpXchg,
    I_BitCast,
    I_BuiltinCall,
    I_Constant,
    I_ExtractValue,
    I_FCmp,
    I_GetElementPtr,
    I_ICmp,
    I_InlineAsmCall,
    I_InlineAsmCallBr,
    I_Invoke,
    I_Load,
    I_PoisonValue,
    I_Select,
    I_SExt,
    I_Store,
    I_UndefValue,
    LegalizedScalarType,
    LLVMValueType,
    LoadProperties,
    MemoryAccessProperties,
    StoreProperties,
)
from isel.generic_print import type_text
from isel.generic_rewrite import GenericRewriteContext
from isel.legalize import (
    R_FORM_EXTENDING_LOAD,
    SCALAR_LEGALIZATION_RULES,
    ScalarLegalizationPolicy,
)
from isel.pool_entries import R_POOL_FLOAT_CONSTANTS
from isel.rewrite import Rewrites, apply_rewrites
from isel.vector_legalize import legalize_vectors
from isel.wide_integers import MAX_WIDE_BITS, lower_wide_integer_bitcasts
from llvm_ir.attributes import Attribute
from llvm_ir.calling_convention import CALLING_CONVENTION_NAMES, CXX_FAST_TLS, FAST, C
from llvm_ir.data_layout import DataLayout
from llvm_ir.fact_attributes import FACT_PARAMETER_ATTRIBUTES
from llvm_ir.float_format import float_type_bits
from llvm_ir.function import Function
from llvm_ir.target import is_darwin
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    VectorType,
    is_floating_point_type,
    typ_half,
    typ_void,
)
from llvm_ir.types import Type as LLVMType
from mir.mifunction import MIFunction
from mir.mioperation import FixedRegisterResult
from mir.mistate import type_state
from mir.registers import Register, RegisterClass
from passes.refusal import RefusedInputError

from ..gen import registers as r
from ..policy import AArch64Policy
from ..thread_local import fast_tls
from .atomics import R_DECLARE_ACQUIRING_LOAD, R_DECLARE_ATOMIC_EXTENSION
from .boundary import (
    AbiGroup,
    GroupKind,
    abi_groups,
    abi_parts,
    float_bits,
    is_float_part,
    is_register_part,
    register_part_bits,
    returns_in_memory,
    vector_part_bits,
)
from .floats import (
    R_FLOAT_UNDEFINED,
    R_STORE_FLOAT_BITS,
    float_immediate,
    is_copysign,
)
from .lanes import shuffle_mask
from .masks import mask_compare
from .matchers import float_class, is_float_value
from .vector_legalize import (
    FLOAT_VECTOR_OPS,
    FP_CONVERSIONS,
    NEON,
    VECTOR_BINARY,
    VECTOR_TRANSFERS,
    constant_division,
    divide_by_constant,
    float_lane,
    lane_conversion,
    lone_products,
    multiply_narrow_doublewords,
    multiply_narrow_lanes,
    must_unroll,
    native_integer_vector,
    own_extensions,
    short_bits,
    stage_cast,
    stage_narrow_product,
    stage_shifted_product,
    variable_lane,
)
from .vectors import (
    funnel_width,
    native_cast,
    pack_short_store,
    vector_builtin,
    vector_width,
)


class IntegerCarriers(ScalarLegalizationPolicy):
    def carrier_bits(self, source_bits: int) -> int | None:
        if source_bits <= 32:
            return 32
        return 64 if source_bits <= 64 else None

    def binary_bits(self, name: OperationName, source_bits: int) -> int | None:
        return self.carrier_bits(source_bits)

    def comparison_bits(self, source_bits: int) -> None:
        return None

    def memory_bits(self, source_bits: int) -> int | None:
        bits = (source_bits + 7) // 8 * 8
        return bits if bits in (8, 16, 32, 64) else None

    def pointer_carrier_bits(
        self, source_type: PointerType, layout: DataLayout
    ) -> int | None:
        return 64 if source_type.address_space_id == 0 else None

    def float_immediate(self, typ: LLVMType, bits: int) -> bool:
        return float_immediate(typ, bits)


CARRIERS = IntegerCarriers(
    (
        R_DECLARE_ACQUIRING_LOAD,
        *SCALAR_LEGALIZATION_RULES,
        R_FORM_EXTENDING_LOAD,
        R_DECLARE_ATOMIC_EXTENSION,
        R_FLOAT_UNDEFINED,
        R_STORE_FLOAT_BITS,
        R_POOL_FLOAT_CONSTANTS,
    ),
    extending_load_forms=frozenset(
        (kind, bits, width)
        for kind in (ExtensionKind.SIGN, ExtensionKind.ZERO)
        for bits in (8, 16, 32)
        for width in (32, 64)
        if bits < width
    ),
)


def _width(
    function: MIFunction, where: str, value: Value, *, wide: bool = False
) -> int:
    typ = value.type
    if isinstance(typ, LLVMValueType):
        typ = typ.llvm_type
    elif isinstance(typ, LegalizedScalarType):
        typ = typ.source_type
    else:
        raise RefusedInputError(f"@{function.name}: expected a generic {where}")
    if isinstance(typ, PointerType) and typ.address_space_id == 0:
        return 64
    if is_float_part(typ):
        policy = function.policy
        assert isinstance(policy, AArch64Policy)
        if typ is typ_half and "fullfp16" not in policy.features:
            # Without FP16 a half would compute in float (llc's promotion).
            raise RefusedInputError(f"@{function.name}: AArch64 half needs FP16")
        return float_bits(typ)
    if isinstance(typ, IntegerType) and 1 <= typ.bits <= (
        MAX_WIDE_BITS if wide else 64
    ):
        return typ.bits
    raise RefusedInputError(
        f"@{function.name}: unsupported AArch64 {where} type {type_text(typ)}"
    )


def _wide_vector_cast(op: Operation) -> tuple[Value, LLVMType] | None:
    """The source and destination type of a bitcast between an i128 or i64
    and a vector of as many bits that is not a mask."""
    if op.name is not I_BitCast:
        return None
    source = op.operands[0].value
    typ = g.value_type(op.results[0])
    pair = (g.value_type(source), typ)
    integer = next(
        (t for t in pair if isinstance(t, IntegerType) and t.bits in (64, 128)), None
    )
    if integer is None:
        return None
    other = pair[0] if pair[1] == integer else pair[1]
    if (
        not isinstance(other, VectorType)
        or other.scalable
        or (
            isinstance(other.element_type, IntegerType) and other.element_type.bits == 1
        )
        or other.num_elements * _lane_bits(other.element_type) != integer.bits
    ):
        return None
    return source, typ


def _lane_bits(lane: LLVMType) -> int:
    """The bits of an integer or floating-point lane, 0 for others."""
    if isinstance(lane, IntegerType):
        return lane.bits
    return float_type_bits(lane) if is_floating_point_type(lane) else 0


def _simple(op: Operation) -> bool:
    access = op.props(MemoryAccessProperties)
    return not access.volatile and access.ordering is None


def _fold_wide_casts(function: MIFunction) -> None:
    """A bitcast between an i128 and a Q vector, or an i64 and a D vector,
    at a plain load or store accesses the other type directly, as LLVM's
    DAG combiner folds `(bitcast (load x))` and `(store (bitcast x))`: one
    LDR or STR of Q or D, or LDP, rather than the value moved between
    register files."""
    for op in [op for block in function for op in block]:
        cast = _wide_vector_cast(op)
        if cast is None:
            continue
        source, typ = cast
        if g.matches(source, I_Load) and len(source.uses) == 1:
            load = g.operation(source)
            props = load.props(LoadProperties)
            if (
                not _simple(load)
                or props.extension
                or props.memory_bits
                or props.elementwise
            ):
                continue
            # A range or nonnull speaks about the old type: per lane on a
            # vector, about the whole number on an i128. Alias facts and
            # alignment describe the memory and stay.
            props = replace(props, range=None, nonnull=False)
            pointer, state = load.operands[0].value, load.operands[1].value
            value, out = build_values(
                load.block, I_Load, (typ, type_state), (pointer, state), props
            )
            replace_uses_with(op.results[0], value)
            replace_uses_with(load.results[1], out)
            invalidate_operation(op)
            invalidate_operation(load)
            continue
        if isinstance(typ, VectorType):
            continue
        for use in list(op.results[0].uses):
            if (
                isinstance(use, OpOperand)
                and use.owner.name is I_Store
                and use.number == 0
                and _simple(use.owner)
                and not use.owner.props(StoreProperties).memory_bits
            ):
                use.set(source)
        if not op.results[0].uses:
            invalidate_operation(op)


def _odd_lanes(value: Value) -> bool:
    """Whether `value` is a vector of integer lanes no NEON lane holds."""
    typ = g.value_type(value)
    return (
        isinstance(typ, VectorType)
        and not typ.scalable
        and isinstance(typ.element_type, IntegerType)
        and typ.element_type.bits not in (1, 8, 16, 32, 64)
    )


def prepare_vectors(
    function: MIFunction, after_split: Rewrites[GenericRewriteContext]
) -> None:
    """Keep store-only literals packed, then split or pad vectors.

    Only compares with full-lane sign-extension readers can remain after
    mask lowering. Leave other masks for the normal unsupported-type check
    before breaking their producers into pieces.
    """
    policy = function.policy
    assert isinstance(policy, AArch64Policy)
    if not policy.neon or fast_tls(function):
        return
    # An i128 to or from a vector goes through <2 x i64>, as llc's FMOV and
    # MOV v.d[1], or UMOV and FMOV; wider ones need the pieces split.
    _fold_wide_casts(function)
    split = lower_wide_integer_bitcasts(function)
    for block in function:
        for op in list(block):
            # What a division of a wide vector builds needs splitting.
            wide = False
            if constant_division(op):
                typ = g.value_type(op.results[0])
                wide = not (isinstance(typ, VectorType) and native_integer_vector(typ))
            if divide_by_constant(op):
                split |= wide
                continue
            if variable_lane(op):
                split = True
                continue
            for result in op.results:
                if not isinstance(result.type, LLVMValueType):
                    continue
                typ = result.type.llvm_type
                if not isinstance(typ, VectorType):
                    continue
                if vector_width(result) or shuffle_mask(result):
                    # A GEP still needs per-lane address computation even
                    # when the resulting pair of pointers fits in Q.
                    if (
                        (typ.num_elements == 1 and float_lane(typ))
                        or op.name is I_GetElementPtr
                        or (op.name in FP_CONVERSIONS and not lane_conversion(op))
                        or must_unroll(op)
                    ):
                        split = True
                    continue
                if (
                    not typ.scalable
                    and isinstance(typ.element_type, PointerType)
                    and typ.element_type.address_space_id == 0
                ):
                    split = True
                    continue
                if not typ.scalable and float_lane(typ):
                    split = True
                    continue
                if typ.scalable:
                    # No SVE: the function is refused whatever else it
                    # holds, for this vector rather than another one left
                    # unsplit.
                    raise RefusedInputError(
                        f"@{function.name}: unsupported AArch64 "
                        f"{op.name.name} type {type_text(typ)}"
                    )
                if not isinstance(typ.element_type, IntegerType):
                    return
                if _odd_lanes(result):
                    # Its lanes become scalars.
                    split = True
                    continue
                if typ.element_type.bits == 1:
                    if not result.uses and op.name in (
                        I_Constant,
                        I_PoisonValue,
                        I_UndefValue,
                    ):
                        # A mask constant nothing reads any more.
                        invalidate_operation(op)
                        break
                    if op.name is I_ICmp and _odd_lanes(op.operands[0].value):
                        # Its lanes become scalars with the operands'.
                        split = True
                        continue
                    if not mask_compare(op):
                        return
                    continue
                if op.name is I_Constant:
                    pack_short_store(function, op)
                    if op.name is not I_Constant:
                        continue
                split = True
    if split:
        for block in function:
            for op in list(block):
                stage_cast(op)
        # Products kept whole for SMULL, where nothing around them goes
        # lane by lane.
        lone = lone_products(function)
        for block in function:
            for op in list(block):
                if op in lone:
                    stage_shifted_product(op)
                    stage_narrow_product(op)
                own_extensions(op)
        legalize_vectors(function, NEON)
        # Divisions by constants and products of narrow doublewords were
        # split into native pieces.
        for block in function:
            for op in list(block):
                if not divide_by_constant(op):
                    multiply_narrow_doublewords(op)
        # Unrolling can leave new scalar integer intrinsics. A second
        # reader of a wide product may also need only one piece, so retry
        # contraction on the pieces whose only reader is a sum.
        apply_rewrites(
            after_split,
            GenericRewriteContext(function, function.data_layout),
            fixpoint=True,
        )
        # Splitting can create a shuffle mask and fold the shuffle
        # immediately. The shared pass cleans up the original constants
        # only. A dead mask need not fit in a NEON register.
        for op in list(function.entry()):
            if op.name is I_Constant and not op.results[0].uses:
                invalidate_operation(op)
    # Products of extended halves, split or native, as SMULL or UMULL.
    for block in function:
        for op in list(block):
            multiply_narrow_lanes(op)


def check_leaf_types(function: MIFunction, *, wide: bool = False) -> bool:
    """Return whether selection needs the FP bank. Before wide
    integer lowering, allow its inputs."""
    policy = function.policy
    assert isinstance(policy, AArch64Policy)
    neon = policy.neon and not fast_tls(function)
    needs_fp = False
    for block in function.blocks:
        for arg in block.arguments:
            if (
                neon
                and vector_width(arg)
                and (
                    block not in (function.blocks[0], function.blocks[-1])
                    # An argument or result in a D or Q register.
                    or vector_bits(arg)
                )
            ):
                needs_fp = True
            elif arg.type is not type_state:
                _width(function, "block argument", arg, wide=wide)
                needs_fp |= is_float_value(arg)
        for op in block.operations:
            if op.name in (I_InlineAsmCall, I_InlineAsmCallBr) or (
                op.name is I_ExtractValue
                and op.operands[0].value.owner.name
                in (I_InlineAsmCall, I_InlineAsmCallBr)
            ):
                # Each direct output has its own constraint.
                continue
            if neon and (
                mask_compare(op)
                or (op.name is I_Load and short_bits(op.results[0]))
                or native_cast(op)
                or (op.name is I_Constant and shuffle_mask(op.results[0]))
                or (
                    (
                        lane_conversion(op)
                        or op.name in VECTOR_TRANSFERS
                        or (
                            op.name is I_Select
                            and not isinstance(
                                g.value_type(op.operands[0].value), VectorType
                            )
                        )
                        or op.name in VECTOR_BINARY
                        or op.name in FLOAT_VECTOR_OPS
                        or vector_builtin(op) is not None
                        or (op.name is I_BuiltinCall and is_copysign(op))
                        or funnel_width(op)
                        or (
                            op.name is I_SExt
                            and op.operands[0].value.owner.name in (I_ICmp, I_FCmp)
                        )
                        or op.name in (I_Constant, I_UndefValue, I_PoisonValue)
                    )
                    and vector_width(op.results[0])
                )
            ):
                needs_fp = True
                continue
            if op.name is I_AtomicCmpXchg:
                # Its old value and success, which selection takes apart.
                _width(function, op.name.name, op.operands[1].value, wide=wide)
                continue
            for value in op.results:
                if (
                    neon
                    and op.name in (*NONTERMINATING_CALLS, I_Invoke)
                    and vector_bits(value)
                ):
                    # A result in a D or Q register.
                    needs_fp = True
                    continue
                if value.type is not type_state and not only_without_code(value):
                    _width(function, op.name.name, value, wide=wide)
                    needs_fp |= is_float_value(value)
    return needs_fp


def only_without_code(value: Value) -> bool:
    """Whether only intrinsics that make no code read `value`, as the
    metadata of `llvm.experimental.noalias.scope.decl`. It is not
    selected."""
    return bool(value.uses) and all(
        isinstance(use, OpOperand)
        and use.owner.name is I_BuiltinCall
        and is_discarded_intrinsic(use.owner.props(BuiltinCallProperties).callee_name)
        for use in value.uses
    )


# ABI numbers are independent of TableGen's allocation order.
ARGUMENT_REGISTERS = (r.R_X0, r.R_X1, r.R_X2, r.R_X3, r.R_X4, r.R_X5, r.R_X6, r.R_X7)
# V0 through V7 as D registers, and their S views.
FLOAT_ARGUMENT_REGISTERS = r.D_REGISTERS[:8]
# V0 through V7 as Q registers.
Q_ARGUMENT_REGISTERS = (
    r.R_Q0,
    r.R_Q1,
    r.R_Q2,
    r.R_Q3,
    r.R_Q4,
    r.R_Q5,
    r.R_Q6,
    r.R_Q7,
)
# The number of each, H, S, D or Q.
FLOAT_ARGUMENT_INDEX = {
    reg: index
    for index, (q, d) in enumerate(
        zip(Q_ARGUMENT_REGISTERS, FLOAT_ARGUMENT_REGISTERS, strict=True)
    )
    for reg in (
        q,
        d,
        d.sub_registers[r.AArch64SubReg.ssub],
        d.sub_registers[r.AArch64SubReg.ssub].sub_registers[r.AArch64SubReg.hsub],
    )
}


def _float_register(index: int, typ: LLVMType) -> Register:
    """V register `index` as the view of a part of type `typ`."""
    bits = register_part_bits(typ)
    if bits == 128:
        return Q_ARGUMENT_REGISTERS[index]
    reg = FLOAT_ARGUMENT_REGISTERS[index]
    if bits == 64:
        return reg
    single = reg.sub_registers[r.AArch64SubReg.ssub]
    return single.sub_registers[r.AArch64SubReg.hsub] if bits == 16 else single


def in_vector_register(value: Value) -> bool:
    """Whether `value` lives in a V register: a float or a D or Q vector."""
    return is_float_value(value) or bool(vector_bits(value))


def vector_bits(value: Value) -> int:
    """64 or 128 for a vector value in a D or Q register at a boundary
    (`vector_part_bits()`), else 0."""
    typ = value.type
    if isinstance(typ, LLVMValueType):
        return vector_part_bits(typ.llvm_type)
    return 0


_SAVED = (
    r.R_X19,
    r.R_X20,
    r.R_X21,
    r.R_X22,
    r.R_X23,
    r.R_X24,
    r.R_X25,
    r.R_X26,
    r.R_X27,
    r.R_X28,
    r.R_FP,
    r.R_LR,
    r.R_SP,
)


def boundary(function: MIFunction, value: Value, reg: Register) -> FixedRegisterResult:
    if in_vector_register(value):
        return FixedRegisterResult(reg)
    sub = r.AArch64SubReg.sub_32 if _width(function, "ABI", value) <= 32 else None
    return FixedRegisterResult(reg, sub)


def call_result_registers(op: Operation) -> list[Register]:
    """The registers of the data results of the call `op`."""
    return result_registers(
        [g.value_type(value) for value in op.results if value.type is not type_state]
    )


def value_class(value: Value) -> RegisterClass:
    """The class a value lives in: FPR16, FPR32 or FPR64 for a half, float
    or double, FPR64 or FPR128 for a D or Q vector, GPR64 for the rest."""
    if width := vector_bits(value):
        return r.CLS_FPR64 if width == 64 else r.CLS_FPR128
    return float_class(value) if is_float_value(value) else r.CLS_GPR64


def result_registers(types: list[LLVMType]) -> list[Register]:
    """The registers of results with these parts: X0 upwards for integers
    and pointers, V0 upwards, as H, S, D or Q, for floats and vectors."""
    regs: list[Register] = []
    integers = floats = 0
    for typ in types:
        if is_register_part(typ):
            regs.append(_float_register(floats, typ))
            floats += 1
        else:
            regs.append(ARGUMENT_REGISTERS[integers])
            integers += 1
    return regs


# Facts, the extensions and pointer alignment the convention honors, and
# the indirect result.
_ARGUMENT_ATTRIBUTES = FACT_PARAMETER_ATTRIBUTES | {
    "signext",
    "zeroext",
    "align",
    "sret",
    "returned",
    "alignstack",
}


def _stack_slot(
    typ: LLVMType, offset: int, *, darwin: bool, unnamed: bool
) -> tuple[StackBlock, int]:
    # The slot spacing and the width actually accessed are separate.
    bits = (
        register_part_bits(typ)
        if is_register_part(typ)
        else typ.bits
        if isinstance(typ, IntegerType)
        else 64
    )
    # LLVM preserves i1, i8 and i16 specifically. Other short integers
    # first legalize to a word, even on the packed ABI.
    size = (
        1
        if bits in (1, 8)
        else 2
        if bits == 16
        else 4
        if bits <= 32
        else 16
        if bits == 128
        else 8
    )
    if darwin and unnamed and bits == 1:
        # Darwin passes a variadic boolean extended over the whole slot.
        size = 8
    # A Q vector takes 16 aligned bytes everywhere (CCAssignToStack<16, 16>).
    align = size if (darwin and not unnamed) or size == 16 else 8
    offset = (offset + align - 1) & -align
    return StackBlock(offset, size, align), offset + align


def _locations(
    function: MIFunction,
    convention: int,
    types: tuple[LLVMType, ...],
    result: LLVMType,
    attributes: list[tuple[Attribute, ...]],
    fixed: int | None = None,
) -> list[Register | StackBlock]:
    """One location for each part of `types` (aarch64/isel/boundary.py)."""
    policy = function.policy
    # The driver restores the ABI plan before attaching the policy
    # when it reads a capture between ABI planning and selection.
    darwin = (
        policy.darwin
        if isinstance(policy, AArch64Policy)
        else (
            function.module is not None
            and is_darwin(function.module.target.triple.encode())
        )
    )
    if convention == CXX_FAST_TLS and darwin:
        if (
            types
            or fixed is not None
            or not (isinstance(result, PointerType) or result is typ_void)
        ):
            raise RefusedInputError(
                f"@{function.name}: unsupported cxx_fast_tlscc signature"
            )
        return []
    if convention not in (C, FAST):
        name = CALLING_CONVENTION_NAMES.get(convention, str(convention))
        raise RefusedInputError(
            f"@{function.name}: unsupported AArch64 calling convention {name}"
        )
    # A result in memory takes its pointer in X8 in front of the arguments.
    regs: list[Register | StackBlock] = (
        [r.R_X8] if returns_in_memory(function.name, result) else []
    )
    offset = 0
    ordinary = 0
    vector = 0
    for index, (typ, attrs) in enumerate(zip(types, attributes, strict=True)):
        for attr in attrs:
            if attr.name not in _ARGUMENT_ATTRIBUTES:
                raise RefusedInputError(
                    f"@{function.name}: unsupported argument attribute {attr.name}"
                )
        groups = abi_groups(function.name, typ)
        stack_align = next(
            (attr.argument for attr in attrs if attr.name == "alignstack"), None
        )
        assert stack_align is None or isinstance(stack_align, int)
        if any(attr.name == "sret" for attr in attrs):
            if (
                r.R_X8 in regs
                or not isinstance(typ, PointerType)
                or result is not typ_void
            ):
                raise RefusedInputError(f"@{function.name}: unsupported sret signature")
            regs.append(r.R_X8)
            continue
        unnamed = darwin and fixed is not None and index >= fixed
        for group in groups:
            count = len(group.parts)
            if is_register_part(group.parts[0]):
                # V0 through V7, counted apart; a block that does not fit
                # goes to the stack whole and closes them (AAPCS64 C.3).
                if not unnamed and vector + count <= len(FLOAT_ARGUMENT_REGISTERS):
                    regs.extend(
                        _float_register(vector + k, part)
                        for k, part in enumerate(group.parts)
                    )
                    vector += count
                    continue
                vector = len(FLOAT_ARGUMENT_REGISTERS)
                offset = _stack_group(
                    group,
                    offset,
                    regs,
                    darwin,
                    unnamed,
                    function.data_layout,
                    stack_align,
                )
                continue
            if group.kind is GroupKind.PAIR:
                # The words of an integer wider than 64 bits: the first in
                # X0 to X6, on Linux an even one; the others follow it into
                # the registers left, then onto the stack, as llc's
                # CCIfSplit rules. Without a register the words go to the
                # stack at 16 and close X7.
                if not darwin:
                    ordinary += ordinary & 1
                if not unnamed and ordinary < len(ARGUMENT_REGISTERS) - 1:
                    take = min(count, len(ARGUMENT_REGISTERS) - ordinary)
                    regs.extend(ARGUMENT_REGISTERS[ordinary : ordinary + take])
                    ordinary += take
                    for part in group.parts[take:]:
                        slot, offset = _stack_slot(
                            part, offset, darwin=darwin, unnamed=unnamed
                        )
                        regs.append(slot)
                    continue
            elif not unnamed and ordinary + count <= len(ARGUMENT_REGISTERS):
                regs.extend(ARGUMENT_REGISTERS[ordinary : ordinary + count])
                ordinary += count
                continue
            if group.kind is not GroupKind.SINGLE:
                # A pair or a block goes to the stack whole and leaves no
                # register to later arguments.
                ordinary = len(ARGUMENT_REGISTERS)
            offset = _stack_group(
                group,
                offset,
                regs,
                darwin,
                unnamed,
                function.data_layout,
                stack_align,
            )
    return regs


def _stack_group(
    group: AbiGroup,
    offset: int,
    regs: list[Register | StackBlock],
    darwin: bool,
    unnamed: bool,
    layout: DataLayout,
    stack_align: int | None = None,
) -> int:
    """Place `group` on the stack from `offset` and return the end. A pair
    or block is aligned once; its integer parts take a slot each, its float
    and vector parts are packed by their size, as LLVM allocates a block
    of them (finishStackBlock). Such a block starts at the data layout
    alignment of its array element, or at an `alignstack` of the argument,
    at most 16 and on Linux at least 8, as llc's CC_AArch64_Custom_Block:
    a block of `<6 x float>` at 16, of floats at 8 on Linux and 4 on
    Darwin. An unnamed block on Darwin starts at 8 whatever its type, as
    llc's CC_AArch64_Custom_Stack_Block. A single value ignores
    `alignstack`, as llc."""
    first = group.parts[0]
    if group.kind is not GroupKind.SINGLE:
        align = group.stack_align
        if unnamed and group.member is not None:
            align = 8
        else:
            if group.member is not None:
                align = layout.abi_alignment(group.member)
            if stack_align is not None:
                align = stack_align
            if group.member is not None or stack_align is not None:
                align = min(align, 16)
                if not darwin:
                    align = max(align, 8)
        offset = (offset + align - 1) & -align
    if group.kind is not GroupKind.SINGLE and is_register_part(first):
        size = register_part_bits(first) // 8
        for _ in group.parts:
            regs.append(StackBlock(offset, size, size))
            offset += size
        return offset
    for part in group.parts:
        slot, offset = _stack_slot(part, offset, darwin=darwin, unnamed=unnamed)
        regs.append(slot)
    return offset


def call_locations(
    function: MIFunction, call: Operation
) -> list[Register | StackBlock]:
    props = g.call_properties(call)
    if props.bundles:
        raise RefusedInputError(f"@{function.name}: unsupported call operand bundles")
    target = g.payload(call.operands[0].value)
    if isinstance(target, Function):
        if target.name.startswith("llvm."):
            raise RefusedInputError(
                f"@{function.name}: unsupported AArch64 call @{target.name}"
            )
        if target.calling_convention and not props.calling_convention:
            name = CALLING_CONVENTION_NAMES.get(
                target.calling_convention, str(target.calling_convention)
            )
            raise RefusedInputError(
                f"@{function.name}: unsupported AArch64 callee {name}"
            )
    types = _call_types(function, call)
    return _locations(
        function,
        props.calling_convention,
        types,
        props.function_type.return_type,
        [call_argument_attributes(call, k) for k in range(len(types))],
        len(tuple(props.function_type.parameter_types))
        if props.function_type.variable_arguments
        else None,
    )


def _hidden(function: MIFunction, call: Operation) -> int:
    """1 if `call` passes the pointer to its result in memory first."""
    result = g.call_properties(call).function_type.return_type
    return int(returns_in_memory(function.name, result))


def _call_types(function: MIFunction, call: Operation) -> tuple[LLVMType, ...]:
    """The types of a call's LLVM arguments: its parameters', whose parts
    are its first operands behind the pointer to a result in memory
    (aarch64/isel/boundary.py), then those of the operands a variadic call
    passes beyond them, or the types it kept of those it split."""
    props = g.call_properties(call)
    parameters = tuple(props.function_type.parameter_types)
    if props.variadic_types:
        return parameters + props.variadic_types
    passed = _hidden(function, call) + sum(
        len(abi_parts(function.name, t)) for t in parameters
    )
    extra = tuple(g.value_type(a) for a in g.call_arguments(call)[passed:])
    return parameters + extra


def call_part_arguments(function: MIFunction, call: Operation) -> list[int | None]:
    """For each argument operand of `call`, the LLVM argument it is a part
    of, whose attributes it has; None for the pointer to a result in
    memory."""
    hidden: list[int | None] = [None] * _hidden(function, call)
    return hidden + [
        index
        for index, typ in enumerate(_call_types(function, call))
        for _ in abi_parts(function.name, typ)
    ]


def leaf_convention(function: MIFunction) -> CallingConvention:
    """X8 carries an indirect result pointer outside the argument sequence."""
    decl = function.declaration
    args = function.entry().arguments[1:]
    results = function.exit().arguments[1:]
    if decl is not None:
        typ = decl.value_type
        assert isinstance(typ, FunctionType)
        inputs = _locations(
            function,
            decl.calling_convention,
            tuple(typ.parameter_types),
            typ.return_type,
            [a.attributes for a in decl.arguments],
            len(decl.arguments) if typ.variable_arguments else None,
        )
    else:
        inputs = _locations(
            function,
            0,
            tuple(g.value_type(arg) for arg in args),
            typ_void,
            [() for _ in args],
        )
    floats = sum(in_vector_register(value) for value in results)
    if (
        len(args) != len(inputs)
        or floats > len(FLOAT_ARGUMENT_REGISTERS)
        or len(results) - floats > len(ARGUMENT_REGISTERS)
    ):
        raise RefusedInputError(
            f"@{function.name}: mismatched AArch64 ABI parameters or multiple returns"
        )
    return CallingConvention(
        arguments=[reg for reg in inputs if isinstance(reg, Register)],
        argument_locations=list(inputs),
        return_values=result_registers([g.value_type(value) for value in results]),
        callee_saves=list(_SAVED),
        clobbers=0,
    )


def plan_aarch64_abi(function: MIFunction) -> None:
    """Constrain the generic entry and exit without inserting copies."""
    cc = leaf_convention(function)
    for block, regs in (
        (function.entry(), cc.argument_locations),
        (function.exit(), cc.return_values),
    ):
        for value, reg in zip(block.arguments[1:], regs, strict=True):
            if not isinstance(reg, Register):
                continue
            typ = value.type
            if not isinstance(typ, (LLVMValueType, LegalizedScalarType)):
                raise RefusedInputError(
                    f"@{function.name}: expected a generic ABI value"
                )
            value.type = replace(
                typ, register_constraint=boundary(function, value, reg)
            )
