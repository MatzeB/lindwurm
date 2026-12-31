"""Recognize ordinary memory intrinsics and expand bounded constant sizes.

`rewrite_memory_intrinsic()` rewrites unscheduled generic MIR before vector
and scalar legalization. The policy supplies scalar/vector access types and
required alignments. Memcpy uses parallel load-to-store chains, joined at the
end; memset uses parallel stores. Memmove joins all reads before a serial
store chain because the ranges may overlap. Disabling parallel loads also
serializes reads and memcpy/memset chunks.
See doc/isel.md for eligibility, alignment and metadata rules.

Function-level layout queries require an owning MIR module.

`plan_memory_accesses()` is a pure chunk planner shared with late ABI copies.
It enforces the supplied alignments and store limit, with all accesses inside
the byte range. allow_overlap permits repeated bytes in the final chunk, not
aliasing between source and destination; consumers still choose memcpy versus
memmove ordering and handle plans that exceed the budget.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field
from functools import partial
from itertools import pairwise
from math import gcd

from ir.ir import Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.calls import builtin_name
from isel.generic_build import (
    build_constant,
    build_value,
    build_values,
    function_of,
)
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import BinOpProperties, CastProperties
from isel.memory_disambiguate import DisambiguationPolicy, stored_ranges
from isel.rewrite import RewriteContext, RewriteRule, rewrite_calls, rewrites_of
from llvm_ir.constant_bytes import constant_global_bytes
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantInt,
    ConstantVector,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.instructions import TailCallKind
from llvm_ir.types import IntegerType, PointerType, VectorType, typ_void
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties
from mir.mistate import input_state, join_states, type_state

MEMORY_INTRINSICS = ("llvm.memcpy.", "llvm.memmove.", "llvm.memset.")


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
    # Splits a copy's reads at the edges of the stores before it in its
    # block (split_at_stores()); None reads in the planned chunks.
    disambiguation: DisambiguationPolicy | None = None
    # Whether an integer chunk of a copy from constant data, given its
    # signed value and width, is stored as an immediate rather than loaded
    # from the source (LLVM's shouldConvertConstantLoadToIntImm()); None
    # stores every one as an immediate.
    immediate: Callable[[int, int], bool] | None = None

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


def plan_memory_accesses(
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


def split_at_stores(
    chunks: list[tuple[int, MemOpAccess]],
    stored: list[tuple[int, int]],
    source_alignment: int,
    destination_alignment: int,
    policy: MemoryLoweringPolicy,
) -> list[tuple[int, MemOpAccess]]:
    """Re-plan each chunk that a store before the copy writes only part of
    in pieces that end at the store's edges, so that every read is one the
    store can forward to, or none writes.

    A read of bytes that several earlier stores wrote, or one store only in
    part, waits until those stores retire instead of taking their data from
    the store buffer, on every x86 core since the Pentium Pro, as LLVM's
    X86AvoidStoreForwardingBlocks says. Reads one store covers completely
    stay as they are. The pieces of a split chunk come from the policy's
    accesses, planned as for a copy of their own; the store budget does
    not bound them.
    """
    edges = sorted({edge for range_ in stored for edge in range_})
    split: list[tuple[int, MemOpAccess]] = []
    for offset, access in chunks:
        end = offset + access.size
        inner = [edge for edge in edges if offset < edge < end]
        if not inner:
            split.append((offset, access))
            continue
        bounds = [offset, *inner, end]
        for start, stop in pairwise(bounds):
            pieces = plan_memory_accesses(
                stop - start,
                gcd(source_alignment, start),
                gcd(destination_alignment, start),
                policy,
                stop - start,
            )
            assert pieces is not None
            split.extend((start + at, piece) for at, piece in pieces)
    return split


def memory_intrinsic_routine(
    value: Operation, size_bits: int, *, allow_volatile: bool = False
) -> str | None:
    """Match nonvolatile address-space-zero calls with lengths <= size_bits,
    volatile ones too with `allow_volatile`.

    Shared by MIR expansion and the libcall fallback. Unsupported overloads,
    bundles and calling conventions need their own lowering; malformed types
    on a recognized overload are errors. Operands come from the current MIR.
    The `.inline` variants, which must not call the library, are
    `inline_memory_intrinsic_routine()`'s.
    """
    return _memory_intrinsic(
        value, size_bits, inline=False, is_volatile=None if allow_volatile else False
    )


def inline_memory_intrinsic_routine(value: Operation, size_bits: int) -> str | None:
    """`memory_intrinsic_routine()` for `llvm.memcpy.inline` and
    `llvm.memset.inline`, which expand at every constant size."""
    return _memory_intrinsic(value, size_bits, inline=True)


def is_volatile_memcpy(value: Operation, size_bits: int) -> bool:
    """An ordinary or inline volatile copy the target can lower directly."""
    name = builtin_name(value)
    if not name.startswith("llvm.memcpy."):
        return False
    inline = name.startswith("llvm.memcpy.inline.")
    return (
        _memory_intrinsic(value, size_bits, inline=inline, is_volatile=True) == "memcpy"
    )


def _memory_intrinsic(
    value: Operation, size_bits: int, *, inline: bool, is_volatile: bool | None = False
) -> str | None:
    """`is_volatile` None matches either kind."""
    if value.name is not ops.I_BuiltinCall:
        return None
    arguments = g.call_arguments(value)
    types = [g.value_type(argument) for argument in arguments]
    volatile = g.int_constant(arguments[-1]) if arguments else None
    typ = g.call_properties(value).function_type.return_type
    function_type = g.call_properties(value).function_type
    bundles = g.call_properties(value).bundles
    convention = g.call_properties(value).calling_convention
    tail_kind = g.call_properties(value).tail_kind
    name = builtin_name(value)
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
        (is_volatile is not None and (volatile != 0) != is_volatile)
        or length_type.bits > size_bits
        or bundles
        or convention != 0
        or tail_kind is TailCallKind.MUSTTAIL
    ):
        return None
    return routine


@dataclass(slots=True)
class Context:
    anchor: Operation = field(repr=False)
    index_type: IntegerType
    fills: dict[IntegerType | VectorType, Value] = field(
        default_factory=dict, repr=False
    )


def _constant(ctx: Context, constant: Constant) -> Value:
    return build_constant(function_of(ctx.anchor), constant)


def _address(ctx: Context, base: Value, offset: int) -> Value:
    if offset == 0:
        return base
    index = _constant(ctx, ConstantInt(ctx.index_type, offset))
    return build_value(
        ctx.anchor.block,
        I_PtrAdd,
        g.value_type(base),
        (base, index),
        MIOperationProperties(),
    )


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
            inserted = build_value(
                ctx.anchor.block,
                ops.I_InsertElement,
                typ,
                (undefined, scalar, zero),
                MIOperationProperties(),
            )
            mask = _constant(
                ctx,
                ConstantAggregateZero(VectorType(IntegerType(32), typ.num_elements)),
            )
            value = build_value(
                ctx.anchor.block,
                ops.I_ShuffleVector,
                typ,
                (inserted, undefined, mask),
                MIOperationProperties(),
            )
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
            value = build_value(
                ctx.anchor.block,
                ops.I_Trunc,
                typ,
                (ctx.fills[larger],),
                CastProperties(),
            )
        else:
            byte = build_value(
                ctx.anchor.block,
                ops.I_ZExt,
                typ,
                (source,),
                CastProperties(),
            )
            multiplier = _constant(ctx, ConstantInt(typ, ((1 << typ.bits) - 1) // 255))
            value = build_value(
                ctx.anchor.block,
                ops.I_Mul,
                typ,
                (byte, multiplier),
                BinOpProperties(),
            )
    ctx.fills[typ] = value
    return value


def _source_constants(
    source: Value,
    chunks: list[tuple[int, MemOpAccess]],
    layout: DataLayout,
    policy: MemoryLoweringPolicy,
) -> dict[int, Constant]:
    """Chunks whose bytes come from a constant initializer, by index.

    Integer chunks become immediates where the policy's `immediate` takes
    them; the others read the source. A vector chunk would have to be loaded
    from a constant pool instead, which is no better than reading the source,
    so only zeros replace a vector load, as in LLVM's getMemcpyLoadsAndStores.
    """
    address = g.constant_source(source, layout)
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
            number = int.from_bytes(data, "little", signed=True)
            if policy.immediate is None or policy.immediate(number, type.bits):
                constants[index] = ConstantInt(type, number)
        elif not any(data):
            constants[index] = ConstantAggregateZero(type)
    return constants


def _expand(
    call: Operation,
    routine: str,
    chunks: list[tuple[int, MemOpAccess]],
    layout: DataLayout,
    policy: MemoryLoweringPolicy,
    *,
    parallel_loads: bool,
) -> None:
    destination, source, _length = g.call_arguments(call)[:3]
    index_type = IntegerType(layout.index_size_bits())
    constants = (
        {} if routine == "memset" else _source_constants(source, chunks, layout, policy)
    )
    # Integer chunks of constant data the policy reads stay loads.
    declined = (
        {
            index
            for index, (_, access) in enumerate(chunks)
            if index not in constants and isinstance(access.type, IntegerType)
        }
        if policy.immediate is not None
        and routine != "memset"
        and g.constant_source(source, layout) is not None
        else set()
    )
    assert len(call.results) == 1 and call.results[0].type is type_state
    incoming = input_state(call)
    state = incoming
    ctx = Context(call, index_type, {IntegerType(8): source})
    source_alignment, destination_alignment = (
        g.argument_alignment(call, 1),
        g.argument_alignment(call, 0),
    )
    values: list[Value] = []
    reads: list[Value] = []
    if routine == "memmove":
        # Unknown overlap requires a snapshot of the complete source range.
        for index, (offset, access) in enumerate(chunks):
            if index in constants:
                values.append(_constant(ctx, constants[index]))
                continue
            value, state = build_values(
                ctx.anchor.block,
                ops.I_Load,
                (access.type, type_state),
                (_address(ctx, source, offset), incoming if parallel_loads else state),
                ops.LoadProperties(
                    align=gcd(source_alignment, offset), keep_constant=index in declined
                ),
            )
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
            value, state = build_values(
                ctx.anchor.block,
                ops.I_Load,
                (access.type, type_state),
                (_address(ctx, source, offset), state),
                ops.LoadProperties(
                    align=gcd(source_alignment, offset), keep_constant=index in declined
                ),
            )
        elif routine == "memset":
            value = _fill(ctx, source, access.type)
        else:
            value = values[index]
        (state,) = build_values(
            ctx.anchor.block,
            ops.I_Store,
            (type_state,),
            (value, _address(ctx, destination, offset), state),
            ops.StoreProperties(align=gcd(destination_alignment, offset)),
        )
        writes.append(state)
    if parallel_stores:
        state = join_states(call.block, writes, fallback=incoming)
    replace_uses_with(call.results[0], state)
    invalidate_operation(call)


def rewrite_memory_intrinsic(
    ctx: RewriteContext,
    call: Operation,
    policy: MemoryLoweringPolicy,
    *,
    parallel_loads: bool,
) -> bool:
    """Plan and expand one bounded memory call; leave unsupported calls alone.

    Inline variants ignore store budgets, zero bytes only forward state, and
    non-integral-pointer modules retain copies to preserve external state.
    """
    layout = ctx.function.data_layout
    pointer_bits = layout.pointer_size_bits()
    routine = memory_intrinsic_routine(call, pointer_bits)
    inline = routine is None
    if inline:
        routine = inline_memory_intrinsic_routine(call, pointer_bits)
    if routine is None:
        return False
    length = g.call_arguments(call)[2]
    length_type = g.value_type(length)
    assert isinstance(length_type, IntegerType)
    constant = g.int_constant(length)
    if constant is None:
        return False
    size = constant & ((1 << length_type.bits) - 1)
    if size >= 1 << (layout.index_size_bits() - 1) or (
        not inline and (policy.max_bytes == 0 or size > policy.max_bytes)
    ):
        return False
    if layout.non_integral_address_spaces and routine != "memset":
        return False
    destination_alignment = g.argument_alignment(call, 0)
    source_alignment = (
        destination_alignment if routine == "memset" else g.argument_alignment(call, 1)
    )
    limit = (
        size
        if inline
        else policy.max_set_stores
        if routine == "memset"
        else policy.max_copy_stores
    )
    chunks = plan_memory_accesses(
        size, source_alignment, destination_alignment, policy, limit
    )
    if chunks is None:
        return False
    if routine != "memset" and policy.disambiguation is not None:
        stored = stored_ranges(
            g.call_arguments(call)[1],
            size,
            input_state(call),
            layout,
            policy.disambiguation,
        )
        chunks = split_at_stores(
            chunks, stored, source_alignment, destination_alignment, policy
        )
    _expand(call, routine, chunks, layout, policy, parallel_loads=parallel_loads)
    return True


def memory_intrinsic_rule(
    policy: MemoryLoweringPolicy, *, parallel_loads: bool = True
) -> RewriteRule[RewriteContext]:
    """The rule for ordinary and inline memory intrinsics under `policy`."""
    return RewriteRule(
        partial(rewrite_memory_intrinsic, policy=policy, parallel_loads=parallel_loads),
        callee_prefixes=MEMORY_INTRINSICS,
    )


def lower_memory_intrinsics(
    function: MIFunction, policy: MemoryLoweringPolicy, *, parallel_loads: bool = True
) -> bool:
    """Apply only the ordinary and inline memory-intrinsic rewrite family."""
    rewrites = rewrites_of(memory_intrinsic_rule(policy, parallel_loads=parallel_loads))
    return rewrite_calls(rewrites, RewriteContext(function))
