"""Local generic MIR rewrites before target instruction selection.

Each rule recognizes a generic operation and may replace it with operations
inserted immediately before the original, built with the functions of
isel/generic_build.py; the context carries the layout, the policy and the
loop tree, and builds nothing. Replacements use ordinary SSA
mutation and state their own properties; a rule that removes or forwards a
memory operation rejoins the state chain around it. Rules are run to a
fixed point so an expansion's new operations may simplify immediately. What
the rules need to know of the target is one `GenericRewritePolicy`. Integral
pointer additions with narrow indices explicitly preserve the upper pointer
bits before address matching. This pass does not edit LLVM IR.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from dataclasses import dataclass

from graph.loops import Loop, LoopInfo, compute_loopinfo
from ir.ir import (
    Block,
    Operation,
    OperationName,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
    value_block,
)
from ir.mutate import invalidate_operation, remove_block_argument, replace_uses_with
from isel.generic_build import build_constant, function_of
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    MemoryAccessProperties,
    SelectProperties,
)
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantInt,
    ConstantPointerNull,
    ConstantVector,
)
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.gep import decompose_gep
from llvm_ir.instructions import (
    FLAG_DISJOINT,
    FLAG_NNEG,
    FLAG_NSW,
    FLAG_NUW,
    Predicate,
)
from llvm_ir.types import IntegerType, PointerType, VectorType, typ_i1
from mir.arbitrary import arbitrary_state
from mir.mifunction import MIFunction, is_abnormal_entry, is_landing_pad
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import StateType, type_state

from . import generic_ops as ops
from . import matchers as g
from .address_arguments import factor_address_arguments
from .byte_combine import combine_byte_accesses, rewrite_bswap, rewrite_integer_slices
from .combined_halves import (
    combine_half_test,
    combine_halves,
    load_vector_as_integer,
)
from .constant_selects import fold_constant_select, split_factor
from .float_bits import (
    select_float_constant_bits,
    store_float_constant_bits,
    store_value_type,
)
from .generic_analysis.demanded_bits import (
    demanded_low_bits,
    drop_poison_flags,
    signed_low_bits,
)
from .generic_analysis.known_bits import known_bits
from .generic_analysis.loop_values import is_tested_carried_add
from .generic_analysis.vector_demanded_bits import demanded_lane_bits
from .generic_build import build_iconst, build_splat, build_value, build_values
from .generic_ops import LLVMValueType
from .invariant_phis import duplicate_over_invariant_phi
from .load_window import rewrite_load_window
from .memory_disambiguate import (
    DEFAULT_DISAMBIGUATION,
    DisambiguationPolicy,
    stored_load_value,
    underlying_object,
)
from .merged_loads import load_low_bits, narrow_merged_load
from .relative_loads import rewrite_relative_load
from .rewrite import RewriteContext, RewriteRule, Rewrites, apply_rewrites, rewrites_of
from .rewrite_utils import replace_pure
from .simplify.context import constant_value, is_all_ones
from .simplify.floating import is_fp_two
from .store_merging import merge_constant_stores, merge_field_copies
from .unread_loads import remove_unread_loads


@dataclass(slots=True, frozen=True, kw_only=True)
class GenericRewritePolicy:
    """What a target tells the generic rules and the combining steps of
    `rewrite_generic_mir()`. One policy serves every run of a function, so
    a rule reads the same target in whichever registry it is listed."""

    # Width an integer register operation may be narrowed to for free: its
    # truncation costs nothing (a register subset) and its result is
    # zero-extended. Zero: none, which disables the rules that need it.
    free_narrow_bits: int = 0
    # Constant factors the target multiplies by in one cheap instruction
    # (x86: 3, 5 and 9, by LEA); larger products of them and powers of two
    # split into those.
    cheap_factors: tuple[int, ...] = ()
    # Whether the target folds an extension into a load: a load with an
    # extension among its users becomes the extension's alone, the other
    # users truncating it, and an extended load costs nothing more.
    free_load_extensions: bool = False
    # The proofs and work limits of the memory queries
    # (isel/memory_disambiguate.py).
    disambiguation: DisambiguationPolicy = DEFAULT_DISAMBIGUATION
    # Whether `((x >> c) & m) << s` with c > s becomes `(x >> (c - s)) &
    # (m << s)`, one instruction fewer where nothing else absorbs the left
    # shift, which takes an immediate mask as wide as the scaled field.
    shift_pair_masks: bool = False
    # Left shifts an address absorbs as its index scale (x86: 1, 2 and 3);
    # such an index keeps its narrow mask and the scale.
    index_scale_shifts: tuple[int, ...] = ()
    # The largest access, in bytes, that may combine narrower ones, also
    # where unaligned (isel/combined_halves.py, isel/byte_combine.py).
    # Zero: none.
    combine_access_bytes: int = 0
    # The widest store, in bytes, that constant stores merge into after GEP
    # expansion (isel/store_merging.py). Zero: none.
    merge_store_bytes: int = 0
    # The size of a zero vector store that runs of zero bytes may merge
    # into, beyond `merge_store_bytes`.
    merge_zero_vector_bytes: int = 0
    # A vector width for repeated runs of scalar constants in local objects.
    merge_pattern_vector_bytes: int = 0
    # The widest vector, in bytes, that two adjacent field copies may merge
    # into.
    merge_copy_bytes: int = 0
    # Whether address-only joins of one common pointer plus constant
    # displacements become a join of offsets, for 64-bit targets that can
    # address memory with a base and an index register.
    fold_pointer_offsets: bool = False


DEFAULT_REWRITE_POLICY = GenericRewritePolicy()


@dataclass(slots=True)
class GenericRewriteContext(RewriteContext):
    layout: DataLayout
    policy: GenericRewritePolicy = DEFAULT_REWRITE_POLICY
    # Whether a rule removed an insert, whose scalar may be a load nothing
    # reads any more.
    removed_inserts: bool = False
    # The loop tree, computed when a rule first asks, and the number of
    # blocks it was computed for. CFG-changing rules invalidate it.
    _loops: LoopInfo[Block] | None = None
    _loop_blocks: int = 0

    def invalidate_cfg(self) -> None:
        self._loops = None

    def loops(self) -> LoopInfo[Block]:
        if self._loops is None:
            self._loops = compute_loopinfo(
                self.function.entry(), predecessor_blocks, successor_blocks
            )
            self._loop_blocks = len(self.function.blocks)
        assert self._loop_blocks == len(self.function.blocks)
        return self._loops


def _rewrite_gep(ctx: GenericRewriteContext, operation: Operation) -> bool:
    block = operation.block
    function = function_of(block)
    if operation.name is not ops.I_GetElementPtr:
        return False
    # The offset planner only needs typed indexes and GEP attributes.
    gep = g.gep_of(operation)
    try:
        plan = decompose_gep(gep, ctx.layout)
    except LayoutError:
        # A target may select GEP forms that the scalar byte-offset planner
        # cannot decompose, notably vector-result or scalable forms.
        return False
    index_type = plan.index_type
    bits = plan.index_type.bits
    base = operation.operands[0].value
    total = plan.constant
    peeled_indices: list[Value] = []
    for index, stride in plan.terms:
        position = next(
            position
            for position, operand in enumerate(gep.operands)
            if operand is index
        )
        value = operation.operands[position].value
        assert isinstance(index.type, IntegerType)
        original = value
        value, peeled = _peel_constant(operation, value, index.type.bits, bits)
        total += peeled * stride
        if peeled:
            peeled_indices.append(original)
        if index.type.bits < bits and not peeled:
            value = build_value(
                block, ops.I_SExt, index_type, (value,), CastProperties()
            )
        elif index.type.bits > bits:
            value = build_value(
                block, ops.I_Trunc, index_type, (value,), CastProperties()
            )
        if stride != 1:
            constant = build_iconst(function, plan.index_type, stride)
            # The flags describe the original index; without its constant,
            # the product may overflow where that one did not.
            flags = (
                0
                if peeled
                else (FLAG_NSW if gep.inbounds or gep.nusw else 0)
                | (FLAG_NUW if gep.nuw else 0)
            )
            value = build_value(
                block,
                ops.I_Mul,
                index_type,
                (value, constant),
                BinOpProperties(flags=flags),
            )
        base = build_value(
            block, I_PtrAdd, gep.type, (base, value), MIOperationProperties()
        )
    total &= (1 << bits) - 1
    if total >= 1 << (bits - 1):
        total -= 1 << bits
    if total:
        offset = build_iconst(function, plan.index_type, total)
        base = build_value(
            block, I_PtrAdd, gep.type, (base, offset), MIOperationProperties()
        )
    replace_pure(operation, base)
    for value in peeled_indices:
        _remove_unread(value)
    return True


R_GEP = RewriteRule(_rewrite_gep, operations=(ops.I_GetElementPtr,))


def _peel_ptradd_offset(ctx: GenericRewriteContext, operation: Operation) -> bool:
    """`p + sext(x +nsw c) * s` is `(p + sext(x) * s) + c * s`, the peeling
    of `_rewrite_gep` for the GEPs that `lower_geps()` expanded before
    strength reduction: its index is `sext(x +nsw c)`, scaled by the
    element size. LLVM's X86 address matching takes the same constant out
    of a sign extension into the displacement. Neither the add nor the
    extension needs to be the index's alone: the original stays for its
    other readers, and the address gains an extension of `x` that others
    can share."""
    block = operation.block
    function = function_of(block)
    if operation.name is not I_PtrAdd:
        return False
    base, index = g.data_inputs(operation)
    typ = g.value_type(index)
    pointer_type = g.value_type(operation.results[0])
    assert isinstance(pointer_type, PointerType)
    if not isinstance(typ, IntegerType) or typ.bits != ctx.layout.index_size_bits(
        pointer_type.address_space_id
    ):
        return False
    scaled = index
    scale = 1
    if g.matches(index, ops.I_Mul, ops.I_Shl):
        scaled, amount = g.data_inputs(g.operation(index))
        factor = g.int_constant(amount)
        if factor is None and g.matches(index, ops.I_Mul):
            amount, scaled = scaled, amount
            factor = g.int_constant(amount)
        if factor is None:
            return False
        if g.matches(index, ops.I_Shl):
            if not 0 <= factor < typ.bits:
                return False
            factor = 1 << factor
        scale = factor
    if not g.matches(scaled, ops.I_SExt):
        return False
    rest, constant = _peel_constant(operation, scaled, typ.bits, typ.bits)
    displacement = signed_low_bits(constant * scale, typ.bits)
    if not constant or not -(1 << 31) <= displacement < 1 << 31:
        _remove_unread(rest)
        return False
    if scaled is not index:
        rest = build_value(
            block,
            ops.I_Mul,
            typ,
            (rest, build_iconst(function, typ, scale)),
            BinOpProperties(),
        )
    result = build_value(
        block, I_PtrAdd, pointer_type, (base, rest), MIOperationProperties()
    )
    result = build_value(
        block,
        I_PtrAdd,
        pointer_type,
        (result, build_iconst(function, typ, displacement)),
        MIOperationProperties(),
    )
    replace_pure(operation, result)
    if scaled is not index and not index.uses:
        invalidate_operation(g.operation(index))
    _remove_unread(scaled)
    return True


R_PEEL_PTRADD_OFFSET = RewriteRule(_peel_ptradd_offset, operations=(I_PtrAdd,))


def _rewrite_narrow_ptradd(ctx: GenericRewriteContext, operation: Operation) -> bool:
    """Wrap the low index-width bits without carrying into higher pointer bits.

    Integer reconstruction is valid only for integral pointer representations.
    It must happen before address matching can absorb a PtrAdd into a native
    full-width memory operand or LEA.
    """
    block = operation.block
    if operation.name is not I_PtrAdd:
        return False
    pointer_type = g.value_type(operation.results[0])
    assert isinstance(pointer_type, PointerType)
    space = pointer_type.address_space_id
    bits = ctx.layout.index_size_bits(space)
    pointer_bits = ctx.layout.pointer_size_bits(space)
    if bits == pointer_bits or space in ctx.layout.non_integral_address_spaces:
        return False
    base, offset = g.data_inputs(operation)
    index_type = IntegerType(bits)
    integer_type = IntegerType(pointer_bits)
    address = build_value(
        block, ops.I_PtrToInt, integer_type, (base,), CastProperties()
    )
    low = build_value(block, ops.I_Trunc, index_type, (address,), CastProperties())
    offset_type = g.value_type(offset)
    assert isinstance(offset_type, IntegerType)
    if offset_type.bits != bits:
        cast = ops.I_SExt if offset_type.bits < bits else ops.I_Trunc
        offset = build_value(block, cast, index_type, (offset,), CastProperties())
    low = build_value(block, ops.I_Add, index_type, (low, offset), BinOpProperties())
    low = build_value(block, ops.I_ZExt, integer_type, (low,), CastProperties())
    mask = build_iconst(function_of(operation), IntegerType(pointer_bits), -(1 << bits))
    high = build_value(
        block, ops.I_And, integer_type, (address, mask), BinOpProperties()
    )
    combined = build_value(
        block,
        ops.I_Or,
        integer_type,
        (high, low),
        BinOpProperties(flags=FLAG_DISJOINT),
    )
    result = build_value(
        block, ops.I_IntToPtr, pointer_type, (combined,), CastProperties()
    )
    replace_pure(operation, result)
    return True


R_NARROW_PTRADD = RewriteRule(_rewrite_narrow_ptradd, operations=(I_PtrAdd,))


def _remove_unread(value: Value) -> None:
    """Remove the extension and arithmetic a peeled index leaves unread, so
    that the load it came from has its one user again and folds into the
    new extension (`movslq 8(%rdi), %rax`)."""
    while not value.uses and value.owner.name in (ops.I_SExt, ops.I_Add, ops.I_Sub):
        operation = value.owner
        assert isinstance(operation, Operation)
        value = operation.operands[0].value
        invalidate_operation(operation)


def _peel_constant(
    anchor: Operation, value: Value, width: int, bits: int
) -> tuple[Value, int]:
    """`(rest, constant)` with `value` equal to `rest + constant` as an index
    of `bits` bits, `rest` already of that width; `(value, 0)` where no
    constant comes off.

    LLVM's SeparateConstOffsetFromGEP does the same: the constant goes into
    the GEP's offset, and from there into an address displacement, rather
    than an add or subtract on the index. `sext(x +nsw c)` is `sext(x) + c`
    since the add does not wrap; so is a narrower index the GEP extends
    itself. An index of the full width may wrap: addresses do too.
    """
    narrow = width < bits
    source = value
    if not narrow and g.matches(value, ops.I_SExt):
        source = g.input_value(value, 0)
        narrow = True
    if not g.matches(source, ops.I_Add, ops.I_Sub):
        return value, 0
    lhs, rhs = g.data_inputs(g.operation(source))
    constant = g.int_constant(rhs)
    if not constant:
        return value, 0
    if narrow and not g.operation(source).props(ops.BinOpProperties).flags & FLAG_NSW:
        return value, 0
    if g.matches(source, ops.I_Sub):
        constant = -constant
    if narrow:
        lhs = build_value(
            anchor.block, ops.I_SExt, IntegerType(bits), (lhs,), CastProperties()
        )
    return lhs, constant


def _rewrite_abs(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    # Read through the MIR attributes: vector legalization makes calls of
    # its own, one per lane of `llvm.abs.v8i32`.
    block = operation.block
    if operation.name is not ops.I_BuiltinCall:
        return False
    function_type = g.call_properties(operation).function_type
    typ = function_type.return_type
    if not isinstance(typ, IntegerType):
        return False
    if operation.props(BuiltinCallProperties).callee_name != f"llvm.abs.i{typ.bits}":
        return False
    arguments = g.call_arguments(operation)
    poison = g.int_constant(arguments[1]) if len(arguments) == 2 else None
    if (
        g.call_properties(operation).bundles
        or function_type.variable_arguments
        or len(arguments) != 2
        or g.value_type(arguments[0]) != typ
        or g.value_type(arguments[1]) != typ_i1
        or poison not in (0, 1)
    ):
        return False
    input_value = arguments[0]
    frozen = build_value(
        block, ops.I_Freeze, typ, (input_value,), MIOperationProperties()
    )
    zero = build_iconst(function_of(operation), typ, 0)
    negative = build_value(
        block,
        ops.I_ICmp,
        typ_i1,
        (frozen, zero),
        CompareProperties(pred=Predicate.SLT),
    )
    negated = build_value(
        block,
        ops.I_Sub,
        typ,
        (zero, frozen),
        BinOpProperties(flags=FLAG_NSW if poison else 0),
    )
    result = build_value(
        block, ops.I_Select, typ, (negative, negated, frozen), SelectProperties()
    )
    if len(operation.results) > 1:
        assert isinstance(operation.results[-1].type, StateType)
        assert isinstance(operation.operands[-1].value.type, StateType)
        replace_uses_with(operation.results[-1], operation.operands[-1].value)
    replace_pure(operation, result)
    return True


R_ABS = RewriteRule(_rewrite_abs, callee_prefixes=("llvm.abs.",))


def _rewrite_freeze(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    if operation.name is not ops.I_Freeze:
        return False
    operand = operation.operands[0].value
    if not g.known_defined(operand):
        return False
    replace_pure(operation, operand)
    return True


R_FREEZE = RewriteRule(_rewrite_freeze, operations=(ops.I_Freeze,))


def _bit_choice_immediate(value: Value) -> bool:
    """Keep operands that selection can choose as immediates on that path."""
    if g.int_constant(value) is not None or g.is_undef_or_poison(value):
        return True
    if not g.matches(value, ops.I_Freeze) or len(value.uses) != 1:
        return False
    owner = g.operation(value)
    reader = value.uses[0]
    return (
        isinstance(reader, OpOperand)
        and reader.owner.block is owner.block
        and g.is_undef_or_poison(g.data_inputs(owner)[0])
    )


def _parallel_bit_choice(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    # combine.xor.parallel-bit-choice (backend, target-dependent).
    block = operation.block
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, IntegerType) or typ.bits not in (32, 64):
        return False
    lhs, rhs = g.data_inputs(operation)
    for masked, base in ((lhs, rhs), (rhs, lhs)):
        if not g.matches(masked, ops.I_And) or len(g.data_uses(masked)) != 1:
            continue
        first, second = g.data_inputs(g.operation(masked))
        for difference, mask in ((first, second), (second, first)):
            if (
                not g.matches(difference, ops.I_Xor)
                or len(g.data_uses(difference)) != 1
            ):
                continue
            a, b = g.data_inputs(g.operation(difference))
            if a is base:
                other = b
            elif b is base:
                other = a
            else:
                continue
            if any(_bit_choice_immediate(value) for value in (base, other, mask)):
                continue
            if not g.known_defined(mask):
                # One observation shared by both arms, before selection splits
                # undefined reads. An existing freeze stays at its definition.
                mask = build_value(
                    block, ops.I_Freeze, typ, (mask,), MIOperationProperties()
                )
            ones = build_iconst(function_of(operation), typ, -1)
            complement = build_value(
                block, ops.I_Xor, typ, (mask, ones), BinOpProperties()
            )
            negative = build_value(
                block, ops.I_And, typ, (complement, base), BinOpProperties()
            )
            positive = build_value(
                block, ops.I_And, typ, (other, mask), BinOpProperties()
            )
            result = build_value(
                block, ops.I_Or, typ, (positive, negative), BinOpProperties()
            )
            replace_pure(operation, result)
            return True
    return False


# Opt in only with cheap AND-not; complement plus AND needs no extended opcode.
R_XOR_PARALLEL_BIT_CHOICE = RewriteRule(_parallel_bit_choice, operations=(ops.I_Xor,))


def _fold_constant_cast(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    """An extension or truncation of an integer constant, which lowering
    creates for call arguments, is a constant of the new width."""
    if operation.name not in (ops.I_ZExt, ops.I_SExt, ops.I_Trunc):
        return False
    source = operation.operands[0].value
    value = g.int_constant(source)
    source_type = g.value_type(source)
    result_type = g.value_type(operation.results[0])
    if (
        value is None
        or not isinstance(source_type, IntegerType)
        or not isinstance(result_type, IntegerType)
    ):
        return False
    # An i1 constant holds 0 or 1, every other one its signed value.
    value &= (1 << source_type.bits) - 1
    if operation.name is ops.I_SExt and value >= 1 << (source_type.bits - 1):
        value -= 1 << source_type.bits
    bits = result_type.bits
    value &= (1 << bits) - 1
    if bits > 1 and value >= 1 << (bits - 1):
        value -= 1 << bits
    replace_pure(operation, build_iconst(function_of(operation), result_type, value))
    return True


R_FOLD_CONSTANT_CAST = RewriteRule(
    _fold_constant_cast, operations=(ops.I_ZExt, ops.I_SExt, ops.I_Trunc)
)


def _single_use_of(value: Value, name: OperationName) -> Operation | None:
    """The `name` operation defining `value`, if `value` has no other use."""
    if not g.matches(value, name) or len(value.uses) != 1:
        return None
    return g.defining_op(value)


def _low_mask_bits(value: Value, bits: int) -> int | None:
    """Positive n if `value` is 2**n - 1 of a `bits`-wide type."""
    mask = g.int_constant(value)
    if mask is None:
        return None
    mask &= (1 << bits) - 1
    return mask.bit_length() if mask != 0 and mask & (mask + 1) == 0 else None


def _fold_shifted_mask_scale(ctx: GenericRewriteContext, operation: Operation) -> bool:
    """`((x >> c) & m) << s`, with m a low mask, in one shift and a mask.

    With c <= s it is `(x & (m << c)) << (s - c)`: the right shift only made
    room for a left shift that puts the bits back. A scaled index then needs
    no shift at all, which LLVM's x86 selection gets from
    foldMaskedShiftToScaledMask. With c > s and the target's
    `shift_pair_masks` it is `(x >> (c - s)) & (m << s)`, LLVM's visitSHL
    folding the shift pair after pulling the mask out: an instruction
    decoder's `((insn >> 14) & 0xff) * 16` becomes `shr $10; and $0xff0`.
    That case stays away from an index the address scales anyway, whose
    narrow mask is the cheaper one.

    Multiplication by 2**s, as GEP expansion scales an index, counts as the
    shift, and a zero extension of the masked field may lie in between: the
    field is then rebuilt in its own width and extended. Equal logical-right/left
    shifts also fold without an intermediate AND, with known bits trimming
    the high mask. Their fresh operations drop the original flags.
    """
    function = function_of(operation)
    if operation.name not in (ops.I_Shl, ops.I_Mul):
        return False
    masked, amount = g.data_inputs(operation)
    typ = g.value_type(operation.results[0])
    factor = g.int_constant(amount)
    if not isinstance(typ, IntegerType) or factor is None:
        return False
    bits = typ.bits
    if operation.name is ops.I_Shl:
        scale = factor if 0 <= factor < bits else None
    else:
        factor &= (1 << bits) - 1
        scale = factor.bit_length() - 1 if factor & (factor - 1) == 0 else None
    extension = _single_use_of(masked, ops.I_ZExt)
    if extension is not None:
        masked = extension.operands[0].value
    shift_operation = _single_use_of(masked, ops.I_LShr)
    field_type = g.value_type(masked)
    if (
        scale is not None
        and isinstance(field_type, IntegerType)
        and 0 < scale < field_type.bits
        and shift_operation is not None
        and g.int_constant(shift_operation.operands[1].value) == scale
    ):
        # combine.shift.opposite-constant: GEP's multiply is also a SHL.
        # Equal shifts need no explicit intermediate field mask.
        source = shift_operation.operands[0].value
        keep = ((1 << field_type.bits) - 1) ^ ((1 << scale) - 1)
        if (known := known_bits(source)) is not None:
            keep &= known.maximum
        value = build_value(
            operation.block,
            ops.I_And,
            field_type,
            (
                source,
                build_iconst(function, field_type, _signed(keep, field_type.bits)),
            ),
            BinOpProperties(),
        )
        if extension is not None:
            # The restored sign bit need not satisfy the old ZExt's nneg.
            value = build_value(
                operation.block, ops.I_ZExt, typ, (value,), CastProperties()
            )
        replace_pure(operation, value)
        if extension is not None:
            invalidate_operation(extension)
        invalidate_operation(shift_operation)
        return True
    mask_operation = _single_use_of(masked, ops.I_And)
    if scale is None or mask_operation is None:
        return False
    field_type = g.value_type(masked)
    if not isinstance(field_type, IntegerType):
        return False
    field_bits = field_type.bits
    shifted, mask = g.data_inputs(mask_operation)
    width = _low_mask_bits(mask, field_bits)
    mask_value = g.int_constant(mask)
    shift_operation = _single_use_of(shifted, ops.I_LShr)
    if mask_value is None or shift_operation is None:
        return False
    source, count = g.data_inputs(shift_operation)
    shift = g.int_constant(count)
    if shift is None or not 0 < shift < field_bits:
        return False
    if shift <= scale:
        mask_value <<= shift
        value = build_value(
            operation.block,
            ops.I_And,
            field_type,
            (
                source,
                build_iconst(function, field_type, _signed(mask_value, field_bits)),
            ),
            BinOpProperties(),
        )
        remaining = scale - shift
    elif _folds_shift_pair(ctx, operation, scale, width, shift, field_bits):
        assert width is not None
        value = build_value(
            operation.block,
            ops.I_LShr,
            field_type,
            (source, build_iconst(function, field_type, shift - scale)),
            BinOpProperties(),
        )
        value = build_value(
            operation.block,
            ops.I_And,
            field_type,
            (
                value,
                build_iconst(function, field_type, ((1 << width) - 1) << scale),
            ),
            BinOpProperties(),
        )
        remaining = 0
    else:
        return False
    if extension is not None:
        value = build_value(
            operation.block,
            ops.I_ZExt,
            typ,
            (value,),
            CastProperties(flags=extension.props(ops.CastProperties).flags),
        )
    if remaining:
        value = build_value(
            operation.block,
            ops.I_Shl,
            typ,
            (value, build_iconst(function, typ, remaining)),
            BinOpProperties(flags=operation.props(ops.BinOpProperties).flags),
        )
    replace_pure(operation, value)
    if extension is not None:
        invalidate_operation(extension)
    invalidate_operation(mask_operation)
    invalidate_operation(shift_operation)
    return True


def _signed(value: int, bits: int) -> int:
    value &= (1 << bits) - 1
    if bits > 1 and value >= 1 << (bits - 1):
        value -= 1 << bits
    return value


def _folds_shift_pair(
    ctx: GenericRewriteContext,
    operation: Operation,
    scale: int,
    width: int | None,
    shift: int,
    field_bits: int,
) -> bool:
    """Whether `((x >> shift) & (2**width - 1)) << scale` with shift > scale
    becomes a right shift and a mask: the target asks for it, the field is a
    low mask that fits its width after scaling, below a 32-bit signed
    immediate, and no address absorbs the scale anyway."""
    if not ctx.policy.shift_pair_masks or width is None or scale == 0:
        return False
    if shift + width >= field_bits or scale + width > min(field_bits, 31):
        return False
    return scale not in ctx.policy.index_scale_shifts or not all(
        isinstance(use, OpOperand) and use.owner.name is I_PtrAdd and use.number == 1
        for use in operation.results[0].uses
    )


# combinespec: combine.shift.scaled-field-mask; also handles c <= scale.
R_SHIFT_SCALED_FIELD_MASK = RewriteRule(
    _fold_shifted_mask_scale, operations=(ops.I_Shl, ops.I_Mul)
)


def _narrow_masked_shift(ctx: GenericRewriteContext, operation: Operation) -> bool:
    """`(x >> c) & (2**n - 1)` of a wide x, with c + n the free narrow width,
    is that narrow shift extended: it leaves positive n bits, so it needs no
    mask. The count must be in range for the new narrow shift.
    LLVM gets there by narrowing the demanded bits; DES's S-box indices
    `(x >> 26) & 63` become one `shrl $26`."""
    block = operation.block
    narrow = ctx.policy.free_narrow_bits
    if operation.name is not ops.I_And or not narrow:
        return False
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, IntegerType) or typ.bits <= narrow:
        return False
    shifted, mask = g.data_inputs(operation)
    shift_operation = _single_use_of(shifted, ops.I_LShr)
    if shift_operation is None:
        shifted, mask = mask, shifted
        shift_operation = _single_use_of(shifted, ops.I_LShr)
    width = _low_mask_bits(mask, typ.bits)
    if shift_operation is None or width is None:
        return False
    source, count = g.data_inputs(shift_operation)
    shift = g.int_constant(count)
    if shift is None or not 0 <= shift < narrow or shift + width != narrow:
        return False
    narrow_type = IntegerType(narrow)
    low = build_value(block, ops.I_Trunc, narrow_type, (source,), CastProperties())
    value = build_value(
        block,
        ops.I_LShr,
        narrow_type,
        (low, build_iconst(function_of(operation), narrow_type, shift)),
        BinOpProperties(),
    )
    replace_pure(
        operation, build_value(block, ops.I_ZExt, typ, (value,), CastProperties())
    )
    invalidate_operation(shift_operation)
    return True


# combinespec: combine.shift.free-width-mask.
R_SHIFT_FREE_WIDTH_MASK = RewriteRule(_narrow_masked_shift, operations=(ops.I_And,))


def _free_width_value(operation: Operation, value: Value, typ: IntegerType) -> Value:
    """Read a low word, reusing an existing word before its zero extension."""
    if g.matches(value, ops.I_ZExt):
        source = g.data_inputs(g.operation(value))[0]
        if g.value_type(source) == typ:
            return source
    return build_value(operation.block, ops.I_Trunc, typ, (value,), CastProperties())


def _narrow_bitwise(ctx: GenericRewriteContext, operation: Operation) -> bool:
    """Use the target's free word width for bitwise integer operations.

    Discarded bits must be known zero or unobserved by every user. Right
    shifts additionally need zero source high bits or a demand that never
    reaches those bits. All shift counts must remain in range. New operations
    drop overflow/exact/disjoint flags.
    """
    bits = ctx.policy.free_narrow_bits
    typ = g.value_type(operation.results[0])
    if not bits or not isinstance(typ, IntegerType) or typ.bits <= bits:
        return False
    first, second = g.data_inputs(operation)
    demanded = demanded_low_bits(operation.results[0])
    shift = operation.name in (ops.I_Shl, ops.I_LShr)
    if shift:
        count = g.int_constant(second)
        if count is None or not 0 <= count < bits:
            return False
        if operation.name is ops.I_LShr and demanded + count > bits:
            source = known_bits(first)
            if source is None or source.count_max_active_bits() > bits:
                return False
    if demanded > bits:
        result = known_bits(operation.results[0])
        if result is None or result.count_max_active_bits() > bits:
            return False
    narrow = IntegerType(bits)
    left = _free_width_value(operation, first, narrow)
    right = left if first is second else _free_width_value(operation, second, narrow)
    if operation.name is ops.I_And and g.int_constant(second) == (1 << bits) - 1:
        value = left
    elif operation.name is ops.I_And and g.int_constant(first) == (1 << bits) - 1:
        value = right
    else:
        name = operation.name
        assert isinstance(name, MIOperationName)
        value = build_value(
            operation.block, name, narrow, (left, right), BinOpProperties()
        )
    replace_pure(
        operation,
        build_value(operation.block, ops.I_ZExt, typ, (value,), CastProperties()),
    )
    # Cast wrappers left unread here must not give the new shifts apparent
    # extra users: the selector folds a one-use pair into a rotate/funnel.
    for operand in dict.fromkeys((first, second)):
        if not operand.uses and g.matches(operand, ops.I_ZExt):
            invalidate_operation(g.operation(operand))
    return True


# combinespec: combine.bitwise.free-width (backend, target-dependent).
# A target opts in via free_narrow_bits.
R_NARROW_BITWISE = RewriteRule(
    _narrow_bitwise, operations=(ops.I_And, ops.I_Or, ops.I_Xor, ops.I_Shl, ops.I_LShr)
)


def _split_multiply(ctx: GenericRewriteContext, operation: Operation) -> bool:
    """A multiplication by f * 2**k or by f * g, with f and g factors the
    target multiplies by cheaply, becomes those multiplications and a shift,
    as in LLVM's x86 combineMul: two LEAs or a LEA and a shift beat `imul`,
    and an address scales away the shift. GEP strides such as 24 for a
    three-pointer struct become `lea (%r,%r,2)` and an index scaled by 8."""
    block = operation.block
    function = function_of(block)
    if operation.name is not ops.I_Mul or not ctx.policy.cheap_factors:
        return False
    value, amount = g.data_inputs(operation)
    factor = g.int_constant(amount)
    if factor is None:
        value, amount = amount, value
        factor = g.int_constant(amount)
    typ = g.value_type(operation.results[0])
    if factor is None or not isinstance(typ, IntegerType) or factor <= 0:
        return False
    split = split_factor(factor & ((1 << typ.bits) - 1), ctx.policy.cheap_factors)
    if split is None or g.int_constant(value) is not None:
        return False
    first, rest = split
    product = build_value(
        block,
        ops.I_Mul,
        typ,
        (value, build_iconst(function, typ, first)),
        BinOpProperties(),
    )
    if rest & (rest - 1) == 0:
        result = build_value(
            block,
            ops.I_Shl,
            typ,
            (product, build_iconst(function, typ, rest.bit_length() - 1)),
            BinOpProperties(),
        )
    else:
        result = build_value(
            block,
            ops.I_Mul,
            typ,
            (product, build_iconst(function, typ, rest)),
            BinOpProperties(),
        )
    replace_pure(operation, result)
    return True


# combinespec: combine.mul.cheap-factor-split.
R_MUL_CHEAP_FACTOR_SPLIT = RewriteRule(_split_multiply, operations=(ops.I_Mul,))


def _combine_constant_adds(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    """`(x + c1) + c2` is `x + (c1 + c2)`, as InstCombine reassociates
    constants: the inner sum then has one reader fewer, often none, and the
    lanes of an unrolled vector index `(i + 3) + 4` stay one add from `i`.
    The flags go. A shared scalar carried update retains its identity."""
    outer = _constant_add(operation.results[0]) if operation.results else None
    if outer is None:
        return False
    inner = _constant_add(outer[0])
    typ = g.value_type(operation.results[0])
    lane = _integer_lanes(typ)
    if inner is None or lane is None or lane.bits > 64:
        return False
    assert isinstance(typ, (IntegerType, VectorType))
    value, constant = inner
    if _splat_int(value) is not None:
        return False
    total = signed_low_bits(constant + outer[1], lane.bits)
    # Keep a materialized next-iteration value: rebuilding an exit's next+c
    # from old+(step+c) keeps old live alongside the update and costs a
    # copy on each backedge. Complete cancellation still removes the add.
    if total and is_tested_carried_add(outer[0]):
        return False
    result = (
        value
        if total == 0
        else build_value(
            operation.block,
            ops.I_Add,
            typ,
            (value, build_splat(function_of(operation), typ, total)),
            BinOpProperties(),
        )
    )
    inner_add = g.operation(outer[0])
    replace_pure(operation, result)
    if not inner_add.results[0].uses:
        invalidate_operation(inner_add)
    return True


R_COMBINE_CONSTANT_ADDS = RewriteRule(_combine_constant_adds, operations=(ops.I_Add,))


def _multiple(value: Value, bits: int, depth: int = 3) -> tuple[Value, int]:
    """`(x, m)` where `value` is `x * m` through shifts and multiplications
    by constants, `(value, 1)` otherwise."""
    if depth and g.matches(value, ops.I_Shl, ops.I_Mul):
        operation = g.operation(value)
        left, right = g.data_inputs(operation)
        constant = g.int_constant(right)
        if constant is None and operation.name is ops.I_Mul:
            left, right = right, left
            constant = g.int_constant(right)
        if constant is not None and g.int_constant(left) is None:
            constant &= (1 << bits) - 1
            if operation.name is ops.I_Mul:
                factor = constant
            elif constant < bits:
                factor = 1 << constant
            else:
                return value, 1
            base, multiple = _multiple(left, bits, depth - 1)
            return base, multiple * factor
    return value, 1


def _combine_repeated_adds(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    """`(y + m*s) + n*s` is `y + (m+n)*s`, and the same of subtractions,
    where nothing else reads the inner sum: the steps of an unrolled loop
    that strength reduction left behind once every reader but the next step
    took `y + k*s` from a multiple of its own. One addition instead of a
    chain, and the multiple leaves a loop that does not change `s`. The
    flags go."""
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, IntegerType) or typ.bits > 64:
        return False
    name = operation.name
    assert isinstance(name, MIOperationName)
    left, right = g.data_inputs(operation)
    sides = ((left, right),) if name is ops.I_Sub else ((left, right), (right, left))
    for inner_value, step in sides:
        if not g.matches(inner_value, name) or g.int_constant(step) is not None:
            continue
        inner = g.operation(inner_value)
        if inner.block is not operation.block or len(inner_value.uses) != 1:
            continue
        base, multiple = _multiple(step, typ.bits)
        first, second = g.data_inputs(inner)
        terms = (
            ((first, second),)
            if name is ops.I_Sub
            else ((first, second), (second, first))
        )
        for rest, term in terms:
            term_base, term_multiple = _multiple(term, typ.bits)
            if term_base is not base:
                continue
            total = (multiple + term_multiple) & ((1 << typ.bits) - 1)
            block = operation.block
            if total == 0:
                result = rest
            else:
                if total == 1:
                    scaled = base
                elif total & (total - 1) == 0:
                    scaled = build_value(
                        block,
                        ops.I_Shl,
                        typ,
                        (
                            base,
                            build_iconst(
                                function_of(block), typ, total.bit_length() - 1
                            ),
                        ),
                        BinOpProperties(),
                    )
                else:
                    scaled = build_value(
                        block,
                        ops.I_Mul,
                        typ,
                        (
                            base,
                            build_iconst(
                                function_of(block),
                                typ,
                                signed_low_bits(total, typ.bits),
                            ),
                        ),
                        BinOpProperties(),
                    )
                result = build_value(
                    block, name, typ, (rest, scaled), BinOpProperties()
                )
            replace_pure(operation, result)
            invalidate_operation(inner)
            for unread in (step, term):
                if (
                    not unread.uses
                    and isinstance(unread.owner, Operation)
                    and unread.owner.name in (ops.I_Shl, ops.I_Mul)
                ):
                    invalidate_operation(unread.owner)
            return True
    return False


R_COMBINE_REPEATED_ADDS = RewriteRule(
    _combine_repeated_adds, operations=(ops.I_Add, ops.I_Sub)
)


def _integer_lanes(typ: object) -> IntegerType | None:
    """The type of an integer, or of an integer vector's lanes."""
    if isinstance(typ, VectorType):
        typ = typ.element_type
    return typ if isinstance(typ, IntegerType) else None


def _splat_int(value: Value) -> int | None:
    """An integer constant, or the one integer in every lane of a constant
    vector."""
    constant = g.int_constant(value)
    if constant is not None:
        return constant
    payload = g.payload(value) if g.matches(value, ops.I_Constant) else None
    if isinstance(payload, ConstantVector):
        lanes = {
            c.value if isinstance(c, ConstantInt) else None for c in payload.operands
        }
        if len(lanes) == 1 and None not in lanes:
            return lanes.pop()
    return None


def _distribute_multiply(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    """`(x + c1) * c2` is `x * c2 + c1 * c2`, as LLVM's DAG combiner folds
    it (`isMulAddWithConstProfitable()`): the constant goes into an address
    displacement or a LEA, and the lanes of an unrolled vector index,
    `x`, `x + 1`, ... times a stride, share one multiplication. Only where
    the add has no other reader, so that it goes away, and where the
    product fits a signed 32-bit immediate. Vectors of a constant in every
    lane distribute alike: a gather's index `(v + 4) * 16000` becomes the
    index `v * 16000` that another gather shares, and a displacement.
    Wrapping arithmetic makes the identity exact; the flags go."""
    if operation.name is not ops.I_Mul:
        return False
    typ = g.value_type(operation.results[0])
    lane = _integer_lanes(typ)
    if lane is None or lane.bits > 64:
        return False
    assert isinstance(typ, (IntegerType, VectorType))
    sum_value, amount = g.data_inputs(operation)
    factor = _splat_int(amount)
    if factor is None:
        sum_value, amount = amount, sum_value
        factor = _splat_int(amount)
    add = _single_use_of(sum_value, ops.I_Add)
    if factor is None or add is None:
        return False
    value, addend = g.data_inputs(add)
    constant = _splat_int(addend)
    if constant is None:
        value, addend = addend, value
        constant = _splat_int(addend)
    if constant is None or _splat_int(value) is not None:
        return False
    product = signed_low_bits(constant * factor, lane.bits)
    if not -(1 << 31) <= product < 1 << 31:
        return False
    scaled = build_value(
        operation.block,
        ops.I_Mul,
        typ,
        (
            value,
            build_splat(
                function_of(operation), typ, signed_low_bits(factor, lane.bits)
            ),
        ),
        BinOpProperties(),
    )
    result = build_value(
        operation.block,
        ops.I_Add,
        typ,
        (scaled, build_splat(function_of(operation), typ, product)),
        BinOpProperties(),
    )
    replace_pure(operation, result)
    invalidate_operation(add)
    return True


R_DISTRIBUTE_MULTIPLY = RewriteRule(_distribute_multiply, operations=(ops.I_Mul,))


# Two comparisons of values with the same constant, joined by `and` or `or`,
# as one comparison of the values joined bitwise (DAGCombiner's
# foldLogicOfSetCCs): (whether `and`, predicate, constant) -> the join.
_LOGIC_OF_COMPARISONS: dict[tuple[bool, Predicate, int], MIOperationName] = {
    (True, Predicate.EQ, 0): ops.I_Or,  # every bit of both clear
    (False, Predicate.NE, 0): ops.I_Or,  # some bit of either set
    (True, Predicate.SGT, -1): ops.I_Or,  # both signs clear
    (False, Predicate.SLT, 0): ops.I_Or,  # either sign set
    (True, Predicate.EQ, -1): ops.I_And,  # every bit of both set
    (False, Predicate.NE, -1): ops.I_And,  # some bit of either clear
    (True, Predicate.SLT, 0): ops.I_And,  # both signs set
    (False, Predicate.SGT, -1): ops.I_And,  # either sign clear
}

_SWAPPED_PREDICATES = {
    Predicate.EQ: Predicate.EQ,
    Predicate.NE: Predicate.NE,
    Predicate.SLT: Predicate.SGT,
    Predicate.SGT: Predicate.SLT,
}


def _constant_or_null(value: Value) -> int | None:
    if isinstance(g.payload(value), ConstantPointerNull):
        return 0
    return g.int_constant(value)


def _compared_with_constant(value: Value) -> tuple[Value, Predicate, int] | None:
    """The value, predicate and constant of an `icmp` that only `value`'s one
    user reads, with the constant second."""
    if not g.matches(value, ops.I_ICmp) or len(value.uses) != 1:
        return None
    first, second = g.data_inputs(g.operation(value))
    predicate = g.operation(value).props(CompareProperties).pred
    constant = _constant_or_null(second)
    if constant is None:
        constant = _constant_or_null(first)
        predicate = _SWAPPED_PREDICATES.get(predicate)
        first = second
    if constant is None or predicate is None:
        return None
    return first, predicate, constant


def _common_mask(x: Value, y: Value) -> tuple[Operation, Operation, Value] | None:
    """The two `and`s defining `x` and `y`, when nothing else reads them, and
    the operand they share."""
    first = _single_use_of(x, ops.I_And)
    second = _single_use_of(y, ops.I_And)
    if first is None or second is None:
        return None
    for mask in g.data_inputs(first):
        if mask in g.data_inputs(second):
            return first, second, mask
    return None


def _other_input(operation: Operation, value: Value) -> Value:
    """The data input of the two-input `operation` that is not `value`."""
    first, second = g.data_inputs(operation)
    return second if first is value else first


def _logic_of_comparisons(operation: Operation) -> tuple[bool, Value, Value] | None:
    """Whether `operation` is an `and` (or else an `or`) of two `i1` values,
    and the two: bitwise, or as the `select` that keeps the second from
    deciding when the first does."""
    if operation.name not in (ops.I_And, ops.I_Or, ops.I_Select) or (
        g.value_type(operation.results[0]) != typ_i1
    ):
        return None
    if operation.name is not ops.I_Select:
        first, second = g.data_inputs(operation)
        return operation.name is ops.I_And, first, second
    condition, if_true, if_false = g.data_inputs(operation)
    if g.int_constant(if_true) == 1:
        return False, condition, if_false
    if g.int_constant(if_false) == 0:
        return True, condition, if_true
    return None


def _merge_comparisons(ctx: GenericRewriteContext, operation: Operation) -> bool:
    """`x != 0 || y != 0` is `(x | y) != 0`, `x == 0 && y == 0` is
    `(x | y) == 0`, and likewise for the signs and for -1
    (`_LOGIC_OF_COMPARISONS`): one `or` and one test where each comparison
    would otherwise set a flag of its own. Two `and`s with one mask join
    before it: `(x & m) | (y & m)` is `(x | y) & m`. A `select` that is a
    logical `and` or `or` becomes bitwise with its second value frozen,
    which the select kept from mattering when the first decided. Pointers
    compare with null as integers."""
    block = operation.block
    logic = _logic_of_comparisons(operation)
    if logic is None:
        return False
    is_and, first, second = logic
    left = _compared_with_constant(first)
    right = _compared_with_constant(second)
    if left is None or right is None:
        return False
    x, predicate, constant = left
    y, other_predicate, other_constant = right
    typ = g.value_type(x)
    if (
        other_predicate is not predicate
        or other_constant != constant
        or g.value_type(y) != typ
    ):
        return False
    join = _LOGIC_OF_COMPARISONS.get((is_and, predicate, constant))
    if join is None:
        return False
    if isinstance(typ, PointerType):
        if predicate not in (Predicate.EQ, Predicate.NE):
            return False
        typ = IntegerType(ctx.layout.pointer_size_bits(typ.address_space_id))
        x = build_value(block, ops.I_PtrToInt, typ, (x,), CastProperties())
        y = build_value(block, ops.I_PtrToInt, typ, (y,), CastProperties())
    elif not isinstance(typ, IntegerType) or typ.bits > 64:
        return False
    masked = _common_mask(x, y)
    if masked is not None:
        x = _other_input(masked[0], masked[2])
        y = _other_input(masked[1], masked[2])
    if operation.name is ops.I_Select:
        # The select kept a poison `y` from mattering when the first
        # comparison decided; the join reads it always (doc/isel.md, "Poison
        # in generic MIR").
        y = build_value(block, ops.I_Freeze, typ, (y,), MIOperationProperties())
    joined = build_value(block, join, typ, (x, y), BinOpProperties())
    if masked is not None:
        joined = build_value(
            block, ops.I_And, typ, (joined, masked[2]), BinOpProperties()
        )
    compared = build_value(
        block,
        ops.I_ICmp,
        typ_i1,
        (joined, build_iconst(function_of(operation), typ, constant)),
        CompareProperties(pred=predicate),
    )
    replace_pure(operation, compared)
    for value in (first, second):
        invalidate_operation(g.operation(value))
    if masked is not None:
        invalidate_operation(masked[0])
        invalidate_operation(masked[1])
    return True


# combinespec: combine.icmp.merge-bit-tests (backend, target-dependent: a target
# opts in by listing this rule; GENERIC_RULES is the default set).
R_ICMP_MERGE_BIT_TESTS = RewriteRule(
    _merge_comparisons, operations=(ops.I_And, ops.I_Or, ops.I_Select)
)


_CALLS = (ops.I_Call, ops.I_Invoke, ops.I_BuiltinCall, ops.I_InlineAsmCall)


def _calls_waited_for(root: Operation, limit: int = 256) -> set[Operation] | None:
    """The calls of its block that `root` waits for: those it reads a result
    or a state of, directly or through other operations of the block. None
    if that takes a walk over more than `limit` operations."""
    calls: set[Operation] = set()
    seen = {root}
    work = [root]
    while work:
        operation = work.pop()
        for operand in operation.operands:
            definition = operand.value.owner
            if (
                not isinstance(definition, Operation)
                or definition.block is not root.block
                or definition in seen
            ):
                continue
            if len(seen) >= limit:
                return None
            seen.add(definition)
            work.append(definition)
            if definition.name in _CALLS:
                calls.add(definition)
    return calls


def _equality_difference(
    block: Block, a: Value, b: Value, typ: IntegerType
) -> tuple[Value, Value | None]:
    """A word that is zero exactly where `a == b`: `a ^ b`, or `x & ~m`
    where the equality is a subset test `(x & m) == x`, which `andn`
    selects as one instruction, with x's load folded (LLVM's InstCombine
    makes `(x & m) ^ x` the same `x & ~m`). Without BMI, `~m` is one `not`
    that tests of the same mask share. Also returns the subset test's AND,
    which the caller removes once the comparison is gone and nothing else
    reads it: a load of x then folds into `andn`."""
    for masked, subset in ((a, b), (b, a)):
        # An AND that stays for other users, or a constant x that `andn`
        # would need in a register, keeps the XOR: one instruction then.
        if (
            not g.matches(masked, ops.I_And)
            or len(masked.uses) != 1
            or g.matches(subset, ops.I_IConst)
        ):
            continue
        first, second = g.data_inputs(g.operation(masked))
        mask = second if first is subset else first if second is subset else None
        if mask is None:
            continue
        ones = build_iconst(function_of(g.operation(masked)), typ, -1)
        inverted = build_value(block, ops.I_Xor, typ, (mask, ones), BinOpProperties())
        difference = build_value(
            block, ops.I_And, typ, (subset, inverted), BinOpProperties()
        )
        return difference, masked
    return build_value(block, ops.I_Xor, typ, (a, b), BinOpProperties()), None


def _equality_conjunction(ctx: GenericRewriteContext, operation: Operation) -> bool:
    """Join a zero test and an equality as a single zero test of XOR/OR.

    This is a target choice: it replaces two separately materialized booleans
    with word operations, allowing the zero-test consumer to use their flags.
    """
    block = operation.block
    logic = _logic_of_comparisons(operation)
    if logic is None or not logic[0]:
        return False
    _, first, second = logic
    if any(
        not g.matches(value, ops.I_ICmp)
        or len(value.uses) != 1
        or g.operation(value).props(CompareProperties).pred is not Predicate.EQ
        for value in (first, second)
    ):
        return False
    # Keep this a local condition rewrite, not a word-residency change across
    # blocks or calls: a comparison ready in front of a call the other one
    # waits for would have its operands carried across instead of its bit.
    if any(g.operation(value).block is not block for value in (first, second)):
        return False
    waited = [_calls_waited_for(g.operation(value)) for value in (first, second)]
    if waited[0] is None or waited[0] != waited[1]:
        return False
    for zero_test, equality in ((first, second), (second, first)):
        zero = _compared_with_constant(zero_test)
        if zero is None or zero[2] != 0:
            continue
        tested = zero[0]
        typ = g.value_type(tested)
        if not isinstance(typ, IntegerType) or typ.bits not in (32, 64):
            continue
        a, b = g.data_inputs(g.operation(equality))
        compared_type = g.value_type(a)
        if isinstance(compared_type, PointerType):
            space = compared_type.address_space_id
            if (
                space in ctx.layout.non_integral_address_spaces
                or ctx.layout.pointer_size_bits(space) != typ.bits
            ):
                continue
            a = build_value(block, ops.I_PtrToInt, typ, (a,), CastProperties())
            b = build_value(block, ops.I_PtrToInt, typ, (b,), CastProperties())
        elif compared_type != typ:
            continue
        difference, masked = _equality_difference(block, a, b, typ)
        if operation.name is ops.I_Select:
            # The second comparison is ignored when the first is false.
            # Freeze only that term before making its evaluation unconditional.
            if equality is second:
                difference = build_value(
                    block, ops.I_Freeze, typ, (difference,), MIOperationProperties()
                )
            else:
                tested = build_value(
                    block, ops.I_Freeze, typ, (tested,), MIOperationProperties()
                )
        combined = build_value(
            block, ops.I_Or, typ, (difference, tested), BinOpProperties()
        )
        result = build_value(
            block,
            ops.I_ICmp,
            typ_i1,
            (combined, build_iconst(function_of(operation), typ, 0)),
            CompareProperties(pred=Predicate.EQ),
        )
        replace_pure(operation, result)
        invalidate_operation(g.operation(first))
        invalidate_operation(g.operation(second))
        if masked is not None and not masked.uses:
            invalidate_operation(g.operation(masked))
        return True
    return False


# Target-dependent: XOR/OR is profitable when a zero-test consumer uses flags.
R_EQUALITY_CONJUNCTION = RewriteRule(
    _equality_conjunction, operations=(ops.I_And, ops.I_Select)
)


def _fold_constant_select(ctx: GenericRewriteContext, operation: Operation) -> bool:
    return fold_constant_select(operation, ctx.policy.cheap_factors)


R_FOLD_CONSTANT_SELECT = RewriteRule(_fold_constant_select, operations=(ops.I_Select,))


def _narrow_demanded_multiply(
    _ctx: GenericRewriteContext, operation: Operation
) -> bool:
    """A multiplication by a constant whose product is read only in its low
    n bits multiplies by the constant's n-bit signed value where that is
    smaller: `trunc(x * 255) to i8` is `trunc(x * -1)`, as LLVM's
    SimplifyDemandedBits shrinks constants; by 1 it is `x`, by 0 zero. The
    wrap flags go: they spoke
    of the product above those bits. So do the poison flags of the users
    the demand passes through, `trunc nuw` of the remainder `x - q * 255`
    among them: the product changes above the bits they pass on
    (combinespec: combine.demanded-bits.low-operands for the constant,
    combine.demanded-bits.trunc, .add and .sub for the users)."""
    if operation.name is not ops.I_Mul:
        return False
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, IntegerType) or typ.bits > 64:
        return False
    value, amount = g.data_inputs(operation)
    constant = g.int_constant(amount)
    if constant is None:
        value, amount = amount, value
        constant = g.int_constant(amount)
    if constant is None:
        return False
    flagged: list[Operation] = []
    demanded = demanded_low_bits(operation.results[0], flagged=flagged)
    if demanded == 0 or demanded >= typ.bits:
        return False
    narrow = signed_low_bits(constant, demanded)
    if abs(narrow) >= abs(signed_low_bits(constant, typ.bits)):
        return False
    drop_poison_flags(flagged)
    if narrow == 1:
        product = value
    elif narrow == 0:
        product = build_iconst(function_of(operation), typ, 0)
    else:
        product = build_value(
            operation.block,
            ops.I_Mul,
            typ,
            (value, build_iconst(function_of(operation), typ, narrow)),
            BinOpProperties(),
        )
    replace_pure(operation, product)
    return True


R_NARROW_DEMANDED_MULTIPLY = RewriteRule(
    _narrow_demanded_multiply, operations=(ops.I_Mul,)
)


def _narrow_demanded_splat(ctx: GenericRewriteContext, operation: Operation) -> bool:
    """Use an all-ones splat where no reader observes a difference."""
    result = operation.results[0]
    typ = g.value_type(result)
    if (
        not isinstance(typ, VectorType)
        or typ.scalable
        or not isinstance(typ.element_type, IntegerType)
        or typ.element_type.bits not in (8, 16, 32, 64)
    ):
        return False
    width = typ.element_type.bits
    full = (1 << width) - 1
    inputs = g.data_inputs(operation)
    for index, operand in enumerate(inputs):
        literal = _splat_int(operand)
        if literal is None or literal & full in (0, full):
            continue
        other = inputs[1 - index]
        if _splat_int(other) is not None:
            return False
        name = operation.name
        if name not in (ops.I_And, ops.I_Or) and len(operand.uses) != 1:
            return False
        flagged = [operation]
        demanded = demanded_lane_bits(result, flagged)
        if name in (ops.I_Add, ops.I_Sub, ops.I_Mul):
            # Carries, borrows and partial products include the low bits
            # below any demanded result bit.
            demanded = (1 << demanded.bit_length()) - 1
        if not demanded or literal & demanded != demanded:
            return False
        drop_poison_flags(flagged)
        if name is ops.I_And:
            replace_pure(operation, other)
        else:
            ones = build_splat(ctx.function, typ, -1)
            if name is ops.I_Or:
                replace_pure(operation, ones)
            else:
                operation.operands[index].set(ones)
        return True
    return False


R_NARROW_DEMANDED_SPLAT = RewriteRule(
    _narrow_demanded_splat,
    operations=(ops.I_Add, ops.I_Sub, ops.I_Mul, ops.I_And, ops.I_Or, ops.I_Xor),
)


def _reads_no_other_state(operation: Operation, states: tuple[Value, ...]) -> bool:
    """Whether `operation` is ordered behind nothing but `states`: what
    reads those can then read its results as well, wherever it stands."""
    return all(
        operand.value in states
        for operand in operation.operands
        if isinstance(operand.value.type, StateType)
    )


def _narrow_demanded_remainder(
    _ctx: GenericRewriteContext, operation: Operation
) -> bool:
    """A remainder by a constant `c` read only in its low n bits, where c's
    n-bit signed value is smaller, is `x - (x / c) * c`: the multiplication
    then narrows as above, and `x % 255` read as a byte is `x + x / 255`,
    as LLVM's DAG expands the remainder and shrinks the factor. The poison
    flags of the users the demand passes through go, `trunc nuw` of the
    remainder among them, here rather than in instruction selection. A
    multiple of 2**n leaves the dividend itself. The dividend is read
    twice, so it is frozen unless known defined, by a freeze already there
    if there is one. The
    quotient keeps the full width and the original divisor; only the
    multiplication and subtraction narrow. The division by a constant is
    left to the target. Otherwise the remainder stays as it is. A target
    opts in: x86 and AArch64, whose selections divide by a constant with
    a magic number either way."""
    if operation.name not in (ops.I_URem, ops.I_SRem):
        return False
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, IntegerType) or typ.bits > 64:
        return False
    value, amount = g.data_inputs(operation)
    constant = g.int_constant(amount)
    if constant is None:
        return False
    signed = operation.name is ops.I_SRem
    divisor = (
        signed_low_bits(constant, typ.bits)
        if signed
        else constant & ((1 << typ.bits) - 1)
    )
    if divisor in (0, 1, -1):
        return False
    flagged: list[Operation] = []
    demanded = demanded_low_bits(operation.results[0], flagged=flagged)
    if demanded == 0 or demanded >= typ.bits:
        return False
    low = signed_low_bits(divisor, demanded)
    if abs(low) >= abs(divisor):
        return False
    drop_poison_flags(flagged)
    if low == 0:
        # A multiple of 2**n: the remainder agrees with the dividend in the
        # low n bits, and no division is needed.
        replace_pure(operation, value)
        return True
    division = ops.I_SDiv if signed else ops.I_UDiv
    # A division by this constant cannot trap and is ordered behind nothing,
    # also where the remainder still has the state of an unknown divisor.
    unordered = arbitrary_state(function_of(operation))
    states = (
        unordered,
        *(
            operand.value
            for operand in operation.operands
            if isinstance(operand.value.type, StateType)
        ),
    )
    quotient = None
    if g.known_defined(value):
        # An existing quotient of the same division serves, unless `exact`:
        # that one may be poison where the remainder is defined.
        quotient = next(
            (
                use.owner.results[0]
                for use in value.uses
                if isinstance(use, OpOperand)
                and use.owner.name is division
                and use.owner.block is operation.block
                and use.number == 0
                and not use.owner.props(ops.BinOpProperties).flags
                and g.int_constant(g.data_inputs(use.owner)[1]) == constant
                and _reads_no_other_state(use.owner, states)
            ),
            None,
        )
    else:
        # The division and the subtraction read `value` both: an undef one
        # could be two values, so they read one freeze of it, an existing
        # one where there is. x86 selects the freeze to nothing.
        value = next(
            (
                use.owner.results[0]
                for use in value.uses
                if isinstance(use, OpOperand)
                and use.owner.name is ops.I_Freeze
                and use.owner.block is operation.block
            ),
            None,
        ) or build_value(
            operation.block, ops.I_Freeze, typ, (value,), MIOperationProperties()
        )
    if quotient is None:
        quotient = build_value(
            operation.block,
            division,
            typ,
            (value, amount, unordered),
            BinOpProperties(),
        )
    product = build_value(
        operation.block, ops.I_Mul, typ, (quotient, amount), BinOpProperties()
    )
    replace_pure(
        operation,
        build_value(
            operation.block, ops.I_Sub, typ, (value, product), BinOpProperties()
        ),
    )
    return True


# combinespec: combine.rem.demanded-low-bits (backend, target-dependent). A target opts
# in by registering it, as x86 and AArch64 do.
R_NARROW_DEMANDED_REMAINDER = RewriteRule(
    _narrow_demanded_remainder, operations=(ops.I_URem, ops.I_SRem)
)


def _negation_operand(value: Value) -> Value | None:
    """`x` if `value` is `0 - x` that nothing else reads."""
    if not g.matches(value, ops.I_Sub) or len(value.uses) != 1:
        return None
    zero, negated = g.data_inputs(g.operation(value))
    return negated if g.int_constant(zero) == 0 else None


def _fold_negation(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    """`x * -1` is `0 - x` and `x * -2**k` is `0 - (x << k)`; `a - (0 - b)`
    is `a + b` and `a + (0 - b)` is `a - b`, as DAGCombiner folds them."""
    if operation.name not in (ops.I_Mul, ops.I_Sub, ops.I_Add):
        return False
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, IntegerType):
        return False
    lhs, rhs = g.data_inputs(operation)
    if operation.name is ops.I_Mul:
        if g.int_constant(lhs) is not None:
            lhs, rhs = rhs, lhs
        factor = g.int_constant(rhs)
        if factor is None or typ.bits > 64:
            return False
        magnitude = -signed_low_bits(factor, typ.bits)
        if magnitude <= 0 or magnitude & (magnitude - 1):
            return False
        if magnitude > 1:
            amount = build_iconst(
                function_of(operation), typ, magnitude.bit_length() - 1
            )
            lhs = build_value(
                operation.block, ops.I_Shl, typ, (lhs, amount), BinOpProperties()
            )
        zero = build_iconst(function_of(operation), typ, 0)
        negation = build_value(
            operation.block, ops.I_Sub, typ, (zero, lhs), BinOpProperties()
        )
        replace_pure(operation, negation)
        return True
    if operation.name is ops.I_Add and _negation_operand(rhs) is None:
        lhs, rhs = rhs, lhs
    negated = _negation_operand(rhs)
    if negated is None:
        return False
    name = ops.I_Add if operation.name is ops.I_Sub else ops.I_Sub
    replace_pure(
        operation,
        build_value(operation.block, name, typ, (lhs, negated), BinOpProperties()),
    )
    if not rhs.uses:
        invalidate_operation(g.operation(rhs))
    return True


R_FOLD_NEGATION = RewriteRule(
    _fold_negation, operations=(ops.I_Mul, ops.I_Sub, ops.I_Add)
)


def _complement_subtraction(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    """`-1 - x` is `x ^ -1`, as DAGCombiner's visitSUB and InstCombine's
    visitSub canonicalize it: the complement that selection and the folds of
    a NOT recognize, such as x86's `not`, instead of a subtraction from a
    materialized -1. At every integer width and in integer vectors; all ones
    is width-aware, `true` (1) for `i1`. The constant moves over as it is,
    so the type and a carrier stay; wrap flags go, as a complement cannot
    wrap."""
    if operation.name is not ops.I_Sub:
        return False
    typ = g.value_type(operation.results[0])
    element = typ.element_type if isinstance(typ, VectorType) else typ
    if not isinstance(element, IntegerType):
        return False
    ones, value = g.data_inputs(operation)
    constant = constant_value(ones)
    if constant is None or not is_all_ones(constant):
        return False
    replace_pure(
        operation,
        build_value(operation.block, ops.I_Xor, typ, (value, ones), BinOpProperties()),
    )
    return True


R_COMPLEMENT_SUBTRACTION = RewriteRule(_complement_subtraction, operations=(ops.I_Sub,))


def _masked_low_bits(value: Value) -> tuple[Value, int] | None:
    """`x` and the constant `m` where `value` is `x & m`, or `zext ((trunc
    x) & m)` back to the width of `x`, which is the same with `m` within the
    narrow width: narrowing makes it of a wide mask."""
    extension = g.defining_op(value) if g.matches(value, ops.I_ZExt) else None
    if extension is not None:
        value = extension.operands[0].value
    if not g.matches(value, ops.I_And):
        return None
    source, mask = g.data_inputs(g.operation(value))
    constant = g.int_constant(mask)
    if constant is None:
        return None
    mask_type = g.value_type(value)
    assert isinstance(mask_type, IntegerType)
    constant &= (1 << mask_type.bits) - 1
    if extension is not None:
        if not g.matches(source, ops.I_Trunc):
            return None
        source = g.operation(source).operands[0].value
        if g.value_type(source) != g.value_type(extension.results[0]):
            return None
    return source, constant


def _masked_subtraction(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    """`x - (x & m)` is `x & ~m` for a constant `m` (combine.sub.mask, as
    InstCombine's visitSub and DAGCombiner's visitSUB fold it): one `and`
    where there were a copy, an `and` and a `sub`. A mask narrowed to a
    free width, `zext ((trunc x) & m)`, counts as `x & m`."""
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, IntegerType):
        return False
    value, masked = g.data_inputs(operation)
    match = _masked_low_bits(masked)
    if match is None or match[0] is not value:
        return False
    keep = ~match[1] & ((1 << typ.bits) - 1)
    replace_pure(
        operation,
        build_value(
            operation.block,
            ops.I_And,
            typ,
            (value, build_iconst(function_of(operation), typ, _signed(keep, typ.bits))),
            BinOpProperties(),
        ),
    )
    return True


R_MASKED_SUBTRACTION = RewriteRule(_masked_subtraction, operations=(ops.I_Sub,))


def _address_base(pointer: Value) -> Value:
    """The pointer a chain of pointer additions and GEPs starts from."""
    while g.matches(pointer, I_PtrAdd, ops.I_GetElementPtr):
        pointer = g.data_inputs(g.operation(pointer))[0]
    return pointer


def _aligned_pointer(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    """`p + (0 - (ptrtoint p & m))`, a pointer rounded down to a multiple of
    `~m + 1` as jemalloc finds the page of an address, is `inttoptr
    (ptrtoint p & ~m)`: LLVM's DAGCombiner folds it once the pointer is an
    integer, InstCombine would need `llvm.ptrmask` to keep the provenance
    (combine.ptradd.aligned-base). The integer form loses what memory
    queries know of the pointer, so only a pointer whose object they cannot
    name anyway is rewritten (`underlying_object()`): a loaded pointer, not
    an alloca, global or argument."""
    pointer, offset = g.data_inputs(operation)
    typ = g.value_type(pointer)
    if not isinstance(typ, PointerType) or not g.matches(offset, ops.I_Sub):
        return False
    zero, masked = g.data_inputs(g.operation(offset))
    if g.int_constant(zero) != 0:
        return False
    match = _masked_low_bits(masked)
    if match is None or not g.matches(match[0], ops.I_PtrToInt):
        return False
    integer = match[0]
    if g.operation(integer).operands[0].value is not pointer:
        return False
    integer_type = g.value_type(integer)
    assert isinstance(integer_type, IntegerType)
    if g.value_type(offset) != integer_type:
        return False
    if underlying_object(_address_base(pointer)) is not None:
        return False
    keep = ~match[1] & ((1 << integer_type.bits) - 1)
    block = operation.block
    aligned = build_value(
        block,
        ops.I_And,
        integer_type,
        (
            integer,
            build_iconst(
                function_of(operation), integer_type, _signed(keep, integer_type.bits)
            ),
        ),
        BinOpProperties(),
    )
    replace_pure(
        operation,
        build_value(block, ops.I_IntToPtr, typ, (aligned,), CastProperties()),
    )
    return True


R_ALIGNED_POINTER = RewriteRule(_aligned_pointer, operations=(I_PtrAdd,))


def _sign_extend_in_register(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    """`ashr (shl x, c), c` keeps the low bits of `x` and extends their sign.
    Where those are 8, 16 or 32 bits, it is `sext (trunc x)`, the
    sign_extend_inreg DAGCombiner makes: one `movsx` for `shl` and `sar`, and
    one that reads a load from memory (`movsbl (mem)`, _narrow_loaded_bits())."""
    if operation.name is not ops.I_AShr:
        return False
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, IntegerType) or typ.bits not in (16, 32, 64):
        return False
    shifted, amount = g.data_inputs(operation)
    count = g.int_constant(amount)
    if count is None or not g.matches(shifted, ops.I_Shl):
        return False
    shift = g.operation(shifted)
    source, inner_amount = g.data_inputs(shift)
    bits = typ.bits - count
    if g.int_constant(inner_amount) != count or bits not in (8, 16, 32):
        return False
    narrow = build_value(
        operation.block, ops.I_Trunc, IntegerType(bits), (source,), CastProperties()
    )
    replace_pure(
        operation,
        build_value(operation.block, ops.I_SExt, typ, (narrow,), CastProperties()),
    )
    if not shifted.uses:
        invalidate_operation(shift)
    return True


R_SIGN_EXTEND_IN_REGISTER = RewriteRule(
    _sign_extend_in_register, operations=(ops.I_AShr,)
)


def _narrow_loaded_bits(ctx: GenericRewriteContext, operation: Operation) -> bool:
    """Read only the low bytes when every data user masks or truncates them.

    Keep the access at its original state position. Do not follow arithmetic:
    changing its high input bits could introduce poison through wrap flags.
    """
    if (
        operation.name is not ops.I_Load
        or not ctx.layout.little_endian
        or operation.props(MemoryAccessProperties).volatile
        or operation.props(MemoryAccessProperties).ordering is not None
    ):
        return False
    loaded = operation.results[0]
    typ = g.value_type(loaded)
    if not isinstance(typ, IntegerType) or typ.bits not in (16, 32, 64):
        return False
    if not loaded.uses or any(
        not isinstance(use, OpOperand) or use.owner.name not in (ops.I_And, ops.I_Trunc)
        for use in loaded.uses
    ):
        return False
    flagged: list[Operation] = []
    demanded = demanded_low_bits(loaded, depth=1, flagged=flagged)
    bits = next((n for n in (8, 16, 32) if demanded <= n < typ.bits), None)
    if bits is None or demanded == 0:
        return False
    # Restoring the original type with zext changes the high bits. A signed
    # truncation of an originally negative, representable value must not
    # become poison just because the restored value is now positive.
    # Dropping the truncation's wrap promises is a valid refinement.
    drop_poison_flags(flagged)
    load_low_bits(operation, bits)
    return True


R_NARROW_LOADED_BITS = RewriteRule(_narrow_loaded_bits, operations=(ops.I_Load,))


def _narrow_merged_load(ctx: GenericRewriteContext, operation: Operation) -> bool:
    """A load read only in its low bytes through block arguments, selects
    and freezes (isel/merged_loads.py)."""
    return (
        operation.name is ops.I_Load
        and ctx.layout.little_endian
        and narrow_merged_load(operation, ctx.function.exit())
    )


R_NARROW_MERGED_LOAD = RewriteRule(_narrow_merged_load, operations=(ops.I_Load,))


def _narrow_shifted_load(ctx: GenericRewriteContext, operation: Operation) -> bool:
    """Load just the bytes a right shift of a load by whole bytes brings
    down, where its users read no more of them: `trunc (lshr (load i16 p),
    8)` loads the byte at p+1 (LLVM's `reduceLoadWidth()` of a shift).

    The load must have no other user, and stays at its state position. A
    high-byte read of the loaded register would need one of four registers
    instead (doc/x86_isel.md, "High-byte registers").
    """
    if operation.name is not ops.I_LShr or not ctx.layout.little_endian:
        return False
    shifted, amount = g.data_inputs(operation)
    count = g.int_constant(amount)
    load = shifted.owner
    if (
        count is None
        or count % 8
        or not isinstance(load, Operation)
        or load.name is not ops.I_Load
        or len(shifted.uses) != 1
        or load.props(MemoryAccessProperties).volatile
        or load.props(MemoryAccessProperties).ordering is not None
    ):
        return False
    typ = g.value_type(shifted)
    if not isinstance(typ, IntegerType) or not 0 < count < typ.bits:
        return False
    # Above the bytes the shift brings down are zeros, which a zero
    # extension of the narrow load gives as well.
    demanded = min(demanded_low_bits(operation.results[0]), typ.bits - count)
    bits = next(
        (n for n in (8, 16, 32) if demanded <= n and count + n <= typ.bits), None
    )
    if bits is None or demanded == 0:
        return False
    (address,) = g.data_inputs(load)
    pointer = g.value_type(address)
    assert isinstance(pointer, PointerType)
    index = IntegerType(ctx.layout.index_size_bits(pointer.address_space_id))
    offset = build_iconst(function_of(load), index, count // 8)
    moved = build_value(
        load.block, I_PtrAdd, pointer, (address, offset), MIOperationProperties()
    )
    align = load.props(MemoryAccessProperties).align or 1
    value, state = build_values(
        load.block,
        ops.I_Load,
        (LLVMValueType(IntegerType(bits)), type_state),
        (
            moved if operand.value is address else operand.value
            for operand in load.operands
        ),
        # The largest power of two dividing both.
        ops.LoadProperties(align=min(align, (count // 8) & -(count // 8))),
    )
    replace_uses_with(load.results[1], state)
    replace_pure(
        operation,
        build_value(operation.block, ops.I_ZExt, typ, (value,), CastProperties()),
    )
    invalidate_operation(load)
    return True


R_NARROW_SHIFTED_LOAD = RewriteRule(_narrow_shifted_load, operations=(ops.I_LShr,))


def _fold_masked_extension(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    """A low mask covering all bits of a zero-extended value is redundant."""
    if operation.name is not ops.I_And:
        return False
    source, mask = g.data_inputs(operation)
    if not g.matches(source, ops.I_ZExt):
        source, mask = mask, source
    if not g.matches(source, ops.I_ZExt):
        return False
    narrow = g.value_type(g.data_inputs(g.operation(source))[0])
    wide = g.value_type(source)
    if not isinstance(narrow, IntegerType) or not isinstance(wide, IntegerType):
        return False
    width = _low_mask_bits(mask, wide.bits)
    if width is None or width < narrow.bits:
        return False
    replace_pure(operation, source)
    return True


R_FOLD_MASKED_EXTENSION = RewriteRule(_fold_masked_extension, operations=(ops.I_And,))


def _narrow_extended_comparison(
    _ctx: GenericRewriteContext, operation: Operation
) -> bool:
    """Compare a zero extension with an in-range constant at the source width.

    Signed wide comparisons become unsigned: the extension is nonnegative,
    but the narrow source may have its sign bit set.
    """
    if operation.name is not ops.I_ICmp:
        return False
    first, second = g.data_inputs(operation)
    extension, constant = first, second
    if not g.matches(extension, ops.I_ZExt):
        extension, constant = second, first
    if not g.matches(extension, ops.I_ZExt):
        return False
    source = g.data_inputs(g.operation(extension))[0]
    narrow = g.value_type(source)
    number = g.int_constant(constant)
    if (
        not isinstance(narrow, IntegerType)
        or narrow.bits not in (8, 16, 32)
        or number is None
        or not 0 <= number < 1 << narrow.bits
    ):
        return False
    predicate = operation.props(CompareProperties).pred
    predicate = {
        Predicate.SLT: Predicate.ULT,
        Predicate.SLE: Predicate.ULE,
        Predicate.SGT: Predicate.UGT,
        Predicate.SGE: Predicate.UGE,
    }.get(predicate, predicate)
    small_constant = build_iconst(
        function_of(operation), narrow, signed_low_bits(number, narrow.bits)
    )
    operands = (
        (source, small_constant) if first is extension else (small_constant, source)
    )
    replace_pure(
        operation,
        build_value(
            operation.block,
            ops.I_ICmp,
            typ_i1,
            operands,
            CompareProperties(pred=predicate),
        ),
    )
    if not extension.uses:
        invalidate_operation(g.operation(extension))
    return True


R_NARROW_EXTENDED_COMPARISON = RewriteRule(
    _narrow_extended_comparison, operations=(ops.I_ICmp,)
)


def _fold_extension_chain(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    """An extension of an extension is one extension: `sext(sext x)` and
    `zext(zext x)` of the inner kind, `sext(zext x)` a `zext`; `trunc(ext x)`
    is `x`, its narrower extension, or its truncation. DAGCombiner folds
    these; expansions and legalization make them (`movsbl` and `movslq`
    where `movsbq` does)."""
    block = operation.block
    name = operation.name
    if name not in (ops.I_SExt, ops.I_ZExt, ops.I_Trunc):
        return False
    inner = operation.operands[0].value
    if not g.matches(inner, ops.I_SExt, ops.I_ZExt):
        return False
    inner_operation = g.operation(inner)
    inner_name = inner_operation.name
    assert isinstance(inner_name, MIOperationName)
    source = inner_operation.operands[0].value
    source_type = g.value_type(source)
    result_type = g.value_type(operation.results[0])
    if not isinstance(source_type, IntegerType) or not isinstance(
        result_type, IntegerType
    ):
        return False
    if operation.name is ops.I_Trunc:
        if len(inner.uses) > 1:
            # The extension stays for its other users, so there is
            # nothing to gain.
            return False
        if result_type.bits == source_type.bits:
            replacement = source
        elif result_type.bits > source_type.bits:
            replacement = build_value(
                block,
                inner_name,
                result_type,
                (source,),
                CastProperties(),
            )
        else:
            replacement = build_value(
                block, ops.I_Trunc, result_type, (source,), CastProperties()
            )
    else:
        name = ops.I_ZExt if inner_name is ops.I_ZExt else name
        assert isinstance(name, MIOperationName)
        if operation.name is ops.I_ZExt and inner_operation.name is ops.I_SExt:
            # zext(sext x) keeps the sign bits only up to the inner width.
            return False
        replacement = build_value(block, name, result_type, (source,), CastProperties())
    replace_pure(operation, replacement)
    if not inner.uses:
        invalidate_operation(inner_operation)
    return True


R_FOLD_EXTENSION_CHAIN = RewriteRule(
    _fold_extension_chain, operations=(ops.I_SExt, ops.I_ZExt, ops.I_Trunc)
)


def _extend_through_add(ctx: GenericRewriteContext, operation: Operation) -> bool:
    """`sext(x + C)` of an `add nsw` is `sext(x) + C`, and the narrow sum
    `trunc(sext(x) + C)`, where `sext(x)` is already computed in x's own
    block: the sum then needs no extension and no narrow copy. A row's
    `a[i] + 1` both compared and used as an index, where `a[i]` is loaded
    extended, becomes llc's
    `leaq 1(%r8), %r9; cmpl %edi, %r9d`, as CodeGenPrepare's type
    promotion moves the extension through the `add`. An extension that only
    indexes memory, of a sum that is also used narrow, is left alone: the
    target's address matching takes the `add` into the displacement anyway,
    and the narrow sum read from `sext(x)` would keep x itself from dying
    there. A sum used by the extension alone still goes, so that the
    addresses of several blocks share the `sext(x)` at hand.

    `sext(x + y)` of two values is `sext(x) + sext(y)` where neither
    extension costs anything in the sum's loop (`_extends_for_free()`): a
    board square plus a loop-invariant offset is one 64-bit `lea` rather
    than a 32-bit `lea` and a `movslq`, as with llc, whose MachineLICM
    then hoists the offset's extension that type promotion made."""
    if operation.name is not ops.I_SExt:
        return False
    total = operation.operands[0].value
    add = g.defining_op(total)
    wide = g.value_type(operation.results[0])
    if (
        add is None
        or add.name is not ops.I_Add
        or not add.props(ops.BinOpProperties).flags & FLAG_NSW
        or not isinstance(wide, IntegerType)
    ):
        return False
    source, addend = g.data_inputs(add)
    constant = g.int_constant(addend)
    narrow = g.value_type(total)
    if not isinstance(narrow, IntegerType):
        return False
    if constant is None:
        if not (
            _extends_for_free(ctx, source, add, wide)
            and _extends_for_free(ctx, addend, add, wide)
        ):
            return False
        operands = (
            _extend_at_definition(source, wide),
            _extend_at_definition(addend, wide),
        )
    else:
        if _only_indexes(operation.results[0]) and any(
            not isinstance(use, OpOperand) or use.owner is not operation
            for use in total.uses
        ):
            return False
        extended = _sign_extended(source, wide)
        if (
            extended is None
            and _can_extend_load(ctx, source)
            and any(
                isinstance(use, OpOperand)
                and use.owner.name is ops.I_SExt
                and g.value_type(use.owner.results[0]) == wide
                for use in source.uses
            )
        ):
            # A later block already wants this extension. Give the promoted
            # add a dominating copy; scalar legalization shares the load.
            extended = _extend_at_definition(source, wide)
        if extended is None:
            return False
        operands = (
            extended,
            build_iconst(
                function_of(add), wide, signed_low_bits(constant, narrow.bits)
            ),
        )
    value = build_value(
        add.block, ops.I_Add, wide, operands, BinOpProperties(flags=FLAG_NSW)
    )
    truncated = build_value(add.block, ops.I_Trunc, narrow, (value,), CastProperties())
    replace_uses_with(operation.results[0], value)
    invalidate_operation(operation)
    replace_pure(add, truncated)
    return True


R_EXTEND_THROUGH_ADD = RewriteRule(_extend_through_add, operations=(ops.I_SExt,))


def _extends_for_free(
    ctx: GenericRewriteContext, value: Value, user: Operation, wide: IntegerType
) -> bool:
    """Whether `value` sign-extended to `wide` costs nothing where `user`
    runs: the extension is already computed (`_sign_extended()`), the
    value is already zero-extended, the target folds it into the load of
    `value`, or `value` is defined outside
    the innermost loop around `user`, so that the extension runs less often
    than `user`."""
    if (
        _sign_extended(value, wide) is not None
        or g.matches(value, ops.I_ZExt)
        or _can_extend_load(ctx, value)
    ):
        return True
    loops = ctx.loops()
    loop = loops.node2loop.get(user.block)
    if loop is None or loop.depth == 0:
        return False
    inner: Loop[Block] | None = loops.node2loop.get(value_block(value))
    while inner is not None:
        if inner is loop:
            return False
        inner = inner.parent
    return True


def _can_extend_load(ctx: GenericRewriteContext, value: Value) -> bool:
    if not ctx.policy.free_load_extensions:
        return False
    load = g.defining_op(value)
    narrow = g.value_type(value)
    return (
        load is not None
        and load.name is ops.I_Load
        and isinstance(narrow, IntegerType)
        and narrow.bits in (8, 16, 32)
        and not load.props(MemoryAccessProperties).volatile
        and load.props(MemoryAccessProperties).ordering is None
    )


def _extend_at_definition(value: Value, wide: IntegerType) -> Value:
    """`value` sign-extended to `wide` where it dominates its readers: the
    extension at hand, or a new one in the block that defines `value`,
    where a load folds it and from where it serves all of its loop."""
    extended = _sign_extended(value, wide)
    if extended is not None:
        return extended
    if g.matches(value, ops.I_ZExt):
        source = g.operation(value).operands[0].value
        return build_value(
            value_block(value), ops.I_ZExt, wide, (source,), CastProperties()
        )
    return build_value(value_block(value), ops.I_SExt, wide, (value,), CastProperties())


def _only_indexes(value: Value) -> bool:
    """Whether every use of `value` is the offset of a `ptr_add`, directly
    or scaled by a constant multiplication or shift."""
    for use in value.uses:
        if not isinstance(use, OpOperand):
            return False
        user = use.owner
        if user.name is I_PtrAdd and user.operands[1] is use:
            continue
        if (
            user.name not in (ops.I_Mul, ops.I_Shl)
            or user.operands[0] is not use
            or g.int_constant(user.operands[1].value) is None
            or not _only_indexes(user.results[0])
        ):
            return False
    return True


def _sign_extended(source: Value, wide: IntegerType) -> Value | None:
    """`source` sign-extended to `wide`, if computed where it dominates
    every reader of `source`: the truncation's operand where `source` truncates a sign
    extension of a value no wider than `source`, or a `sext` of `source` in
    its own block."""
    if g.matches(source, ops.I_Trunc):
        inner = g.operation(source).operands[0].value
        if (
            g.matches(inner, ops.I_SExt)
            and g.value_type(inner) == wide
            and g.integer_bits(g.input_value(inner, 0)) <= g.integer_bits(source)
        ):
            return inner
    owner = source.owner
    home = owner if isinstance(owner, Block) else g.operation(source).block
    for use in source.uses:
        if not isinstance(use, OpOperand):
            continue
        extension = use.owner
        if (
            extension.name is ops.I_SExt
            and extension.block is home
            and g.value_type(extension.results[0]) == wide
        ):
            return extension.results[0]
    return None


def _mask_odd_truncation(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    """`zext(trunc x to iN)` back to x's width, N no register width, is
    `x & (2**N - 1)`, which scalar legalization would make of it later.
    Strength reduction expands a vector loop's trip count so,
    `zext(trunc i28 (n >> 3)) << 3`, and as a mask the shifts fold
    (`_fold_shifted_mask_scale()`) into one `and`, as DAGCombiner turns
    the extension of a truncation into an `and`."""
    if operation.name is not ops.I_ZExt:
        return False
    truncated = operation.operands[0].value
    if not g.matches(truncated, ops.I_Trunc):
        return False
    source = g.operation(truncated).operands[0].value
    narrow = g.value_type(truncated)
    typ = g.value_type(operation.results[0])
    if (
        not isinstance(narrow, IntegerType)
        or not isinstance(typ, IntegerType)
        or g.value_type(source) != typ
        or narrow.bits in (1, 8, 16, 32, 64)
        or typ.bits > 64
    ):
        return False
    mask = build_iconst(function_of(operation), typ, (1 << narrow.bits) - 1)
    replace_pure(
        operation,
        build_value(operation.block, ops.I_And, typ, (source, mask), BinOpProperties()),
    )
    if not truncated.uses:
        invalidate_operation(g.operation(truncated))
    return True


R_MASK_ODD_TRUNCATION = RewriteRule(_mask_odd_truncation, operations=(ops.I_ZExt,))


def _rewrite_relative_load(ctx: GenericRewriteContext, operation: Operation) -> bool:
    return rewrite_relative_load(operation, ctx.layout)


R_RELATIVE_LOAD = RewriteRule(
    _rewrite_relative_load, callee_prefixes=("llvm.load.relative.",)
)


@dataclass(slots=True, frozen=True)
class _ByteTerm:
    byte: Value  # the i8 load's result
    signed: bool  # whether its own extend is I_SExt (vs. I_ZExt)
    shift: int  # bits shifted left, a multiple of 8
    anchor: Operation  # the old leaf extend; insertion point for the new one,
    # so it stays adjacent to its load for memory-operand folding


def _match_byte_term(value: Value, internal: list[Operation]) -> _ByteTerm | None:
    """A single term of a big-endian byte composition: a byte, sign or zero
    extended, optionally shifted left. `internal` collects the extend (and
    shift, if any) operations to invalidate once the tree is rebuilt."""
    shift = 0
    if g.matches(value, ops.I_Shl) and len(value.uses) == 1:
        owner = g.operation(value)
        base, amount = g.data_inputs(owner)
        shift = g.int_constant(amount)
        if shift is None or not (0 < shift <= 16) or shift % 8:
            return None
        internal.append(owner)
        value = base
    if not (
        (g.matches(value, ops.I_SExt) or g.matches(value, ops.I_ZExt))
        and len(value.uses) == 1
    ):
        return None
    owner = g.operation(value)
    (byte,) = g.data_inputs(owner)
    source_type = g.value_type(byte)
    dest_type = g.value_type(value)
    if (
        not isinstance(source_type, IntegerType)
        or source_type.bits != 8
        or not isinstance(dest_type, IntegerType)
        or dest_type.bits != 32
        or not g.matches(byte, ops.I_Load)
        or len(byte.uses) != 1
    ):
        return None
    internal.append(owner)
    return _ByteTerm(byte, g.matches(value, ops.I_SExt), shift, owner)


def _match_byte_compose(
    value: Value, internal: list[Operation]
) -> list[_ByteTerm] | None:
    """The terms of a tree of `I_Or`s of `_match_byte_term()`s, most deeply
    nested operand first; None where `value` is not such a tree."""
    if g.matches(value, ops.I_Or) and len(value.uses) == 1:
        # Parent before children: invalidate_operation() requires zero uses,
        # so the tree is torn down root first, each step clearing the
        # operand links that make its children safe to invalidate next.
        owner = g.operation(value)
        left, right = g.data_inputs(owner)
        internal.append(owner)
        left_terms = _match_byte_compose(left, internal)
        if left_terms is None:
            return None
        right_terms = _match_byte_compose(right, internal)
        if right_terms is None:
            return None
        return left_terms + right_terms
    term = _match_byte_term(value, internal)
    return None if term is None else [term]


def _rewrite_widen_signed_byte_compose(
    _ctx: GenericRewriteContext, operation: Operation
) -> bool:
    """`sext i32 (composed big-endian value) to i64` -> compose directly at
    i64, dropping the i32 intermediate and its final extend. A `zext nneg`
    counts as `sext`; a plain `zext` does not.

    SQLite decodes N-byte (N<4) big-endian signed integers by sign-extending
    the most significant byte to i32 and zero-extending the rest, shifting
    each into place and or-ing them together, then sign-extends the i32
    result to i64 for storage (`sqlite3VdbeSerialGet`). Selection computes
    this literally: the i32 tree, then a separate i32->i64 `movslq`. llc
    instead starts from a sign-extending byte load and builds the value
    directly in 64-bit registers, needing no later extend.

    This holds exactly when the most significant byte -- the term with the
    largest shift -- is the one sign-extended and leaves genuine headroom in
    the i32 (`shift + 8 < 32`, so at most 3 bytes): its sign bit, replicated
    by i32 sign-extension up through bit 31, is then replicated again by the
    outer i32->i64 sign-extension up through bit 63 -- exactly what directly
    sign-extending that byte to i64 and shifting it there does. The other
    (zero-extended, lower-positioned) terms only ever touch bits below the
    top term's, so composing them directly at i64 changes nothing. A byte
    composition that fills the whole i32 (N=4, no headroom: the top byte's
    own bit 7 *is* bit 31, a data bit, not something to replicate again) is
    not eligible and is correctly left alone.
    """
    # A `zext nneg` is a sign extension of what is not poison; a plain `zext`
    # of a negative composition would keep bits 32 to 63 clear.
    if operation.name is not ops.I_SExt and not (
        operation.name is ops.I_ZExt
        and operation.props(ops.CastProperties).flags & FLAG_NNEG
    ):
        return False
    (source,) = g.data_inputs(operation)
    dest_type = g.value_type(operation.results[0])
    source_type = g.value_type(source)
    if (
        not isinstance(dest_type, IntegerType)
        or dest_type.bits != 64
        or not isinstance(source_type, IntegerType)
        or source_type.bits != 32
        or len(source.uses) != 1
    ):
        return False
    internal: list[Operation] = []
    terms = _match_byte_compose(source, internal)
    if terms is None or len(terms) < 2:
        return False
    top = max(terms, key=lambda term: term.shift)
    if (
        not top.signed
        or any(term.signed for term in terms if term is not top)
        or top.shift + 8 >= 32
    ):
        return False
    bits64 = IntegerType(64)
    built: Value | None = None
    for term in terms:
        # Anchored at the old leaf extend's own position, right after its
        # load, not bunched up at the outer extend far away: x86 selection
        # only folds a load into a sign/zero-extending move when nothing
        # stateful comes between them.
        wide = build_value(
            term.anchor.block,
            ops.I_SExt if term.signed else ops.I_ZExt,
            bits64,
            (term.byte,),
            CastProperties(),
        )
        if term.shift:
            shifted = build_value(
                operation.block,
                ops.I_Shl,
                bits64,
                (wide, build_iconst(function_of(operation), bits64, term.shift)),
                BinOpProperties(flags=FLAG_NSW if term.signed else FLAG_NUW | FLAG_NSW),
            )
        else:
            shifted = wide
        built = (
            shifted
            if built is None
            else build_value(
                operation.block, ops.I_Or, bits64, (built, shifted), BinOpProperties()
            )
        )
    assert built is not None
    replace_pure(operation, built)
    # Top down: by the time invalidate_operation() reaches a child, its
    # parent (visited first here) has already cleared its own operand links.
    for dead in internal:
        invalidate_operation(dead)
    return True


# combinespec: combine.sext.byte-composition. Backend, target-dependent: it
# wants an extending byte load to the final width and
# operations at that width as cheap as at i32, so a target opts in by listing
# this rule; GENERIC_RULES is the default set.
R_WIDEN_SIGNED_BYTE_COMPOSE = RewriteRule(
    _rewrite_widen_signed_byte_compose, operations=(ops.I_SExt, ops.I_ZExt)
)


def _rewrite_bswap(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    return rewrite_bswap(operation)


R_BSWAP = RewriteRule(_rewrite_bswap, callee_prefixes=("llvm.bswap.",))


def _rewrite_integer_slices(ctx: GenericRewriteContext, operation: Operation) -> bool:
    return rewrite_integer_slices(operation, ctx.layout)


R_INTEGER_SLICES = RewriteRule(
    _rewrite_integer_slices, operations=(ops.I_InsertElement,)
)


def _forward_stored_load(ctx: GenericRewriteContext, operation: Operation) -> bool:
    value = stored_load_value(operation, ctx.layout, ctx.policy.disambiguation)
    if value is None:
        return False
    replace_pure(operation, value)
    return True


R_STORED_LOAD = RewriteRule(_forward_stored_load, operations=(ops.I_Load,))


def _rewrite_load_window(ctx: GenericRewriteContext, operation: Operation) -> bool:
    return rewrite_load_window(operation, ctx.layout, ctx.policy.disambiguation)


R_LOAD_WINDOW = RewriteRule(
    _rewrite_load_window, operations=(ops.I_InsertElement, ops.I_ShuffleVector)
)


def _skip_unread_inserts(ctx: GenericRewriteContext, shuffle: Operation) -> bool:
    """A shuffle whose mask reads no lane that an `insertelement` at a
    constant index sets reads the insert's vector instead, through a chain
    of such inserts. The insert stays for its other readers and goes once
    it has none, but the shuffle does not read the middle of a chain of
    inserts that stays. Both operands the same value change together, so
    that the shuffle keeps one source; an operand no lane reads stays as it
    is."""
    # An undefined mask is no constant.
    if not g.matches(shuffle.operands[2].value, ops.I_Constant):
        return False
    mask = g.vector_mask(shuffle.results[0])
    first, second = (operand.value for operand in shuffle.operands[:2])
    typ = g.value_type(first)
    if mask is None or not isinstance(typ, VectorType) or typ.scalable:
        return False
    lanes = typ.num_elements
    reads: tuple[set[int], set[int]] = (set(), set())
    for lane in mask:
        if lane is not None:
            reads[lane // lanes].add(lane % lanes)
    if first is second:
        groups = [((0, 1), reads[0] | reads[1])]
    else:
        groups = [((0,), reads[0]), ((1,), reads[1])]
    changed = False
    for positions, read in groups:
        value = shuffle.operands[positions[0]].value
        if not read:
            continue
        source = value
        while g.matches(source, ops.I_InsertElement):
            vector, _, index = g.data_inputs(g.operation(source))
            lane = g.int_constant(index)
            if lane is None or not 0 <= lane < lanes or lane in read:
                break
            source = vector
        if source is value:
            continue
        # An insert that stays for other readers keeps a chain of inserts
        # whole: reading its middle would build the chain in two parts.
        kept = any(
            not (isinstance(use, OpOperand) and use.owner is shuffle)
            for use in value.uses
        )
        if kept and g.matches(source, ops.I_InsertElement):
            continue
        for position in positions:
            shuffle.operands[position].set(source)
        ctx.removed_inserts |= _remove_dead_inserts(value)
        changed = True
    return changed


def _remove_dead_inserts(value: Value) -> bool:
    """Remove the chain of inserts that made `value` as far as nothing
    reads it any more; return whether one went."""
    removed = False
    while g.matches(value, ops.I_InsertElement):
        operation = g.operation(value)
        if operation.results[0].uses:
            break
        value = operation.operands[0].value
        invalidate_operation(operation)
        removed = True
    return removed


# combinespec: combine.demanded-elts.shuffle-mask with
# combine.demanded-elts.insert, the base of an insertion whose lane the
# shuffle does not demand. Unlike InstCombine this also skips an insert
# with other readers, as TargetLowering's
# SimplifyMultipleUseDemandedVectorElts does: the shuffle's operand changes,
# not the insert. Splitting a vector makes such pieces: a half's splat of
# lane 0 then waits on no insert into lane 2 (ecbdes's des_encrypt).
R_SKIP_UNREAD_INSERTS = RewriteRule(
    _skip_unread_inserts, operations=(ops.I_ShuffleVector,)
)


def _combine_halves(ctx: GenericRewriteContext, operation: Operation) -> bool:
    return combine_halves(
        operation,
        ctx.layout,
        ctx.policy.disambiguation,
        ctx.policy.combine_access_bytes,
    )


# combinespec: combine.load.halves (backend, target-dependent).
# The target's combine_access_bytes bounds profitable access width; memory
# disambiguation separately proves the common snapshot and adjacency.
R_COMBINE_HALVES = RewriteRule(_combine_halves, operations=(ops.I_Or, ops.I_Add))


def _combine_half_test(ctx: GenericRewriteContext, operation: Operation) -> bool:
    return combine_half_test(
        operation,
        ctx.layout,
        ctx.policy.disambiguation,
        ctx.policy.combine_access_bytes,
    )


# combinespec: combine.load.half-test (backend, target-dependent).
# combine.icmp.merge-bit-tests can expose the strict half join; this family
# additionally proves that the underlying memory accesses can be fused.
R_COMBINE_HALF_TEST = RewriteRule(_combine_half_test, operations=(ops.I_ICmp,))


def _load_vector_as_integer(ctx: GenericRewriteContext, operation: Operation) -> bool:
    return load_vector_as_integer(operation, ctx.layout)


# combinespec: combine.load.vector-as-integer (backend, target-dependent).
# Retype a small vector load when every user is a bitcast to the integer.
# A store of the vector would need the whole value noundef to keep partial
# poison, which MIR loads do not record: such a vector stays one, and x86
# combining copies it through a general register (x86/combine.py).
R_LOAD_VECTOR_AS_INTEGER = RewriteRule(
    _load_vector_as_integer, operations=(ops.I_BitCast,)
)


def _select_float_constant_bits(
    _ctx: GenericRewriteContext, operation: Operation
) -> bool:
    return select_float_constant_bits(operation)


# combinespec: combine.select.fp-constant-bits.
# backend, target-dependent: a target opts in by listing this rule.
# Select the bits of floating constants on a non-fcmp condition when only
# stores read the result; combine.store.value-type exposes integer stores.
# This opposes combine.bitcast.select-constant, which moves the cast inside.
R_SELECT_FLOAT_CONSTANT_BITS = RewriteRule(
    _select_float_constant_bits, operations=(ops.I_Select,)
)


def _store_value_type(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    return store_value_type(operation)


# combinespec: combine.store.value-type, for unordered stores of scalars.
R_STORE_VALUE_TYPE = RewriteRule(_store_value_type, operations=(ops.I_Store,))


def _store_float_constant_bits(
    _ctx: GenericRewriteContext, operation: Operation
) -> bool:
    # x86 stores immediates of 32 bits, sign-extended for 64-bit stores.
    return store_float_constant_bits(operation, 32)


# combinespec: combine.store.fp-constant-bits.
# backend, target-dependent: a target opts in by listing this rule.
# One immediate writes the exact constant bits at the original store size.
# On x86 this covers all floats and fitting doubles such as 0.0; other double
# encodings can require materialization in a register.
R_STORE_FLOAT_CONSTANT_BITS = RewriteRule(
    _store_float_constant_bits, operations=(ops.I_Store,)
)


def _rewrite_double_fmul(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    """LLVM visitFMUL: X * +2.0 is X + X, without fast-math assumptions."""
    if operation.name is not ops.I_FMul:
        return False
    left, right = (operand.value for operand in operation.operands)
    if is_fp_two(left):
        left, right = right, left
    if not is_fp_two(right):
        return False
    result = build_value(
        operation.block,
        ops.I_FAdd,
        g.value_type(operation.results[0]),
        (left, left),
        BinOpProperties(flags=operation.props(ops.BinOpProperties).flags),
    )
    replace_pure(operation, result)
    return True


R_DOUBLE_FMUL = RewriteRule(_rewrite_double_fmul, operations=(ops.I_FMul,))


# An edge that passes both arguments on with the same constant added.
_KEEPS = object()


def _constant_add(value: Value) -> tuple[Value, int] | None:
    """`(x, c)` if `value` is `x + c` for a constant c, in every lane of a
    vector."""
    if not g.matches(value, ops.I_Add):
        return None
    left, right = g.data_inputs(g.operation(value))
    constant = _splat_int(right)
    if constant is None:
        left, right = right, left
        constant = _splat_int(right)
    return None if constant is None else (left, constant)


def _difference(
    first: Value, second: Value, edge_first: Value, edge_second: Value, bits: int
) -> int | object | None:
    """What one edge passes `first` and `second`: their constant difference,
    `_KEEPS` for their own values plus one constant, None otherwise."""
    a, b = g.int_constant(edge_first), g.int_constant(edge_second)
    if a is not None and b is not None:
        return signed_low_bits(b - a, bits)
    if edge_first is first and edge_second is second:
        return _KEEPS
    first_add, second_add = _constant_add(edge_first), _constant_add(edge_second)
    if (
        first_add is not None
        and second_add is not None
        and first_add[0] is first
        and second_add[0] is second
        and signed_low_bits(first_add[1] - second_add[1], bits) == 0
    ):
        return _KEEPS
    return None


def _offset(block: Block, first: Value, second: Value, bits: int) -> int | None:
    """d if `second` is always `first + d`."""
    offset: int | None = None
    for edge in block.ins:
        difference = _difference(
            first,
            second,
            edge.operands[first.number].value,
            edge.operands[second.number].value,
            bits,
        )
        if difference is None:
            return None
        if difference is _KEEPS:
            continue
        assert isinstance(difference, int)
        if offset is not None and offset != difference:
            return None
        offset = difference
    return offset


def _constant_lanes(value: Value) -> list[int] | None:
    """The lanes of a constant integer vector."""
    payload = g.payload(value) if g.matches(value, ops.I_Constant) else None
    if isinstance(payload, ConstantAggregateZero):
        typ = g.value_type(value)
        assert isinstance(typ, VectorType)
        return [0] * typ.num_elements
    if isinstance(payload, ConstantVector) and all(
        isinstance(c, ConstantInt) for c in payload.operands
    ):
        return [c.value for c in payload.operands]  # ty: ignore[unresolved-attribute]
    return None


def _vector_constant(anchor: Operation, typ: VectorType, lanes: list[int]) -> Value:
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    constant = ConstantVector(
        typ,
        [ConstantInt(type=lane, value=signed_low_bits(v, lane.bits)) for v in lanes],
    )
    return build_constant(function_of(anchor), constant)


def _vector_recurrence(argument: Value) -> list[tuple[list[int] | None, Value]] | None:
    """What each incoming edge of a vector block argument passes: constant
    lanes, or the argument plus a constant vector (its step, as the second
    item); None if any edge passes something else."""
    block = argument.owner
    assert isinstance(block, Block)
    incoming: list[tuple[list[int] | None, Value]] = []
    for edge in block.ins:
        value = edge.operands[argument.number].value
        lanes = _constant_lanes(value)
        if lanes is not None:
            incoming.append((lanes, value))
            continue
        if not g.matches(value, ops.I_Add):
            return None
        left, right = g.data_inputs(g.operation(value))
        if right is argument:
            left, right = right, left
        if left is not argument or _constant_lanes(right) is None:
            return None
        incoming.append((None, value))
    return incoming


def _scale_vector_inductions(ctx: GenericRewriteContext) -> bool:
    """Give the multiple `v * c` of a vector induction variable `v` a loop
    argument of its own, as loop strength reduction does for scalars: where
    every edge into `v`'s block passes constant lanes or `v` plus constant
    lanes, the product starts at the constants times c and steps by the
    step times c. A gather's index `v * 16000` is then one add per
    iteration, rather than a multiplication of qwords, which takes five
    instructions without AVX-512. Only for lanes of 32 bits or more, whose
    multiplication costs more than an add and a register; wrapping
    arithmetic makes it exact."""
    function = ctx.function
    changed = False
    for block in function:
        if block is function.entry() or block is function.exit() or not block.ins:
            continue
        for argument in list(block.arguments):
            if not isinstance(argument.type, LLVMValueType):
                continue
            typ = argument.type.llvm_type
            if not isinstance(typ, VectorType):
                continue
            lane = typ.element_type
            if not isinstance(lane, IntegerType) or not 32 <= lane.bits <= 64:
                continue
            incoming = _vector_recurrence(argument)
            if incoming is None or all(lanes is not None for lanes, _ in incoming):
                continue
            scaled: dict[int, Value] = {}
            for use in list(argument.uses):
                if not isinstance(use, OpOperand) or use.owner.name is not ops.I_Mul:
                    continue
                multiply = use.owner
                left, right = g.data_inputs(multiply)
                factor = _splat_int(right if left is argument else left)
                if factor is None or (left is argument) == (right is argument):
                    continue
                product = scaled.get(factor)
                if product is None:
                    product = block.add_argument(LLVMValueType(typ))
                    for edge, (lanes, value) in zip(block.ins, incoming, strict=True):
                        anchor = edge.source.terminator()
                        if lanes is not None:
                            start = _vector_constant(
                                anchor, typ, [v * factor for v in lanes]
                            )
                            edge.add_operand(start)
                            continue
                        step_add = g.operation(value)
                        left_step, right_step = g.data_inputs(step_add)
                        step = right_step if left_step is argument else left_step
                        step_lanes = _constant_lanes(step)
                        assert step_lanes is not None
                        anchor = step_add
                        next_value = build_value(
                            anchor.block,
                            ops.I_Add,
                            typ,
                            (
                                product,
                                _vector_constant(
                                    anchor, typ, [v * factor for v in step_lanes]
                                ),
                            ),
                            BinOpProperties(),
                        )
                        edge.add_operand(next_value)
                    scaled[factor] = product
                replace_pure(multiply, product)
                changed = True
    return changed


def _merge_offset_arguments(ctx: GenericRewriteContext) -> bool:
    """Replace a block argument that is always another of the same block
    plus a constant by that sum, as LLVM's IndVarSimplify folds congruent
    induction variables (`replaceCongruentIVs()`): vector legalization
    unrolls a vector induction variable `<i, i+1, i+2, i+3>` into one
    loop-carried argument per lane, each with its own update, and the
    lanes become `i + k`, which fold into address displacements, or past a
    multiplication by a stride (`_distribute_multiply()`).

    Two arguments differ by d where every incoming edge passes constants d
    apart, or both arguments' own values plus one constant, which keeps the
    difference. Wrapping arithmetic makes the sum exact. The update of the
    replaced argument goes when nothing else reads it."""
    function = ctx.function
    changed = False
    for block in function:
        if block is function.entry() or block is function.exit() or not block.ins:
            continue
        kept: list[Value] = []
        for argument in list(block.arguments):
            typ = argument.type
            if not isinstance(typ, LLVMValueType) or not isinstance(
                typ.llvm_type, IntegerType
            ):
                continue
            bits = typ.llvm_type.bits
            for first in kept:
                if first.type != typ:
                    continue
                offset = _offset(block, first, argument, bits)
                if offset is None:
                    continue
                anchor = block.operations[0]
                total = build_value(
                    anchor.block,
                    ops.I_Add,
                    typ.llvm_type,
                    (first, build_iconst(function_of(anchor), typ.llvm_type, offset)),
                    BinOpProperties(),
                )
                updates = [edge.operands[argument.number].value for edge in block.ins]
                replace_uses_with(argument, total)
                remove_block_argument(argument)
                for update in updates:
                    if not update.uses and _constant_add(update) is not None:
                        invalidate_operation(g.operation(update))
                if not total.uses:
                    invalidate_operation(g.operation(total))
                changed = True
                break
            else:
                kept.append(argument)
    return changed


def _merge_congruent_arguments(ctx: GenericRewriteContext) -> bool:
    """Replace a block argument by an earlier one of the same block that
    every incoming edge passes the same value, or passes where it passes
    undef or poison, which may become any value. The loop vectorizer's
    epilogue join has two: the sum for the exit, poison on the edge that
    cannot leave, and the same sum for the unrolled loop, the row's start
    value on that edge. Kept apart, they get two registers and a copy on
    each way in."""
    function = ctx.function
    changed = False
    for block in function:
        if block is function.entry() or not block.ins:
            continue
        # Distinct values supplied at runtime can have identical placeholders.
        if is_landing_pad(block) or is_abnormal_entry(block):
            continue
        kept: list[Value] = []
        for argument in list(block.arguments):
            if not isinstance(argument.type, LLVMValueType):
                continue
            for index, first in enumerate(kept):
                if first.type != argument.type:
                    continue
                if _covers(block, first, argument):
                    replace_uses_with(argument, first)
                    remove_block_argument(argument)
                elif _covers(block, argument, first):
                    replace_uses_with(first, argument)
                    remove_block_argument(first)
                    kept[index] = argument
                else:
                    continue
                changed = True
                break
            else:
                kept.append(argument)
    return changed


def _covers(block: Block, kept: Value, replaced: Value) -> bool:
    """Whether every edge into `block` passes `replaced` what it passes
    `kept`, or undef or poison."""
    return all(
        (value := edge.operands[replaced.number].value)
        is edge.operands[kept.number].value
        or g.is_undef_or_poison(value)
        for edge in block.ins
    )


def _duplicate_over_invariant_phi(
    ctx: GenericRewriteContext, operation: Operation
) -> bool:
    """An operation on a block argument of loop invariants, copied into the
    edges that feed it (isel/invariant_phis.py)."""
    block = operation.block
    inputs = [operand.value for operand in operation.operands]
    argument = duplicate_over_invariant_phi(operation, ctx.loops())
    if argument is None:
        return False
    # The argument carries the operation's value now, and its name.
    function = ctx.function
    result = operation.results[0]
    name = function.value_names.get(result)
    replace_pure(operation, argument)
    if name is not None:
        function.value_names[argument] = name
        if result in function.numbered_values:
            function.numbered_values.add(argument)
        else:
            function.numbered_values.discard(argument)
    else:
        function.value_names.pop(argument, None)
    # An argument that an earlier copy made for the other operand goes once
    # these copies take over its last use.
    for value in dict.fromkeys(inputs):
        if value is not argument and value.owner is block and not value.uses:
            remove_block_argument(value)
    return True


R_DUPLICATE_OVER_INVARIANT_PHI = RewriteRule(
    _duplicate_over_invariant_phi,
    operations=(
        ops.I_Add,
        ops.I_Sub,
        ops.I_Mul,
        ops.I_And,
        ops.I_Or,
        ops.I_Xor,
        ops.I_FAdd,
        ops.I_FSub,
        ops.I_FMul,
    ),
)


def _mark_disjoint_or(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    """Record the carry-free OR fact without prescribing target arithmetic."""
    properties = operation.props(ops.BinOpProperties)
    if properties.flags & FLAG_DISJOINT:
        return False
    left, right = g.data_inputs(operation)
    a, b = known_bits(left), known_bits(right)
    if a is None or b is None or a.bits != b.bits or (a.zero | b.zero) != a.mask:
        return False
    properties.flags |= FLAG_DISJOINT
    return True


R_MARK_DISJOINT_OR = RewriteRule(_mark_disjoint_or, operations=(ops.I_Or,))


# The rules every target can use, in the order rules sharing a key are
# tried. R_FOLD_CONSTANT_SELECT is a target's choice: it follows them
# (after R_ICMP_MERGE_BIT_TESTS, the other Select rule) where wanted.
GENERIC_RULES: tuple[RewriteRule[GenericRewriteContext], ...] = (
    R_MARK_DISJOINT_OR,
    R_DOUBLE_FMUL,
    R_GEP,
    R_PEEL_PTRADD_OFFSET,
    R_NARROW_PTRADD,
    R_ABS,
    R_FREEZE,
    R_FOLD_CONSTANT_CAST,
    R_MASK_ODD_TRUNCATION,
    R_SHIFT_SCALED_FIELD_MASK,
    R_SHIFT_FREE_WIDTH_MASK,
    R_ICMP_MERGE_BIT_TESTS,
    R_NARROW_DEMANDED_MULTIPLY,
    R_NARROW_DEMANDED_SPLAT,
    R_ALIGNED_POINTER,
    R_FOLD_NEGATION,
    R_MASKED_SUBTRACTION,
    R_COMPLEMENT_SUBTRACTION,
    R_SIGN_EXTEND_IN_REGISTER,
    R_NARROW_LOADED_BITS,
    R_NARROW_SHIFTED_LOAD,
    R_FOLD_MASKED_EXTENSION,
    R_NARROW_EXTENDED_COMPARISON,
    R_EXTEND_THROUGH_ADD,
    R_FOLD_EXTENSION_CHAIN,
    R_COMBINE_CONSTANT_ADDS,
    R_COMBINE_REPEATED_ADDS,
    R_DISTRIBUTE_MULTIPLY,
    R_MUL_CHEAP_FACTOR_SPLIT,
    R_RELATIVE_LOAD,
    R_WIDEN_SIGNED_BYTE_COMPOSE,
    R_BSWAP,
    R_INTEGER_SLICES,
    R_LOAD_WINDOW,
    R_SKIP_UNREAD_INSERTS,
    R_STORED_LOAD,
    R_STORE_VALUE_TYPE,
    R_COMBINE_HALVES,
    R_COMBINE_HALF_TEST,
    R_DUPLICATE_OVER_INVARIANT_PHI,
)

GENERIC_REWRITES = rewrites_of(*GENERIC_RULES)

# Run after whole-word load/store and vector-slice recognition: demoting a
# byte-extraction shift first would hide its common word from those matchers.
FREE_WIDTH_REWRITES = rewrites_of(
    R_NARROW_BITWISE,
    R_FOLD_CONSTANT_CAST,
    R_FOLD_EXTENSION_CHAIN,
    R_FOLD_MASKED_EXTENSION,
    R_NARROW_EXTENDED_COMPARISON,
    R_NARROW_LOADED_BITS,
    R_NARROW_MERGED_LOAD,
)


def rewrite_generic_mir(
    function: MIFunction,
    policy: GenericRewritePolicy = DEFAULT_REWRITE_POLICY,
    *,
    rewrites: Rewrites[GenericRewriteContext] = GENERIC_REWRITES,
) -> bool:
    """Rewrite supported generic operations in place; return whether changed.

    `policy` holds the target's numbers and choices, each described at its
    field; the default enables nothing that needs one. `rewrites` are the
    local rules, by default `GENERIC_REWRITES`; a target that wants more or
    fewer builds its own from the `R_*` rules with `rewrites_of()`, such as
    `R_FOLD_CONSTANT_SELECT`, which turns selects of two constants into
    arithmetic on the condition (isel/constant_selects.py).

    Around the fixpoint of the rules run the steps over the whole function:
    equal and offset block arguments merge before it; after it come pointer
    offset factoring, vector induction scaling, byte access combining,
    which assumes profitable unaligned accesses, and the merging of
    constant stores and field copies.
    """
    ctx = GenericRewriteContext(function, function.data_layout, policy)
    changed = _merge_offset_arguments(ctx)
    changed |= _merge_congruent_arguments(ctx)
    changed |= apply_rewrites(rewrites, ctx, fixpoint=True)
    if ctx.removed_inserts:
        # The scalars of removed inserts, loaded and read by nothing else.
        remove_unread_loads(function)
    if policy.fold_pointer_offsets:
        changed |= factor_address_arguments(function)
    changed |= _scale_vector_inductions(ctx)
    changed |= combine_byte_accesses(function, policy.combine_access_bytes)
    changed |= merge_constant_stores(
        function,
        policy.merge_store_bytes,
        policy.disambiguation,
        policy.merge_zero_vector_bytes,
        policy.merge_pattern_vector_bytes,
    )
    changed |= merge_field_copies(
        function, policy.merge_copy_bytes, policy.disambiguation
    )
    return changed
