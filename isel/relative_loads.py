"""Expand llvm.load.relative before memory-state planning.

The table entry is a signed i32 displacement relative to the base pointer,
not to the entry address. The intrinsic's integer suffix describes the byte
index into the table, not the width of the loaded displacement.
"""

from __future__ import annotations

from isel.metadata import metadata_values
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.instructions import Call, Load, PtrAdd, SExt, Trunc
from llvm_ir.transform import erase_instruction, insert_before, replace_all_uses_with
from llvm_ir.types import IntegerType, PointerType
from llvm_ir.values import Value


def lower_relative_loads(function: Function, layout: DataLayout) -> bool:
    calls = [
        inst
        for block in function
        for inst in block
        if isinstance(inst, Call)
        and (inst.operands[Call.OP_target].name or "").startswith("llvm.load.relative.")
    ]
    if not calls:
        return False
    refs = metadata_values(function)
    for call in calls:
        name = call.operands[Call.OP_target].name
        arguments = call.arguments
        if (
            len(arguments) != 2
            or arguments[0].type != PointerType(0)
            or call.type != arguments[0].type
            or not isinstance(arguments[1].type, IntegerType)
            or name != f"llvm.load.relative.i{arguments[1].type.bits}"
            or call.function_type.variable_arguments
        ):
            raise ValueError(f"Invalid relative-load intrinsic {name}")
        base, offset = arguments
        index_type = IntegerType(layout.index_size_bits())

        address = PtrAdd(call.parent, base, _index(call, offset, index_type))
        insert_before(call, address)
        displacement = Load(call.parent, IntegerType(32), address, align=4)
        displacement.metadata = [
            (key, node) for key, node in call.metadata if key == "dbg"
        ]
        insert_before(call, displacement)
        result = PtrAdd(call.parent, base, _index(call, displacement, index_type))
        result.name = call.name
        insert_before(call, result)
        replace_all_uses_with(call, result)
        for ref in refs:
            if ref.value is call:
                ref.value = result
        erase_instruction(call)
    return True


def _index(call: Call, value: Value, index_type: IntegerType) -> Value:
    assert isinstance(value.type, IntegerType)
    if value.type == index_type:
        return value
    cast = SExt if value.type.bits < index_type.bits else Trunc
    result = cast(index_type, call.parent, value)
    insert_before(call, result)
    return result
