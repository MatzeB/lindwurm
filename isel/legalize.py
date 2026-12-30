"""Scalar type and operation legalization driven by a target policy.

The carrier retains the logical integer/pointer type and target register width.
Integer consumers extend when high bits matter. Pointers retain their address
space, and the target chooses their carrier using the module's data layout.
Memory access and comparison widths are separate choices. Local extension
proofs avoid creating obvious redundant SExt/ZExt operations; broader
simplification remains a later concern.

Form an extending load or truncating store only when the target supports the
exact form directly or its core instruction selector handles that form.

The operation legalizers are `R_LEGALIZE_*` rewrite rules; a policy runs the
ones it is given, `SCALAR_LEGALIZATION_RULES` by default.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass, field, replace

from ir.ir import (
    Block,
    BlockEdgeOperand,
    Operand,
    Operation,
    OperationName,
    OpOperand,
    Value,
)
from ir.mutate import invalidate_operation, replace_uses_with
from isel.phases import GenericPhase
from llvm_ir.constants import ConstantPointerNull
from llvm_ir.data_layout import DataLayout
from llvm_ir.instructions import FLAG_DISJOINT, FLAG_NNEG, Predicate, Store
from llvm_ir.types import IntegerType, PointerType
from llvm_ir.types import Type as LLVMType
from mir.arbitrary import ARBITRARY, ArbitraryProperties
from mir.definition_order import sort_into_definition_order
from mir.mifunction import (
    MIFunction,
    inherit_value_name,
    is_abnormal_entry,
    is_landing_pad,
)

from . import generic_ops as ops
from . import matchers as g
from .extensions import Extension, ExtensionKind
from .generic_analysis.demanded_bits import demanded_low_bits
from .generic_build import build_iconst, build_value, function_of
from .generic_ops import (
    LegalizedScalarType,
    LLVMSourceProperties,
    LLVMValueType,
    value_extension,
)
from .rewrite import (
    RewriteContext,
    RewriteRule,
    apply_rewrites,
    rewrite_operation,
    rewrites_of,
)


def legalize_scalar_types(
    function: MIFunction, policy: ScalarLegalizationPolicy
) -> bool:
    """Assign integer/pointer carriers while preserving each logical source type."""
    GenericPhase.SCALAR_CARRIERS.enter(function)
    layout = function.data_layout
    changed = False
    values: list[Value] = [
        argument for block in function for argument in block.arguments
    ]
    values.extend(result for block in function for op in block for result in op.results)
    for value in values:
        changed |= _legalize_scalar_type(value, policy, layout)
    return changed


def _legalize_scalar_type(
    value: Value, policy: ScalarLegalizationPolicy, layout: DataLayout
) -> bool:
    typ = value.type
    if not isinstance(typ, LLVMValueType):
        return False
    legalized = required_carrier(typ, policy, layout)
    if legalized is None:
        return False
    value.type = replace(
        legalized,
        register_constraint=typ.register_constraint,
        extension=typ.extension,
    )
    return True


def required_carrier(
    typ: LLVMValueType, policy: ScalarLegalizationPolicy, layout: DataLayout
) -> LegalizedScalarType | None:
    """The carrier an unlegalized type must acquire, if any."""
    result = legalize_type(typ.llvm_type, policy, layout)
    return result if isinstance(result, LegalizedScalarType) else None


def legalize_type(
    source_type: LLVMType, policy: ScalarLegalizationPolicy, layout: DataLayout
) -> LLVMValueType | LegalizedScalarType:
    """Choose a MIR type, also for members exposed by aggregate expansion."""
    if isinstance(source_type, IntegerType):
        width = policy.carrier_bits(source_type.bits)
    elif isinstance(source_type, PointerType):
        width = policy.pointer_carrier_bits(source_type, layout)
    else:
        return LLVMValueType(source_type)
    if width is None:
        return LLVMValueType(source_type)
    return LegalizedScalarType(source_type, width)


def _logical_bits(value: Value) -> int | None:
    typ = value.type
    if isinstance(typ, LegalizedScalarType) and isinstance(
        typ.source_type, IntegerType
    ):
        return typ.source_type.bits
    if isinstance(typ, LLVMValueType) and isinstance(typ.llvm_type, IntegerType):
        return typ.llvm_type.bits
    return None


def _legalize_null_pointer(
    _ctx: ScalarLegalizationContext, operation: Operation
) -> bool:
    assert not operation.operands and len(operation.results) == 1
    source = operation.properties
    assert isinstance(source, LLVMSourceProperties)
    typ = operation.results[0].type
    if not isinstance(source.value, ConstantPointerNull) or not isinstance(
        typ, LegalizedScalarType
    ):
        return False
    assert isinstance(typ.source_type, PointerType)
    operation.name = ops.I_IConst
    operation.properties = ops.IConstProperties(0)
    return True


R_LEGALIZE_NULL_POINTER = RewriteRule(
    _legalize_null_pointer, operations=(ops.I_Constant,)
)


def _legalize_undefined(_ctx: ScalarLegalizationContext, operation: Operation) -> bool:
    assert not operation.operands and len(operation.results) == 1
    if not isinstance(operation.results[0].type, LegalizedScalarType):
        return False
    operation.name = ARBITRARY
    operation.properties = ArbitraryProperties()
    return True


R_LEGALIZE_UNDEFINED = RewriteRule(
    _legalize_undefined, operations=(ops.I_UndefValue, ops.I_PoisonValue)
)


def known_extended(value: Value, kind: ExtensionKind, width: int) -> bool:
    """Whether the carrier of `value` holds its value extended by `kind` to
    `width` bits: it has no bits below `width` above its type, or it
    declares so (`value_extension()`: its type, or a constant's value)."""
    bits = _logical_bits(value)
    if bits is None:
        return False
    if bits >= width:
        return True
    extension = value_extension(value)
    return (
        extension is not None
        and extension.source_bits == bits
        and extension.covers(kind, width)
    )


def _masked_value(block: Block, value: Value, typ: LegalizedScalarType) -> Value:
    """`value` of carrier `typ` with the bits above its source type cleared,
    for an operation of `block`: `and i32 %x, 8` for `%value = and i4 %x, -8`,
    whose constant takes the mask in."""
    assert isinstance(typ.source_type, IntegerType)
    function = function_of(block)
    low_bits = (1 << typ.source_type.bits) - 1
    constant = g.int_constant(value)
    if constant is not None:
        return build_iconst(function, typ, constant & low_bits)
    carrier = LegalizedScalarType(IntegerType(typ.carrier_bits), typ.carrier_bits)
    if g.matches(value, ops.I_And):
        for source, other in (
            (g.input_value(value, 0), g.input_value(value, 1)),
            (g.input_value(value, 1), g.input_value(value, 0)),
        ):
            if (constant := g.int_constant(other)) is not None:
                value, low_bits = source, low_bits & constant
                break
    mask = build_iconst(function, carrier, low_bits)
    # The mask clears the carrier above the source bits, which the result
    # declares (isel/extensions.py).
    extended = replace(
        typ,
        extension=Extension(ExtensionKind.ZERO, typ.source_type.bits, typ.carrier_bits),
    )
    return build_value(
        block,
        ops.I_And,
        extended,
        (value, mask),
        ops.BinOpProperties(operation_bits=typ.carrier_bits),
    )


def extend_before(block: Block, value: Value, kind: ExtensionKind, width: int) -> Value:
    """`value` extended by `kind` to `width` bits in `block`, unless its
    bits above its type are known to be so already."""
    if known_extended(value, kind, width):
        return value
    return _extended(block, value, kind, width)


def _extended(block: Block, value: Value, kind: ExtensionKind, width: int) -> Value:
    """`value` extended by `kind` to `width` bits in `block`, as a value of
    that width also where the carrier has the bits already."""
    name = ops.I_SExt if kind is ExtensionKind.SIGN else ops.I_ZExt
    # Legalization has run: the result is a carrier of its own width.
    return build_value(
        block,
        name,
        LegalizedScalarType(IntegerType(width), width),
        (value,),
        ops.CastProperties(operation_bits=width),
    )


def _legalize_binary(ctx: ScalarLegalizationContext, operation: Operation) -> bool:
    policy = ctx.policy
    assert len(operation.results) == 1
    assert len(operation.operands) == 2
    bits = _logical_bits(operation.results[0])
    properties = operation.props(ops.BinOpProperties)
    if bits is None or properties.operation_bits is not None:
        return False
    assert all(_logical_bits(operand.value) == bits for operand in operation.operands)
    width = policy.binary_bits(operation.name, bits)
    if width is None:
        return False
    # Wrapping arithmetic and bitwise operations depend only on low bits.
    # Dropping poison-producing nsw/nuw flags is a valid refinement; they
    # would not hold above the logical width. `disjoint` still does where it
    # counts: carries only move up, so adding gives the same low bits.
    operation.properties = replace(
        properties, flags=properties.flags & FLAG_DISJOINT, operation_bits=width
    )
    return True


R_LEGALIZE_BINARY = RewriteRule(
    _legalize_binary,
    operations=(ops.I_Add, ops.I_Sub, ops.I_Mul, ops.I_And, ops.I_Or, ops.I_Xor),
)

_SIGNED_PREDICATES = (
    Predicate.SLT,
    Predicate.SLE,
    Predicate.SGT,
    Predicate.SGE,
)


def _legalize_compare(ctx: ScalarLegalizationContext, operation: Operation) -> bool:
    policy = ctx.policy
    assert len(operation.operands) == 2
    assert len(operation.results) == 1
    properties = operation.props(ops.CompareProperties)
    if properties.operation_bits is not None:
        return False
    predicate = properties.pred
    bits = _logical_bits(operation.operands[0].value)
    if bits is None or bits != _logical_bits(operation.operands[1].value):
        return False
    width = policy.comparison_bits(bits)
    if width is None:
        return False
    if width != bits:
        kind = (
            ExtensionKind.SIGN
            if predicate in _SIGNED_PREDICATES
            else ExtensionKind.ZERO
        )
        # Both or neither: the operands keep one type. Simplification reads a
        # constant at its source width, where the -64 of an i7 that has the
        # carrier of a 32-bit comparison would be 64.
        if not all(
            known_extended(operand.value, kind, width) for operand in operation.operands
        ):
            for operand in operation.operands:
                operand.set(_extended(operation.block, operand.value, kind, width))
    operation.properties = replace(properties, operation_bits=width)
    return True


R_LEGALIZE_COMPARE = RewriteRule(_legalize_compare, operations=(ops.I_ICmp,))


def _legalize_load(ctx: ScalarLegalizationContext, operation: Operation) -> bool:
    policy = ctx.policy
    assert len(operation.operands) in (1, 2)
    assert len(operation.results) in (1, 2)
    properties = operation.props(ops.MemoryAccessProperties)
    if properties.memory_bits is not None:
        return False
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, IntegerType):
        return False
    width = policy.memory_bits(typ.bits)
    if width is None:
        return False
    if properties.ordering is not None and width != typ.bits:
        raise ValueError(f"Atomic i{typ.bits} memory access is not legalized")
    operation.properties = replace(properties, memory_bits=width)
    return True


R_LEGALIZE_LOAD = RewriteRule(_legalize_load, operations=(ops.I_Load,))


def _legalize_store(ctx: ScalarLegalizationContext, operation: Operation) -> bool:
    policy = ctx.policy
    assert len(operation.operands) in (2, 3)
    assert len(operation.results) in (0, 1)
    properties = operation.props(ops.MemoryAccessProperties)
    if properties.memory_bits is not None:
        return False
    typ = g.value_type(operation.operands[Store.OP_value].value)
    if not isinstance(typ, IntegerType):
        return False
    width = policy.memory_bits(typ.bits)
    if width is None:
        return False
    if properties.ordering is not None and width != typ.bits:
        raise ValueError(f"Atomic i{typ.bits} memory access is not legalized")
    if width != typ.bits:
        value = operation.operands[Store.OP_value].value
        value_type = value.type
        if isinstance(value_type, LegalizedScalarType) and not known_extended(
            value, ExtensionKind.ZERO, width
        ):
            operation.operands[Store.OP_value].set(
                _masked_value(operation.block, value, value_type)
            )
    operation.properties = replace(properties, memory_bits=width)
    return True


R_LEGALIZE_STORE = RewriteRule(_legalize_store, operations=(ops.I_Store,))


def _widen_nonnegative_range(
    bounds: tuple[int, ...] | None, source_bits: int
) -> tuple[int, ...] | None:
    """Translate a range whose every interval excludes a set source sign bit."""
    if not bounds or len(bounds) % 2:
        return None
    sign_bit = 1 << (source_bits - 1)
    # LLVM normalizes endpoints to signed integers. The sign bit itself can
    # occur as an exclusive upper endpoint without belonging to the range.
    wide_bounds = tuple(sign_bit if bound == -sign_bit else bound for bound in bounds)
    if all(
        0 <= start < end <= sign_bit
        for start, end in zip(wide_bounds[::2], wide_bounds[1::2], strict=True)
    ):
        return wide_bounds
    return None


def _form_extending_load(ctx: ScalarLegalizationContext, cast: Operation) -> bool:
    """Share one native extending load across its narrow and wide users."""
    source = cast.operands[0].value
    load = g.defining_op(source)
    if load is None or load.name is not ops.I_Load:
        return False
    result = cast.results[0]
    narrow, wide = g.value_type(source), g.value_type(result)
    if not isinstance(narrow, IntegerType) or not isinstance(wide, IntegerType):
        return False
    access = load.props(ops.LoadProperties)
    kind = ExtensionKind.SIGN if cast.name is ops.I_SExt else ExtensionKind.ZERO
    if (
        (kind, narrow.bits, wide.bits) not in ctx.policy.extending_load_forms
        or access.extension is not None
        or access.memory_bits not in (None, narrow.bits)
        or access.ordering is not None
        or access.volatile
        or access.elementwise
    ):
        return False

    wide_range = _widen_nonnegative_range(access.range, narrow.bits)
    extensions = [cast]
    narrow_users: list[Operand] = []
    for use in source.uses:
        if not isinstance(use, OpOperand) or use.owner.name not in (
            ops.I_SExt,
            ops.I_ZExt,
        ):
            narrow_users.append(use)
            continue
        other = use.owner
        if other is cast:
            continue
        # A range can prove both cast kinds agree. A zext nneg also agrees
        # with a sext on every input for which the zext is defined.
        if other.results[0].type != result.type or (
            other.name is not cast.name
            and wide_range is None
            and not (
                kind is ExtensionKind.SIGN
                and other.props(ops.CastProperties).flags & FLAG_NNEG
            )
        ):
            return False
        extensions.append(other)

    already_truncated = any(
        isinstance(use, OpOperand)
        and use.owner.name is ops.I_Trunc
        and g.value_type(use.owner.results[0]) == narrow
        for use in result.uses
    )
    if (
        not narrow_users
        and len(extensions) == 1
        and load.block is cast.block
        and not already_truncated
    ):
        return False
    if all(demanded_low_bits(other.results[0]) <= narrow.bits for other in extensions):
        return False

    narrow_type = source.type
    assert isinstance(narrow_type, LegalizedScalarType | LLVMValueType)
    # Keep the original address, state edges and access metadata.
    # A nonnegative range translates to the same bounds at the wider width.
    # The load always extends its bits. In particular, a zext nneg may give
    # poison for a negative input, but its narrow siblings still need that
    # input unchanged. Omitting nneg on the widened result is a refinement.
    load.properties = replace(
        access, memory_bits=narrow.bits, extension=kind, range=wide_range
    )
    source.type = result.type
    if narrow_users:
        truncated = build_value(
            load.block,
            ops.I_Trunc,
            narrow_type if isinstance(narrow_type, LegalizedScalarType) else narrow,
            (source,),
            ops.CastProperties(),
        )
        # Preserve any ABI information on the original narrow view.
        truncated.type = narrow_type
        for use in narrow_users:
            use.set(truncated)
    inherit_value_name(result, source)
    for extension in extensions:
        replace_uses_with(extension.results[0], source)
        invalidate_operation(extension)
    return True


R_FORM_EXTENDING_LOAD = RewriteRule(
    _form_extending_load, operations=(ops.I_SExt, ops.I_ZExt)
)

# The generic constant, undef/poison, binary, comparison, load and store rules.
SCALAR_LEGALIZATION_RULES = (
    R_LEGALIZE_NULL_POINTER,
    R_LEGALIZE_UNDEFINED,
    R_LEGALIZE_BINARY,
    R_LEGALIZE_COMPARE,
    R_LEGALIZE_LOAD,
    R_LEGALIZE_STORE,
)


@dataclass(slots=True)
class ScalarLegalizationContext(RewriteContext):
    policy: ScalarLegalizationPolicy = field(repr=False)


class ScalarLegalizationPolicy:
    """Target scalar carrier choices and the operation rules, by default
    `SCALAR_LEGALIZATION_RULES`. Extending load forms opt in by extension
    kind, memory width and logical result width."""

    __slots__ = ("extending_load_forms", "rewrites")

    def __init__(
        self,
        rules: Iterable[
            RewriteRule[ScalarLegalizationContext]
        ] = SCALAR_LEGALIZATION_RULES,
        *,
        extending_load_forms: frozenset[tuple[ExtensionKind, int, int]] = frozenset(),
    ) -> None:
        self.extending_load_forms = extending_load_forms
        self.rewrites = rewrites_of(*rules)

    def carrier_bits(self, source_bits: int) -> int | None:
        raise NotImplementedError

    def pointer_carrier_bits(
        self, source_type: PointerType, layout: DataLayout
    ) -> int | None:
        """Leave unsupported pointer representations for a later phase."""
        return None

    def binary_bits(self, name: OperationName, source_bits: int) -> int | None:
        raise NotImplementedError

    def comparison_bits(self, source_bits: int) -> int | None:
        raise NotImplementedError

    def memory_bits(self, source_bits: int) -> int | None:
        raise NotImplementedError

    def float_immediate(self, typ: LLVMType, bits: int) -> bool:
        """Whether a float constant of `typ` with these bits is selected
        directly rather than loaded from the constant pool
        (isel/pool_entries.py)."""
        return False


def legalize_operation(
    function: MIFunction, operation: Operation, policy: ScalarLegalizationPolicy
) -> bool:
    """Legalize one operation as `legalize_scalar_operations()` would."""
    return rewrite_operation(
        policy.rewrites, ScalarLegalizationContext(function, policy), operation
    )


def legalize_scalar_operations(
    function: MIFunction, policy: ScalarLegalizationPolicy
) -> bool:
    """Apply target scalar operation, constant and memory rules, to the
    operations in their definition order: what the rules make follows the
    order in which they are visited."""
    sort_into_definition_order(function.blocks)
    changed = declare_argument_extensions(function)
    return (
        apply_rewrites(policy.rewrites, ScalarLegalizationContext(function, policy))
        or changed
    )


def meet_extensions(
    first: Extension | None, second: Extension | None
) -> Extension | None:
    """What two extensions of one source width both hold; `ANY_EXTENSION` holds
    whatever the other does."""
    if first is None or second is None:
        return None
    if first is ANY_EXTENSION:
        return second
    if second is ANY_EXTENSION:
        return first
    if first.kind is second.kind or second.kind is ExtensionKind.BOTH:
        kind = first.kind
    elif first.kind is ExtensionKind.BOTH:
        kind = second.kind
    else:
        return None
    return Extension(
        kind, first.source_bits, min(first.extent_bits, second.extent_bits)
    )


def may_declare_extension(argument: Value) -> bool:
    """Whether a block argument could declare an extension: a narrow integer
    carrier that its edges set, not the function's interface or what the
    unwinder sets."""
    typ = argument.type
    block = argument.owner
    return (
        isinstance(typ, LegalizedScalarType)
        and typ.register_constraint is None
        and isinstance(typ.source_type, IntegerType)
        and typ.source_type.bits < typ.carrier_bits
        and isinstance(block, Block)
        and bool(block.ins)
        and not is_landing_pad(block)
        and not is_abnormal_entry(block)
    )


# What an argument holds before any edge has said: anything, the top.
ANY_EXTENSION = Extension(ExtensionKind.BOTH, 0, 1 << 30)


def declare_argument_extensions(function: MIFunction) -> bool:
    """Give each narrow block argument the extension that every value its
    edges pass holds (`value_extension()`), solved from the top, so that a
    loop's arguments may keep one: each starts at anything and only goes
    down with what its edges pass. Return whether a declaration changed."""
    arguments = [
        argument
        for block in function.blocks
        if block is not function.exit()  # the function's results
        for argument in block.arguments
        if may_declare_extension(argument)
    ]
    solved: dict[Value, Extension | None] = dict.fromkeys(arguments, ANY_EXTENSION)
    pending = list(reversed(arguments))
    while pending:
        argument = pending.pop()
        block = argument.owner
        assert isinstance(block, Block)
        typ = argument.type
        assert isinstance(typ, LegalizedScalarType)
        assert isinstance(typ.source_type, IntegerType)
        held: Extension | None = ANY_EXTENSION
        for edge in block.ins:
            value = edge.operands[argument.number].value
            extension = solved[value] if value in solved else value_extension(value)
            if extension is not None and extension.source_bits not in (
                0,
                typ.source_type.bits,
            ):
                extension = None
            held = meet_extensions(held, extension)
        if held != solved[argument]:
            solved[argument] = held
            pending.extend(
                use.owner.dest.arguments[use.number]
                for use in argument.uses
                if isinstance(use, BlockEdgeOperand)
                and use.owner.dest.arguments[use.number] in solved
            )
    changed = False
    for argument in arguments:
        typ = argument.type
        assert isinstance(typ, LegalizedScalarType)
        assert isinstance(typ.source_type, IntegerType)
        extension = solved[argument]
        if extension is ANY_EXTENSION:
            extension = None  # nothing reaches it
        if extension is not None:
            extension = replace(extension, source_bits=typ.source_type.bits)
        if extension != typ.extension:
            argument.type = replace(typ, extension=extension)
            changed = True
    return changed
