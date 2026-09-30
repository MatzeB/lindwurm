"""Recognize ordinary memory intrinsics and expand bounded constant sizes.

`lower_memory_intrinsics()` mutates LLVM IR before state planning/selection.
The policy supplies legal scalar/vector types and their required alignments.
Copies read every chunk before writing, including for memmove.
See doc/isel.md for eligibility, alignment and metadata rules.
"""

from __future__ import annotations

from dataclasses import dataclass
from math import gcd

from ir.ir import Operation
from isel import generic as g
from isel import generic_ops
from llvm_ir.basic_block import Instruction
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantInt,
    ConstantVector,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.instructions import (
    Call,
    InsertElement,
    Load,
    Mul,
    PtrAdd,
    ShuffleVector,
    Store,
    TailCallKind,
    Trunc,
    ZExt,
)
from llvm_ir.transform import erase_instruction, insert_before
from llvm_ir.types import IntegerType, PointerType, VectorType, typ_void
from llvm_ir.values import Value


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


def _chunks(
    size: int,
    source_alignment: int,
    destination_alignment: int,
    policy: MemoryLoweringPolicy,
    limit: int,
) -> list[tuple[int, MemOpAccess]] | None:
    """Plan every access before mutation, including any overlapping last chunk."""
    chunks: list[tuple[int, MemOpAccess]] = []
    offset = 0
    first = 0

    def aligned(access: MemOpAccess, at: int) -> bool:
        return (
            min(gcd(source_alignment, at), gcd(destination_alignment, at))
            >= access.minimum_alignment
        )

    while offset < size:
        remaining = size - offset
        for index in range(first, len(policy.accesses)):
            access = policy.accesses[index]
            width = access.size
            if width <= remaining and aligned(access, offset):
                chunks.append((offset, access))
                offset += width
                first = index
                break
            if (
                policy.allow_overlap
                and chunks
                and width > remaining
                and index + 1 < len(policy.accesses)
                and policy.accesses[index + 1].size < remaining
                and aligned(access, size - width)
            ):
                chunks.append((size - width, access))
                offset = size
                break
        else:
            raise AssertionError("Policy must provide an unaligned byte access")
        if len(chunks) > limit:
            return None
    return chunks


def memory_intrinsic_routine(value: Value | Operation, size_bits: int) -> str | None:
    """Match nonvolatile address-space-zero calls with lengths <= size_bits.

    Shared by preparation and the libcall fallback. Unsupported overloads,
    bundles and calling conventions need their own lowering; malformed types
    on a recognized overload are errors.
    """
    if not isinstance(value, (Call, Operation)):
        return None
    if isinstance(value, Operation):
        if value.name is not generic_ops.I_Call:
            return None
        target = g.payload(value.operands[0].value)
        arguments = g.call_arguments(value)
        types = [g.value_type(argument) for argument in arguments]
        volatile = g.int_constant(arguments[-1])
        typ = g.value_type(value)
        function_type = g.attr(value, "function_type")
        bundles = g.attr(value, "bundles")
        convention = g.attr(value, "calling_convention")
        tail_kind = g.attr(value, "tail_kind")
    else:
        target = value.operands[Call.OP_target]
        arguments = value.arguments
        types = [argument.type for argument in arguments]
        volatile = (
            arguments[-1].value
            if arguments and isinstance(arguments[-1], ConstantInt)
            else None
        )
        typ = value.type
        function_type = value.function_type
        bundles = value.bundles
        convention = value.calling_convention
        tail_kind = value.tail_kind
    if not isinstance(target, Function):
        return None
    name = target.name or ""
    parts = name.split(".")
    if len(parts) < 3 or parts[0] != "llvm":
        return None
    routine = parts[1]
    if routine not in ("memcpy", "memmove", "memset"):
        return None
    pointer_suffix = "p0" if routine == "memset" else "p0.p0"
    prefix = f"llvm.{routine}.{pointer_suffix}.i"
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


def _alignment(call: Call, index: int) -> int:
    if index < len(call.argument_attributes):
        for attribute in call.argument_attributes[index]:
            if attribute.name == "align":
                assert isinstance(attribute.argument, int)
                return attribute.argument
    return 1


def lower_memory_intrinsics(
    function: Function, data_layout: DataLayout, policy: MemoryLoweringPolicy
) -> bool:
    """Expand eligible constant sizes at their original program position.

    No access extends past the requested length. Zero bytes remove the call
    without touching either pointer. Modules with non-integral pointers keep
    their copies: integer accesses cannot preserve external pointer state.
    """
    if policy.max_bytes == 0:
        return False
    specification = data_layout.specification
    if isinstance(specification, bytes):
        specification = specification.decode("ascii")
    non_integral = any(part.startswith("ni:") for part in specification.split("-"))
    instructions = [instruction for block in function for instruction in block]
    names = {
        value.name
        for value in [*function.arguments, *function.basic_blocks, *instructions]
    }
    serial = 0

    def emit(anchor: Call, new: Instruction) -> Instruction:
        nonlocal serial
        if new.type is not typ_void:
            while (name := f"mem.prep.{serial}") in names:
                serial += 1
            serial += 1
            names.add(name)
            new.name = name
        # Whole-copy metadata (notably tbaa.struct) does not describe a slice.
        new.metadata = [(kind, md) for kind, md in anchor.metadata if kind == "dbg"]
        insert_before(anchor, new)
        return new

    index_type = IntegerType(data_layout.index_size_bits())

    def address(anchor: Call, base: Value, offset: int) -> Value:
        if offset == 0:
            return base
        return emit(
            anchor, PtrAdd(None, base, ConstantInt(type=index_type, value=offset))
        )

    def fill(
        anchor: Call,
        source: Value,
        type: IntegerType | VectorType,
        fills: dict[IntegerType | VectorType, Value],
    ) -> Value:
        if type in fills:
            return fills[type]
        value: Value
        if isinstance(type, VectorType):
            element = type.element_type
            assert isinstance(element, IntegerType)
            scalar = fill(anchor, source, element, fills)
            if isinstance(scalar, ConstantInt):
                value = ConstantVector(type, [scalar] * type.num_elements)
            else:
                undefined = UndefValue(type)
                inserted = emit(
                    anchor,
                    InsertElement(
                        None,
                        undefined,
                        scalar,
                        ConstantInt(IntegerType(32), 0),
                    ),
                )
                mask = ConstantAggregateZero(
                    VectorType(IntegerType(32), type.num_elements)
                )
                value = emit(anchor, ShuffleVector(None, inserted, undefined, mask))
        elif isinstance(source, ConstantInt):
            bits = (source.value & 255) * ((1 << type.bits) - 1) // 255
            if bits >= 1 << (type.bits - 1):
                bits -= 1 << type.bits
            value = ConstantInt(type=type, value=bits)
        else:
            larger = next(
                (t for t in fills if isinstance(t, IntegerType) and t.bits > type.bits),
                None,
            )
            if larger is not None:
                value = emit(anchor, Trunc(type, None, fills[larger]))
            else:
                byte = emit(anchor, ZExt(type, None, source))
                multiplier = ConstantInt(type=type, value=((1 << type.bits) - 1) // 255)
                value = emit(anchor, Mul(None, type, byte, multiplier))
        fills[type] = value
        return value

    changed = False
    for call in instructions:
        routine = memory_intrinsic_routine(call, data_layout.pointer_size_bits())
        if routine is None:
            continue
        assert isinstance(call, Call)
        destination, source, length = call.arguments[:3]
        if not isinstance(length, ConstantInt):
            continue
        assert isinstance(length.type, IntegerType)
        size = length.value & ((1 << length.type.bits) - 1)
        if size > policy.max_bytes or size >= 1 << (index_type.bits - 1):
            continue
        if non_integral and routine != "memset":
            continue

        destination_alignment = _alignment(call, 0)
        source_alignment = (
            destination_alignment if routine == "memset" else _alignment(call, 1)
        )
        chunks = _chunks(
            size,
            source_alignment,
            destination_alignment,
            policy,
            policy.max_set_stores if routine == "memset" else policy.max_copy_stores,
        )
        if chunks is None:
            continue

        fills: dict[IntegerType | VectorType, Value] = {IntegerType(8): source}

        values: list[Value] = []
        for offset, access in chunks:
            if routine != "memset":
                pointer = address(call, source, offset)
                value = emit(
                    call,
                    Load(None, access.type, pointer, gcd(source_alignment, offset)),
                )
            else:
                value = fill(call, source, access.type, fills)
            values.append(value)

        # All reads precede every write, even when the ranges overlap by one byte.
        for (offset, _), value in zip(chunks, values, strict=True):
            pointer = address(call, destination, offset)
            emit(call, Store(None, value, pointer, gcd(destination_alignment, offset)))
        erase_instruction(call)
        changed = True
    return changed
