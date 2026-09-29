"""Scalar fallback for fixed-vector computations before GEP/state preparation.

Targets decide when to use this fallback. It preserves the CFG and builds
one scalar SSA value per lane, including loop-carried phis. Ordinary
memory operations keep their original position and exact byte range. Vector
ABI values, atomic/volatile memory and genuinely masked gathers are rejected.
"""

from __future__ import annotations

from math import gcd

from isel.metadata import metadata_values
from llvm_ir import instructions as op
from llvm_ir.basic_block import Instruction
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantVector,
    PoisonValue,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.transform import (
    clear_operands,
    erase_instruction,
    insert_before,
    replace_all_uses_with,
    set_operand,
)
from llvm_ir.types import (
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
)
from llvm_ir.values import Value


def scalarize_vectors(function: Function, layout: DataLayout) -> bool:
    """Replace local fixed-vector computations with scalar instructions."""
    instructions = [inst for block in function for inst in block]
    affected = {
        inst
        for inst in instructions
        if isinstance(inst.type, VectorType)
        or any(isinstance(v.type, VectorType) for v in inst.operands)
    }
    if not affected:
        return False
    if any(isinstance(arg.type, VectorType) for arg in function.arguments):
        raise ValueError("Scalarization does not support vector function arguments")
    for inst in affected:
        if not isinstance(
            inst,
            (
                op.BinOp,
                op.CastInst,
                op.ComparisonOp,
                op.FNeg,
                op.Freeze,
                op.Select,
                op.Phi,
                op.GetElementPtr,
                op.InsertElement,
                op.ExtractElement,
                op.ShuffleVector,
                op.Load,
                op.Store,
                op.Call,
            ),
        ):
            raise ValueError(f"Cannot scalarize {type(inst).__name__}")
        for value in (inst, *inst.operands):
            if isinstance(value.type, VectorType) and value.type.scalable:
                raise ValueError("Cannot scalarize scalable vectors")
        if isinstance(inst, (op.Load, op.Store)):
            if (
                inst.volatile
                or inst.ordering is not None
                or (isinstance(inst, op.Load) and inst.elementwise)
            ):
                raise ValueError("Cannot scalarize volatile or atomic vector memory")
            typ = inst.type if isinstance(inst, op.Load) else inst.operands[0].type
            assert isinstance(typ, VectorType)
            if (
                layout.store_size(typ)
                != layout.store_size(typ.element_type) * typ.num_elements
            ):
                raise ValueError("Cannot scalarize packed vector memory")
        if isinstance(inst, (op.ExtractElement, op.InsertElement)) and not isinstance(
            inst.operands[-1], ConstantInt
        ):
            raise ValueError("Cannot scalarize variable vector indices")
        if isinstance(inst, op.Call):
            name = inst.operands[op.Call.OP_target].name or ""
            if not name.startswith(("llvm.vector.reduce.", "llvm.masked.gather.")):
                raise ValueError(f"Cannot scalarize vector call {name}")
            if name.startswith("llvm.masked.gather."):
                mask = inst.arguments[2]
                if not isinstance(mask, ConstantVector) or not all(
                    isinstance(v, ConstantInt) and v.value == 1 for v in mask.operands
                ):
                    raise ValueError("Cannot scalarize a gather with inactive lanes")
    if any(ref.value in affected for ref in metadata_values(function)):
        raise ValueError("Cannot scalarize vector values referenced by metadata")

    pieces: dict[tuple[Value, int], Value] = {}
    replacements: dict[Instruction, Value] = {}
    names = {
        v.name
        for v in (*function.arguments, *function.basic_blocks, *instructions)
        if v.name is not None
    }
    serial = 0

    def emit(anchor: Instruction, result: Instruction) -> Instruction:
        nonlocal serial
        while f"scalar.{serial}" in names:
            serial += 1
        result.name = f"scalar.{serial}"
        names.add(result.name)
        serial += 1
        result.metadata = [(k, md) for k, md in anchor.metadata if k == "dbg"]
        insert_before(anchor, result)
        return result

    def zero(typ: Type) -> Value:
        if isinstance(typ, PointerType):
            return ConstantPointerNull(typ)
        if typ in (typ_float, typ_double):
            return ConstantFP(typ, bits=0)
        assert isinstance(typ, IntegerType)
        return ConstantInt(typ, 0)

    def address(anchor: Instruction, base: Value, offset: int) -> Value:
        if not offset:
            return base
        assert isinstance(base.type, PointerType)
        typ = IntegerType(layout.index_size_bits(base.type.address_space_id))
        return emit(anchor, op.PtrAdd(None, base, ConstantInt(typ, offset)))

    def lane(value: Value, number: int) -> Value:
        typ = value.type
        if not isinstance(typ, VectorType):
            return (
                replacements.get(value, value)
                if isinstance(value, Instruction)
                else value
            )
        if not 0 <= number < typ.num_elements:
            return PoisonValue(typ.element_type)
        key = (value, number)
        if key in pieces:
            return pieces[key]
        elem = typ.element_type
        result: Value
        if isinstance(value, ConstantVector):
            result = value.operands[number]
        elif isinstance(value, ConstantAggregateZero):
            result = zero(elem)
        elif isinstance(value, UndefValue):
            result = type(value)(elem)
        elif isinstance(value, op.Phi):
            # Publish before following backedges. Build all scalar inputs with
            # reciprocal use lists, just as a normal Phi constructor would.
            operands = [
                operand if i % 2 else PoisonValue(elem)
                for i, operand in enumerate(value.operands)
            ]
            result = emit(value, op.Phi(None, elem, operands))
            pieces[key] = result
            assert isinstance(result, op.Phi)
            for i in range(0, len(value.operands), 2):
                set_operand(result, i, lane(value.operands[i], number))
        elif isinstance(value, op.InsertElement):
            index = value.operands[2]
            assert isinstance(index, ConstantInt) and isinstance(
                index.type, IntegerType
            )
            n = index.value & ((1 << index.type.bits) - 1)
            result = (
                PoisonValue(elem)
                if n >= typ.num_elements
                else value.operands[1]
                if n == number
                else lane(value.operands[0], number)
            )
        elif isinstance(value, op.ShuffleVector):
            mask = value.mask()
            assert mask is not None
            n = mask[number]
            source = value.operands[0].type
            assert isinstance(source, VectorType)
            result = (
                PoisonValue(elem)
                if n is None
                else lane(
                    value.operands[n // source.num_elements], n % source.num_elements
                )
            )
        elif isinstance(value, op.Load):
            offset = number * layout.store_size(elem)
            ptr = address(value, value.operands[0], offset)
            result = emit(value, op.Load(None, elem, ptr, gcd(value.align, offset)))
        elif isinstance(value, op.GetElementPtr):
            result = emit(
                value,
                op.GetElementPtr(
                    type=elem,
                    _parent=None,
                    operands=[lane(v, number) for v in value.operands],
                    source_element_type=value.source_element_type,
                    inbounds=value.inbounds,
                    nusw=value.nusw,
                    nuw=value.nuw,
                ),
            )
        elif isinstance(value, op.ComparisonOp):
            result = emit(
                value,
                type(value)(
                    None, value.pred, *(lane(v, number) for v in value.operands)
                ),
            )
        elif isinstance(value, op.BinOp):
            result = emit(
                value,
                type(value)(None, elem, *(lane(v, number) for v in value.operands)),
            )
        elif isinstance(value, op.Select):
            result = emit(
                value, op.Select(None, *(lane(v, number) for v in value.operands))
            )
        elif isinstance(value, (op.CastInst, op.FNeg, op.Freeze)):
            source = value.operands[0]
            if (
                not isinstance(source.type, VectorType)
                or source.type.num_elements != typ.num_elements
            ):
                raise ValueError(
                    "Cannot scalarize a vector cast that changes lane count"
                )
            result = emit(value, type(value)(elem, None, lane(source, number)))
        elif isinstance(value, op.Call):
            # Preflight limited vector-result calls to an all-active gather.
            ptrs, align, _mask, _passthrough = value.arguments
            assert isinstance(align, ConstantInt)
            result = emit(value, op.Load(None, elem, lane(ptrs, number), align.value))
        else:
            raise ValueError(f"Cannot scalarize vector source {type(value).__name__}")
        if (
            isinstance(value, (op.BinOp, op.CastInst, op.ComparisonOp, op.FNeg))
            and isinstance(result, Instruction)
            and result is not value
        ):
            # Forwarded lane values must retain their own flags, not those of
            # an insert/shuffle which merely refers to them.
            result.flags = value.flags
        pieces[key] = result
        return result

    for inst in instructions:
        if inst not in affected:
            continue
        if isinstance(inst, op.Store):
            vector, ptr = inst.operands
            typ = vector.type
            assert isinstance(typ, VectorType)
            for n in range(typ.num_elements):
                offset = n * layout.store_size(typ.element_type)
                emit(
                    inst,
                    op.Store(
                        None,
                        lane(vector, n),
                        address(inst, ptr, offset),
                        gcd(inst.align, offset),
                    ),
                )
        elif isinstance(inst, op.ExtractElement):
            index = inst.operands[1]
            assert isinstance(index, ConstantInt) and isinstance(
                index.type, IntegerType
            )
            replacements[inst] = lane(
                inst.operands[0], index.value & ((1 << index.type.bits) - 1)
            )
        elif isinstance(inst, op.Call) and not isinstance(inst.type, VectorType):
            name = inst.operands[0].name or ""
            binary = {
                "add": op.Add,
                "mul": op.Mul,
                "and": op.And,
                "or": op.Or,
                "xor": op.Xor,
            }
            kind = name.split(".")[3]
            if kind not in binary or len(inst.arguments) != 1:
                raise ValueError(f"Cannot scalarize vector reduction {name}")
            vector = inst.arguments[0]
            typ = vector.type
            assert isinstance(typ, VectorType)
            result = lane(vector, 0)
            for n in range(1, typ.num_elements):
                result = emit(
                    inst, binary[kind](None, inst.type, result, lane(vector, n))
                )
            replacements[inst] = result
        elif isinstance(inst, op.BitCast) and not isinstance(inst.type, VectorType):
            # Little-endian lane packing for the scalar integer bitcasts that
            # remain after LLVM vectorizes byte operations.
            vector = inst.operands[0]
            typ = vector.type
            if (
                not layout.little_endian
                or not isinstance(typ, VectorType)
                or not isinstance(typ.element_type, IntegerType)
                or not isinstance(inst.type, IntegerType)
            ):
                raise ValueError("Cannot scalarize this vector-to-scalar bitcast")
            result = ConstantInt(inst.type, 0)
            for n in range(typ.num_elements):
                part = lane(vector, n)
                if part.type != inst.type:
                    part = emit(inst, op.ZExt(inst.type, None, part))
                if n:
                    part = emit(
                        inst,
                        op.Shl(
                            None,
                            inst.type,
                            part,
                            ConstantInt(inst.type, n * typ.element_type.bits),
                        ),
                    )
                result = emit(inst, op.Or(None, inst.type, result, part))
            replacements[inst] = result
        elif isinstance(inst.type, VectorType):
            for n in range(inst.type.num_elements):
                lane(inst, n)
        else:
            raise ValueError(f"Cannot scalarize vector user {type(inst).__name__}")

    for old, new in replacements.items():
        replace_all_uses_with(old, new)
    # Disconnect the old graph, including phi cycles, before removing it.
    for inst in affected:
        clear_operands(inst)
    for inst in affected:
        erase_instruction(inst)
    return True
