from __future__ import annotations

from dataclasses import fields

import pytest

from ir.ir import TERMINATOR
from mir.mioperation import (
    ControlFlowShape,
    MIOperationName,
    MIOperationProperties,
    mioperation_name,
)
from x86.gen import instructions
from x86.llvmtables.make_instruction_defs import process_operands
from x86.operands import BranchTargetOperand


@pytest.mark.parametrize("shape", list(ControlFlowShape))
def test_operation_name_rejects_mismatched_terminator_trait(
    shape: ControlFlowShape,
) -> None:
    traits = (TERMINATOR,) if shape is ControlFlowShape.NONE else ()
    with pytest.raises(
        AssertionError, match="`control_flow` must be set for terminators"
    ):
        mioperation_name("TEST", "", MIOperationProperties, traits, control_flow=shape)


def test_branch_target_has_no_property_or_operand_index() -> None:
    data = {"EFLAGS": {"!name": "EFLAGS", "!superclasses": ["Register"]}}
    instance = {
        "!name": "TEST_BRANCH",
        "Uses": [{"def": "EFLAGS"}],
        "InOperandList": {
            "kind": "dag",
            "operator": {"def": "ins"},
            "args": [({"def": "brtarget8"}, "dst"), ({"def": "ccode"}, "cond")],
        },
        "OutOperandList": {"kind": "dag", "operator": {"def": "outs"}, "args": []},
    }
    info = process_operands(data, instance)
    assert not info.unsupported
    assert [(prop.name, prop.python_type) for prop in info.properties] == [
        ("cond", "CCODE"),
    ]
    assert info.operands_results == [
        ("OP_EFLAGS", "ReadRegister(None, 0, registers.R_EFLAGS)"),
        ("OP_dst", 'BranchTargetOperand("dst", 8)'),
        ("OP_cond", 'CCodeOperand("cond")'),
    ]


@pytest.mark.parametrize("width, size", [(1, 8), (2, 16), (4, 32)])
def test_generated_branch_definitions(width: int, size: int) -> None:
    jump = getattr(instructions, f"I_JMP_{width}")
    conditional = getattr(instructions, f"I_JCC_{width}")
    assert jump.control_flow is ControlFlowShape.JUMP
    assert conditional.control_flow is ControlFlowShape.CONDITIONAL
    assert jump.properties_type is MIOperationProperties
    assert {field.name for field in fields(conditional.properties_type)} == {
        "operand_constraints",
        "successor_probabilities",
        "cond",
    }
    for opcode in (jump, conditional):
        assert opcode.has_trait(TERMINATOR)
        assert opcode.OP_dst == BranchTargetOperand("dst", size)
        assert not hasattr(opcode.OP_dst, "operand_index")


@pytest.mark.parametrize(
    "name",
    ["JCXZ", "JECXZ", "JRCXZ", "LOOP", "LOOPE", "LOOPNE", "XBEGIN_2", "XBEGIN_4"],
)
def test_noninvertible_branches_have_fixed_shape(name: str) -> None:
    opcode = getattr(instructions, f"I_{name}")
    assert opcode.control_flow is ControlFlowShape.CONDITIONAL_FIXED


@pytest.mark.parametrize("name", ["RET16", "RET32", "RET64", "TAILJMPd64"])
def test_returns_and_tailcalls_have_exit_shape(name: str) -> None:
    opcode = getattr(instructions, f"I_{name}")
    assert opcode.control_flow is ControlFlowShape.EXIT
    assert opcode.has_trait(TERMINATOR)


@pytest.mark.parametrize("name", ["MOV32ri", "ADD32rr", "CALL64pcrel32"])
def test_ordinary_instructions_have_no_control_flow(name: str) -> None:
    opcode = getattr(instructions, f"I_{name}")
    assert opcode.control_flow is ControlFlowShape.NONE
    assert not opcode.has_trait(TERMINATOR)


@pytest.mark.parametrize("name", ["CATCHRET", "EH_SjLj_Setup", "TAILJMPd64_CC", "HLT"])
def test_unmodeled_control_flow_is_unsupported(name: str) -> None:
    assert getattr(instructions, f"I_{name}") is None


def test_all_generated_terminators_have_a_control_flow_shape() -> None:
    for opcode in vars(instructions).values():
        if isinstance(opcode, MIOperationName):
            assert opcode.has_trait(TERMINATOR) == (
                opcode.control_flow is not ControlFlowShape.NONE
            )


def test_indirect_register_jump_has_finite_successor_shape() -> None:
    opcode = instructions.I_JMP64r
    assert opcode.control_flow is ControlFlowShape.INDIRECT
    assert opcode.has_trait(TERMINATOR)
