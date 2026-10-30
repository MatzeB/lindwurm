"""Recognize ordinary memory intrinsics and expand bounded constant sizes.

`lower_memory_intrinsics()` rewrites unscheduled generic MIR before vector
and scalar legalization. The policy supplies scalar/vector access types and
required alignments. Memcpy uses parallel load-to-store chains, joined at the
end; memset uses parallel stores. Memmove joins all reads before a serial
store chain because the ranges may overlap. Disabling parallel loads also
serializes reads and memcpy/memset chunks.
See doc/isel.md for eligibility, alignment and metadata rules.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from math import gcd

from ir.ir import Operation, OperationName, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import GenericAttributes, LLVMValueType
from isel.rewrite import as_value, insert_before
from llvm_ir.constant_bytes import constant_global_address, constant_global_bytes
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantInt,
    ConstantVector,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.globals import GlobalVariable
from llvm_ir.instructions import TailCallKind
from llvm_ir.types import IntegerType, PointerType, Type, VectorType, typ_void
from mir.mifunction import MIFunction
from mir.mistate import type_state
from mir.state_join import join_states


@dataclass(slots=True, frozen=True)
class MemOpAccess:
    """A legal, profitable type at or above minimum_alignment.

    Integer scalars and fixed integer vectors have no padding or pointer state.
    Widths are powers of two bytes. Vector width is not capped by this pass.
    """

    type: IntegerType | VectorType
    minimum_alignment: int = 1

    def __post_init__(self) -> None:
        type = self.type
        element = type.element_type if isinstance(type, VectorType) else type
        if (
            not isinstance(element, IntegerType)
            or element.bits < 8
            or element.bits & (element.bits - 1)
            or (
                isinstance(type, VectorType)
                and (
                    type.scalable
                    or type.num_elements < 1
                    or type.num_elements & (type.num_elements - 1)
                )
            )
            or self.minimum_alignment < 1
            or self.minimum_alignment & (self.minimum_alignment - 1)
        ):
            raise ValueError("Invalid memory access type or alignment")

    @property
    def size(self) -> int:
        type = self.type
        if isinstance(type, IntegerType):
            return type.bits // 8
        assert isinstance(type.element_type, IntegerType)
        return type.num_elements * type.element_type.bits // 8


SCALAR_ACCESSES = tuple(MemOpAccess(IntegerType(bits)) for bits in (64, 32, 16, 8))


@dataclass(slots=True, frozen=True)
class MemoryLoweringPolicy:
    """Byte/store budgets and descending access types; zero bytes disables.

    With allow_overlap, the target also promises that accesses at the supplied
    minimum alignments are fast enough to repeat bytes in the final chunk.
    """

    max_bytes: int = 64
    accesses: tuple[MemOpAccess, ...] = SCALAR_ACCESSES
    max_copy_stores: int = 8
    max_set_stores: int = 16
    allow_overlap: bool = False

    def __post_init__(self) -> None:
        if (
            self.max_bytes < 0
            or self.max_copy_stores < 0
            or self.max_set_stores < 0
            or not self.accesses
            or self.accesses[-1] != MemOpAccess(IntegerType(8))
            or any(
                a.size <= b.size
                for a, b in zip(self.accesses, self.accesses[1:], strict=False)
            )
        ):
            raise ValueError("Invalid memory lowering policy")


def _aligned(access: MemOpAccess, at: int, source: int, destination: int) -> bool:
    return min(gcd(source, at), gcd(destination, at)) >= access.minimum_alignment


def _chunks(
    size: int,
    source_alignment: int,
    destination_alignment: int,
    policy: MemoryLoweringPolicy,
    limit: int,
) -> list[tuple[int, MemOpAccess]] | None:
    """Plan every access before mutation, including any overlapping last
    chunk: one that replaces several smaller accesses, or a vector whose
    rest no integer access covers, as LLVM's findOptimalMemOpLowering does
    (a memset then needs no second splat)."""
    chunks: list[tuple[int, MemOpAccess]] = []
    offset = 0
    first = 0
    widest_integer = max(
        (a.size for a in policy.accesses if isinstance(a.type, IntegerType)),
        default=1,
    )

    while offset < size:
        remaining = size - offset
        for index in range(first, len(policy.accesses)):
            access = policy.accesses[index]
            width = access.size
            if width <= remaining and _aligned(
                access, offset, source_alignment, destination_alignment
            ):
                chunks.append((offset, access))
                offset += width
                first = index
                break
            if (
                policy.allow_overlap
                and chunks
                and width > remaining
                and index + 1 < len(policy.accesses)
                and (
                    policy.accesses[index + 1].size < remaining
                    or (
                        isinstance(access.type, VectorType)
                        and remaining > widest_integer
                    )
                )
                and _aligned(
                    access, size - width, source_alignment, destination_alignment
                )
            ):
                chunks.append((size - width, access))
                offset = size
                break
        else:
            raise AssertionError("Policy must provide an unaligned byte access")
        if len(chunks) > limit:
            return None
    return chunks


def memory_intrinsic_routine(value: Operation, size_bits: int) -> str | None:
    """Match nonvolatile address-space-zero calls with lengths <= size_bits.

    Shared by MIR expansion and the libcall fallback. Unsupported overloads,
    bundles and calling conventions need their own lowering; malformed types
    on a recognized overload are errors. Operands come from the current MIR.
    The `.inline` variants, which must not call the library, are
    `inline_memory_intrinsic_routine()`'s.
    """
    return _memory_intrinsic(value, size_bits, inline=False)


def inline_memory_intrinsic_routine(value: Operation, size_bits: int) -> str | None:
    """`memory_intrinsic_routine()` for `llvm.memcpy.inline` and
    `llvm.memset.inline`, which expand at every constant size."""
    return _memory_intrinsic(value, size_bits, inline=True)


def _memory_intrinsic(value: Operation, size_bits: int, *, inline: bool) -> str | None:
    if value.name is not ops.I_Call:
        return None
    target = g.payload(value.operands[0].value)
    arguments = g.call_arguments(value)
    types = [g.value_type(argument) for argument in arguments]
    volatile = g.int_constant(arguments[-1]) if arguments else None
    typ = g.attr(value, "function_type").return_type
    function_type = g.attr(value, "function_type")
    bundles = g.attr(value, "bundles")
    convention = g.attr(value, "calling_convention")
    tail_kind = g.attr(value, "tail_kind")
    if not isinstance(target, Function):
        return None
    name = target.name or ""
    parts = name.split(".")
    if len(parts) < 3 or parts[0] != "llvm":
        return None
    routine = parts[1]
    if routine not in (
        ("memcpy", "memset") if inline else ("memcpy", "memmove", "memset")
    ):
        return None
    pointer_suffix = "p0" if routine == "memset" else "p0.p0"
    variant = f"{routine}.inline" if inline else routine
    prefix = f"llvm.{variant}.{pointer_suffix}.i"
    if not name.startswith(prefix) or not name[len(prefix) :].isdigit():
        return None
    length_type = IntegerType(int(name[len(prefix) :]))
    expected = [
        PointerType(0),
        IntegerType(8) if routine == "memset" else PointerType(0),
        length_type,
        IntegerType(1),
    ]
    if (
        typ is not typ_void
        or types != expected
        or function_type.variable_arguments
        or volatile is None
    ):
        raise ValueError(f"Invalid memory intrinsic {name}")
    if (
        volatile != 0
        or length_type.bits > size_bits
        or bundles
        or convention != 0
        or tail_kind is TailCallKind.MUSTTAIL
    ):
        return None
    return routine


def _alignment(call: Operation, index: int) -> int:
    attributes = g.attr(call, "argument_attributes", ())
    if index < len(attributes):
        for attribute in attributes[index]:
            if attribute.name == "align":
                assert isinstance(attribute.argument, int)
                return attribute.argument
    return 1


@dataclass(slots=True)
class Context:
    anchor: Operation = field(repr=False)
    index_type: IntegerType
    fills: dict[IntegerType | VectorType, Value] = field(
        default_factory=dict, repr=False
    )


def _emit(
    ctx: Context,
    name: OperationName,
    typ: Type,
    operands: tuple[Value, ...],
    *,
    state: Value | None = None,
    align: int | None = None,
) -> Operation:
    anchor = ctx.anchor
    attributes: dict[str, object] = {"flags": 0}
    if align is not None:
        attributes.update(align=align, volatile=False, ordering=None, elementwise=False)
    result = Operation(
        name, anchor.block, GenericAttributes(attributes, anchor.properties)
    )
    for value in operands:
        result.add_operand(value)
    if typ is not typ_void:
        result.add_result(LLVMValueType(typ))
    if state is not None:
        result.add_operand(state)
        result.add_result(type_state)
    anchor.block.operations.insert(anchor.block.operations.index(anchor), result)
    return result


def _constant(ctx: Context, constant: Constant) -> Value:
    value = as_value(ctx.anchor.block, constant)
    insert_before(ctx.anchor, value)
    return value


def _address(ctx: Context, base: Value, offset: int) -> Value:
    if offset == 0:
        return base
    index = _constant(ctx, ConstantInt(ctx.index_type, offset))
    return _emit(ctx, ops.I_PtrAdd, g.value_type(base), (base, index)).results[0]


def _fill(ctx: Context, source: Value, typ: IntegerType | VectorType) -> Value:
    if typ in ctx.fills:
        return ctx.fills[typ]
    value: Value
    if isinstance(typ, VectorType):
        element = typ.element_type
        assert isinstance(element, IntegerType)
        scalar = _fill(ctx, source, element)
        constant = g.int_constant(scalar)
        if constant is not None:
            lane = ConstantInt(element, constant)
            value = _constant(ctx, ConstantVector(typ, [lane] * typ.num_elements))
        else:
            undefined = _constant(ctx, UndefValue(typ))
            zero = _constant(ctx, ConstantInt(IntegerType(32), 0))
            inserted = _emit(
                ctx, ops.I_InsertElement, typ, (undefined, scalar, zero)
            ).results[0]
            mask = _constant(
                ctx,
                ConstantAggregateZero(VectorType(IntegerType(32), typ.num_elements)),
            )
            value = _emit(
                ctx, ops.I_ShuffleVector, typ, (inserted, undefined, mask)
            ).results[0]
    elif (constant := g.int_constant(source)) is not None:
        bits = (constant & 255) * ((1 << typ.bits) - 1) // 255
        if bits >= 1 << (typ.bits - 1):
            bits -= 1 << typ.bits
        value = _constant(ctx, ConstantInt(type=typ, value=bits))
    else:
        larger = next(
            (t for t in ctx.fills if isinstance(t, IntegerType) and t.bits > typ.bits),
            None,
        )
        if larger is not None:
            value = _emit(ctx, ops.I_Trunc, typ, (ctx.fills[larger],)).results[0]
        else:
            byte = _emit(ctx, ops.I_ZExt, typ, (source,)).results[0]
            multiplier = _constant(ctx, ConstantInt(typ, ((1 << typ.bits) - 1) // 255))
            value = _emit(ctx, ops.I_Mul, typ, (byte, multiplier)).results[0]
    ctx.fills[typ] = value
    return value


def constant_source(
    source: Value, layout: DataLayout, depth: int = 0
) -> tuple[GlobalVariable, int] | None:
    """The constant global and offset a copy reads from, if known."""
    target = g.payload(source)
    if isinstance(target, Constant):
        return constant_global_address(target, layout)
    if depth < 8 and g.matches(source, ops.I_PtrAdd):
        operands = g.defining_op(source)
        assert operands is not None
        base, amount = (operand.value for operand in operands.operands[:2])
        offset = g.int_constant(amount)
        if offset is None:
            return None
        address = constant_source(base, layout, depth + 1)
        if address is not None:
            return address[0], address[1] + offset
    return None


def _source_constants(
    source: Value, chunks: list[tuple[int, MemOpAccess]], layout: DataLayout
) -> dict[int, Constant]:
    """Chunks whose bytes come from a constant initializer, by index.

    Integer chunks become immediates. A vector chunk would have to be loaded
    from a constant pool instead, which is no better than reading the source,
    so only zeros replace a vector load, as in LLVM's getMemcpyLoadsAndStores.
    """
    address = constant_source(source, layout)
    if address is None:
        return {}
    variable, base = address
    constants: dict[int, Constant] = {}
    for index, (offset, access) in enumerate(chunks):
        data = constant_global_bytes(variable, base + offset, access.size, layout)
        if data is None:
            return {}
        type = access.type
        if isinstance(type, IntegerType):
            constants[index] = ConstantInt(
                type, int.from_bytes(data, "little", signed=True)
            )
        elif not any(data):
            constants[index] = ConstantAggregateZero(type)
    return constants


def _expand(
    call: Operation,
    routine: str,
    chunks: list[tuple[int, MemOpAccess]],
    layout: DataLayout,
    *,
    parallel_loads: bool,
) -> None:
    destination, source, _length = g.call_arguments(call)[:3]
    index_type = IntegerType(layout.index_size_bits())
    constants = {} if routine == "memset" else _source_constants(source, chunks, layout)
    inputs = [
        operand.value for operand in call.operands if operand.value.type is type_state
    ]
    assert len(inputs) == 1
    assert len(call.results) == 1 and call.results[0].type is type_state
    incoming = inputs[0]
    state = incoming
    ctx = Context(call, index_type, {IntegerType(8): source})
    source_alignment, destination_alignment = _alignment(call, 1), _alignment(call, 0)
    values: list[Value] = []
    reads: list[Value] = []
    if routine == "memmove":
        # Unknown overlap requires a snapshot of the complete source range.
        for index, (offset, access) in enumerate(chunks):
            if index in constants:
                values.append(_constant(ctx, constants[index]))
                continue
            load = _emit(
                ctx,
                ops.I_Load,
                access.type,
                (_address(ctx, source, offset),),
                state=incoming if parallel_loads else state,
                align=gcd(source_alignment, offset),
            )
            value, state = load.results
            values.append(value)
            reads.append(state)
        if parallel_loads:
            state = join_states(call.block, reads, fallback=incoming)
    writes: list[Value] = []
    parallel_stores = parallel_loads and routine != "memmove"
    for index, (offset, access) in enumerate(chunks):
        if parallel_stores:
            state = incoming
        if index in constants and routine == "memcpy":
            value = _constant(ctx, constants[index])
        elif routine == "memcpy":
            load = _emit(
                ctx,
                ops.I_Load,
                access.type,
                (_address(ctx, source, offset),),
                state=state,
                align=gcd(source_alignment, offset),
            )
            value, state = load.results
        elif routine == "memset":
            value = _fill(ctx, source, access.type)
        else:
            value = values[index]
        store = _emit(
            ctx,
            ops.I_Store,
            typ_void,
            (value, _address(ctx, destination, offset)),
            state=state,
            align=gcd(destination_alignment, offset),
        )
        state = store.results[0]
        writes.append(state)
    if parallel_stores:
        state = join_states(call.block, writes, fallback=incoming)
    replace_uses_with(call.results[0], state)
    invalidate_operation(call)


def lower_memory_intrinsics(
    function: MIFunction,
    policy: MemoryLoweringPolicy,
    *,
    parallel_loads: bool = True,
) -> bool:
    """Expand bounded memory calls using current MIR data and state operands.

    Run before vector and scalar legalization. No access extends past the
    requested length. The `.inline` variants expand at every constant size,
    whatever the policy's limits, as LLVM's `AlwaysInline`. Zero bytes
    forward incoming state without touching either pointer.
    Non-integral-pointer modules keep copies: integer accesses cannot
    preserve external pointer state. All eligibility/budget checks precede
    mutation of a call; unsupported calls remain available to libcall
    lowering.
    """
    data_layout = function.data_layout
    specification = data_layout.specification
    if isinstance(specification, bytes):
        specification = specification.decode("ascii")
    non_integral = any(part.startswith("ni:") for part in specification.split("-"))
    index_type = IntegerType(data_layout.index_size_bits())
    changed = False
    for block in function:
        for call in tuple(block.operations):
            pointer_bits = data_layout.pointer_size_bits()
            routine = memory_intrinsic_routine(call, pointer_bits)
            inline = routine is None
            if inline:
                routine = inline_memory_intrinsic_routine(call, pointer_bits)
            if routine is None:
                continue
            length = g.call_arguments(call)[2]
            length_type = g.value_type(length)
            assert isinstance(length_type, IntegerType)
            constant = g.int_constant(length)
            if constant is None:
                continue
            size = constant & ((1 << length_type.bits) - 1)
            if size >= 1 << (index_type.bits - 1) or (
                not inline and (policy.max_bytes == 0 or size > policy.max_bytes)
            ):
                continue
            if non_integral and routine != "memset":
                continue
            destination_alignment = _alignment(call, 0)
            source_alignment = (
                destination_alignment if routine == "memset" else _alignment(call, 1)
            )
            if inline:
                limit = size
            elif routine == "memset":
                limit = policy.max_set_stores
            else:
                limit = policy.max_copy_stores
            chunks = _chunks(
                size, source_alignment, destination_alignment, policy, limit
            )
            if chunks is None:
                continue
            _expand(call, routine, chunks, data_layout, parallel_loads=parallel_loads)
            changed = True
    return changed
