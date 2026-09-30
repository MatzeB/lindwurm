"""Fixed vector shapes selected with baseline SSE2, and wide memory lowering.

One selected vector occupies one XMM register. Wide ordinary loads/constants
may feed extracts, narrow shuffles, or stores; lower those to exact-size pieces
before instruction selection builds its state chains. Other wide computations
use scalar legalization when needed; volatile/atomic splitting is unsupported.
"""

from __future__ import annotations

from isel import generic as g
from isel.scalarize import scalarize_vectors
from llvm_ir import instructions as llvm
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
    ExtractElement,
    InsertElement,
    Load,
    PtrAdd,
    ShuffleVector,
    Store,
)
from llvm_ir.transform import erase_instruction, insert_before, replace_all_uses_with
from llvm_ir.types import (
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
)
from llvm_ir.values import Value
from mir.mifunction import MIFunction
from x86.gen.features import X86Feature
from x86.policy import X86Policy


def lower_unsupported_vectors(function: Function, layout: DataLayout) -> bool:
    """Keep SSE2 patterns; scalarize functions needing unsupported vector work.

    This correctness fallback precedes GEP preparation, so vector GEPs become
    ordinary scalar GEPs. Wide load/extract/store-only patterns retain their
    existing chunked memory lowering.
    """
    for block in function:
        for inst in block:
            typ = inst.type
            if isinstance(typ, VectorType) and not typ.scalable:
                if typ.element_type == IntegerType(1):
                    return scalarize_vectors(function, layout)
                if isinstance(
                    inst, (llvm.ComparisonOp, llvm.Select, llvm.GetElementPtr)
                ):
                    return scalarize_vectors(function, layout)
                bits = element_bits(typ) * typ.num_elements
                if bits not in (32, 64, 128) and (
                    bits < 32 or not isinstance(inst, llvm.Load)
                ):
                    return scalarize_vectors(function, layout)
                if isinstance(inst, (llvm.SIToFP, llvm.UIToFP)):
                    source = inst.operands[0].type
                    assert isinstance(source, VectorType)
                    if source.element_type != IntegerType(32):
                        return scalarize_vectors(function, layout)
                if isinstance(inst, (llvm.Shl, llvm.LShr, llvm.AShr)):
                    counts = inst.operands[1]
                    if (
                        not isinstance(counts, ConstantVector)
                        or len(
                            {
                                lane.value
                                for lane in counts.operands
                                if isinstance(lane, ConstantInt)
                            }
                        )
                        != 1
                    ):
                        return scalarize_vectors(function, layout)
    return False


def element_bits(typ: VectorType) -> int:
    if typ.scalable:
        raise ValueError("X86 scalable vectors are not supported")
    element = typ.element_type
    if element is typ_float:
        return 32
    if element is typ_double:
        return 64
    if isinstance(element, IntegerType) and element.bits in (8, 16, 32, 64):
        return element.bits
    if isinstance(element, PointerType) and element.address_space_id == 0:
        return 64
    raise ValueError(f"Unsupported X86 vector element type: {element}")


def vector_bits(typ: Type) -> int:
    assert isinstance(typ, VectorType)
    bits = element_bits(typ) * typ.num_elements
    if bits not in (32, 64, 128):
        raise ValueError(f"X86 vector requires legalization: {bits} bits")
    return bits


def lane_index(index: ConstantInt) -> int:
    """LLVM lane indices are unsigned, including narrow integer indices."""
    typ = index.type
    assert isinstance(typ, IntegerType)
    return index.value & ((1 << typ.bits) - 1)


def require_vector_features(function: Function | MIFunction, policy: X86Policy) -> None:
    """The complete initial vector lowering requires SSE2, even for float lanes.

    Constants, general shuffles and integer lanes can use SSE2 instructions.
    Check before legalization so split/removed vector operations cannot hide the
    requirement. CPU and explicit feature dependencies are resolved by policy.
    """
    required = X86Feature.FeatureSSE1 | X86Feature.FeatureSSE2
    if required in policy.features:
        return
    has_vectors = False
    if isinstance(function, MIFunction):
        has_vectors = any(
            isinstance(g.value_type(value), VectorType)
            for block in function
            for instruction in block
            for value in (instruction, *g.data_inputs(instruction))
        )
    else:
        has_vectors = any(
            isinstance(value.type, VectorType)
            for block in function
            for instruction in block
            for value in (instruction, *instruction.operands)
        )
    if has_vectors:
        raise ValueError(
            f"@{function.name}: X86 vector selection requires SSE2 (and SSE)"
        )


def lower_wide_vector_memory(function: Function) -> bool:
    """Split wide loads and constant stores, preserving the input CFG.

    Only demanded load pieces are read. This is valid for ordinary loads,
    whose unused result (or lanes) may be discarded; volatile/atomic accesses
    are rejected. Every retained piece stays at the original load's position.
    No access reads or writes beyond the original vector's byte range.
    """
    instructions = [inst for block in function for inst in block]

    def wide(value: Value) -> bool:
        typ = value.type
        return (
            isinstance(typ, VectorType) and element_bits(typ) * typ.num_elements > 128
        )

    # A shuffle's mask is metadata for selection, not a computed vector.
    affected = [
        inst
        for inst in instructions
        if wide(inst)
        or any(
            wide(op)
            for op in (
                inst.operands[:2] if isinstance(inst, ShuffleVector) else inst.operands
            )
        )
    ]
    if not affected:
        return False
    for inst in affected:
        if isinstance(inst, Load):
            if inst.volatile or inst.ordering is not None or inst.elementwise:
                raise ValueError("Cannot split volatile or atomic vector loads")
        elif isinstance(inst, Store):
            if inst.volatile or inst.ordering is not None:
                raise ValueError("Cannot split volatile or atomic vector stores")
        elif (isinstance(inst, ShuffleVector) and not wide(inst)) or (
            isinstance(inst, ExtractElement)
            and isinstance(inst.operands[1], ConstantInt)
        ):
            pass
        else:
            raise ValueError(
                f"Unsupported wide vector operation: {type(inst).__name__}"
            )
        # Validate tail sizes before changing the IR.
        for value in (inst, *inst.operands[:2]):
            typ = value.type
            if isinstance(typ, VectorType) and wide(value):
                lanes = 128 // element_bits(typ)
                tail = typ.num_elements % lanes or lanes
                vector_bits(VectorType(typ.element_type, tail))

    pieces: dict[tuple[Value, int], Value] = {}
    serial = 0
    names = {
        v.name for v in (*function.arguments, *function.basic_blocks, *instructions)
    }

    def emit(anchor: Instruction, new: Instruction) -> Instruction:
        nonlocal serial
        while (name := f"vector.prep.{serial}") in names:
            serial += 1
        serial += 1
        names.add(name)
        new.name = name
        new.metadata = [(k, md) for k, md in anchor.metadata if k == "dbg"]
        insert_before(anchor, new)
        return new

    def piece(value: Value, number: int) -> Value:
        if not wide(value):
            assert number == 0
            return value
        key = (value, number)
        if key in pieces:
            return pieces[key]
        typ = value.type
        assert isinstance(typ, VectorType)
        lanes = 128 // element_bits(typ)
        start = number * lanes
        part_type = VectorType(typ.element_type, min(lanes, typ.num_elements - start))
        result: Value
        if isinstance(value, (UndefValue, ConstantAggregateZero)):
            result = type(value)(part_type)
        elif isinstance(value, ConstantVector):
            result = ConstantVector(part_type, value.operands[start : start + lanes])
        elif isinstance(value, Load):
            ptr = value.operands[0]
            offset = number * 16
            if offset:
                ptr = emit(
                    value, PtrAdd(None, ptr, ConstantInt(IntegerType(64), offset))
                )
            align = min(value.align, offset & -offset) if offset else value.align
            result = emit(value, Load(None, part_type, ptr, align))
        else:
            raise ValueError(f"Unsupported wide vector source: {type(value).__name__}")
        pieces[key] = result
        return result

    def lane(value: Value, index: int) -> tuple[Value, int]:
        typ = value.type
        assert isinstance(typ, VectorType)
        if not 0 <= index < typ.num_elements:
            # An out-of-range extract is poison; choosing zero is legal.
            return UndefValue(VectorType(typ.element_type, 128 // element_bits(typ))), 0
        lanes = 128 // element_bits(typ)
        return piece(value, index // lanes), index % lanes

    for inst in affected:
        if isinstance(inst, ExtractElement):
            index = inst.operands[1]
            assert isinstance(index, ConstantInt)
            value, number = lane(inst.operands[0], lane_index(index))
            replacement = emit(
                inst, ExtractElement(None, value, ConstantInt(index.type, number))
            )
            replace_all_uses_with(inst, replacement)
            erase_instruction(inst)
        elif isinstance(inst, ShuffleVector):
            mask = inst.mask()
            assert mask is not None
            first, second = inst.operands[:2]
            typ = first.type
            assert isinstance(typ, VectorType)
            selected = [
                None
                if index is None
                else lane(
                    first if index < typ.num_elements else second,
                    index % typ.num_elements,
                )
                for index in mask
            ]
            sources = list(
                dict.fromkeys(item[0] for item in selected if item is not None)
            )
            # Most wide SLP loads select two lanes from two different pieces.
            if 1 <= len(sources) <= 2 and all(
                v.type == sources[0].type for v in sources
            ):
                a = sources[0]
                b = sources[-1]
                a_type = a.type
                assert isinstance(a_type, VectorType)
                indices = [
                    UndefValue(IntegerType(32))
                    if item is None
                    else ConstantInt(
                        IntegerType(32),
                        item[1] + (a_type.num_elements if item[0] is not a else 0),
                    )
                    for item in selected
                ]
                replacement = emit(
                    inst,
                    ShuffleVector(
                        None,
                        a,
                        b,
                        ConstantVector(
                            VectorType(IntegerType(32), len(indices)), indices
                        ),
                    ),
                )
            else:
                replacement = UndefValue(inst.type)
                for i, item in enumerate(selected):
                    if item is None:
                        continue
                    value, index = item
                    element = emit(
                        inst,
                        ExtractElement(
                            None, value, ConstantInt(IntegerType(32), index)
                        ),
                    )
                    replacement = emit(
                        inst,
                        InsertElement(
                            None, replacement, element, ConstantInt(IntegerType(32), i)
                        ),
                    )
            replace_all_uses_with(inst, replacement)
            erase_instruction(inst)
        elif isinstance(inst, Store):
            value, ptr = inst.operands
            typ = value.type
            assert isinstance(typ, VectorType)
            count = (element_bits(typ) * typ.num_elements + 127) // 128
            for number in range(count):
                offset = number * 16
                address = (
                    ptr
                    if not offset
                    else emit(
                        inst, PtrAdd(None, ptr, ConstantInt(IntegerType(64), offset))
                    )
                )
                align = min(inst.align, offset & -offset) if offset else inst.align
                emit(inst, Store(None, piece(value, number), address, align))
            erase_instruction(inst)
    for inst in affected:
        if isinstance(inst, Load):
            erase_instruction(inst)
    return True
