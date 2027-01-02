"""Numbered integer pipeline. Reduce loop recurrences before transfer."""

from __future__ import annotations

import dataclasses
from collections.abc import Callable
from dataclasses import dataclass, field
from functools import partial

from asm_emit.elf_sections import ELFSections, SectionOptions, function_section_prefix
from asm_emit.lsda import ModuleExceptions
from ir.ir import Block, Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.aggregates import split_aggregates
from isel.byte_combine import combine_byte_accesses
from isel.calls import callee_name
from isel.cse import cse_constants
from isel.divisibility import R_DIVISIBILITY_TEST
from isel.expand import (
    FLOAT_MINMAX_OPERATIONS,
    build_constant_operation,
    expand_constant_expression,
    expand_funnel_shift,
    expand_integer_intrinsic,
    expand_minmax,
    expand_odd_bit_count,
    expand_odd_reversal,
    expand_shift_saturating,
    expand_three_way_compare,
    float_class_test,
)
from isel.generic_build import (
    build_constant,
    build_fconst,
    build_iconst,
    build_poison,
    build_value,
    function_of,
)
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import BinOpProperties, CastProperties, CompareProperties
from isel.generic_rewrite import (
    GENERIC_RULES,
    R_ABS,
    R_COMBINE_CONSTANT_ADDS,
    R_EXTEND_THROUGH_ADD,
    R_FOLD_EXTENSION_CHAIN,
    R_NARROW_DEMANDED_REMAINDER,
    R_NARROW_LOADED_BITS,
    R_PEEL_PTRADD_OFFSET,
    GenericRewriteContext,
)
from isel.generic_simplify import simplify_legalized_mir
from isel.legalize import legalize_scalar_operations, legalize_scalar_types
from isel.lower_switch import lower_switches
from isel.masked_memory import masked_memory_rules
from isel.math_intrinsics import build_math_call, lower_float_pair
from isel.memory_disambiguate import DEFAULT_DISAMBIGUATION
from isel.odd_memory import R_SPLIT_ODD_MEMORY
from isel.phases import GenericPhase
from isel.quad import lower_fp128
from isel.raise_load_states import raise_load_states
from isel.rewrite import RewriteRule, apply_rewrites, rewrites_of
from isel.rewrite_utils import replace_pure
from isel.runtime_calls import (
    I128_CONVERSIONS,
    I128_DIVISION,
    LIBM_FUNCTIONS,
    RUNTIME_FUNCTIONS,
    build_runtime_call,
    libm_intrinsic,
    lower_frem,
    lower_i128_conversion,
    lower_i128_division,
    lower_libm_call,
    lower_runtime_function,
    reads_no_order,
)
from isel.store_merging import merge_constant_stores
from isel.switch import SwitchLoweringPolicy
from isel.tail_returns import duplicate_returns_for_tail_calls
from isel.unread_loads import remove_unread_loads
from isel.vector_intrinsics import (
    R_FIRST_SET_LANE,
    R_FIXED_VECTOR_SPLICE,
    R_INTEGER_REDUCTIONS,
    R_LAST_ACTIVE_LANE,
    R_THREE_WAY_COMPARE,
    R_VECTOR_WITH_OVERFLOW,
    expand_float_reduction,
    halving_reduction,
)
from isel.wide_integers import (
    WideIntegerPolicy,
    expand_i128_bit_intrinsic,
    expand_wide_funnel_shift,
    expand_wide_population_count,
    expand_wide_saturating,
    lower_wide_integers,
)
from llvm_ir.constants import (
    Constant,
    ConstantInt,
    ConstantVector,
    GetElementPtrConstantExpr,
    PtrAddConstantExpr,
)
from llvm_ir.float_format import FORMATS
from llvm_ir.instructions import Predicate
from llvm_ir.types import (
    IntegerType,
    VectorType,
    typ_double,
    typ_float,
    typ_fp128,
    typ_half,
)
from llvm_transform.memset_pattern import expand_memset_pattern
from mir.critical_edges import split_critical_edges, split_edges
from mir.dead_code import remove_dead_code
from mir.mifunction import MIFunction, is_landing_pad
from mir.mioperation import MIOperationProperties, new_mi_operation
from mir.mistate import input_state, type_state
from passes.pipeline import Stage, StageRole, number_stages, phase_stages
from passes.refusal import RefusedInputError
from passes.stages import (
    StageContext,
    detach_stage,
    emit_stage,
    select_stage,
    transfer_stage,
)
from regalloc.check import ValueFlowSnapshot
from scheduler.block_layout import layout_blocks
from scheduler.edge_moves import hoist_edge_moves
from scheduler.schedule import schedule_function

from .constants import materialize
from .emit import aarch64_emit_function
from .flags import reuse_aarch64_flags, reuse_surviving_aarch64_compares
from .frame import lower_aarch64_frame
from .gen import instructions as i
from .gen import registers as r
from .instruction_lists import DIVISIONS, UNORDERED_LOADS
from .isel import aarch64_select_instructions, check_aarch64_leaf
from .isel.atomics import ATOMIC_REWRITES
from .isel.boundary import split_aarch64_boundaries, split_aarch64_call
from .isel.dynamic_stack import lower_aarch64_allocas
from .isel.floats import FLOAT_REWRITES, float_intrinsic
from .isel.large_offsets import split_large_offsets
from .isel.leaf import CARRIERS, plan_aarch64_abi
from .isel.mask_bits import pure_builtin_call
from .isel.matchers import native_funnel
from .isel.memory_calls import lower_aarch64_memory_calls
from .isel.overflow import OVERFLOW_REWRITES
from .isel.reductions import reduction
from .isel.tail_calls import aarch64_tail_obstacle
from .isel.vectors import FLOAT_INTRINSICS, expand_address_lanes
from .known_zeros import drop_known_zeros
from .loop_order import aarch64_order_loop_bodies
from .merging import duplicate_aarch64_branch_tails, merge_aarch64_blocks
from .moves import expand_aarch64_moves
from .narrow_loads import narrow_aarch64_loads
from .pairs import neighbour_key, pair_aarch64_accesses, place_aarch64_updates
from .placement import aarch64_place_operations, share_aarch64_literals
from .policy import AArch64Policy, aarch64_protect_stack
from .regalloc import aarch64_allocate_registers, aarch64_pressure_banks
from .strength_reduction import aarch64_strength_reduce
from .thread_local import fast_tls
from .zero_call_used_regs import zero_aarch64_call_used_registers


@dataclass(slots=True)
class AArch64Options:
    static_relocation: bool = False
    check_regalloc: bool = False
    # Default-off allocator alternatives (regalloc/context.py).
    regalloc_experiments: frozenset[str] = frozenset()
    strip_definitions: bool = False
    section_layout: bool = False
    # Even without -function-sections, explicit names can need unique IDs
    # when grouped and ungrouped functions use the same name.
    named_sections: ELFSections = field(
        default_factory=lambda: ELFSections(SectionOptions(), frozenset())
    )
    module_exceptions: ModuleExceptions = field(default_factory=ModuleExceptions)
    value_flow: ValueFlowSnapshot | None = field(default=None, repr=False)


type State = StageContext[AArch64Options, AArch64Policy]


def _policy(function: MIFunction) -> AArch64Policy:
    assert isinstance(function.policy, AArch64Policy)
    return function.policy


def _constant_expression(ctx: GenericRewriteContext, op: Operation) -> bool:
    expr = g.payload(op.results[0])
    if not isinstance(expr, (GetElementPtrConstantExpr, PtrAddConstantExpr)):
        replacement = expand_constant_expression(op)
        if replacement is None:
            return False
        replace_pure(op, replacement)
        return True
    operands = []
    for value in expr.operands:
        assert isinstance(value, Constant)
        operands.append(build_constant(ctx.function, value))
    # Scalar GEP preparation before strength reduction uses byte offsets.
    replacement = (
        build_value(op.block, I_PtrAdd, expr.type, operands, MIOperationProperties())
        if isinstance(expr, PtrAddConstantExpr)
        else build_constant_operation(op.block, expr, operands)
    )
    replace_pure(op, replacement)
    return True


def _split_memory(ctx: GenericRewriteContext, op: Operation) -> bool:
    data = op.results[0] if op.name is ops.I_Load else op.operands[0].value
    typ = g.value_type(data)
    if (
        not isinstance(typ, IntegerType)
        or typ.bits > 64
        or CARRIERS.memory_bits(typ.bits) is not None
    ):
        return False
    access = op.props(ops.MemoryAccessProperties)
    if access.volatile or access.ordering is not None:
        kind = "atomic" if access.ordering is not None else "volatile"
        raise RefusedInputError(
            f"@{ctx.function.name}: cannot split {kind} i{typ.bits} {op.name.name}"
        )
    return R_SPLIT_ODD_MEMORY.callback(ctx, op)


R_CONSTANT_EXPRESSION = RewriteRule(_constant_expression, operations=(ops.I_Constant,))

# The shared rules that cost AArch64 instructions, where its addressing
# and extended operands already do better than the rewritten form.
_COSTLY_RULES = (
    # A bit test of a loaded word becomes a byte load at an offset; LDRB
    # scales a register index by one, so a word index loses its
    # `[x, w, uxtw #2]` and takes an extension and a shift.
    R_NARROW_LOADED_BITS,
    # Peeling the constant out of a sign-extended index makes an extended
    # ADD and an offset load of `[x, w, sxtw #3]` with the index already
    # incremented.
    R_PEEL_PTRADD_OFFSET,
    # Merging constant additions across a loop's increment removes the
    # step post-indexed accesses take and adds copies at the latch.
    R_COMBINE_CONSTANT_ADDS,
    # Extending the operands of an addition rather than its sum moves the
    # extension out of ADD and addresses, which take it as `w, sxtw`.
    R_EXTEND_THROUGH_ADD,
    # Only changes what the allocator gets, as often worse as better;
    # together with the others, leaving it out saves more.
    R_FOLD_EXTENSION_CHAIN,
)
_ADDRESSES = rewrites_of(
    R_CONSTANT_EXPRESSION,
    *(rule for rule in GENERIC_RULES if all(rule is not c for c in _COSTLY_RULES)),
    RewriteRule(_split_memory, operations=(ops.I_Load, ops.I_Store)),
)


def lower_aarch64_addresses(function: MIFunction) -> None:
    apply_rewrites(
        _ADDRESSES, GenericRewriteContext(function, function.data_layout), fixpoint=True
    )


def _constant_cost(bits: int, size: int) -> int:
    """Instructions to build a stored constant of `size` bytes: none for
    zero, which WZR or XZR stores."""
    if not bits:
        return 0
    return len(materialize(bits, 64 if size > 4 else 32))


def merge_aarch64_constant_stores(function: MIFunction) -> None:
    """Merge neighbouring constant stores as llc does: into stores of up
    to 8 bytes where the merged constant costs no more instructions than
    those it replaces. Two 8-byte zeros pair later as STP XZR, XZR, one
    instruction where a zero Q register takes two. Under strict-align,
    where an unaligned merged store is refused, nothing merges."""
    policy = _policy(function)
    if "strict-align" in policy.features:
        return
    merge_constant_stores(
        function,
        8,
        constant_cost=_constant_cost,
    )


# As llc: a remainder compared with a constant is a divisibility test, and
# one read only in its low bits narrows, unless minsize keeps the division.
_REMAINDERS = rewrites_of(R_NARROW_DEMANDED_REMAINDER, R_DIVISIBILITY_TEST)


def lower_aarch64_fp128(function: MIFunction) -> None:
    """`fp128` as the bits of a Q register and calls of the runtime library
    (isel/quad.py), before the boundaries are split: Linux's `long double`
    is `fp128`, so the C library's functions of it end in `l`, which llc
    calls on macOS too."""
    for block in function.blocks:
        for op in block.operations:
            if op.name is ops.I_VAArg and g.value_type(op.results[0]) is typ_fp128:
                # llc cannot select it either; Clang expands va_arg itself.
                raise RefusedInputError(
                    f"@{function.name}: unsupported AArch64 va_arg fp128"
                )
    lower_fp128(function, "l")


def lower_aarch64_remainders(function: MIFunction) -> None:
    if _policy(function).minimum_size:
        return
    apply_rewrites(_REMAINDERS, GenericRewriteContext(function, function.data_layout))


_SATURATING = ("llvm.sadd.sat.", "llvm.ssub.sat.", "llvm.uadd.sat.", "llvm.usub.sat.")


_SIGNED_SATURATING = ("llvm.sadd.sat.", "llvm.ssub.sat.")


def _promoted_saturating(op: Operation, typ: IntegerType) -> Value:
    """`sadd.sat` or `ssub.sat` narrower than a word, in 32 bits: the
    operands sign-extended (SXTH folds into the ADD), the exact sum or
    difference, which overflowed where it differs from its own truncation
    sign-extended (one CMP with SXTH), and then the bound on its side,
    `(s >> 31) ^ MAX`."""
    block = op.block
    function = function_of(block)
    word = IntegerType(32)
    bits = typ.bits
    adding = op.props(ops.BuiltinCallProperties).callee_name.startswith("llvm.sadd")
    lhs, rhs = (
        build_value(block, ops.I_SExt, word, (value,), ops.CastProperties())
        for value in g.call_arguments(op)
    )
    exact = build_value(
        block,
        ops.I_Add if adding else ops.I_Sub,
        word,
        (lhs, rhs),
        ops.BinOpProperties(),
    )
    narrow = build_value(block, ops.I_Trunc, typ, (exact,), ops.CastProperties())
    fits = build_value(block, ops.I_SExt, word, (narrow,), ops.CastProperties())
    overflow = build_value(
        block,
        ops.I_ICmp,
        IntegerType(1),
        (exact, fits),
        ops.CompareProperties(pred=Predicate.NE),
    )
    sign = build_value(
        block,
        ops.I_AShr,
        word,
        (exact, build_iconst(function, word, 31)),
        ops.BinOpProperties(),
    )
    bound = build_value(
        block,
        ops.I_Xor,
        word,
        (sign, build_iconst(function, word, (1 << (bits - 1)) - 1)),
        ops.BinOpProperties(),
    )
    chosen = build_value(
        block, ops.I_Select, word, (overflow, bound, exact), ops.SelectProperties()
    )
    return build_value(block, ops.I_Trunc, typ, (chosen,), ops.CastProperties())


def _integer_intrinsic(_ctx: GenericRewriteContext, op: Operation) -> bool:
    if g.call_properties(op).bundles:
        return False
    name = op.props(ops.BuiltinCallProperties).callee_name
    typ = g.call_properties(op).function_type.return_type
    if not isinstance(typ, IntegerType):
        return False
    # Wider than a register: in limbs, which wide integer lowering takes.
    wide = typ.bits > 64
    if name.startswith(("llvm.fshl.", "llvm.fshr.")):
        if native_funnel(op) is not None:
            return False
        replacement = expand_funnel_shift(op)
        if replacement is None and wide:
            replacement = expand_wide_funnel_shift(op)
    elif wide and name.startswith("llvm.ctpop."):
        replacement = expand_wide_population_count(op)
    elif wide and name.startswith(_SATURATING):
        replacement = expand_wide_saturating(op)
    elif name.startswith(_SIGNED_SATURATING) and isinstance(typ, IntegerType):
        if typ.bits < 32:
            replacement = _promoted_saturating(op, typ)
        else:
            # ADDS or SUBS and CSEL on V, as LLVM's expandAddSubSat().
            replacement = expand_integer_intrinsic(op, use_signed_overflow=True)
    else:
        replacement = expand_minmax(op) or expand_integer_intrinsic(
            op, use_signed_overflow=False
        )
    if replacement is None:
        return False
    replace_pure(op, replacement)
    return True


def _wide_bit_intrinsic(ctx: GenericRewriteContext, op: Operation) -> bool:
    """Counts, reversals and absolute values wider than a register, which
    selection takes only up to 64 bits: per limb, or a compare, negation
    and select (`R_ABS`). Vector counts go to `_vector_bit_count()`."""
    typ = g.call_properties(op).function_type.return_type
    if isinstance(typ, VectorType):
        return _vector_bit_count(ctx, op)
    if not isinstance(typ, IntegerType) or typ.bits <= 64:
        return False
    if op.props(ops.BuiltinCallProperties).callee_name.startswith("llvm.abs."):
        return R_ABS.callback(ctx, op)
    if g.call_properties(op).bundles:
        return False
    replacement = (
        expand_i128_bit_intrinsic(op)
        or expand_odd_reversal(op)
        # ctlz and cttz of 65 to 127 bits in 128, as x86 and llc.
        or expand_odd_bit_count(op)
    )
    if replacement is None:
        return False
    replace_pure(op, replacement)
    return True


def _expand(
    _ctx: GenericRewriteContext,
    op: Operation,
    expand: Callable[[Operation], Value | None],
) -> bool:
    """A builtin that `expand` replaces by ordinary operations, if it does."""
    if g.call_properties(op).bundles:
        return False
    replacement = expand(op)
    if replacement is None:
        return False
    replace_pure(op, replacement)
    return True


def _math_lane(op: Operation, arg: Value, index: Value) -> Value:
    typ = g.value_type(arg)
    if not isinstance(typ, VectorType):
        return arg  # The exponent of powi is shared by all lanes.
    return build_value(
        op.block,
        ops.I_ExtractElement,
        typ.element_type,
        (arg, index),
        MIOperationProperties(),
    )


def _vector_math(ctx: GenericRewriteContext, op: Operation) -> bool:
    """Expose scalar library operations while the ordinary call rewrites
    can still split their boundaries. Native operations stay packed."""
    typ = g.value_type(op.results[0])
    if (
        not isinstance(typ, VectorType)
        or typ.scalable
        or typ.element_type not in (typ_float, typ_double)
    ):
        return False
    element = typ.element_type
    if op.name is ops.I_FRem:
        args = tuple(g.data_inputs(op))
        name = None
    else:
        if g.call_properties(op).bundles:
            return False
        args = tuple(g.call_arguments(op))
        stem = op.props(ops.BuiltinCallProperties).callee_name.split(".")[1]
        suffix = "f32" if element is typ_float else "f64"
        name = f"llvm.{stem}.{suffix}"
        if stem in ("powi", "ldexp"):
            # Only the i32 exponent has a scalar runtime rule.
            exponent = g.value_type(args[1])
            if isinstance(exponent, VectorType):
                exponent = exponent.element_type
            if exponent != IntegerType(32):
                return False
            name += ".i32"
    result = build_poison(ctx.function, typ)
    for number in range(typ.num_elements):
        index = build_iconst(ctx.function, IntegerType(64), number)
        inputs = tuple(_math_lane(op, arg, index) for arg in args)
        lane = (
            build_math_call(op.block, name, element, inputs)
            if name
            else build_value(
                op.block,
                ops.I_FRem,
                element,
                inputs,
                dataclasses.replace(op.props(BinOpProperties)),
            )
        )
        result = build_value(
            op.block,
            ops.I_InsertElement,
            typ,
            (result, lane, index),
            MIOperationProperties(),
        )
    replace_pure(op, result)
    return True


def _extremum(op: Operation) -> Value | None:
    """Reduce real lanes only, even for an odd number of elements."""
    if reduction(op) is not None:
        return None
    (vector,) = g.call_arguments(op)
    typ = g.value_type(vector)
    if (
        not isinstance(typ, VectorType)
        or typ.scalable
        or typ.element_type not in (typ_float, typ_double)
    ):
        return None
    fn = function_of(op)
    kind = op.props(ops.BuiltinCallProperties).callee_name.split(".")[3]
    suffix = "f32" if typ.element_type is typ_float else "f64"
    stem = FLOAT_MINMAX_OPERATIONS[kind]
    name = f"llvm.{stem}.{suffix}"
    # Combine complete Q pieces vertically before one horizontal
    # reduction. A D pair of floats also has a native reduction.
    width = 4 if typ.element_type is typ_float and typ.num_elements >= 4 else 2
    count = typ.num_elements // width
    if count:
        piece_type = VectorType(typ.element_type, width)
        shape = f"v{width}{suffix}"
        combined = None
        i32 = IntegerType(32)
        for start in range(0, count * width, width):
            mask = ConstantVector(
                VectorType(i32, width),
                [ConstantInt(i32, start + j) for j in range(width)],
            )
            piece = build_value(
                op.block,
                ops.I_ShuffleVector,
                piece_type,
                (vector, build_poison(fn, typ), build_constant(fn, mask)),
                MIOperationProperties(),
            )
            combined = (
                piece
                if combined is None
                else build_math_call(
                    op.block, f"llvm.{stem}.{shape}", piece_type, (combined, piece)
                )
            )
        assert combined is not None
        result = build_math_call(
            op.block,
            f"llvm.vector.reduce.{kind}.{shape}",
            typ.element_type,
            (combined,),
        )
    else:
        result = _math_lane(op, vector, build_iconst(fn, IntegerType(64), 0))
    for number in range(max(1, count * width), typ.num_elements):
        lane = _math_lane(op, vector, build_iconst(fn, IntegerType(64), number))
        result = build_math_call(op.block, name, typ.element_type, (result, lane))
    return result


def _float_reduction(op: Operation) -> Value | None:
    args = g.call_arguments(op)
    typ = g.value_type(args[1]) if len(args) == 2 else None
    if (
        not isinstance(typ, VectorType)
        or typ.scalable
        or typ.element_type not in (typ_float, typ_double)
    ):
        return None
    return expand_float_reduction(op)


def _i128_division(_ctx: GenericRewriteContext, op: Operation) -> bool:
    """`__divti3` and its siblings, as llc calls them; the call is made
    after the boundaries were split, and splits its own."""
    if (call := lower_i128_division(op)) is None:
        return False
    split_aarch64_call(call)
    return True


def _libm_call(_ctx: GenericRewriteContext, op: Operation) -> bool:
    """A math intrinsic without an instruction as a call of the C library,
    as llc calls it, of half the float function (`_half_call()`);
    float_intrinsic() selects the others (`fma` and the roundings)."""
    if g.value_type(op.results[0]) is typ_half:
        return _half_call(_ctx, op)
    if isinstance(g.value_type(op.results[0]), VectorType):
        stem = op.props(ops.BuiltinCallProperties).callee_name.split(".")[1]
        return stem not in FLOAT_INTRINSICS and _vector_math(_ctx, op)
    found = libm_intrinsic(op)
    if found is None or float_intrinsic(op) is not None or found[0] == "fma":
        return False
    split_aarch64_call(lower_libm_call(op, *found))
    return True


# The float functions of the half intrinsics that call one.
_HALF_RUNTIME = {"llvm.powi.f16.i32": "__powisf2", "llvm.ldexp.f16.i32": "ldexpf"}


def _half_runtime_name(op: Operation) -> str | None:
    """The float function a half intrinsic without an instruction calls."""
    if g.call_properties(op).bundles or float_intrinsic(op) is not None:
        return None
    name = callee_name(op)
    parts = name.split(".")
    if len(parts) == 3 and parts[2] == "f16" and parts[1] in LIBM_FUNCTIONS:
        return parts[1] + "f"
    return _HALF_RUNTIME.get(name)


def _widened(op: Operation, values: list[Value]) -> tuple[Value, ...]:
    """`values` with each half extended to float."""
    return tuple(
        build_value(op.block, ops.I_FPExt, typ_float, (value,), CastProperties())
        if g.value_type(value) is typ_half
        else value
        for value in values
    )


def _half_call(_ctx: GenericRewriteContext, op: Operation) -> bool:
    """A math intrinsic of half without an instruction calls the float
    function, the result rounded back, as llc promotes it."""
    if g.value_type(op.results[0]) is not typ_half:
        return False
    name = _half_runtime_name(op)
    if name is None:
        return False
    call = build_runtime_call(
        op.block,
        name,
        typ_float,
        _widened(op, list(g.call_arguments(op))),
        unordered=reads_no_order(op),
    )
    call.add_operand(input_state(op))
    state = call.add_result(type_state)
    rounded = build_value(
        op.block, ops.I_FPTrunc, typ_half, (call.results[0],), CastProperties()
    )
    for old in op.results:
        replace_uses_with(old, state if old.type is type_state else rounded)
    invalidate_operation(op)
    split_aarch64_call(call)
    return True


# Class masks of `llvm.is.fpclass` that are one compare, as llc selects
# them: NaN, not NaN, zero (denormals are never flushed here, the function
# attributes that would ask for it are refused), one infinity.
_NAN, _NOT_NAN, _ZERO, _NEGATIVE_INFINITY, _POSITIVE_INFINITY = 3, 1020, 96, 4, 512
# Finite and not finite: one compare of the magnitude with infinity.
_FINITE, _NOT_FINITE = 504, 519
_CLASS_TESTS = {
    f"llvm.is.fpclass.{suffix}": typ
    for suffix, typ in (("f16", typ_half), ("f32", typ_float), ("f64", typ_double))
}


def _class_test(_ctx: GenericRewriteContext, op: Operation) -> bool:
    """`llvm.is.fpclass` of half, float or double: FCMP where the mask is
    one compare, as llc; finite or not as one integer compare of the
    magnitude; else the integer tests of `float_class_test()`."""
    source, mask_value = g.call_arguments(op)
    typ = _CLASS_TESTS[callee_name(op)]
    mask = g.int_constant(mask_value)
    if mask is None or g.value_type(source) is not typ or g.call_properties(op).bundles:
        return False
    block = op.block
    fmt = FORMATS[typ]
    infinity = ((1 << (fmt.bits - fmt.fraction_bits - 1)) - 1) << fmt.fraction_bits
    compares = {
        _NAN: (Predicate.UNO, None),
        _NOT_NAN: (Predicate.ORD, None),
        _ZERO: (Predicate.OEQ, 0),
        _NEGATIVE_INFINITY: (Predicate.OEQ, infinity | 1 << (fmt.bits - 1)),
        _POSITIVE_INFINITY: (Predicate.OEQ, infinity),
    }
    if mask in compares:
        pred, bits = compares[mask]
        other = source if bits is None else build_fconst(function_of(block), typ, bits)
        result = build_value(
            block,
            ops.I_FCmp,
            IntegerType(1),
            (source, other),
            CompareProperties(pred=pred),
        )
    elif mask in (_FINITE, _NOT_FINITE):
        integer = IntegerType(fmt.bits)
        function = function_of(block)
        pattern = build_value(
            block, ops.I_BitCast, integer, (source,), CastProperties()
        )
        magnitude = build_value(
            block,
            ops.I_And,
            integer,
            (pattern, build_iconst(function, integer, (1 << (fmt.bits - 1)) - 1)),
            BinOpProperties(),
        )
        result = build_value(
            block,
            ops.I_ICmp,
            IntegerType(1),
            (magnitude, build_iconst(function, integer, infinity)),
            CompareProperties(pred=Predicate.ULT if mask == _FINITE else Predicate.UGE),
        )
    else:
        result = float_class_test(block, typ, source, mask)
    replace_pure(op, result)
    return True


def _runtime_function(_ctx: GenericRewriteContext, op: Operation) -> bool:
    """`ldexp` and the `powi` helpers (isel/runtime_calls.py)."""
    if (call := lower_runtime_function(op)) is None:
        return False
    split_aarch64_call(call)
    return True


def _frem(ctx: GenericRewriteContext, op: Operation) -> bool:
    """`fmod` or `fmodf`, as llc calls them; `fmodf` for half, whose
    remainder is exact in it."""
    if g.value_type(op.results[0]) is typ_half:
        remainder = build_value(
            op.block,
            ops.I_FRem,
            typ_float,
            _widened(op, list(g.data_inputs(op))),
            dataclasses.replace(op.props(BinOpProperties)),
        )
        replace_pure(
            op,
            build_value(
                op.block, ops.I_FPTrunc, typ_half, (remainder,), CastProperties()
            ),
        )
        op = g.operation(remainder)
    if (call := lower_frem(ctx.function, op)) is None:
        return False
    split_aarch64_call(call)
    return True


# `llvm.frexp`, `llvm.modf` and `llvm.sincos` of float and double, calls
# of the C library's functions as llc makes them.
_FLOAT_PAIRS = tuple(
    f"llvm.{stem}.{suffix}{exponent}"
    for stem, exponent in (("frexp", ".i32"), ("modf", ""), ("sincos", ""))
    for suffix in ("f32", "f64")
)


def _float_pair(_ctx: GenericRewriteContext, op: Operation) -> bool:
    if g.call_properties(op).bundles:
        return False
    split_aarch64_call(lower_float_pair(op, extracts=True))
    return True


def _i128_conversion(ctx: GenericRewriteContext, op: Operation) -> bool:
    """`__floattidf` and its siblings, as llc calls them."""
    if (call := lower_i128_conversion(ctx.function, op)) is None:
        return False
    split_aarch64_call(call)
    return True


def _population_count(_ctx: GenericRewriteContext, op: Operation) -> bool:
    """CNT counts the bits of each byte in a NEON register; ADDV sums them
    for an integer, UADDLP adds them in pairs up to wider lanes, as llc.
    Takes vectors of one D or Q register, and after vector legalization
    the pieces of wider ones."""
    function = function_of(op)
    policy = _policy(function)
    if not policy.neon or fast_tls(function) or g.call_properties(op).bundles:
        return False
    typ = g.call_properties(op).function_type.return_type
    (value,) = g.call_arguments(op)
    block = op.block
    byte = IntegerType(8)
    if isinstance(typ, IntegerType):
        if typ.bits > 128:
            return False
        # An i128 is one Q register, as llc's.
        width = 128 if typ.bits > 64 else 64
        if typ.bits < width:
            value = build_value(
                block, ops.I_ZExt, IntegerType(width), [value], CastProperties()
            )
        lanes = VectorType(byte, width // 8)
        value = build_value(block, ops.I_BitCast, lanes, [value], CastProperties())
        counts = pure_builtin_call(block, f"llvm.ctpop.v{width // 8}i8", lanes, value)
        if typ.bits <= 8:
            # One byte's count is the whole count.
            zero = build_iconst(function, IntegerType(64), 0)
            total = build_value(
                block,
                ops.I_ExtractElement,
                byte,
                [counts, zero],
                MIOperationProperties(),
            )
        else:
            total = pure_builtin_call(
                block, f"llvm.vector.reduce.add.v{width // 8}i8", byte, counts
            )
        if typ.bits != 8:
            cast = ops.I_ZExt if typ.bits > 8 else ops.I_Trunc
            total = build_value(block, cast, typ, [total], CastProperties())
        replace_pure(op, total)
        return True
    if (counts := _lane_population(block, value)) is None:
        return False
    replace_pure(op, counts)
    return True


def _lane_population(block: Block, value: Value) -> Value | None:
    """The bits of each lane of `value` counted: CNT of its bytes, then
    UADDLP up to its lanes, for 16- to 64-bit lanes in a D or Q register."""
    typ = g.value_type(value)
    if not isinstance(typ, VectorType) or not isinstance(typ.element_type, IntegerType):
        return None
    bits = typ.element_type.bits
    size = bits * typ.num_elements
    if bits not in (16, 32, 64) or size not in (64, 128):
        return None
    lanes = VectorType(IntegerType(8), size // 8)
    value = build_value(block, ops.I_BitCast, lanes, [value], CastProperties())
    value = pure_builtin_call(block, f"llvm.ctpop.v{size // 8}i8", lanes, value)
    width = 8
    while width < bits:
        narrow = f"v{size // width}i{width}"
        width *= 2
        wide = VectorType(IntegerType(width), size // width)
        name = f"llvm.aarch64.neon.uaddlp.v{size // width}i{width}.{narrow}"
        value = pure_builtin_call(block, name, wide, value)
    return value


def _vector_bit_count(_ctx: GenericRewriteContext, op: Operation) -> bool:
    """Vector ctlz and cttz of 64-bit lanes as llc, which CLZ does not take
    (selection has the others: CLZ, after reversing the bits for cttz). One
    lane counts in an X register. Two count the zero bits of the value with
    its leading one smeared to the right, or the ones of ~x & (x - 1),
    which are the trailing zeros; both give the width for a zero lane."""
    function = function_of(op)
    if not _policy(function).neon or fast_tls(function):
        return False
    if g.call_properties(op).bundles:
        return False
    value = g.call_arguments(op)[0]
    typ = g.value_type(value)
    if (
        not isinstance(typ, VectorType)
        or typ.scalable
        or not isinstance(typ.element_type, IntegerType)
    ):
        return False
    element = typ.element_type
    size = element.bits * typ.num_elements
    if size not in (64, 128):
        return False
    block = op.block
    callee = op.props(ops.BuiltinCallProperties).callee_name
    if not callee.startswith(("llvm.ctlz.", "llvm.cttz.")):
        return False
    leading = callee.startswith("llvm.ctlz.")
    if element.bits != 64:
        return False
    if typ.num_elements == 1:
        # One lane counts in an X register: CLZ, or RBIT and CLZ.
        name = "ctlz" if leading else "cttz"
        scalar = build_value(block, ops.I_BitCast, element, [value], CastProperties())
        count = pure_builtin_call(
            block,
            f"llvm.{name}.i64",
            element,
            scalar,
            g.call_arguments(op)[1],
        )
        replace_pure(
            op, build_value(block, ops.I_BitCast, typ, [count], CastProperties())
        )
        return True
    if leading:
        for shift in (1, 2, 4, 8, 16, 32):
            shifted = build_value(
                block,
                ops.I_LShr,
                typ,
                [value, _splat(function, typ, shift)],
                BinOpProperties(),
            )
            value = build_value(
                block, ops.I_Or, typ, [value, shifted], BinOpProperties()
            )
        below = build_value(
            block, ops.I_Xor, typ, [value, _splat(function, typ, -1)], BinOpProperties()
        )
    else:
        less = build_value(
            block, ops.I_Sub, typ, [value, _splat(function, typ, 1)], BinOpProperties()
        )
        inverted = build_value(
            block, ops.I_Xor, typ, [value, _splat(function, typ, -1)], BinOpProperties()
        )
        below = build_value(block, ops.I_And, typ, [inverted, less], BinOpProperties())
    counts = _lane_population(block, below)
    assert counts is not None
    replace_pure(op, counts)
    return True


def _splat(function: MIFunction, typ: VectorType, number: int) -> Value:
    element = typ.element_type
    assert isinstance(element, IntegerType)
    return build_constant(
        function,
        ConstantVector(typ, [ConstantInt(element, number)] * typ.num_elements),
    )


_VECTOR_BIT_COUNT = RewriteRule(
    _vector_bit_count, callee_prefixes=("llvm.ctlz.", "llvm.cttz.")
)


def _lone_lane_reduction(_ctx: GenericRewriteContext, op: Operation) -> bool:
    """An integer reduction of one lane is that lane, whatever its kind. Such
    a call comes from the input or from splitting three or five 64-bit
    lanes; ADDV and its kin take none."""
    arguments = g.call_arguments(op)
    if g.call_properties(op).bundles or len(arguments) != 1:
        return False
    typ = g.value_type(arguments[0])
    if (
        not isinstance(typ, VectorType)
        or typ.scalable
        or typ.num_elements != 1
        or not isinstance(typ.element_type, IntegerType)
    ):
        return False
    lane = build_value(
        op.block,
        ops.I_ExtractElement,
        typ.element_type,
        (arguments[0], build_iconst(function_of(op.block), IntegerType(64), 0)),
        MIOperationProperties(),
    )
    replace_pure(op, lane)
    return True


_LONE_LANE_REDUCTION = RewriteRule(
    _lone_lane_reduction,
    callee_prefixes=tuple(
        f"llvm.vector.reduce.{kind}."
        for kind in ("add", "mul", "and", "or", "xor", "smin", "smax", "umin", "umax")
    ),
)


def _long_minmax_reduction(_ctx: GenericRewriteContext, op: Operation) -> bool:
    """A minimum or maximum of 64-bit lanes, which SMINV and its kin do not
    take: halves until one lane is left, as llc without SVE. The vector
    steps and the last, scalar one are compares and selects."""
    if g.call_properties(op).bundles:
        return False
    (vector,) = g.call_arguments(op)
    typ = g.value_type(vector)
    if (
        not isinstance(typ, VectorType)
        or typ.scalable
        or typ.element_type != IntegerType(64)
    ):
        return False
    kind = op.props(ops.BuiltinCallProperties).callee_name.split(".")[3]
    replace_pure(
        op,
        halving_reduction(op.block, partial(_minmax_step, op.block, kind), vector),
    )
    return True


def _minmax_step(block: Block, kind: str, low: Value, high: Value) -> Value:
    typ = g.value_type(low)
    assert isinstance(typ, (IntegerType, VectorType))
    lanes = f"v{typ.num_elements}i64" if isinstance(typ, VectorType) else "i64"
    return pure_builtin_call(block, f"llvm.{kind}.{lanes}", typ, low, high)


_POPULATION_COUNT = RewriteRule(_population_count, callee_prefixes=("llvm.ctpop.",))

_INTEGER_LANES = RewriteRule(
    _integer_intrinsic,
    callee_prefixes=(
        "llvm.ctpop.",
        "llvm.fshl.",
        "llvm.fshr.",
        *_SATURATING,
        "llvm.smin.",
        "llvm.smax.",
        "llvm.umin.",
        "llvm.umax.",
    ),
)
_AFTER_SPLIT = rewrites_of(
    *FLOAT_REWRITES,
    *OVERFLOW_REWRITES,
    _VECTOR_BIT_COUNT,
    _POPULATION_COUNT,
    _LONE_LANE_REDUCTION,
    _INTEGER_LANES,
    # A store of odd lanes packs them into an integer no access has.
    RewriteRule(_split_memory, operations=(ops.I_Load, ops.I_Store)),
)

_INTRINSICS = rewrites_of(
    # Vector forms of intrinsics whose scalar forms the rules below take,
    # shared with x86.
    R_THREE_WAY_COMPARE,
    R_FIXED_VECTOR_SPLICE,
    R_LAST_ACTIVE_LANE,
    R_VECTOR_WITH_OVERFLOW,
    *ATOMIC_REWRITES,
    *FLOAT_REWRITES,
    RewriteRule(
        partial(_expand, expand=_float_reduction),
        callee_prefixes=("llvm.vector.reduce.fadd.", "llvm.vector.reduce.fmul."),
    ),
    # The number of the first set lane: llvm.cttz of the mask's bits.
    R_FIRST_SET_LANE,
    _LONE_LANE_REDUCTION,
    # No NEON product across lanes or partial sum: halves and pieces.
    *R_INTEGER_REDUCTIONS,
    RewriteRule(
        _long_minmax_reduction,
        callee_prefixes=tuple(
            f"llvm.vector.reduce.{kind}." for kind in ("smin", "smax", "umin", "umax")
        ),
    ),
    # Without SVE every masked access goes lane by lane.
    *masked_memory_rules(),
    RewriteRule(_i128_division, operations=tuple(I128_DIVISION)),
    RewriteRule(_i128_conversion, operations=I128_CONVERSIONS),
    RewriteRule(_vector_math, operations=(ops.I_FRem,)),
    RewriteRule(
        _vector_math,
        callee_prefixes=tuple(f"llvm.{name}.v" for name in ("ldexp", "powi")),
    ),
    RewriteRule(
        partial(_expand, expand=_extremum),
        callee_prefixes=tuple(
            f"llvm.vector.reduce.{kind}."
            for kind in ("fmin", "fmax", "fminimum", "fmaximum")
        ),
    ),
    RewriteRule(_frem, operations=(ops.I_FRem,)),
    RewriteRule(_float_pair, callees=_FLOAT_PAIRS),
    RewriteRule(
        _libm_call,
        callee_prefixes=tuple(f"llvm.{name}." for name in sorted(LIBM_FUNCTIONS)),
    ),
    RewriteRule(_runtime_function, callees=tuple(RUNTIME_FUNCTIONS)),
    RewriteRule(_half_call, callees=tuple(_HALF_RUNTIME)),
    RewriteRule(_class_test, callees=tuple(_CLASS_TESTS)),
    RewriteRule(
        partial(_expand, expand=expand_three_way_compare),
        callee_prefixes=("llvm.scmp.", "llvm.ucmp."),
    ),
    RewriteRule(
        partial(_expand, expand=expand_shift_saturating),
        callee_prefixes=("llvm.ushl.sat.", "llvm.sshl.sat."),
    ),
    RewriteRule(
        _wide_bit_intrinsic,
        callee_prefixes=(
            "llvm.ctlz.",
            "llvm.cttz.",
            "llvm.bswap.",
            "llvm.bitreverse.",
            "llvm.abs.",
        ),
    ),
    *OVERFLOW_REWRITES,
    _POPULATION_COUNT,
    _INTEGER_LANES,
)


def lower_aarch64_intrinsics(function: MIFunction) -> None:
    # A reader nothing needs must not keep a product from fusing: llc's
    # DAG has dropped it by then. The transfer removes dead code only
    # where its simplification changed something.
    remove_dead_code(function)
    apply_rewrites(
        _INTRINSICS,
        GenericRewriteContext(function, function.data_layout),
        fixpoint=True,
    )


# SMULH gives the high limb of a product of two sign-extended limbs.
_WIDE_INTEGERS = WideIntegerPolicy(
    carry_operations=True, signed_high=True, limb_arguments=True
)

_SWITCH_POLICY = SwitchLoweringPolicy(
    # Counted in clusters as LLVM does; llc makes a table of ten cases.
    min_jump_table_cases=10,
    allow_value_tables=False,
    allow_packed_values=False,
    allow_affine_values=False,
    allow_constant_results=False,
)


def aarch64_split_critical_edges(function: MIFunction) -> None:
    blocks = split_critical_edges(function)
    # Transfers to a normal successor must follow the call clobbers.
    normal = [
        block.outs[0]
        for block in function.blocks
        if len(block.outs) >= 2
        and is_landing_pad(block.outs[1].dest)
        and block.outs[0].operands
    ]
    blocks.extend(split_edges(function, normal))
    for block in blocks:
        new_mi_operation(i.I_B, block)


def _compare_branch(_producer: Operation, branch: Operation) -> bool:
    # The sole operand of Bcc is the NZCV definition.
    return branch.name is i.I_Bcc


def _schedule_keywords(state: State) -> dict[str, object]:
    # Budget neighbours and intermediate readers only.
    return {
        "pressure_banks": aarch64_pressure_banks(state.mir()),
        "carried_readers_unreached": False,
        "carried_intermediates": True,
        "neighbour_key": neighbour_key,
        "defer_carried_loads": UNORDERED_LOADS,
    }


def pipeline_stages() -> tuple[Stage[State], ...]:
    return _PIPELINE


_PIPELINE: tuple[Stage[State], ...] = number_stages(
    (
        detach_stage(),
        Stage(aarch64_protect_stack, StageContext.llvm),
        Stage(expand_memset_pattern, StageContext.llvm),
        Stage(
            aarch64_strength_reduce,
            StageContext.llvm,
            arguments=lambda state: (state.metadata_index,),
        ),
        transfer_stage(
            lambda state: {
                "simplify": True,
                # Consumed while LLVM alloca types and uses were available.
                "kept_attribute": lambda name: name
                not in ("ssp", "sspstrong", "sspreq"),
                "section_prefix": function_section_prefix
                if state.options.section_layout
                else None,
            },
            lambda _, p: p,
            lambda: PHASE_STAGES,
            lambda state: state.options.strip_definitions,
        ),
        Stage(
            duplicate_returns_for_tail_calls,
            StageContext.mir,
            keywords=lambda _: {"obstacle": aarch64_tail_obstacle},
        ),
        Stage(lower_aarch64_fp128, StageContext.mir),
        Stage(split_aarch64_boundaries, StageContext.mir),
        Stage(split_aggregates, StageContext.mir, phase=GenericPhase.AGGREGATES_SPLIT),
        # After aggregate constants are taken apart, before address lowering.
        Stage(expand_address_lanes, StageContext.mir),
        Stage(lower_aarch64_addresses, StageContext.mir),
        Stage(merge_aarch64_constant_stores, StageContext.mir),
        Stage(lower_aarch64_remainders, StageContext.mir),
        Stage(lower_aarch64_intrinsics, StageContext.mir),
        Stage(
            cse_constants, StageContext.mir, keywords=lambda _: {"local_selects": True}
        ),
        Stage(lower_switches, StageContext.mir, lambda _: (_SWITCH_POLICY,)),
        Stage(lower_aarch64_memory_calls, StageContext.mir),
        Stage(lower_aarch64_allocas, StageContext.mir),
        Stage(
            check_aarch64_leaf,
            StageContext.mir,
            lambda _: (_AFTER_SPLIT,),
            phase=GenericPhase.VECTOR_PIECES,
        ),
        Stage(remove_unread_loads, StageContext.mir),
        Stage(
            lower_wide_integers,
            StageContext.mir,
            lambda _: (_WIDE_INTEGERS,),
            phase=GenericPhase.WIDE_INTEGERS_LOWERED,
        ),
        Stage(combine_byte_accesses, StageContext.mir, lambda _: (8,)),
        Stage(plan_aarch64_abi, StageContext.mir, role=StageRole.PLAN_ABI),
        Stage(
            legalize_scalar_types,
            StageContext.mir,
            lambda _: (CARRIERS,),
            phase=GenericPhase.SCALAR_CARRIERS,
        ),
        Stage(legalize_scalar_operations, StageContext.mir, lambda _: (CARRIERS,)),
        Stage(
            simplify_legalized_mir,
            StageContext.mir,
            lambda _: (CARRIERS,),
            keywords=lambda _: {"fold_vector_loads": False},
        ),
        Stage(narrow_aarch64_loads, StageContext.mir),
        Stage(
            raise_load_states,
            StageContext.mir,
            lambda _: (DEFAULT_DISAMBIGUATION,),
        ),
        Stage(split_large_offsets, StageContext.mir),
        select_stage(aarch64_select_instructions, _policy),
        Stage(aarch64_split_critical_edges, StageContext.mir),
        Stage(aarch64_place_operations, StageContext.mir),
        Stage(place_aarch64_updates, StageContext.mir),
        Stage(
            schedule_function,
            StageContext.mir,
            lambda _: (frozenset({r.R_NZCV}),),
            keywords=_schedule_keywords,
            full_after=True,
        ),
        Stage(share_aarch64_literals, StageContext.mir),
        Stage(reuse_aarch64_flags, StageContext.mir),
        Stage(
            aarch64_allocate_registers,
            StageContext.mir,
            arguments=lambda state: (state.options.regalloc_experiments,),
            role=StageRole.CLASSES_FINAL,
            full_after=True,
        ),
        Stage(
            hoist_edge_moves,
            StageContext.mir,
            keywords=lambda _: {
                "should_schedule_adjacent": _compare_branch,
                "no_speculation": DIVISIONS,
            },
        ),
        Stage(drop_known_zeros, StageContext.mir),
        Stage(expand_aarch64_moves, StageContext.mir),
        Stage(lower_aarch64_frame, StageContext.mir, full_after=True),
        # Again: a move into a callee-saved register waited behind its
        # shrink-wrapped save on the edge, which frame lowering has placed.
        Stage(
            hoist_edge_moves,
            StageContext.mir,
            keywords=lambda _: {
                "should_schedule_adjacent": _compare_branch,
                "no_speculation": DIVISIONS,
            },
        ),
        Stage(pair_aarch64_accesses, StageContext.mir),
        # After pairing, which may take a scratch register anew, and before
        # block merging, which shares the returns' zeroing tails.
        Stage(zero_aarch64_call_used_registers, StageContext.mir),
        Stage(merge_aarch64_blocks, StageContext.mir),
        Stage(layout_blocks, StageContext.mir),
        Stage(duplicate_aarch64_branch_tails, StageContext.mir, full_after=True),
        Stage(aarch64_order_loop_bodies, StageContext.mir),
        Stage(reuse_surviving_aarch64_compares, StageContext.mir),
        emit_stage(aarch64_emit_function),
    )
)
PHASE_STAGES = phase_stages(_PIPELINE)
