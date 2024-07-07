from __future__ import annotations

import re
from typing import TextIO

from ir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction
from ir.mioperation import (
    FixedRegisterConstraint,
    MIOperation,
    MIOperationName,
    ReadRegister,
    RegisterClassConstraint,
    WriteRegister,
    operand_constraints,
)
from ir.mlir import Block, BlockOperand, Value
from target.registers import Register

from .encoding import (
    CCODE,
    CCODE_ASMNAME,
    BranchTargetOperand,
    CCodeOperand,
    ImmediateOperand,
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


def _emit_operation(out: TextIO, operation: MIOperation) -> None:
    out.write("\t")
    operation_name = operation.name
    assert isinstance(operation_name, MIOperationName)
    asmstring = _att_asmstring(operation_name.asmstring)

    # Build operand representations
    results = operation.results
    operands = operation.operands
    constraints = operand_constraints(operation)
    for operand_spec in operation_name.operands_results:
        operand_name = operand_spec.name
        if operand_name is None:
            continue
        if isinstance(operand_spec, WriteRegister):
            result_index = operand_spec.result_index
            result = results[result_index]
            result_type = result.type
            assert isinstance(
                result_type, (FixedRegisterConstraint, RegisterClassConstraint)
            )
            register = result_type.register
            assert register is not None
            subregister_index = result_type.subregister_index
            if subregister_index is not None:
                register = register.sub_registers[subregister_index]
            operand_string = _att_register(register)
        elif isinstance(operand_spec, ReadRegister):
            operand_index = operand_spec.operand_index
            operand = operands[operand_index]
            value = operand.value
            assert isinstance(value, Value)
            value_type = value.type
            assert isinstance(
                value_type, (FixedRegisterConstraint, RegisterClassConstraint)
            )
            register = value_type.register
            assert register is not None
            constraint = constraints[operand_index]
            assert isinstance(
                constraint, (FixedRegisterConstraint, RegisterClassConstraint)
            )
            subregister_index = constraint.subregister_index
            if subregister_index is not None:
                register = register.sub_registers[subregister_index]
            operand_string = _att_register(register)
        elif isinstance(operand_spec, ImmediateOperand):
            value = getattr(operation.properties, operand_name)
            assert isinstance(value, int)
            operand_string = f"${value}"
        elif isinstance(operand_spec, BranchTargetOperand):
            operand = operands[operand_spec.operand_index]
            assert isinstance(operand, BlockOperand)
            block = operand.value
            assert block is not None
            operand_string = f"LBB_{block.name}"
        elif isinstance(operand_spec, CCodeOperand):
            value = getattr(operation.properties, operand_name)
            assert isinstance(value, CCODE)
            asmname = CCODE_ASMNAME.get(value)
            assert asmname is not None
            operand_string = asmname
        else:
            raise Exception(f"Unexpected operand {operand_spec}")
        asmstring = asmstring.replace(f"${operand_name}", operand_string)

    out.write(asmstring)
    out.write("\n")


def _emit_block(out: TextIO, block: Block) -> None:
    out.write(f"LBB_{block.name}:\n")
    for operation in block.operations:
        assert isinstance(operation, MIOperation)
        _emit_operation(out, operation)


def x86_emit_function(out: TextIO, name: str, function: MIFunction) -> None:
    assert function.has_property(SCHEDULED)
    assert function.has_property(REGISTERS_ASSIGNED)

    _begin_function(out, name)

    blocks = function.blocks
    assert function.exit() == blocks[-1]
    for block in blocks[:-1]:
        _emit_block(out, block)
