from __future__ import annotations

import re
from collections.abc import Callable
from typing import TextIO, TypeVar, cast

from ir.ir import Block, BlockOperand, Operation, Value
from mir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperandSpec,
    MIOperation,
    MIOperationName,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    is_mi_operation,
    operand_constraints,
)
from mir.mistack import StackObject
from target.registers import Register, get_recursive_sub_register

from .encoding import (
    CCODE,
    CCODE_ASMNAME,
    AddressOperand,
    AddressProperties,
    BranchTargetOperand,
    CallTargetOperand,
    CCodeOperand,
    ConstantAddress,
    ImmediateOperand,
    RelocationType,
)


def _begin_function(out: TextIO, name: str) -> None:
    out.write(
        f"""\
.section\t__TEXT,__text,regular,pure_instructions
.build_version macos, 13, 0\tsdk_version 14, 2
.globl\t{name}
.p2align\t4, 0x90
{name}:
"""
    )


ASSEMBLER_VARIANTS = re.compile(r"{(?P<variants>[^}]*)}")


def _pick_att(match: re.Match[str]) -> str:
    variants_str = match.group("variants")
    variants = variants_str.split("|")
    return variants[0]


def _att_asmstring(asmstring: str) -> str:
    return ASSEMBLER_VARIANTS.sub(_pick_att, asmstring)


def _att_register(register: Register) -> str:
    return f"%{register.asmname}"


def _operand_register(operation: MIOperation, operand_index: int) -> str:
    operands = operation.operands
    constraints = operand_constraints(operation)
    operand = operands[operand_index]
    value = operand.value
    assert isinstance(value, Value)
    value_type = value.type
    assert isinstance(value_type, (FixedRegisterResult, RegisterClassResult))
    register = value_type.register
    assert register is not None
    constraint = constraints[operand_index]
    assert isinstance(constraint, (FixedRegisterOperand, RegisterClassOperand))
    subregister_index = constraint.subregister_index
    if subregister_index is not None:
        sub_register = get_recursive_sub_register(register, subregister_index)
        assert sub_register is not None
        register = sub_register
    return _att_register(register)


def _read_register_op(operation: MIOperation, spec: ReadRegister) -> str:
    return _operand_register(operation, spec.operand_index)


def _write_register_op(operation: MIOperation, spec: WriteRegister) -> str:
    result_index = spec.result_index
    results = operation.results
    result = results[result_index]
    result_type = result.type
    assert isinstance(result_type, (FixedRegisterResult, RegisterClassResult))
    register = result_type.register
    assert register is not None
    subregister_index = result_type.subregister_index
    if subregister_index is not None:
        sub_register = get_recursive_sub_register(register, subregister_index)
        assert sub_register is not None
        register = sub_register
    return _att_register(register)


def _immediate_op(operation: MIOperation, spec: ImmediateOperand) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    value = getattr(operation.properties, operand_name)
    assert isinstance(value, int)
    return f"${value}"


def _branch_target_op(operation: MIOperation, spec: BranchTargetOperand) -> str:
    operands = operation.operands
    operand = operands[spec.operand_index]
    assert isinstance(operand, BlockOperand)
    block = operand.value
    assert block is not None
    return f"LBB_{block.name}"


def _call_target_op(operation: MIOperation, spec: CallTargetOperand) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    value = getattr(operation.properties, operand_name)
    assert isinstance(value, ConstantAddress)
    symbol = value.symbol_or_stackaddress
    result = f"{symbol}"
    offset = value.offset
    if offset != 0:
        result += f"{offset:+d}"
    return result


def _ccode_op(operation: MIOperation, spec: CCodeOperand) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    value = getattr(operation.properties, operand_name)
    assert isinstance(value, CCODE)
    asmname = CCODE_ASMNAME.get(value)
    assert asmname is not None
    return asmname


def _address_op(operation: MIOperation, spec: AddressOperand) -> str:
    operand_name = spec.name
    assert isinstance(operand_name, str)
    address_properties = getattr(operation.properties, operand_name)
    assert isinstance(address_properties, AddressProperties)
    address = address_properties.address

    result = ""
    base_reg = None
    if address is not None:
        symbol = address.symbol_or_stackaddress
        if isinstance(symbol, str):
            assert isinstance(symbol, str)
            relocation = address.relocation
            result = symbol
            if relocation is RelocationType.ABSOLUTE:
                pass
            elif relocation is RelocationType.RIPREL:
                base_reg = "%rip"
            elif relocation is RelocationType.GOTPCREL:
                base_reg = "%rip"
                result += "@GOTPCREL"
            else:
                raise Exception(f"Unsupported/invalid relocation {relocation}")
        elif isinstance(symbol, StackObject):
            base_reg = "%rsp"
            # Offset should alreay be transfered

        offset = address.offset
        if offset != 0:
            result += f"{offset:+d}" if result else f"{offset:d}"

    base = address_properties.base
    index = address_properties.index
    if base_reg is None and base < 0 and index < 0:
        return result

    result += "("
    if base_reg is not None:
        assert base == -1
        result += base_reg
    elif base >= 0:
        result += _operand_register(operation, base)
    if index >= 0:
        result += f",{_operand_register(operation, index)}"
        scale = address_properties.scale
        if scale > 0:
            result += f",{1 << scale}"
    result += ")"
    return result


def _invalid_op(operation: MIOperation, spec: MIOperandSpec) -> str:
    raise Exception(f"No emit code for operand {spec} of {operation.name}")


TSpec = TypeVar("TSpec", bound=MIOperandSpec)
type OperandFunc[TSpec] = Callable[[MIOperation, TSpec], str]
OPERAND_TO_STR = {
    AddressOperand: _address_op,
    BranchTargetOperand: _branch_target_op,
    CCodeOperand: _ccode_op,
    CallTargetOperand: _call_target_op,
    ImmediateOperand: _immediate_op,
    ReadRegister: _read_register_op,
    WriteRegister: _write_register_op,
}


def _emit_operation(out: TextIO, operation: Operation) -> None:
    if not is_mi_operation(operation):
        return

    out.write("\t")
    operation_name = operation.name
    assert isinstance(operation_name, MIOperationName)
    asmstring = _att_asmstring(operation_name.asmstring)

    # Build operand representations
    for operand_spec in operation_name.operands_results:
        operand_name = operand_spec.name
        if operand_name is None:
            continue
        operand_type = type(operand_spec)
        operand_to_str = cast(
            OperandFunc[MIOperandSpec],
            OPERAND_TO_STR.get(operand_type, _invalid_op),
        )
        operand_string = operand_to_str(operation, operand_spec)
        asmstring = asmstring.replace(f"${operand_name}", operand_string)

    out.write(asmstring)
    out.write("\n")


def _emit_block(out: TextIO, block: Block) -> None:
    out.write(f"LBB_{block.name}:\n")
    for operation in block.operations:
        _emit_operation(out, operation)


def x86_emit_function(out: TextIO, name: str, function: MIFunction) -> None:
    assert function.has_property(SCHEDULED)
    assert function.has_property(REGISTERS_ASSIGNED)

    _begin_function(out, name)

    blocks = function.blocks
    assert function.exit() == blocks[-1]
    for block in blocks[:-1]:
        _emit_block(out, block)
