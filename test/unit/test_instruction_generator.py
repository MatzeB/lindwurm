from __future__ import annotations

import pytest

from x86.llvmtables.make_instruction_defs import process_operands


@pytest.mark.parametrize("constraint", ["$src = $dst", "$dst = $src"])
def test_operand_tie_accepts_either_order(constraint: str) -> None:
    data = {"GR32": {"!name": "GR32", "!superclasses": ["RegisterClass"]}}
    instance = {
        "Constraints": constraint,
        "InOperandList": {
            "kind": "dag",
            "operator": {"def": "ins"},
            "args": [[{"def": "GR32"}, "src"]],
        },
        "OutOperandList": {
            "kind": "dag",
            "operator": {"def": "outs"},
            "args": [[{"def": "GR32"}, "dst"]],
        },
    }

    info = process_operands(data, instance)

    assert not info.unsupported
    assert dict(info.operands_results)["RES_dst"] == (
        'WriteRegister("dst", 0, registers.CLS_GR32, tied_to=0)'
    )
