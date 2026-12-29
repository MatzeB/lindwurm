"""Small register sets in the JSON format of llvm-tblgen --dump-json."""

from __future__ import annotations

import pytest

from llvmtables.registers import Record, RegisterClasses, register_units


def _ref(name: str) -> Record:
    return {"kind": "def", "def": name}


def _class(operator: str, *arguments: object) -> Record:
    return {
        "!superclasses": ["RegisterClass"],
        "MemberList": {
            "kind": "dag",
            "operator": _ref(operator),
            "args": [[value, None] for value in arguments],
        },
    }


def _register(**subs: str) -> Record:
    return {
        "!superclasses": ["Register"],
        "CoveredBySubRegs": 1,
        "SubRegIndices": [_ref(index) for index in subs],
        "SubRegs": [_ref(name) for name in subs.values()],
    }


def test_requested_classes_only() -> None:
    records = {
        "X0": _register(),
        "X1": _register(),
        "X2": _register(),
        "GPR": _class("sequence", "X%u", 0, 2),
        "Reverse": _class("add", _ref("X2"), _ref("X1")),
        "Common": _class("and", _ref("Reverse"), _ref("GPR")),
        "Rest": _class("sub", _ref("GPR"), _ref("X1"), _ref("X2")),
        "Empty": _class("sub", _ref("GPR"), _ref("GPR")),
        "QQ": _class("add", _ref("QSeqPairs")),
        "QSeqPairs": {"!superclasses": ["RegisterTuples"]},
    }
    classes = RegisterClasses(records)
    assert classes.members("Common") == ("X2", "X1")
    assert classes.members("Rest") == ("X0",)
    other = RegisterClasses(records | {"GPR": _class("add", _ref("X1"))})
    assert other.members("GPR") == ("X1",)
    with pytest.raises(ValueError, match="QSeqPairs"):
        classes.members("QQ")
    with pytest.raises(ValueError, match="Empty register class Empty"):
        classes.members("Empty")


def test_requested_registers_include_children_in_stable_order() -> None:
    records = {
        "X0": _register(sub_32="W0", sub_32_hi="W0_HI"),
        "W0_HI": _register(),
        "W0": _register(),
        "NZCV": _register(),
        "Unused": _register(),
    }
    registers, units = register_units(records, ["X0", "NZCV"])
    assert units == ["NZCV", "W0", "W0_HI"]
    assert list(registers) == [*units, "X0"]
    assert registers["X0"].sub_registers["sub_32"] == "W0"
    assert registers["X0"].register_units == 0b110
    assert registers["W0"].register_units == 0b010
