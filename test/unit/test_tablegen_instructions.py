"""Read instruction facts independently of the target's encoding choices."""

from __future__ import annotations

from llvmtables.instruction_flags import apply_effects
from llvmtables.instructions import (
    constraints,
    implicit_registers,
    operand_def,
    operands,
    register_class,
)


def test_shifted_register_parts_stay_named() -> None:
    shifted = {
        "kind": "dag",
        "operator": {"def": "arith_shifted_reg64"},
        "args": [[None, "Rm"], [None, "shift"]],
    }
    inst = {
        "InOperandList": {
            "kind": "dag",
            "operator": {"def": "ins"},
            "args": [[shifted, "Rm_and_shift"]],
        },
        "Defs": [{"def": "NZCV"}],
    }
    ((arg, name),) = operands(inst, "ins")
    assert name == "Rm_and_shift"
    assert operand_def(arg) == "arith_shifted_reg64"
    assert arg["args"] == [[None, "Rm"], [None, "shift"]]
    assert implicit_registers(inst, "Defs") == ["NZCV"]


def test_load_with_writeback() -> None:
    inst = {"Constraints": "$Rn = $wback,@earlyclobber $wback", "mayLoad": None}
    assert constraints(inst) == ({"Rn": "wback", "wback": "Rn"}, ["wback"], [])
    apply_effects("LDRXpost", inst, {"LDRXpost": ["MayLoad"]})
    assert inst["mayLoad"] == 1
    gpr = {"!superclasses": ["RegisterClass"]}
    operand = {"!superclasses": ["RegisterOperand"], "RegClass": {"def": "GPR64"}}
    assert register_class({"GPR64": gpr}, operand) is gpr
