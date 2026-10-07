"""Facts about generic MIR values, after LLVM's ValueTracking.

`is_known_nonzero()` (isKnownNonZero) and `is_known_non_equal()`
(isKnownNonEqual) look through the operations LLVM's versions understand,
to depth 6. `implies_poison()` is impliesPoison. `underlying_objects()`
and `object_size()` find what a pointer points into, for pointer
comparisons. Function arguments are read through the context's LLVM
function.
"""

from __future__ import annotations

from ir.ir import Operation, OperationName, Value
from isel.generic_ops import (
    I_Add,
    I_AddrSpaceCast,
    I_Alloca,
    I_And,
    I_AShr,
    I_BitCast,
    I_Call,
    I_GetElementPtr,
    I_Global,
    I_ICmp,
    I_IntToPtr,
    I_Load,
    I_LShr,
    I_Mul,
    I_Or,
    I_PtrAdd,
    I_PtrToInt,
    I_SDiv,
    I_Select,
    I_SExt,
    I_Shl,
    I_Sub,
    I_Trunc,
    I_UDiv,
    I_Xor,
    I_ZExt,
    LLVMSource,
)
from llvm_ir.attributes import Attribute
from llvm_ir.constants import (
    Constant,
    ConstantInt,
    ConstantPointerNull,
    PoisonValue,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.function import Argument, Function
from llvm_ir.gep import signed_index
from llvm_ir.globals import GlobalValue, GlobalVariable
from llvm_ir.instructions import (
    FLAG_DISJOINT,
    FLAG_EXACT,
    FLAG_NSW,
    FLAG_NUW,
    FLAG_SAMESIGN,
    Alloca,
    GetElementPtr,
)
from llvm_ir.linkage import Linkage
from llvm_ir.types import (
    ArrayType,
    IntegerType,
    PointerType,
    StructType,
    Type,
    VectorType,
)
from llvm_ir.types import Type as LLVMType
from llvm_ir.unnamed_addr import UnnamedAddr
from llvm_ir.visibility import Visibility
from mir.mistate import type_state

from .binary import POISON_FLAGS, is_known_negation
from .constant_range import annotated_range
from .context import (
    SimplifyContext,
    Term,
    as_constant,
    entry_argument,
    incoming,
    int_lanes,
    intrinsic,
    phi_block,
    producer,
    property_flags,
    same,
    scalar,
    signed,
    splat,
    term_type,
)
from .known_bits import known_bits

MAX_DEPTH = 6


def _attributes(argument: Argument) -> list[Attribute]:
    return [attribute for attribute in argument.attributes if not attribute.is_string]


def argument_attribute(argument: Argument, name: str) -> Attribute | None:
    for attribute in _attributes(argument):
        if attribute.name == name:
            return attribute
    return None


def null_is_valid(ctx: SimplifyContext, typ: Type | None) -> bool:
    """LLVM's NullPointerIsDefined: always outside address space 0."""
    pointer = None if typ is None else scalar(typ)
    if isinstance(pointer, PointerType) and pointer.address_space_id != 0:
        return True
    return ctx.null_pointer_is_valid


def global_value(term: Term) -> GlobalValue | None:
    constant = as_constant(term)
    if isinstance(constant, GlobalValue):
        return constant
    owner = None if isinstance(term, Constant) else term.owner
    if owner is not None and owner.name is I_Global:
        assert isinstance(owner, Operation)
        source = owner.properties
        if isinstance(source, LLVMSource) and isinstance(source.value, GlobalValue):
            return source.value
    return None


def _constant_nonzero(constant: Constant) -> bool:
    lanes = int_lanes(constant)
    if lanes is not None:
        defined = [lane for lane in lanes if not isinstance(lane, PoisonValue)]
        return bool(defined) and all(
            isinstance(lane, int) and lane != 0 for lane in defined
        )
    return False


def _range_excludes_zero(ctx: SimplifyContext, term: Term) -> bool:
    annotated = annotated_range(ctx, term)
    return annotated is not None and not annotated.contains_value(0)


def is_known_nonzero(ctx: SimplifyContext, term: Term, depth: int = 0) -> bool:
    """LLVM's isKnownNonZero."""
    constant = as_constant(term)
    typ = term_type(term)
    if constant is not None:
        if isinstance(constant, ConstantPointerNull | UndefValue):
            return False
        glob = global_value(term)
        if glob is not None:
            return glob.linkage is not Linkage.EXTERNAL_WEAK and not null_is_valid(
                ctx, typ
            )
        return _constant_nonzero(constant)
    glob = global_value(term)
    if glob is not None:
        return glob.linkage is not Linkage.EXTERNAL_WEAK and not null_is_valid(ctx, typ)
    if depth >= MAX_DEPTH:
        return False
    assert not isinstance(term, Constant)
    argument = entry_argument(ctx, term)
    if argument is not None:
        if argument_attribute(argument, "nonnull") is not None:
            return True
        dereferenceable = argument_attribute(argument, "dereferenceable")
        if (
            dereferenceable is not None
            and isinstance(dereferenceable.argument, int)
            and dereferenceable.argument > 0
            and not null_is_valid(ctx, typ)
        ):
            return True
    if _range_excludes_zero(ctx, term):
        return True
    known = known_bits(term, depth)
    if known is not None and known.one:
        return True
    if phi_block(term) is not None:
        values = [value for _source, value in incoming(term) if value is not term]
        return bool(values) and all(
            is_known_nonzero(ctx, value, MAX_DEPTH - 1) for value in values
        )
    operation = term.owner
    if not isinstance(operation, Operation):
        return False
    return _operation_nonzero(ctx, operation, depth + 1)


def _operation_nonzero(ctx: SimplifyContext, operation: Operation, depth: int) -> bool:
    name = operation.name
    operands = [o.value for o in operation.operands]
    flags = property_flags(operation.properties)
    nonzero = is_known_nonzero
    if name is I_Alloca:
        source = operation.properties
        return (
            isinstance(source, LLVMSource)
            and isinstance(source.value, Alloca)
            and not null_is_valid(ctx, source.value.type)
        )
    if name is I_GetElementPtr or name is I_PtrAdd:
        # An inbounds or nuw GEP of a nonnull pointer stays nonnull.
        source = operation.properties
        inbounds = False
        if isinstance(source, LLVMSource) and isinstance(source.value, GetElementPtr):
            inbounds = source.value.inbounds or source.value.nuw
        if name is I_PtrAdd:
            inbounds = bool(flags & FLAG_NUW)
        result = operation.results[0]
        return (
            inbounds
            and not null_is_valid(ctx, term_type(result))
            and nonzero(ctx, operands[0], depth)
        )
    if name is I_BitCast:
        return nonzero(ctx, operands[0], depth)
    if name in (I_PtrToInt, I_IntToPtr):
        source_type = term_type(operands[0])
        result_type = term_type(operation.results[0])
        if (
            source_type is not None
            and result_type is not None
            and _width(ctx, source_type) <= _width(ctx, result_type)
        ):
            return nonzero(ctx, operands[0], depth)
        return False
    if name is I_Or:
        return nonzero(ctx, operands[0], depth) or nonzero(ctx, operands[1], depth)
    if name in (I_SExt, I_ZExt):
        return nonzero(ctx, operands[0], depth)
    if name is I_Trunc:
        return bool(flags & (FLAG_NUW | FLAG_NSW)) and nonzero(ctx, operands[0], depth)
    if name is I_Shl:
        return bool(flags & (FLAG_NUW | FLAG_NSW)) and nonzero(ctx, operands[0], depth)
    if name in (I_LShr, I_AShr):
        if flags & FLAG_EXACT:
            return nonzero(ctx, operands[0], depth)
        known = known_bits(operands[0], depth)
        return bool(
            name is I_AShr and known is not None and known.one >> (known.bits - 1)
        )
    if name in (I_UDiv, I_SDiv):
        return bool(flags & FLAG_EXACT) and nonzero(ctx, operands[0], depth)
    if name is I_Add:
        return _nonzero_add(ctx, operands[0], operands[1], flags, depth)
    if name is I_Sub:
        return is_known_non_equal(ctx, operands[0], operands[1], depth)
    if name is I_Xor:
        return is_known_non_equal(ctx, operands[0], operands[1], depth)
    if name is I_Mul:
        if flags & (FLAG_NSW | FLAG_NUW):
            return nonzero(ctx, operands[0], depth) and nonzero(ctx, operands[1], depth)
        left, right = known_bits(operands[0], depth), known_bits(operands[1], depth)
        return (
            left is not None
            and right is not None
            and bool(left.one & 1 and right.one & 1)
        )
    if name is I_Select:
        return nonzero(ctx, operands[1], depth) and nonzero(ctx, operands[2], depth)
    if name is I_Load:
        source = operation.properties
        metadata = (
            getattr(source.value, "metadata", ())
            if isinstance(source, LLVMSource)
            else ()
        )
        return any(kind == "nonnull" for kind, _node in metadata)
    if name is I_Call:
        found = intrinsic(operation.results[0])
        if found is None:
            return _call_nonnull(operation)
        base, arguments, _ = found
        if base in ("llvm.abs", "llvm.bswap", "llvm.bitreverse", "llvm.ctpop"):
            return nonzero(ctx, arguments[0], depth)
        if base in ("llvm.umax", "llvm.uadd.sat"):
            return nonzero(ctx, arguments[0], depth) or nonzero(
                ctx, arguments[1], depth
            )
        if base in ("llvm.umin", "llvm.smin", "llvm.smax"):
            return nonzero(ctx, arguments[0], depth) and nonzero(
                ctx, arguments[1], depth
            )
        return False
    return False


def _call_nonnull(operation: Operation) -> bool:
    source = operation.properties
    call = source.value if isinstance(source, LLVMSource) else None
    attributes = tuple(getattr(call, "return_attributes", ()))
    return any(a.name == "nonnull" and not a.is_string for a in attributes)


def _width(ctx: SimplifyContext, typ: Type) -> int:
    element = scalar(typ)
    if isinstance(element, IntegerType):
        return element.bits
    if isinstance(element, PointerType):
        return ctx.layout.pointer_size_bits(element.address_space_id)
    return 0


def _nonzero_add(
    ctx: SimplifyContext, left: Term, right: Term, flags: int, depth: int
) -> bool:
    """LLVM's isNonZeroAdd."""
    if flags & FLAG_NUW:
        return is_known_nonzero(ctx, left, depth) or is_known_nonzero(ctx, right, depth)
    left_known, right_known = known_bits(left, depth), known_bits(right, depth)
    if left_known is None or right_known is None:
        return False
    sign = 1 << (left_known.bits - 1)
    if left_known.zero & sign and right_known.zero & sign:
        return is_known_nonzero(ctx, left, depth) or is_known_nonzero(ctx, right, depth)
    return bool(left_known.one & sign and right_known.one & sign)


def _invertible_operands(
    first: Operation, second: Operation
) -> tuple[Value, Value] | None:
    """LLVM's getInvertibleOperands: operands of two equal one-to-one
    operations that are equal exactly when the results are."""
    name = first.name
    if second.name is not name:
        return None
    a = [o.value for o in first.operands]
    b = [o.value for o in second.operands]
    first_flags = property_flags(first.properties)
    second_flags = property_flags(second.properties)
    if name in (I_Add, I_Sub, I_Xor):
        if same(a[0], b[0]):
            return a[1], b[1]
        if same(a[1], b[1]):
            return a[0], b[0]
        if name is not I_Sub:
            if same(a[0], b[1]):
                return a[1], b[0]
            if same(a[1], b[0]):
                return a[0], b[1]
        return None
    if name is I_Mul:
        factor = splat(a[1])
        both = first_flags & second_flags
        if factor and same(a[1], b[1]) and (both & FLAG_NUW or (both & FLAG_NSW)):
            return a[0], b[0]
        return None
    if name is I_Shl:
        both = first_flags & second_flags
        if same(a[1], b[1]) and both & (FLAG_NUW | FLAG_NSW):
            return a[0], b[0]
        return None
    if name in (I_AShr, I_LShr):
        if same(a[1], b[1]) and first_flags & second_flags & FLAG_EXACT:
            return a[0], b[0]
        return None
    if name in (I_SExt, I_ZExt):
        if term_type(a[0]) == term_type(b[0]):
            return a[0], b[0]
        return None
    return None


def _modifying_binop_of_nonzero(
    ctx: SimplifyContext, first: Term, second: Term, depth: int
) -> bool:
    """LLVM's isModifyingBinopOfNonZero: `first` is `second op N` with a
    nonzero N, for op `add`, `xor`, disjoint `or` and `sub`."""
    operation = None
    for name in (I_Add, I_Xor, I_Or, I_Sub):
        operation = producer(first, name)
        if operation is not None:
            break
    if operation is None:
        return False
    name = operation.name
    if name is I_Or and not property_flags(operation.properties) & FLAG_DISJOINT:
        return False
    a, b = (o.value for o in operation.operands)
    if same(second, a):
        other = b
    elif same(second, b) and name is not I_Sub:
        other = a
    else:
        return False
    return is_known_nonzero(ctx, other, depth + 1)


def _non_equal_scaled(
    ctx: SimplifyContext, first: Term, second: Term, name: OperationName, depth: int
) -> bool:
    """`second` is `first * C` (C not 0 or 1) or `first << C` (C not 0)
    without wrapping, and `first` is nonzero."""
    operation = producer(second, name)
    if operation is None:
        return False
    a, b = (o.value for o in operation.operands)
    constant = splat(b)
    if not same(a, first) or constant is None:
        return False
    if not property_flags(operation.properties) & (FLAG_NUW | FLAG_NSW):
        return False
    if name is I_Mul and constant in (0, 1):
        return False
    if name is I_Shl and constant == 0:
        return False
    return is_known_nonzero(ctx, first, depth + 1)


def is_known_non_equal(
    ctx: SimplifyContext, first: Term, second: Term, depth: int = 0
) -> bool:
    """LLVM's isKnownNonEqual."""
    if same(first, second):
        return False
    if term_type(first) != term_type(second) or depth >= MAX_DEPTH:
        return False
    left_constant, right_constant = as_constant(first), as_constant(second)
    if left_constant is not None and right_constant is not None:
        left_lanes, right_lanes = int_lanes(left_constant), int_lanes(right_constant)
        if left_lanes is not None and right_lanes is not None:
            return all(
                isinstance(x, int) and isinstance(y, int) and x != y
                for x, y in zip(left_lanes, right_lanes, strict=True)
            )
    first_operation = None if isinstance(first, Constant) else first.owner
    second_operation = None if isinstance(second, Constant) else second.owner
    if isinstance(first_operation, Operation) and isinstance(
        second_operation, Operation
    ):
        pair = _invertible_operands(first_operation, second_operation)
        if pair is not None:
            return is_known_non_equal(ctx, pair[0], pair[1], depth + 1)
    if _modifying_binop_of_nonzero(ctx, first, second, depth) or (
        _modifying_binop_of_nonzero(ctx, second, first, depth)
    ):
        return True
    for name in (I_Mul, I_Shl):
        if _non_equal_scaled(ctx, first, second, name, depth) or _non_equal_scaled(
            ctx, second, first, name, depth
        ):
            return True
    left, right = known_bits(first, depth), known_bits(second, depth)
    if (
        left is not None
        and right is not None
        and (left.zero & right.one or right.zero & left.one)
    ):
        return True
    for this, other in ((first, second), (second, first)):
        select = producer(this, I_Select)
        if select is not None and all(
            is_known_non_equal(ctx, select.operands[index].value, other, depth + 1)
            for index in (1, 2)
        ):
            return True
    left_cast, right_cast = producer(first, I_PtrToInt), producer(second, I_PtrToInt)
    if left_cast is not None and right_cast is not None:
        return is_known_non_equal(
            ctx, left_cast.operands[0].value, right_cast.operands[0].value, depth + 1
        )
    return False


def guaranteed_not_poison(term: Term) -> bool:
    """A constant without undefined lanes; LLVM's
    isGuaranteedNotToBePoison as far as constants go."""
    constant = as_constant(term)
    if constant is None or isinstance(constant, UndefValue):
        return False
    lanes = int_lanes(constant)
    if lanes is None:
        return isinstance(constant, ConstantInt | ConstantPointerNull)
    return not any(isinstance(lane, UndefValue) for lane in lanes)


def _propagating_operands(operation: Operation) -> list[Value]:
    """The operands poison in which makes the result poison."""
    name = operation.name
    if name is I_Select:
        return [operation.operands[0].value]
    if name is I_Call or name is I_Alloca:
        return []
    return [o.value for o in operation.operands if o.value.type is not type_state]


def directly_implies_poison(assumed: Term, term: Term, depth: int = 0) -> bool:
    """LLVM's directlyImpliesPoison."""
    if same(assumed, term):
        return True
    if depth >= 2 or isinstance(term, Constant):
        return False
    operation = term.owner
    if not isinstance(operation, Operation):
        return False
    return any(
        directly_implies_poison(assumed, value, depth + 1)
        for value in _propagating_operands(operation)
    )


def _can_create_poison(operation: Operation) -> bool:
    name = operation.name
    flags = property_flags(operation.properties)
    if name is I_ICmp:
        return bool(flags & FLAG_SAMESIGN)
    if name in (I_Shl, I_LShr, I_AShr, I_Call, I_UDiv, I_SDiv):
        return True
    return bool(flags & POISON_FLAGS)


def implies_poison(assumed: Term, term: Term, depth: int = 0) -> bool:
    """LLVM's impliesPoison: whether `assumed` being poison makes `term`
    poison."""
    if guaranteed_not_poison(assumed):
        return True
    if directly_implies_poison(assumed, term):
        return True
    if depth >= 2 or isinstance(assumed, Constant):
        return False
    operation = assumed.owner
    if not isinstance(operation, Operation) or _can_create_poison(operation):
        return False
    return all(
        implies_poison(value, term, depth + 1)
        for value in _propagating_operands(operation)
    )


def underlying_object(term: Term) -> Term:
    """LLVM's getUnderlyingObject: through GEPs, ptradds and pointer casts."""
    for _ in range(MAX_DEPTH):
        stepped = False
        for name in (I_GetElementPtr, I_PtrAdd, I_BitCast, I_AddrSpaceCast):
            operation = producer(term, name)
            if operation is not None:
                term = operation.operands[0].value
                stepped = True
                break
        if not stepped:
            return term
    return term


def underlying_objects(term: Term) -> list[Term]:
    """LLVM's getUnderlyingObjects: also through selects and PHIs."""
    result: list[Term] = []
    pending = [term]
    seen: list[Term] = []
    while pending and len(seen) < 6:
        value = underlying_object(pending.pop())
        if any(value is other for other in seen):
            continue
        seen.append(value)
        select = producer(value, I_Select)
        if select is not None:
            pending.extend((select.operands[1].value, select.operands[2].value))
            continue
        if phi_block(value) is not None:
            pending.extend(v for _source, v in incoming(value))
            continue
        result.append(value)
    if pending:
        result.extend(pending)
    return result


def is_alloca(term: Term) -> Alloca | None:
    operation = producer(term, I_Alloca)
    if operation is None:
        return None
    source = operation.properties
    if isinstance(source, LLVMSource) and isinstance(source.value, Alloca):
        return source.value
    return None


def global_variable(term: Term) -> GlobalVariable | None:
    glob = global_value(term)
    return glob if isinstance(glob, GlobalVariable) else None


def is_static_alloca(ctx: SimplifyContext, term: Term) -> bool:
    alloca = is_alloca(term)
    if alloca is None or ctx.function is None:
        return False
    operation = producer(term, I_Alloca)
    assert operation is not None
    count = as_constant(operation.operands[0].value)
    return operation.block is ctx.function.entry() and isinstance(count, ConstantInt)


def is_byval(ctx: SimplifyContext, term: Term) -> bool:
    argument = entry_argument(ctx, term)
    return argument is not None and argument_attribute(argument, "byval") is not None


def is_dereferenceable_argument(ctx: SimplifyContext, term: Term) -> bool:
    argument = entry_argument(ctx, term)
    return argument is not None and (
        argument_attribute(argument, "dereferenceable") is not None
    )


def is_noalias_call(term: Term) -> bool:
    """A call whose result is `noalias`: a fresh allocation."""
    operation = producer(term, I_Call)
    if operation is None:
        return False
    source = operation.properties
    call = source.value if isinstance(source, LLVMSource) else None
    attributes: list[Attribute] = list(getattr(call, "return_attributes", ()))
    callee = operation.operands[0].value.owner
    if callee.name is I_Global:
        assert isinstance(callee, Operation)
        callee_source = callee.properties
        if isinstance(callee_source, LLVMSource) and isinstance(
            callee_source.value, Function
        ):
            attributes += list(callee_source.value.return_attributes)
    return any(a.name == "noalias" and not a.is_string for a in attributes)


def is_alloc_like_call(term: Term) -> bool:
    """LLVM's isAllocLikeFn: a call of a function marked as allocating."""
    operation = producer(term, I_Call)
    if operation is None:
        return False
    callee = operation.operands[0].value.owner
    if callee.name is not I_Global:
        return False
    assert isinstance(callee, Operation)
    source = callee.properties
    if not isinstance(source, LLVMSource) or not isinstance(source.value, Function):
        return False
    function = source.value
    attributes = list(function.attributes)
    attributes += [a for group in function.attribute_groups for a in group.attributes]
    for attribute in attributes:
        if attribute.name == "allockind" and isinstance(attribute.argument, str):
            kinds = attribute.argument.strip('"').split(",")
            if "alloc" in kinds:
                return True
        if attribute.name == "allocsize":
            return True
    return False


def is_alloc_disjoint(ctx: SimplifyContext, term: Term) -> bool:
    """LLVM's isAllocDisjoint: storage no allocation call can return."""
    if is_alloca(term) is not None:
        return is_static_alloca(ctx, term)
    glob = global_value(term)
    if glob is not None:
        return (
            glob.linkage in (Linkage.INTERNAL, Linkage.PRIVATE)
            or glob.visibility in (Visibility.HIDDEN, Visibility.PROTECTED)
            or glob.unnamed_addr is UnnamedAddr.GLOBAL
        ) and getattr(glob, "thread_local_mode", None) is None
    return is_byval(ctx, term)


def object_size(ctx: SimplifyContext, term: Term) -> int | None:
    """The smallest size of what `term` points to (getObjectSize in Min
    mode): allocas, globals, byval and dereferenceable arguments."""
    layout = ctx.layout
    try:
        alloca = is_alloca(term)
        if alloca is not None:
            operation = producer(term, I_Alloca)
            assert operation is not None
            count = as_constant(operation.operands[0].value)
            if not isinstance(count, ConstantInt):
                return None
            return count.value * layout.alloc_size(alloca.allocated_type)
        variable = global_variable(term)
        if variable is not None:
            if variable.linkage is Linkage.EXTERNAL_WEAK:
                return None
            return layout.alloc_size(variable.value_type)
        argument = entry_argument(ctx, term)
        if argument is not None:
            byval = argument_attribute(argument, "byval")
            if byval is not None and isinstance(byval.argument, Type):
                return layout.alloc_size(byval.argument)
            dereferenceable = argument_attribute(argument, "dereferenceable")
            if dereferenceable is not None and isinstance(
                dereferenceable.argument, int
            ):
                return dereferenceable.argument
    except LayoutError:
        return None
    return None


_STRIPPED = frozenset((I_GetElementPtr, I_PtrAdd, I_AddrSpaceCast, I_BitCast))


def _constant_gep_offset(gep: GetElementPtr, layout: DataLayout) -> int | None:
    """The byte offset of a GEP whose indices are all constant, scalar or
    splat, also of vectors of pointers; None for any other."""
    indices = gep.operands[1:]
    typ: LLVMType = gep.source_element_type
    offset = 0
    try:
        for position, index in enumerate(indices):
            amount = splat(index) if isinstance(index, Constant) else None
            index_type = scalar(index.type)
            if amount is None or not isinstance(index_type, IntegerType):
                return None
            amount = signed_index(amount, index_type.bits)
            if position == 0:
                offset += amount * layout.alloc_size(typ)
            elif isinstance(typ, StructType):
                offset += layout.struct_layout(typ).field_offsets[amount]
                typ = typ.element_types[amount]
            elif isinstance(typ, (ArrayType, VectorType)):
                typ = typ.element_type
                offset += amount * layout.alloc_size(typ)
            else:
                return None
    except (LayoutError, IndexError):
        return None
    return offset


def strip_offsets(
    ctx: SimplifyContext, value: Value, *, inbounds_only: bool = False
) -> tuple[Value, int]:
    """The base of `value` and its constant byte offset, through GEPs and
    ptradds with constant offsets and through pointer casts, as LLVM's
    stripAndAccumulateConstantOffsets; `inbounds_only` stops at a GEP that
    is not inbounds."""
    offset = 0
    while True:
        operation = value.owner
        name = operation.name
        if name not in _STRIPPED:
            return value, offset
        assert isinstance(operation, Operation)
        if name is I_GetElementPtr:
            source = operation.properties
            assert isinstance(source, LLVMSource)
            gep = source.value
            assert isinstance(gep, GetElementPtr)
            if inbounds_only and not gep.inbounds:
                return value, offset
            constant = _constant_gep_offset(gep, ctx.layout)
            if constant is None:
                return value, offset
            offset += constant
        elif name is I_PtrAdd:
            if inbounds_only:
                return value, offset
            step = operation.operands[1].value
            amount, step_type = splat(step), term_type(step)
            if step_type is not None:
                step_type = scalar(step_type)
            if amount is None or not isinstance(step_type, IntegerType):
                return value, offset
            offset += signed(amount, step_type.bits)
        value = operation.operands[0].value


def _constant_power_of_two(term: Term, or_zero: bool) -> bool:
    constant = as_constant(term)
    lanes = None if constant is None else int_lanes(constant)
    if lanes is None:
        return False
    defined = [lane for lane in lanes if not isinstance(lane, PoisonValue)]
    return bool(defined) and all(
        isinstance(lane, int) and (lane & (lane - 1) == 0) and (lane != 0 or or_zero)
        for lane in defined
    )


def is_known_power_of_two(
    ctx: SimplifyContext, term: Term, or_zero: bool, depth: int = 0
) -> bool:
    """LLVM's isKnownToBeAPowerOfTwo (or zero, if `or_zero`)."""
    if _constant_power_of_two(term, or_zero):
        return True
    if isinstance(term, Constant):
        return False
    # 1 << X and SignMask >> X: the bit shifted out would be poison.
    shift = producer(term, I_Shl)
    if shift is not None and splat(shift.operands[0].value) == 1:
        return True
    shift = producer(term, I_LShr)
    bits = None
    typ = term_type(term)
    element = None if typ is None else scalar(typ)
    if isinstance(element, IntegerType):
        bits = element.bits
    if (
        shift is not None
        and bits is not None
        and splat(shift.operands[0].value) == 1 << (bits - 1)
    ):
        return True
    if depth >= MAX_DEPTH:
        return False
    depth += 1
    if phi_block(term) is not None:
        values = [value for _source, value in incoming(term) if value is not term]
        return bool(values) and all(
            is_known_power_of_two(ctx, value, or_zero, MAX_DEPTH - 1)
            for value in values
        )
    operation = term.owner
    if not isinstance(operation, Operation):
        return False
    name = operation.name
    operands = [o.value for o in operation.operands if o.value.type is not type_state]
    flags = property_flags(operation.properties)
    power = is_known_power_of_two
    if name is I_ZExt:
        return power(ctx, operands[0], or_zero, depth)
    if name is I_Trunc:
        return or_zero and power(ctx, operands[0], or_zero, depth)
    if name is I_Shl:
        if or_zero or flags & (FLAG_NUW | FLAG_NSW):
            return power(ctx, operands[0], or_zero, depth)
        return False
    if name is I_LShr:
        if or_zero or flags & FLAG_EXACT:
            return power(ctx, operands[0], or_zero, depth)
        return False
    if name is I_UDiv:
        return bool(flags & FLAG_EXACT) and power(ctx, operands[0], or_zero, depth)
    if name is I_Mul:
        return (
            power(ctx, operands[1], or_zero, depth)
            and power(ctx, operands[0], or_zero, depth)
            and (or_zero or is_known_nonzero(ctx, term, depth))
        )
    if name is I_And:
        if or_zero and (
            power(ctx, operands[1], True, depth) or power(ctx, operands[0], True, depth)
        ):
            return True
        if is_known_negation(operands[0], operands[1]):
            return or_zero or is_known_nonzero(ctx, operands[0], depth)
        return False
    if name is I_Select:
        return power(ctx, operands[1], or_zero, depth) and power(
            ctx, operands[2], or_zero, depth
        )
    if name is I_Call:
        found = intrinsic(term)
        if found is None:
            return False
        base, arguments, _ = found
        if base in ("llvm.umax", "llvm.umin", "llvm.smax", "llvm.smin"):
            return power(ctx, arguments[0], or_zero, depth) and power(
                ctx, arguments[1], or_zero, depth
            )
        if base in ("llvm.bitreverse", "llvm.bswap"):
            return power(ctx, arguments[0], or_zero, depth)
        return False
    return False
