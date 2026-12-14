"""Expand generic MIR before ABI planning and scalar legalization.

Target choices (FMA availability and runtime calls) live here. Replacements
belong to real blocks with explicit state. Constant-expression and aggregate
children are exposed before legalization, including typed GEPs with symbolic
indices for the generic GEP rewrite; selection never builds scratch MIR.
Run after vector legalization. `lower_x86_mir()` runs the lowering rules,
thread-local addresses and the generic rewrites in one registry and one
fixpoint (`rewrite_generic_mir()` with x86's limits), the lowering rules
first where both have rules for a key; dynamic-stack/division/FMA
preparation remain separate steps before it.

Registered callbacks require their opcode/callee keys to match; they do not
repeat those checks. Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import replace
from fractions import Fraction
from functools import partial
from math import gcd

from ir.ir import Block, Operation, OperationName, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.atomic_expand import atomic_rmw_rule
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import build_call, build_call_properties, callee_name, callee_properties
from isel.divisibility import R_DIVISIBILITY_TEST
from isel.expand import (
    FLOAT_MINMAX_INTRINSICS,
    expand_abs_difference,
    expand_byte_funnel_shift,
    expand_constant_expression,
    expand_deposit_extract,
    expand_float_minmax,
    expand_fmuladd,
    expand_infinity_compare,
    expand_integer_intrinsic,
    expand_is_fpclass,
    expand_is_fpclass_f80,
    expand_minmax,
    expand_narrow_umul_overflow,
    expand_non_native_funnel_shift,
    expand_odd_bit_count,
    expand_odd_bitreverse,
    expand_three_way_compare,
    fabs_source,
)
from isel.fma_negation import fold_fma_negations
from isel.generic_build import (
    build,
    build_constant,
    build_fconst,
    build_iconst,
    build_poison,
    build_undef,
    build_value,
    build_values,
    function_of,
)
from isel.generic_ext_ops import (
    I_FMA,
    FMAProperties,
    I_AddCarry,
    I_ExtractInteger,
    I_JoinIntegers,
    I_PtrAdd,
    I_SubBorrow,
)
from isel.generic_ops import (
    AllocaProperties,
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    GetElementPtrProperties,
    IndicesProperties,
    LoadProperties,
    MemoryAccessProperties,
    SelectProperties,
    StoreProperties,
    piece_properties,
)
from isel.generic_rewrite import (
    FREE_WIDTH_REWRITES,
    GENERIC_RULES,
    R_EQUALITY_CONJUNCTION,
    R_FOLD_CONSTANT_SELECT,
    R_LOAD_VECTOR_AS_INTEGER,
    R_NARROW_DEMANDED_REMAINDER,
    R_SELECT_FLOAT_CONSTANT_BITS,
    R_STORE_FLOAT_CONSTANT_BITS,
    R_XOR_PARALLEL_BIT_CHOICE,
    GenericRewriteContext,
    GenericRewritePolicy,
    rewrite_generic_mir,
)
from isel.libcalls import expand_memory_intrinsic
from isel.lower_memops import is_volatile_memcpy
from isel.rewrite import (
    RewriteContext,
    RewriteRule,
    Rewrites,
    apply_rewrites,
    rewrites_of,
)
from isel.rewrite_utils import (
    append_operation,
    declare_function,
    replace_call,
    replace_pure,
)
from isel.vector_legalize import constant_lane
from isel.wide_integers import expand_i128_bit_intrinsic, i128_overflow_parts
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantArray,
    ConstantDataArray,
    ConstantExpr,
    ConstantExprOpcode,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantStruct,
    ConstantVector,
    GetElementPtrConstantExpr,
    PtrAddConstantExpr,
)
from llvm_ir.float_format import FORMATS, FloatClass, decode, encode
from llvm_ir.gep import decompose_gep
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import Predicate, TailCallKind
from llvm_ir.types import (
    ArrayType,
    FunctionType,
    IntegerType,
    PointerType,
    StructType,
    Type,
    VectorType,
    typ_double,
    typ_float,
    typ_i1,
    typ_void,
    typ_x86_fp80,
)
from mir.arbitrary import arbitrary_state, is_arbitrary
from mir.definition_order import sort_into_definition_order
from mir.exceptions import exception_type_ids
from mir.mifunction import MIFunction, landing_pads
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import input_state, optional_input_state, type_state
from x86.gen.features import X86Feature
from x86.generic_ops import (
    I_FloatAbs,
    I_FloatAnd,
    I_FloatNeg,
    I_FloatOr,
    I_FloatSign,
    I_FP80FromBits,
    I_FP80HighBits,
    I_FP80LowBits,
    I_FPToUI64,
)
from x86.instruction_lists import ROUNDING_IMMEDIATES
from x86.isel._isel_atomics import native_atomic_rmw
from x86.isel._isel_dynamic_stack import (
    lower_dynamic_allocas,
    save_stack_around_invokes,
)
from x86.isel.atomic_pairs import (
    atomic_pair_rules,
    atomic_widths,
    split_cmpxchg_arguments,
)
from x86.isel.atomic_rewrites import (
    R_ATOMIC_BIT_TEST,
    R_ATOMIC_FLAG_TEST,
    R_ATOMIC_SIGN_XOR,
    R_LOWER_ATOMIC_BIT_TEST_VALUES,
)
from x86.isel.packed_extracts import R_SHARED_PACKED_SIGNED_EXTRACTS
from x86.isel.shuffle_rewrites import R_SHARED_YMM_INTERLEAVES
from x86.isel.thread_local import thread_local_rule, thread_pointer_rule
from x86.isel.vector import vector_register_bits
from x86.isel.word_rewrites import R_TRUNCATED_FIELD, R_WIDEN_MASKED_RMW
from x86.policy import X86Policy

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


def _reads_no_order(operation: Operation) -> bool:
    """Whether `operation` reads no state or the arbitrary one."""
    state = optional_input_state(operation)
    return state is None or is_arbitrary(state)


def build_runtime_call(
    block: Block,
    name: str,
    typ: Type,
    arguments: tuple[Value | Operation, ...],
    *,
    unordered: bool = False,
) -> Operation:
    """A call of the runtime function `name`; `unordered` when it stands for
    an operation with nothing to order, and so reads the arbitrary state."""
    function_type = FunctionType(
        typ, tuple(g.value_type(g.result_value(v)) for v in arguments), False
    )
    target = declare_function(function_of(block), name, function_type)
    return build_call(
        block,
        typ,
        (
            build_constant(function_of(block), target),
            *(g.result_value(value) for value in arguments),
        ),
        build_call_properties(
            ops.I_Call,
            {
                "function_type": function_type,
                "num_arguments": len(arguments),
                "tail_kind": TailCallKind.NONE,
                "runtime_call": True,
                "argument_attributes": (),
                "return_attributes": (),
                "attributes": UNORDERED_ATTRIBUTES if unordered else (),
                "calling_convention": 0,
                "bundles": [],
                "forwards_variadic_arguments": False,
            },
        ),
    )


def _lower_memory_call(_ctx: RewriteContext, operation: Operation) -> bool:
    """`llvm.memcpy`, `llvm.memmove` and `llvm.memset` as calls of the C
    library's functions."""
    if g.call_properties(operation).bundles:
        return False
    if is_volatile_memcpy(operation, 64):
        return False
    call = expand_memory_intrinsic(
        operation, size_type=IntegerType(64), int_type=IntegerType(32)
    )
    if call is None:
        raise ValueError(f"Unsupported memory intrinsic {callee_name(operation)}")
    replace_call(operation, call)
    return True


R_LOWER_MEMORY_CALL = RewriteRule(
    _lower_memory_call,
    callee_prefixes=("llvm.memcpy.", "llvm.memmove.", "llvm.memset."),
)


def _form_native_fma(_ctx: RewriteContext, operation: Operation) -> bool:
    call = g.call_properties(operation)
    if call.bundles:
        return False
    signature = call.function_type
    typ = signature.return_type
    lane_type = typ.element_type if isinstance(typ, VectorType) else typ
    if lane_type not in (typ_float, typ_double):
        return False
    width = 32 if lane_type is typ_float else 64
    vector = f"v{typ.num_elements}" if isinstance(typ, VectorType) else ""
    name = callee_name(operation)
    if name.rsplit(".", 1)[-1] != f"{vector}f{width}":
        return False
    arguments = g.call_arguments(operation)
    if (
        len(arguments) != 3
        or any(g.value_type(argument) != typ for argument in arguments)
        or signature.variable_arguments
    ):
        raise ValueError(f"Invalid floating-point intrinsic {name}")
    replace_pure(
        operation,
        build_value(operation.block, I_FMA, typ, arguments, FMAProperties()),
    )
    return True


R_FORM_FMA = RewriteRule(
    _form_native_fma,
    callees=("llvm.fmuladd.f32", "llvm.fmuladd.f64"),
    callee_prefixes=("llvm.fma.", "llvm.fmuladd.v"),
)


def _fold_fma_negations(_ctx: RewriteContext, operation: Operation) -> bool:
    return fold_fma_negations(operation, I_FloatNeg)


R_FOLD_FMA_NEGATIONS = RewriteRule(_fold_fma_negations, operations=(I_FMA,))


def _lower_libm_call(
    _ctx: RewriteContext, operation: Operation, policy: X86Policy
) -> bool:
    """A scalar floating-point intrinsic as a call of the C library's
    function, except the roundings SSE4.1 selects and the `fma` FMA3 does."""
    if g.call_properties(operation).bundles:
        return False
    name = callee_name(operation)
    parts = name.split(".")
    if len(parts) != 3:
        return False
    rounding = parts[1] in ROUNDING_IMMEDIATES
    if rounding and parts[2] != "f80" and X86Feature.FeatureSSE41 in policy.features:
        # `roundss`/`roundsd` (`_rounding_intrinsic()` in x86/isel).
        return False
    if not (
        parts[1] in _LIBM
        or (rounding and parts[2] == "f80")
        or (
            # fma rounds once: without FMA3, fma(), fmaf() or fmal(),
            # never a product and a sum.
            parts[1] == "fma"
            and (parts[2] == "f80" or X86Feature.FeatureFMA not in policy.features)
        )
    ) or parts[2] not in ("f32", "f64", "f80"):
        return False
    typ = {"f32": typ_float, "f64": typ_double, "f80": typ_x86_fp80}[parts[2]]
    arguments = g.call_arguments(operation)
    if (
        g.call_properties(operation).function_type.return_type is not typ
        or len(arguments) != (3 if parts[1] == "fma" else 2 if parts[1] == "pow" else 1)
        or any(g.value_type(arg) is not typ for arg in arguments)
    ):
        raise ValueError(f"Invalid floating-point intrinsic {name}")
    call = build_runtime_call(
        operation.block,
        parts[1] + ("f" if typ is typ_float else "l" if typ is typ_x86_fp80 else ""),
        typ,
        tuple(arguments),
        # It keeps the state of the intrinsic it stands for.
        unordered=_reads_no_order(operation),
    )
    replace_call(operation, call)
    return True


def _lower_fmuladd(
    _ctx: RewriteContext, operation: Operation, policy: X86Policy
) -> bool:
    """`llvm.fmuladd` as a product and a sum where no FMA3 instruction
    computes it."""
    typ = g.call_properties(operation).function_type.return_type
    if g.call_properties(operation).bundles or (
        typ is not typ_x86_fp80 and X86Feature.FeatureFMA in policy.features
    ):
        return False
    replace_pure(operation, expand_fmuladd(operation))
    return True


def _lower_minmax(ctx: RewriteContext, operation: Operation) -> bool:
    if g.call_properties(operation).bundles:
        return False
    typ = g.call_properties(operation).function_type.return_type
    # Vector legalization has already unrolled unsupported min/max;
    # supported forms survive to packed instruction selection.
    if isinstance(typ, VectorType):
        # These intrinsics are pure. Remove their conservative call
        # state so a saturating pack can cover an otherwise unsupported
        # clamp without selection visiting its unused intermediate calls.
        if any(result.type is type_state for result in operation.results):
            replacement = Operation(
                ops.I_BuiltinCall,
                operation.block,
                replace(g.call_properties(operation)),
            )
            for argument in g.data_inputs(operation):
                replacement.add_operand(argument)
            replacement.add_result(operation.results[0].type)
            append_operation(operation.block, replacement)
            replace_pure(operation, replacement)
            return True
        return False
    # Any width: the comparison and select it expands to are legalized
    # after it, a wide one in limbs (doc/wide_integers.md, "Computations").
    return _expand_intrinsic(ctx, operation, expand_minmax)


R_LOWER_MINMAX = RewriteRule(
    _lower_minmax,
    callee_prefixes=("llvm.smin.", "llvm.smax.", "llvm.umin.", "llvm.umax."),
)


def _lower_ctpop(ctx: RewriteContext, operation: Operation, policy: X86Policy) -> bool:
    name = callee_name(operation)
    if (
        X86Feature.FeaturePOPCNT in policy.features
        and name
        in ("llvm.ctpop.i8", "llvm.ctpop.i16", "llvm.ctpop.i32", "llvm.ctpop.i64")
        and g.call_properties(operation).function_type.return_type
        == IntegerType(int(name.split(".")[2][1:]))
    ):
        # `popcnt` (`_ctpop()` in x86/isel/_isel_intrinsics.py).
        return False
    return _expand_intrinsic(ctx, operation, expand_integer_intrinsic)


def _lower_deposit_extract(
    ctx: RewriteContext, operation: Operation, policy: X86Policy
) -> bool:
    name = callee_name(operation)
    typ = g.call_properties(operation).function_type.return_type
    if (
        X86Feature.FeatureBMI2 in policy.features
        and isinstance(typ, IntegerType)
        and typ.bits in (8, 16, 32, 64)
        and name.endswith(f".i{typ.bits}")
    ):
        # `pdep`/`pext` (`_deposit_extract()` in x86/isel/_isel_intrinsics.py).
        return False
    return _expand_intrinsic(ctx, operation, expand_deposit_extract)


def _expand_intrinsic(
    _ctx: RewriteContext,
    operation: Operation,
    expand: Callable[[Operation], Value | None],
) -> bool:
    """An intrinsic `expand` replaces with ordinary operations, if it does."""
    if g.call_properties(operation).bundles:
        return False
    replacement = expand(operation)
    if replacement is None:
        return False
    replace_pure(operation, replacement)
    return True


def _expand_saturating_conversion(operation: Operation) -> Value | None:
    """Use a truncating conversion for in-range values and select endpoints.

    The exclusive upper bound is a power of two, so rounding an integer
    maximum to the source format cannot move the saturation boundary.
    An ordered lower-bound test also selects zero for NaN.
    """
    signed = callee_name(operation).startswith("llvm.fptosi.sat.")
    typ = g.value_type(operation.results[0])
    (source,) = g.call_arguments(operation)
    source_type = g.value_type(source)
    if (
        not isinstance(typ, IntegerType)
        or not 1 <= typ.bits <= 64
        or source_type not in (typ_float, typ_double, typ_x86_fp80)
    ):
        return None
    block = operation.block
    function = function_of(block)
    limit = 1 << (typ.bits - signed)
    fmt = FORMATS[source_type]
    upper_bits, _ = encode(fmt, False, Fraction(limit))
    lower_bits, _ = encode(fmt, signed, Fraction(limit if signed else 0))
    lower = build_fconst(function, source_type, lower_bits)
    upper = build_fconst(function, source_type, upper_bits)
    zero = build_iconst(function, typ, 0)
    maximum = build_iconst(function, typ, limit - 1)
    converted = build_value(
        block,
        ops.I_FPToSI if signed else ops.I_FPToUI,
        typ,
        (source,),
        CastProperties(),
    )
    high = build_value(
        block,
        ops.I_FCmp,
        typ_i1,
        (source, upper),
        CompareProperties(pred=Predicate.OGE),
    )
    enough = build_value(
        block,
        ops.I_FCmp,
        typ_i1,
        (source, lower),
        CompareProperties(pred=Predicate.OGE),
    )
    if signed:
        ordered = build_value(
            block,
            ops.I_FCmp,
            typ_i1,
            (source, source),
            CompareProperties(pred=Predicate.ORD),
        )
        minimum = build_iconst(function, typ, -limit)
        below = build_value(
            block, ops.I_Select, typ, (ordered, minimum, zero), SelectProperties()
        )
    else:
        below = zero
    clamped = build_value(
        block, ops.I_Select, typ, (high, maximum, converted), SelectProperties()
    )
    return build_value(
        block, ops.I_Select, typ, (enough, clamped, below), SelectProperties()
    )


R_EXPAND_SATURATING_CONVERSION = RewriteRule(
    partial(_expand_intrinsic, expand=_expand_saturating_conversion),
    callee_prefixes=("llvm.fptosi.sat.", "llvm.fptoui.sat."),
)


def _lower_integer_rounding(_ctx: RewriteContext, operation: Operation) -> bool:
    if g.call_properties(operation).bundles:
        return False
    typ = g.value_type(operation.results[0])
    (source,) = g.call_arguments(operation)
    source_type = g.value_type(source)
    if (
        not isinstance(typ, IntegerType)
        or not 1 <= typ.bits <= 64
        or source_type not in (typ_float, typ_double, typ_x86_fp80)
    ):
        return False

    block = operation.block
    kind = callee_name(operation).split(".")[1]
    if (
        kind in ("lrint", "llrint")
        and typ.bits in (32, 64)
        and source_type in (typ_float, typ_double)
    ):
        return False

    # long and long long both return i64 on the supported x86-64 ABIs.
    suffix = (
        "f" if source_type is typ_float else "l" if source_type is typ_x86_fp80 else ""
    )
    wide = IntegerType(64)
    call = build_runtime_call(
        block, kind + suffix, wide, (source,), unordered=_reads_no_order(operation)
    )
    if typ == wide:
        replace_call(operation, call)
        return True
    call.add_operand(input_state(operation))
    state = call.add_result(type_state)
    for result in operation.results:
        if result.type is type_state:
            replace_uses_with(result, state)
    converted = build_value(
        block, ops.I_Trunc, typ, (call.results[0],), CastProperties()
    )
    replace_pure(operation, converted)
    return True


R_LOWER_INTEGER_ROUNDING = RewriteRule(
    _lower_integer_rounding,
    callee_prefixes=("llvm.lrint.", "llvm.llrint.", "llvm.lround.", "llvm.llround."),
)


R_EXPAND_I128_BIT_INTRINSIC = RewriteRule(
    partial(_expand_intrinsic, expand=expand_i128_bit_intrinsic),
    callee_prefixes=(
        "llvm.ctlz.",
        "llvm.cttz.",
        "llvm.ctpop.",
        "llvm.bswap.",
        "llvm.bitreverse.",
    ),
)
R_EXPAND_ODD_BIT_COUNT = RewriteRule(
    partial(_expand_intrinsic, expand=expand_odd_bit_count),
    callee_prefixes=("llvm.ctlz.", "llvm.cttz."),
)
R_EXPAND_BITREVERSE = RewriteRule(
    partial(_expand_intrinsic, expand=expand_odd_bitreverse),
    callee_prefixes=("llvm.bitreverse.",),
)
R_EXPAND_SATURATING = RewriteRule(
    partial(_expand_intrinsic, expand=expand_integer_intrinsic),
    callee_prefixes=(
        "llvm.uadd.sat.",
        "llvm.usub.sat.",
        "llvm.sadd.sat.",
        "llvm.ssub.sat.",
    ),
)
R_EXPAND_ABS = RewriteRule(
    partial(_expand_intrinsic, expand=expand_abs_difference),
    callee_prefixes=("llvm.abs.",),
)
R_EXPAND_THREE_WAY_COMPARE = RewriteRule(
    partial(_expand_intrinsic, expand=expand_three_way_compare),
    callee_prefixes=("llvm.scmp.", "llvm.ucmp."),
)


def _expand_funnel_shift(operation: Operation) -> Value | None:
    return expand_byte_funnel_shift(operation) or expand_non_native_funnel_shift(
        operation
    )


def _expand_ptrmask(operation: Operation) -> Value | None:
    """Mask a 64-bit integral pointer with ordinary integer code."""
    pointer = PointerType(0)
    integer = IntegerType(64)
    layout = function_of(operation).data_layout
    if (
        layout.pointer_size_bits() != 64
        or 0 in layout.non_integral_address_spaces
        or g.call_properties(operation).function_type
        != FunctionType(pointer, (pointer, integer), False)
    ):
        return None
    address, mask = g.call_arguments(operation)
    block = operation.block
    bits = build_value(block, ops.I_PtrToInt, integer, (address,), CastProperties())
    masked = build_value(block, ops.I_And, integer, (bits, mask), BinOpProperties())
    return build_value(block, ops.I_IntToPtr, pointer, (masked,), CastProperties())


R_EXPAND_PTRMASK = RewriteRule(
    partial(_expand_intrinsic, expand=_expand_ptrmask),
    callees=("llvm.ptrmask.p0.i64",),
)


def _narrow_overflow_result(
    block: Block,
    typ: IntegerType,
    result: Value,
    overflow: Value | None,
    extend: MIOperationName,
) -> tuple[Value, Value]:
    """Detect overflow of the original width as well as the carrier width."""
    narrow = build_value(block, ops.I_Trunc, typ, (result,), CastProperties())
    extended = build_value(
        block, extend, g.value_type(result), (narrow,), CastProperties()
    )
    flag_type = IntegerType(1)
    lost = build_value(
        block,
        ops.I_ICmp,
        flag_type,
        (extended, result),
        CompareProperties(pred=Predicate.NE),
    )
    if overflow is not None:
        lost = build_value(
            block, ops.I_Or, flag_type, (overflow, lost), BinOpProperties()
        )
    return narrow, lost


def _expand_overflow(ctx: RewriteContext, operation: Operation) -> bool:
    kind = callee_name(operation).split(".")[1]
    pair = g.call_properties(operation).function_type.return_type
    if not isinstance(pair, StructType) or len(pair.contained_types) != 2:
        return False
    typ = pair.contained_types[0]
    if not isinstance(typ, IntegerType) or typ.bits > 128:
        return False
    if typ.bits <= 64:
        return kind == "umul" and _expand_intrinsic(
            ctx, operation, expand_narrow_umul_overflow
        )
    if g.call_properties(operation).bundles:
        return False
    extracts: list[Operation] = []
    for use in g.result_value(operation).uses:
        if not isinstance(use, OpOperand) or use.owner.name is not ops.I_ExtractValue:
            return False
        extracts.append(use.owner)
    first, second = g.call_arguments(operation)
    if typ.bits < 128:
        block = operation.block
        carrier = IntegerType(128)
        extend = ops.I_SExt if kind.startswith("s") else ops.I_ZExt
        first, second = (
            build_value(block, extend, carrier, (operand,), CastProperties())
            for operand in (first, second)
        )
        result, overflow = i128_overflow_parts(operation, kind, first, second)
        parts = _narrow_overflow_result(block, typ, result, overflow, extend)
    else:
        parts = i128_overflow_parts(operation, kind, first, second)
    for extract in extracts:
        (index,) = extract.props(IndicesProperties).indices
        replace_pure(extract, parts[index])
    replace_pure(operation, parts[0])
    return True


R_EXPAND_FUNNEL_SHIFT = RewriteRule(
    partial(_expand_intrinsic, expand=_expand_funnel_shift),
    callee_prefixes=("llvm.fshl.", "llvm.fshr."),
)
R_EXPAND_OVERFLOW = RewriteRule(
    _expand_overflow,
    callee_prefixes=tuple(
        f"llvm.{kind}.with.overflow."
        for kind in ("sadd", "uadd", "ssub", "usub", "smul", "umul")
    ),
)
# Before wide integers are lowered: its tests read parts of an i80.
R_EXPAND_IS_FPCLASS_F80 = RewriteRule(
    partial(_expand_intrinsic, expand=expand_is_fpclass_f80),
    callees=("llvm.is.fpclass.f80",),
)
R_EXPAND_IS_FPCLASS = RewriteRule(
    partial(_expand_intrinsic, expand=expand_is_fpclass),
    callees=("llvm.is.fpclass.f32", "llvm.is.fpclass.f64"),
)


def _absolute_source(value: Value) -> Value | None:
    """x of `fabs(x)`, as the call or as the `I_FloatAbs` it lowers to."""
    if not g.matches(value, I_FloatAbs):
        return fabs_source(value)
    source, mask = g.data_inputs(g.operation(value))
    bits = 32 if g.value_type(source) is typ_float else 64
    return source if g.float_constant_bits(mask) == (1 << (bits - 1)) - 1 else None


def _expand_infinity_compare(_ctx: RewriteContext, operation: Operation) -> bool:
    """`fcmp (fabs x), +inf` as an integer test of x's bits."""
    replacement = expand_infinity_compare(operation, _absolute_source)
    if replacement is None:
        return False
    replace_pure(operation, replacement)
    return True


R_EXPAND_INFINITY_COMPARE = RewriteRule(
    _expand_infinity_compare, operations=(ops.I_FCmp,)
)
R_EXPAND_FLOAT_MINMAX = RewriteRule(
    partial(_expand_intrinsic, expand=expand_float_minmax),
    callees=FLOAT_MINMAX_INTRINSICS,
)


def _zero(typ: Type) -> Constant:
    if isinstance(typ, IntegerType):
        return ConstantInt(typ, 0)
    if isinstance(typ, PointerType):
        return ConstantPointerNull(typ)
    if typ in (typ_float, typ_double, typ_x86_fp80):
        return ConstantFP(typ, 0)
    return ConstantAggregateZero(typ)


def _lower_constant(ctx: RewriteContext, operation: Operation) -> bool:
    function = function_of(operation)
    layout = ctx.function.data_layout
    constant = g.payload(operation.results[0])
    assert isinstance(constant, Constant)
    typ = constant.type
    replacement = expand_constant_expression(operation)
    if replacement is not None:
        replace_pure(operation, replacement)
        return True
    if isinstance(typ, VectorType) and (
        (
            isinstance(typ.element_type, PointerType)
            and isinstance(constant, (ConstantVector, GetElementPtrConstantExpr))
        )
        or (
            isinstance(constant, ConstantVector)
            and any(_is_pointer_integer(lane) for lane in constant.operands)
        )
    ):
        # Select symbolic lanes through scalar address lowering. Expand casts
        # before building insertions so simplification cannot rebuild the
        # original vector constant from its unchanged constant operands.
        result = build_undef(function, typ)
        for index in range(typ.num_elements):
            element = constant_lane(constant, index)
            lane = build_constant(function, element)
            if _is_pointer_integer(element):
                assert isinstance(lane.owner, Operation)
                expanded = expand_constant_expression(lane.owner)
                assert expanded is not None
                lane = expanded
            result = build_value(
                operation.block,
                ops.I_InsertElement,
                typ,
                (
                    result,
                    lane,
                    build_iconst(function, IntegerType(32), index),
                ),
                MIOperationProperties(),
            )
        replace_pure(operation, result)
        return True
    if isinstance(constant, (PtrAddConstantExpr, GetElementPtrConstantExpr)):
        if isinstance(constant, GetElementPtrConstantExpr):
            plan = decompose_gep(constant, layout)
            if plan.terms:
                assert constant.source_element_type is not None
                replacement = build_value(
                    operation.block,
                    ops.I_GetElementPtr,
                    typ,
                    tuple(
                        build_constant(function, _constant_operand(v))
                        for v in constant.operands
                    ),
                    GetElementPtrProperties(
                        source_element_type=constant.source_element_type,
                        inbounds=constant.inbounds,
                        nusw=constant.nusw,
                        nuw=constant.nuw,
                    ),
                )
                replace_pure(operation, replacement)
                return True
            operands = (
                build_constant(function, _constant_operand(constant.operands[0])),
                build_iconst(function, plan.index_type, plan.constant),
            )
        else:
            operands = tuple(
                build_constant(function, _constant_operand(v))
                for v in constant.operands
            )
        replace_pure(
            operation,
            build_value(
                operation.block, I_PtrAdd, typ, operands, MIOperationProperties()
            ),
        )
        return True
    elements = _aggregate_elements(constant)
    if elements is not None:
        result = build_undef(function, typ)
        for index, element in enumerate(elements):
            result = build_value(
                operation.block,
                ops.I_InsertValue,
                typ,
                (result, build_constant(function, element)),
                IndicesProperties(indices=(index,)),
            )
        replace_pure(operation, result)
        return True
    return False


R_LOWER_CONSTANT = RewriteRule(_lower_constant, operations=(ops.I_Constant,))


def _is_pointer_integer(value: object) -> bool:
    return (
        isinstance(value, ConstantExpr) and value.opcode is ConstantExprOpcode.PTRTOINT
    )


def _aggregate_elements(constant: Constant) -> tuple[Constant, ...] | None:
    """The members of a struct or array constant, which lowering builds
    with `insertvalue` as selection takes aggregates: a call argument, a
    returned value, a PHI. An array of bytes spelled as a string is one."""
    typ = constant.type
    if isinstance(typ, StructType):
        if isinstance(constant, ConstantStruct):
            return tuple(_constant_operand(v) for v in constant.operands)
        if isinstance(constant, ConstantAggregateZero):
            return tuple(_zero(t) for t in typ.contained_types)
        return None
    if not isinstance(typ, ArrayType):
        return None
    if isinstance(constant, ConstantArray):
        return tuple(_constant_operand(v) for v in constant.operands)
    if isinstance(constant, ConstantAggregateZero):
        return (_zero(typ.element_type),) * typ.num_elements
    element = typ.element_type
    if (
        isinstance(constant, ConstantDataArray)
        and isinstance(element, IntegerType)
        and element.bits == 8
    ):
        return tuple(
            ConstantInt(element, byte - 256 if byte > 127 else byte)
            for byte in constant.data_elements
        )
    return None


_I128_DIVISION: dict[OperationName, str] = {
    ops.I_SDiv: "__divti3",
    ops.I_UDiv: "__udivti3",
    ops.I_SRem: "__modti3",
    ops.I_URem: "__umodti3",
}


def _lower_i128_runtime(ctx: RewriteContext, operation: Operation) -> bool:
    """Use compiler runtime helpers for i128 division and float conversions.

    Divisions keep their input/output state, including arbitrary state for
    safe divisions and real state for potentially trapping ones. Pure
    conversions use an arbitrary state like frem.
    """
    function = ctx.function
    name = operation.name
    typ = g.value_type(operation.results[0])
    arguments = tuple(g.data_inputs(operation))
    wide = IntegerType(128)
    if name in _I128_DIVISION:
        if typ != wide:
            return False
        helper = _I128_DIVISION[name]
    else:
        to_float = name in (ops.I_SIToFP, ops.I_UIToFP)
        source_type = g.value_type(arguments[0])
        float_type = typ if to_float else source_type
        if (source_type if to_float else typ) != wide or float_type not in (
            typ_float,
            typ_double,
        ):
            return False
        suffix = "sf" if float_type is typ_float else "df"
        if to_float:
            prefix = "float" if name is ops.I_SIToFP else "floatun"
            helper = f"__{prefix}ti{suffix}"
        else:
            prefix = "fix" if name is ops.I_FPToSI else "fixuns"
            helper = f"__{prefix}{suffix}ti"
    call = build_runtime_call(
        operation.block,
        helper,
        typ,
        arguments,
        unordered=name not in _I128_DIVISION or _reads_no_order(operation),
    )
    if name in _I128_DIVISION:
        replace_call(operation, call)
    else:
        call.add_operand(arbitrary_state(function))
        call.add_result(type_state)
        replace_pure(operation, call)
    return True


R_LOWER_I128_RUNTIME = RewriteRule(
    _lower_i128_runtime,
    operations=(
        *_I128_DIVISION,
        ops.I_SIToFP,
        ops.I_UIToFP,
        ops.I_FPToSI,
        ops.I_FPToUI,
    ),
)


def _lower_float_helpers(_ctx: RewriteContext, operation: Operation) -> bool:
    block = operation.block
    function = function_of(block)
    if operation.name is ops.I_BuiltinCall and g.call_properties(operation).bundles:
        return False
    typ = (
        g.call_properties(operation).function_type.return_type
        if operation.name is ops.I_BuiltinCall
        else g.value_type(operation.results[0])
    )
    if operation.name is ops.I_FNeg and typ in (typ_float, typ_double):
        operand = operation.operands[0].value
        bits = 1 << (31 if typ is typ_float else 63)
        result = build_value(
            block,
            I_FloatNeg,
            typ,
            (operand, build_fconst(function, typ, bits)),
            MIOperationProperties(),
        )
    elif callee_name(operation) in ("llvm.fabs.f32", "llvm.fabs.f64"):
        arguments = g.call_arguments(operation)
        if (
            typ not in (typ_float, typ_double)
            or len(arguments) != 1
            or g.value_type(arguments[0]) is not typ
        ):
            raise ValueError("Invalid floating-point absolute value")
        bits = (1 << (31 if typ is typ_float else 63)) - 1
        result = build_value(
            block,
            I_FloatAbs,
            typ,
            (arguments[0], build_fconst(function, typ, bits)),
            MIOperationProperties(),
        )
    elif callee_name(operation) in ("llvm.copysign.f32", "llvm.copysign.f64"):
        arguments = g.call_arguments(operation)
        if (
            typ not in (typ_float, typ_double)
            or len(arguments) != 2
            or any(g.value_type(argument) is not typ for argument in arguments)
        ):
            raise ValueError("Invalid floating-point copysign")
        sign = 1 << (31 if typ is typ_float else 63)
        magnitude = build_value(
            block,
            I_FloatAbs,
            typ,
            (arguments[0], build_fconst(function, typ, sign - 1)),
            MIOperationProperties(),
        )
        sign_bit = build_value(
            block,
            I_FloatSign,
            typ,
            (arguments[1], build_fconst(function, typ, sign)),
            MIOperationProperties(),
        )
        result = build_value(
            block,
            I_FloatOr,
            typ,
            (magnitude, sign_bit),
            MIOperationProperties(),
        )
    elif (
        operation.name is ops.I_FPToUI
        and typ == IntegerType(64)
        and g.value_type(operation.operands[0].value) in (typ_float, typ_double)
    ):
        operand = operation.operands[0].value
        source_type = g.value_type(operand)
        bits = 1593835520 if source_type is typ_float else 4890909195324358656
        result = build_value(
            block,
            I_FPToUI64,
            typ,
            (operand, build_fconst(function, source_type, bits)),
            MIOperationProperties(),
        )
    else:
        return False
    replace_pure(operation, result)
    return True


R_LOWER_FLOAT_HELPERS = RewriteRule(
    _lower_float_helpers,
    operations=(ops.I_FNeg, ops.I_FPToUI),
    callees=(
        "llvm.fabs.f32",
        "llvm.fabs.f64",
        "llvm.copysign.f32",
        "llvm.copysign.f64",
    ),
)


def _lower_resume(_ctx: RewriteContext, operation: Operation) -> bool:
    block = operation.block
    exception = build_value(
        block,
        ops.I_ExtractValue,
        PointerType(0),
        (operation.operands[0].value,),
        IndicesProperties(indices=(0,)),
    )
    call = build_runtime_call(block, "_Unwind_Resume", typ_void, (exception,))
    call.add_operand(input_state(operation))
    state = call.add_result(type_state)
    # Build a fresh terminator rather than retaining parsed Resume operand
    # constraints after replacing its exception/state operands by one state.
    build(block, ops.I_Unreachable, (state,), MIOperationProperties())
    invalidate_operation(operation)
    return True


R_LOWER_RESUME = RewriteRule(_lower_resume, operations=(ops.I_Resume,))


def _lower_type_id(ctx: RewriteContext, operation: Operation) -> bool:
    """`llvm.eh.typeid.for` is the constant type ID of its type info, the
    selector value a landing pad compares the unwinder's against
    (`exception_type_ids()` in mir/exceptions.py)."""
    function = ctx.function
    (argument,) = g.call_arguments(operation)
    payload = g.payload(argument)
    if isinstance(payload, ConstantPointerNull):
        type_info = None
    elif isinstance(payload, GlobalValue):
        type_info = payload.name
    else:
        raise ValueError(f"llvm.eh.typeid.for of {type(payload).__name__}")
    ids = exception_type_ids(landing_pads(function))
    # A type info no landing pad names gets the next number, as in LLVM.
    number = ids.get(type_info, len(ids) + 1)
    replace_pure(operation, build_iconst(function, IntegerType(32), number))
    return True


# The historical startswith check, including the unsuffixed name.
R_LOWER_TYPE_ID = RewriteRule(_lower_type_id, callee_prefixes=("llvm.eh.typeid.for",))


_FLOAT_PAIR_LIBCALLS = {
    "llvm.modf.f32": ("modff", typ_float, typ_float),
    "llvm.modf.f64": ("modf", typ_double, typ_double),
    "llvm.frexp.f32.i32": ("frexpf", typ_float, IntegerType(32)),
    "llvm.frexp.f64.i32": ("frexp", typ_double, IntegerType(32)),
    "llvm.frexp.f80.i32": ("frexpl", typ_x86_fp80, IntegerType(32)),
}


def _lower_float_pair(ctx: RewriteContext, operation: Operation) -> bool:
    """Return libm's result together with the value it wrote to its private slot."""
    block = operation.block
    function = ctx.function
    symbol, typ, stored_type = _FLOAT_PAIR_LIBCALLS[callee_name(operation)]
    (argument,) = g.call_arguments(operation)
    pair_type = g.call_properties(operation).function_type.return_type
    if pair_type != StructType((typ, stored_type)) or g.value_type(argument) is not typ:
        raise ValueError(f"Invalid signature for {callee_name(operation)}")
    entry = function.entry()
    slot = build_value(
        entry,
        ops.I_Alloca,
        PointerType(0),
        (build_iconst(function_of(entry), IntegerType(32), 1),),
        AllocaProperties(allocated_type=stored_type, align=0),
    )
    call = build_runtime_call(block, symbol, typ, (argument, slot))
    # The call writes the slot, which is its own: where the intrinsic orders
    # against nothing, call and load go in a chain of their own from the
    # block's state rather than from the arbitrary one, which a call that
    # writes memory may not read (isel/call_state.py).
    state = input_state(operation)
    if is_arbitrary(state):
        state = block.arguments[0]
    call.add_operand(state)
    state = call.add_result(type_state)
    stored, after = build_values(
        block,
        ops.I_Load,
        (stored_type, type_state),
        (slot, state),
        LoadProperties(
            align=function.data_layout.abi_alignment(stored_type),
            volatile=False,
            ordering=None,
            elementwise=False,
        ),
    )
    pair = build_value(
        block,
        ops.I_InsertValue,
        pair_type,
        (build_poison(function_of(operation), pair_type), call.results[0]),
        IndicesProperties(indices=(0,)),
    )
    pair = build_value(
        block,
        ops.I_InsertValue,
        pair_type,
        (pair, stored),
        IndicesProperties(indices=(1,)),
    )
    for result in operation.results:
        replace_uses_with(result, after if result.type is type_state else pair)
    invalidate_operation(operation)
    return True


R_LOWER_FLOAT_PAIR = RewriteRule(_lower_float_pair, callees=tuple(_FLOAT_PAIR_LIBCALLS))


_X86_CARRY = {
    f"llvm.x86.{stem}.{bits}": (opcode, IntegerType(bits))
    for stem, opcode in (("addcarry", I_AddCarry), ("subborrow", I_SubBorrow))
    for bits in (32, 64)
}


def _lower_x86_carry(_ctx: RewriteContext, operation: Operation) -> bool:
    if g.call_properties(operation).bundles:
        return False
    name = callee_name(operation)
    opcode, word_type = _X86_CARRY[name]
    byte = IntegerType(8)
    bit = IntegerType(1)
    pair_type = StructType((byte, word_type))
    arguments = g.call_arguments(operation)
    if g.call_properties(operation).function_type.return_type != pair_type or tuple(
        g.value_type(argument) for argument in arguments
    ) != (byte, word_type, word_type):
        raise ValueError(f"Invalid signature for {name}")
    carry, lhs, rhs = arguments
    block = operation.block
    function = function_of(block)
    carry_in = build_value(
        block,
        ops.I_ICmp,
        bit,
        (carry, build_iconst(function, byte, 0)),
        CompareProperties(pred=Predicate.NE),
    )
    word, carry_out = build_values(
        block,
        opcode,
        (word_type, bit),
        (lhs, rhs, carry_in),
        MIOperationProperties(),
    )
    flag = build_value(block, ops.I_ZExt, byte, (carry_out,), CastProperties())
    result = g.result_value(operation)
    for use in tuple(result.uses):
        if isinstance(use, OpOperand) and use.owner.name is ops.I_ExtractValue:
            reader = use.owner
            (index,) = reader.props(IndicesProperties).indices
            # Name neither replacement after a projection: several
            # projections can read the same field in any use-list order.
            replace_uses_with(reader.results[0], (flag, word)[index])
            invalidate_operation(reader)
    if not result.uses:
        replace_pure(operation, word)
        return True
    pair = build_value(
        block,
        ops.I_InsertValue,
        pair_type,
        (build_poison(function, pair_type), flag),
        IndicesProperties(indices=(0,)),
    )
    pair = build_value(
        block,
        ops.I_InsertValue,
        pair_type,
        (pair, word),
        IndicesProperties(indices=(1,)),
    )
    replace_pure(operation, pair)
    return True


R_LOWER_X86_CARRY = RewriteRule(_lower_x86_carry, callees=tuple(_X86_CARRY))


# The widths `_with_overflow()` of x86/isel/_isel_intrinsics.py selects an
# instruction for, whose flags say whether the result overflowed.
_OVERFLOW_WIDTHS = {
    "add": (8, 16, 32, 64),
    "sub": (8, 16, 32, 64),
    "smul": (16, 32, 64),
    "umul": (32, 64),
}
_OVERFLOW_OPERATIONS = {"add": ops.I_Add, "sub": ops.I_Sub, "mul": ops.I_Mul}


def _native_multiply_with_overflow(
    block: Block, kind: str, typ: IntegerType, first: Value, second: Value
) -> tuple[Value, Value]:
    flag_type = IntegerType(1)
    pair_type = StructType((typ, flag_type))
    pair = build_value(
        block,
        ops.I_BuiltinCall,
        pair_type,
        (first, second),
        BuiltinCallProperties(
            callee_name=f"llvm.{kind}.with.overflow.i{typ.bits}",
            function_type=FunctionType(pair_type, (typ, typ), False),
            num_arguments=2,
            attributes=UNORDERED_ATTRIBUTES,
        ),
    )
    return (
        build_value(block, ops.I_ExtractValue, typ, (pair,), IndicesProperties((0,))),
        build_value(
            block, ops.I_ExtractValue, flag_type, (pair,), IndicesProperties((1,))
        ),
    )


def _widen_overflow_arithmetic(_ctx: RewriteContext, operation: Operation) -> bool:
    """`llvm.{s,u}{add,sub,mul}.with.overflow` of a width without an
    instruction that reports the overflow in its flags, such as i4, which
    clang makes of a switch on a narrow field, or an i8 multiplication: the
    arithmetic in a wider type. It overflowed if the carrier overflows or
    extending the narrowed result does not give the wide one."""
    name = callee_name(operation)
    kind = name.removeprefix("llvm.").split(".")[0]
    signed, arithmetic = kind[0] == "s", kind[1:]
    pair_type = g.call_properties(operation).function_type.return_type
    if (
        arithmetic not in _OVERFLOW_OPERATIONS
        or not isinstance(pair_type, StructType)
        or len(pair_type.contained_types) != 2
    ):
        return False
    typ = pair_type.contained_types[0]
    if not isinstance(typ, IntegerType):
        return False
    supported = _OVERFLOW_WIDTHS[kind if arithmetic == "mul" else arithmetic]
    if typ.bits in supported:
        return False
    # A sum or difference needs one more bit, a product twice as many.
    needed = 2 * typ.bits if arithmetic == "mul" else typ.bits + 1
    bits = next((n for n in (8, 16, 32, 64) if n >= needed), None)
    if bits is None and not (arithmetic == "mul" and typ.bits < 64):
        return False
    wide = IntegerType(bits or 64)
    block = operation.block
    extend = ops.I_SExt if signed else ops.I_ZExt
    first, second = (
        build_value(block, extend, wide, (argument,), CastProperties())
        for argument in g.call_arguments(operation)
    )
    if bits is None:
        result, carrier_overflow = _native_multiply_with_overflow(
            block, kind, wide, first, second
        )
    else:
        result = build_value(
            block,
            _OVERFLOW_OPERATIONS[arithmetic],
            wide,
            (first, second),
            BinOpProperties(),
        )
        carrier_overflow = None
    narrow, overflow = _narrow_overflow_result(
        block, typ, result, carrier_overflow, extend
    )
    pair = build_value(
        block,
        ops.I_InsertValue,
        pair_type,
        (build_poison(function_of(block), pair_type), narrow),
        IndicesProperties(indices=(0,)),
    )
    pair = build_value(
        block,
        ops.I_InsertValue,
        pair_type,
        (pair, overflow),
        IndicesProperties(indices=(1,)),
    )
    for result in operation.results:
        replace_uses_with(
            result,
            input_state(operation) if result.type is type_state else pair,
        )
    invalidate_operation(operation)
    return True


R_WIDEN_OVERFLOW_ARITHMETIC = RewriteRule(
    _widen_overflow_arithmetic,
    callee_prefixes=tuple(
        f"llvm.{sign}{arithmetic}.with.overflow."
        for sign in "su"
        for arithmetic in _OVERFLOW_OPERATIONS
    ),
)


def _lower_frem(ctx: RewriteContext, operation: Operation) -> bool:
    """A scalar `frem` calls libm's `fmod` (`fmodf` for float), which
    computes the same remainder, truncated toward zero with the sign of the
    dividend. Like LLVM's libcall from the entry chain, the call takes the
    ARBITRARY state: `frem` is pure, and `fmod` at most sets `errno`, which
    LLVM does not order either. Vector legalization has unrolled vector
    `frem` into these; extended precision uses `fmodl`."""
    function = ctx.function
    typ = g.value_type(operation.results[0])
    if typ not in (typ_float, typ_double, typ_x86_fp80):
        return False
    call = build_runtime_call(
        operation.block,
        "fmod" if typ is typ_double else "fmodl" if typ is typ_x86_fp80 else "fmodf",
        typ,
        (operation.operands[0].value, operation.operands[1].value),
        unordered=True,
    )
    call.add_operand(arbitrary_state(function))
    call.add_result(type_state)
    replace_pure(operation, call)
    return True


R_LOWER_FREM = RewriteRule(_lower_frem, operations=(ops.I_FRem,))


def _byte_pieces(size: int) -> list[tuple[int, int]]:
    """`(offset, bytes)` of the power-of-two pieces of `size` bytes, largest
    first, as LLVM splits a load or store of a size no register access has."""
    pieces = []
    offset = 0
    for piece in (8, 4, 2, 1):
        while size - offset >= piece:
            pieces.append((offset, piece))
            offset += piece
    return pieces


def _piece_address(block: Block, address: Value, offset: int) -> Value:
    if not offset:
        return address
    return build_value(
        block,
        I_PtrAdd,
        g.value_type(address),
        (address, build_iconst(function_of(block), IntegerType(64), offset)),
        MIOperationProperties(),
    )


def _lower_fp80_bitcast(_ctx: RewriteContext, operation: Operation) -> bool:
    """Expose i80 limbs while keeping the exact fp80 carrier bits."""
    (source,) = g.data_inputs(operation)
    source_type = g.value_type(source)
    result_type = g.value_type(operation.results[0])
    block = operation.block
    limb_type = IntegerType(64)
    if source_type is typ_x86_fp80 and result_type == IntegerType(80):
        limbs = tuple(
            build_value(block, name, limb_type, (source,), MIOperationProperties())
            for name in (I_FP80LowBits, I_FP80HighBits)
        )
        result = build_value(
            block, I_JoinIntegers, result_type, limbs, MIOperationProperties()
        )
    elif result_type is typ_x86_fp80 and source_type == IntegerType(80):
        limbs = tuple(
            build_value(
                block,
                I_ExtractInteger,
                limb_type,
                (source,),
                IndicesProperties(indices=(index,)),
            )
            for index in range(2)
        )
        result = build_value(
            block, I_FP80FromBits, result_type, limbs, MIOperationProperties()
        )
    else:
        return False
    replace_pure(operation, result)
    return True


R_LOWER_FP80_BITCAST = RewriteRule(_lower_fp80_bitcast, operations=(ops.I_BitCast,))

_FLOAT_LOGIC: dict[OperationName, MIOperationName] = {
    ops.I_And: I_FloatAnd,
    ops.I_Or: I_FloatOr,
}


def _float_logic(_ctx: RewriteContext, operation: Operation) -> bool:
    """`bitcast(and/or(bitcast a, bitcast b))` of `float` or `double`, the
    `and` or `or` read only there, as ANDPS or ORPS of `a` and `b` in their
    XMM registers rather than through general ones, as the signed zeros of
    `float_minmax()` have it."""
    typ = g.value_type(operation.results[0])
    (source,) = g.data_inputs(operation)
    if (
        typ not in (typ_float, typ_double)
        or not g.matches(source, ops.I_And, ops.I_Or)
        or len(source.uses) != 1
    ):
        return False
    logic = g.operation(source)
    operands = []
    for value in g.data_inputs(logic):
        if not g.matches(value, ops.I_BitCast):
            return False
        (original,) = g.data_inputs(g.operation(value))
        if g.value_type(original) is not typ:
            return False
        operands.append(original)
    result = build_value(
        operation.block,
        _FLOAT_LOGIC[logic.name],
        typ,
        operands,
        MIOperationProperties(),
    )
    replace_pure(operation, result)
    return True


R_FLOAT_LOGIC = RewriteRule(_float_logic, operations=(ops.I_BitCast,))


def _split_odd_memory(_ctx: RewriteContext, operation: Operation) -> bool:
    """A load or store of an integer of 17 to 63 bits other than 32, which
    no x86 instruction accesses, as power-of-two pieces of its store size in
    the state chain, little end first, as LLVM legalizes it: a load joins
    its pieces with zero extensions, shifts and ors, a store shifts its value
    down for each. A width of no whole bytes goes through the integer of its
    store size, `i28` through `i32`, `i36` through `i40`: the load truncates
    to it, the store zero-extends from it, as LLVM promotes them."""
    block = operation.block
    function = function_of(block)
    loading = operation.name is ops.I_Load
    original = g.value_type(
        operation.results[0] if loading else operation.operands[0].value
    )
    if not isinstance(original, IntegerType) or original.bits in (8, 16, 32, 64):
        return False
    if not 16 < original.bits < 64:
        return False
    if (
        operation.props(MemoryAccessProperties).volatile
        or operation.props(MemoryAccessProperties).ordering is not None
    ):
        raise ValueError(f"Volatile or atomic i{original.bits} access is not split")
    typ = IntegerType((original.bits + 7) // 8 * 8)
    align = operation.props(MemoryAccessProperties).align or 1
    state = input_state(operation)
    address = operation.operands[0 if loading else 1].value
    value: Value | None = None
    stored_value: Value = (
        operation.operands[0].value
        if loading or typ == original
        else build_value(
            block,
            ops.I_ZExt,
            typ,
            (operation.operands[0].value,),
            CastProperties(),
        )
    )
    stored_type = typ
    if not loading and typ == original and g.matches(stored_value, ops.I_Trunc):
        source = g.operation(stored_value).operands[0].value
        source_type = g.value_type(source)
        if isinstance(source_type, IntegerType) and source_type.bits in (32, 64):
            # Each piece truncates the shifted value before storing it.
            # All bits it reads are already below the original truncation.
            stored_value = source
            stored_type = source_type
    for offset, size in _byte_pieces(typ.bits // 8):
        piece_type = IntegerType(size * 8)
        piece_address = _piece_address(block, address, offset)
        piece_align = gcd(align, offset) if offset else align
        if loading:
            piece, state = build_values(
                block,
                ops.I_Load,
                (piece_type, type_state),
                (piece_address, state),
                LoadProperties(align=piece_align),
            )
            part: Value = build_value(
                block, ops.I_ZExt, typ, (piece,), CastProperties()
            )
            if offset:
                part = build_value(
                    block,
                    ops.I_Shl,
                    typ,
                    (part, build_iconst(function, typ, offset * 8)),
                    BinOpProperties(),
                )
            value = (
                part
                if value is None
                else build_value(
                    block,
                    ops.I_Or,
                    typ,
                    (value, part),
                    BinOpProperties(),
                )
            )
        else:
            stored: Value = stored_value
            if offset:
                stored = build_value(
                    block,
                    ops.I_LShr,
                    stored_type,
                    (stored, build_iconst(function, stored_type, offset * 8)),
                    BinOpProperties(),
                )
            stored = build_value(
                block,
                ops.I_Trunc,
                piece_type,
                (stored,),
                CastProperties(),
            )
            (state,) = build_values(
                block,
                ops.I_Store,
                (type_state,),
                (stored, piece_address, state),
                StoreProperties(align=piece_align),
            )
    if value is not None and typ != original:
        value = build_value(block, ops.I_Trunc, original, (value,), CastProperties())
    for result in operation.results:
        if result.type is type_state:
            replace_uses_with(result, state)
        else:
            assert value is not None
            replace_uses_with(result, value)
    invalidate_operation(operation)
    return True


R_SPLIT_ODD_MEMORY = RewriteRule(
    _split_odd_memory, operations=(ops.I_Load, ops.I_Store)
)


def _aggregate_leaf(
    block: Block, value: Value, typ: Type, indices: tuple[int, ...]
) -> Value:
    """Follow insertions that cover a leaf before extracting it."""
    while g.matches(value, ops.I_InsertValue):
        insertion = g.operation(value)
        prior, member = g.data_inputs(insertion)
        path = insertion.props(IndicesProperties).indices
        if path == indices:
            return member
        if indices[: len(path)] == path:
            value, indices = member, indices[len(path) :]
        else:
            value = prior
    return build_value(
        block, ops.I_ExtractValue, typ, (value,), IndicesProperties(indices=indices)
    )


def _split_volatile_aggregate_store(_ctx: RewriteContext, operation: Operation) -> bool:
    """Store aggregate members in layout order, with a single serial state chain."""
    properties = operation.props(StoreProperties)
    if not properties.volatile or properties.ordering is not None:
        return False
    value, address = g.data_inputs(operation)
    value_type = g.value_type(value)
    if not isinstance(value_type, (StructType, ArrayType)):
        return False
    block = operation.block
    layout = function_of(block).data_layout
    members: list[tuple[Type, int, tuple[int, ...]]] = [(value_type, 0, ())]
    state = input_state(operation)
    align = properties.align or 1
    while members:
        typ, offset, indices = members.pop()
        if isinstance(typ, StructType):
            fields = tuple(
                zip(
                    typ.contained_types,
                    layout.struct_layout(typ).field_offsets,
                    strict=True,
                )
            )
        elif isinstance(typ, ArrayType):
            element = typ.element_type
            stride = layout.alloc_size(element)
            fields = tuple(
                (element, index * stride) for index in range(typ.num_elements)
            )
        else:
            member = _aggregate_leaf(block, value, typ, indices)
            (state,) = build_values(
                block,
                ops.I_Store,
                (type_state,),
                (member, _piece_address(block, address, offset), state),
                piece_properties(ops.I_Store, operation, align=gcd(align, offset)),
            )
            continue
        for index in reversed(range(len(fields))):
            member_type, displacement = fields[index]
            members.append((member_type, offset + displacement, (*indices, index)))
    replace_uses_with(operation.results[0], state)
    invalidate_operation(operation)
    return True


R_SPLIT_VOLATILE_AGGREGATE_STORE = RewriteRule(
    _split_volatile_aggregate_store, operations=(ops.I_Store,)
)


def _integer_atomic_float(_ctx: RewriteContext, operation: Operation) -> bool:
    """Order atomic float accesses as bitwise integer accesses of the same width."""
    properties = operation.props(MemoryAccessProperties)
    if properties.ordering is None:
        return False
    load = operation.name is ops.I_Load
    inputs = g.data_inputs(operation)
    typ = g.value_type(operation.results[0] if load else inputs[0])
    if typ is not typ_float and typ is not typ_double:
        return False
    carrier = IntegerType(32 if typ is typ_float else 64)
    block = operation.block
    state = input_state(operation)
    if load:
        bits, outgoing = build_values(
            block,
            ops.I_Load,
            (carrier, type_state),
            (*inputs, state),
            operation.props(LoadProperties),
        )
        value = build_value(block, ops.I_BitCast, typ, (bits,), CastProperties())
        replace_uses_with(operation.results[0], value)
    else:
        source, address = inputs
        bits = build_value(block, ops.I_BitCast, carrier, (source,), CastProperties())
        (outgoing,) = build_values(
            block,
            ops.I_Store,
            (type_state,),
            (bits, address, state),
            operation.props(StoreProperties),
        )
    replace_uses_with(operation.results[-1], outgoing)
    invalidate_operation(operation)
    return True


R_INTEGER_ATOMIC_FLOAT = RewriteRule(
    _integer_atomic_float, operations=(ops.I_Load, ops.I_Store)
)


def _split_struct_select(_ctx: RewriteContext, operation: Operation) -> bool:
    """A `select` of structs selects member by member, as SelectionDAG
    splits it (Olden/mst picks one of two `{ ptr, i32 }` results): an
    extractvalue of each side and a select for each member, the struct
    built again with insertvalue, which simplification folds into the
    extractvalues that read it."""
    block = operation.block
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, StructType):
        return False
    condition, chosen, other = g.data_inputs(operation)
    result = build_poison(function_of(operation), typ)
    for index, member in enumerate(typ.contained_types):
        sides = [
            build_value(
                block,
                ops.I_ExtractValue,
                member,
                (side,),
                IndicesProperties(indices=(index,)),
            )
            for side in (chosen, other)
        ]
        # Each member's select is a piece of this one: its probabilities,
        # mark and flags describe the same condition.
        picked = build_value(
            block,
            ops.I_Select,
            member,
            (condition, *sides),
            piece_properties(ops.I_Select, operation),
        )
        result = build_value(
            block,
            ops.I_InsertValue,
            typ,
            (result, picked),
            IndicesProperties(indices=(index,)),
        )
    replace_pure(operation, result)
    return True


R_SPLIT_STRUCT_SELECT = RewriteRule(_split_struct_select, operations=(ops.I_Select,))


# The largest value below one half, by lane width: added with the sign of
# the argument before truncating, it rounds halfway cases away from zero
# and nothing else up (`expand_round()`).
_BELOW_HALF = {32: 0x3EFFFFFF, 64: 0x3FDFFFFFFFFFFFFF}


def _splat(typ: VectorType, bits: int, value: int) -> ConstantVector:
    """`value`, an unsigned `bits`-bit pattern, in every lane of `typ`."""
    lane = IntegerType(bits)
    signed = value - (1 << bits) if value >> (bits - 1) else value
    return ConstantVector(typ, [ConstantInt(lane, signed)] * typ.num_elements)


def expand_round(operation: Operation, policy: X86Policy) -> bool:
    """Expand a generic call to `llvm.round` (callers enforce `I_BuiltinCall`).

    Float or double, or vectors of them, follow LLVM's x86 LowerFROUND
    with SSE4.1: `trunc(x + copysign(0.5 - ulp, x))`,
    the call retargeted to `llvm.trunc`, `roundsd`/`roundpd` with
    immediate 11. Scalars take the sign through `FloatSign`/`FloatOr` in
    an XMM register; vectors through integer `and`/`or`, which vector
    legalization keeps packed."""
    block = operation.block
    function = function_of(block)
    if X86Feature.FeatureSSE41 not in policy.features:
        return False
    name = operation.props(BuiltinCallProperties).callee_name
    parts = name.split(".")
    if len(parts) != 3 or parts[:2] != ["llvm", "round"]:
        return False
    function_type = g.call_properties(operation).function_type
    typ = function_type.return_type
    element = typ.element_type if isinstance(typ, VectorType) else typ
    arguments = g.call_arguments(operation)
    if (
        element not in (typ_float, typ_double)
        or len(arguments) != 1
        or g.value_type(arguments[0]) != typ
        or g.call_properties(operation).bundles
    ):
        return False
    (x,) = arguments
    bits = 32 if element is typ_float else 64
    sign = 1 << (bits - 1)
    if isinstance(typ, VectorType):
        integer = VectorType(IntegerType(bits), typ.num_elements)
        pattern = build_value(block, ops.I_BitCast, integer, (x,), CastProperties())
        sign_bits = build_value(
            block,
            ops.I_And,
            integer,
            (
                pattern,
                build_constant(function, _splat(integer, bits, sign)),
            ),
            BinOpProperties(),
        )
        offset_bits = build_value(
            block,
            ops.I_Or,
            integer,
            (
                sign_bits,
                build_constant(function, _splat(integer, bits, _BELOW_HALF[bits])),
            ),
            BinOpProperties(),
        )
        offset = build_value(
            block, ops.I_BitCast, typ, (offset_bits,), CastProperties()
        )
    else:
        sign_bit = build_value(
            block,
            I_FloatSign,
            typ,
            (x, build_fconst(function, typ, sign)),
            MIOperationProperties(),
        )
        offset = build_value(
            block,
            I_FloatOr,
            typ,
            (sign_bit, build_fconst(function, typ, _BELOW_HALF[bits])),
            MIOperationProperties(),
        )
    total = build_value(block, ops.I_FAdd, typ, (x, offset), BinOpProperties())
    assert isinstance(operation.properties, BuiltinCallProperties)
    target = declare_function(function, f"llvm.trunc.{parts[2]}", function_type)
    operation.properties = callee_properties(target, operation.properties)
    operation.operands[0].set(total)
    return True


def x86_fast_sqrt(typ: Type) -> bool:
    """Whether `sqrtss`/`sqrtsd` compute the square root of `typ`: SSE2,
    always present on x86-64 (`X86TTIImpl::haveFastSqrt`)."""
    return typ is typ_float or typ is typ_double


def _fold_subtracted_constant_divisions(function: MIFunction) -> bool:
    """Put the sign of a sole subtracted quotient into its constant divisor.

    C - (x / K) becomes (x / -K) + C. In the default FP environment,
    round-to-nearest is symmetric under negation, including underflow and
    overflow. The subtraction's signed-zero behavior is exactly addition
    of the negated quotient. NaN sign/payload choices are unspecified. This
    neither reassociates operations nor removes an intermediate rounding.

    Keep shared quotients, variable divisors, vectors, non-finite constants
    and zero divisors unchanged. The constant on the right of the add can
    use an x86 memory operand; a constant on the left of SUB cannot.
    """
    changed = False
    for block in function:
        for operation in tuple(block.operations):
            if operation.name is not ops.I_FSub:
                continue
            typ = g.value_type(operation.results[0])
            if typ is not typ_float and typ is not typ_double:
                continue
            constant, quotient = g.data_inputs(operation)
            bits = g.float_constant_bits(constant)
            division = quotient.owner
            if (
                bits is None
                or not isinstance(division, Operation)
                or division.name is not ops.I_FDiv
                or len(quotient.uses) != 1
            ):
                continue
            divisor = division.operands[1].value
            divisor_bits = g.float_constant_bits(divisor)
            fmt = FORMATS[typ]
            if divisor_bits is None or divisor_bits & ((1 << (fmt.bits - 1)) - 1) == 0:
                continue
            if any(
                decode(fmt, pattern).float_class is not FloatClass.FINITE
                for pattern in (bits, divisor_bits)
            ):
                continue
            negative = build_fconst(function, typ, divisor_bits ^ (1 << (fmt.bits - 1)))
            division.operands[1].set(negative)
            operation.name = ops.I_FAdd
            operation.operands[0].set(quotient)
            operation.operands[1].set(constant)
            changed = True
    return changed


def _rewrite_round(
    _ctx: RewriteContext, operation: Operation, policy: X86Policy
) -> bool:
    return expand_round(operation, policy)


def x86_lowering_rules(policy: X86Policy) -> tuple[RewriteRule[RewriteContext], ...]:
    """The lowering rules keyed by their audited opcode/callee domains, in the
    order rules sharing a key are tried: round before the libm call, i128
    conversions before ordinary float helpers.

    No unkeyed rule is needed. Each intrinsic family has its own callback,
    which relies on its keys; only eligibility and feature checks remain in
    them, including SSE4.1 rounding, native FMA/POPCNT and bundles. The
    rules that read `policy` are made here, the others are `R_*` constants.
    """
    return (
        R_LOWER_CONSTANT,
        *((R_FORM_FMA,) if X86Feature.FeatureFMA in policy.features else ()),
        R_FOLD_FMA_NEGATIONS,
        # This prefix needs both rules: round's SSE4.1 rewrite, then the libm
        # call. Callee keys cannot overlap, so no exact scalar key can hide
        # the first.
        RewriteRule(
            partial(_rewrite_round, policy=policy), callee_prefixes=("llvm.round.",)
        ),
        RewriteRule(
            partial(_lower_libm_call, policy=policy),
            callee_prefixes=(
                *(
                    f"llvm.{name}."
                    for name in sorted(_LIBM | ROUNDING_IMMEDIATES.keys())
                ),
                "llvm.fma.",
            ),
        ),
        R_LOWER_MEMORY_CALL,
        RewriteRule(
            partial(_lower_fmuladd, policy=policy),
            callees=("llvm.fmuladd.f32", "llvm.fmuladd.f64", "llvm.fmuladd.f80"),
            callee_prefixes=("llvm.fmuladd.v",),
        ),
        R_LOWER_MINMAX,
        R_EXPAND_I128_BIT_INTRINSIC,
        R_EXPAND_SATURATING_CONVERSION,
        R_LOWER_INTEGER_ROUNDING,
        R_EXPAND_ODD_BIT_COUNT,
        R_LOWER_X86_CARRY,
        RewriteRule(
            partial(_lower_ctpop, policy=policy), callee_prefixes=("llvm.ctpop.",)
        ),
        RewriteRule(
            partial(_lower_deposit_extract, policy=policy),
            callee_prefixes=("llvm.pdep.", "llvm.pext."),
        ),
        R_EXPAND_BITREVERSE,
        R_EXPAND_SATURATING,
        R_EXPAND_ABS,
        R_EXPAND_THREE_WAY_COMPARE,
        R_EXPAND_FUNNEL_SHIFT,
        R_EXPAND_PTRMASK,
        R_EXPAND_OVERFLOW,
        R_EXPAND_IS_FPCLASS,
        R_EXPAND_INFINITY_COMPARE,
        R_EXPAND_FLOAT_MINMAX,
        # Before the expansion, which would make their RMWs loops.
        R_ATOMIC_BIT_TEST,
        R_ATOMIC_FLAG_TEST,
        R_ATOMIC_SIGN_XOR,
        # A single load reads up to 64 bits atomically; the loops of i128
        # load plainly, the exchange checks what they read.
        atomic_rmw_rule(native_atomic_rmw, atomic_widths(policy), load_bits=64),
        *atomic_pair_rules(policy),
        R_INTEGER_ATOMIC_FLOAT,
        R_LOWER_ATOMIC_BIT_TEST_VALUES,
        R_LOWER_I128_RUNTIME,
        R_LOWER_FLOAT_HELPERS,
        R_LOWER_RESUME,
        R_LOWER_TYPE_ID,
        R_LOWER_FLOAT_PAIR,
        R_WIDEN_OVERFLOW_ARITHMETIC,
        R_LOWER_FREM,
        R_LOWER_FP80_BITCAST,
        R_FLOAT_LOGIC,
        R_SPLIT_ODD_MEMORY,
        R_SPLIT_STRUCT_SELECT,
    )


def x86_rewrites(policy: X86Policy) -> Rewrites[GenericRewriteContext]:
    """The registry of one function's lowering and generic rewrites: the
    lowering rules first where both have rules for a key (`llvm.abs.`,
    loads and selects), as when the lowering rules ran to their own
    fixpoint before, then thread-local addresses, which constant
    expressions the lowering rules expand may hold, the generic rules and
    selects of two constants as arithmetic on the condition, which x86
    computes with SETcc, LEA and shifts."""
    return rewrites_of(
        *x86_lowering_rules(policy),
        thread_local_rule(policy),
        thread_pointer_rule(policy),
        R_SHARED_PACKED_SIGNED_EXTRACTS,
        *(
            (R_SHARED_YMM_INTERLEAVES,)
            if X86Feature.FeatureAVX2 in policy.features
            else ()
        ),
        *GENERIC_RULES,
        R_FOLD_CONSTANT_SELECT,
        R_EQUALITY_CONJUNCTION,
        R_NARROW_DEMANDED_REMAINDER,
        R_DIVISIBILITY_TEST,
        R_LOAD_VECTOR_AS_INTEGER,
        R_SELECT_FLOAT_CONSTANT_BITS,
        R_STORE_FLOAT_CONSTANT_BITS,
        *(
            (R_XOR_PARALLEL_BIT_CHOICE,)
            if X86Feature.FeatureBMI in policy.features
            else ()
        ),
    )


def x86_rewrite_policy(policy: X86Policy) -> GenericRewritePolicy:
    """x86's numbers and choices for the generic rules."""
    return GenericRewritePolicy(
        merge_store_bytes=8,
        # Sixteen zero bytes are one store of a zeroed XMM register.
        merge_zero_vector_bytes=16,
        # Two fields copied as one XMM register of 8 or 16 bytes.
        merge_copy_bytes=16,
        combine_access_bytes=8,
        free_narrow_bits=32,
        cheap_factors=(3, 5, 9),
        free_load_extensions=True,
        fold_pointer_offsets=True,
        # LLVM's x86 shouldFoldConstantShiftPairToMask(): unless shifts are
        # as cheap as masks on the CPU, a shift pair becomes shift and mask.
        shift_pair_masks=X86Feature.TuningFastScalarShiftMasks not in policy.features,
        index_scale_shifts=(1, 2, 3),
        disambiguation=policy.disambiguation,
    )


def lower_x86_mir(function: MIFunction, policy: X86Policy) -> bool:
    """Expose all expansion-created operations before ABI/type legalization:
    the preparation steps, then the lowering and the generic rewrites in one
    fixpoint, with x86's policy for the generic ones and for the two runs
    after it.

    What the rewrites make follows the order in which they visit the
    operations, so the lists are put into the definition order first."""
    sort_into_definition_order(function.blocks)
    changed = lower_dynamic_allocas(function)
    changed |= split_cmpxchg_arguments(function)
    changed |= save_stack_around_invokes(function, vector_register_bits(policy))
    changed |= _fold_subtracted_constant_divisions(function)
    rewrite_policy = x86_rewrite_policy(policy)
    changed |= rewrite_generic_mir(
        function, rewrite_policy, rewrites=x86_rewrites(policy)
    )
    # Preserve complete word idioms before choosing their free-width parts.
    changed |= apply_rewrites(
        FREE_WIDTH_REWRITES,
        GenericRewriteContext(function, function.data_layout, rewrite_policy),
        fixpoint=True,
    )
    # Recover whole-word memory operations after the narrowing fixpoint.
    changed |= apply_rewrites(
        rewrites_of(
            R_WIDEN_MASKED_RMW,
            *(
                (R_TRUNCATED_FIELD,)
                if (X86Feature.FeatureBMI | X86Feature.TuningFastBEXTR)
                in policy.features
                else ()
            ),
        ),
        GenericRewriteContext(function, function.data_layout, rewrite_policy),
    )
    return changed


def _constant_operand(value: object) -> Constant:
    assert isinstance(value, Constant)
    return value
