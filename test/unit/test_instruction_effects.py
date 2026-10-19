"""LLVM's inferred memory and side effects as the floor of the generated
instructions' state (x86/llvmtables/instruction_flags.py and
`apply_llvm_effects()` in make_instruction_defs.py)."""

from __future__ import annotations

import pytest

from x86.gen import instructions as ins
from x86.llvmtables.instruction_flags import parse
from x86.llvmtables.make_instruction_defs import NO_STATE, apply_llvm_effects

_FIELDS = "\t6,\t1,\t0,\t74,\t0,\t0,\tX86OpInfoBase + 249,\t0,\t"
_INC = "\n".join(
    [
        "    { 2587,"
        + _FIELDS
        + "0|(1ULL<<MCID::FoldableAsLoad)|(1ULL<<MCID::MayLoad)"
        + "|(1ULL<<MCID::Rematerializable), 0x4580000119ULL },  // MOV32rm",
        "    { 1082," + _FIELDS + "0, 0x5e00002129ULL },  // BSF32rr",
        "    { 9131,"
        + _FIELDS
        + "0|(1ULL<<MCID::MayLoad)|(1ULL<<MCID::MayStore)"
        + "|(1ULL<<MCID::UnmodeledSideEffects), 0x570000203eULL },  // MFENCE",
        "    2587, // MOV32rm",
    ]
)


def test_parse_reads_the_effect_flags_of_each_description() -> None:
    assert parse(_INC.splitlines()) == {
        "MOV32rm": ["MayLoad"],
        "BSF32rr": [],
        "MFENCE": ["MayLoad", "MayStore", "UnmodeledSideEffects"],
    }


def _instruction() -> dict[str, object]:
    return {"!superclasses": ["X86Inst"]}


def test_llvm_effects_are_adopted() -> None:
    data = {"MFENCE": _instruction(), "BSF32rr": _instruction()}
    flags = parse(_INC.splitlines()) | {name: ["MayLoad"] for name in NO_STATE}
    apply_llvm_effects(data, flags)
    assert data["MFENCE"] | {} == {
        "!superclasses": ["X86Inst"],
        "mayLoad": 1,
        "mayStore": 1,
        "hasSideEffects": 1,
    }
    assert data["BSF32rr"] == _instruction()


def test_missing_descriptions_and_stale_exemptions_fail() -> None:
    exempt = {name: ["UnmodeledSideEffects"] for name in NO_STATE}
    with pytest.raises(ValueError, match="No LLVM instruction description"):
        apply_llvm_effects({"BSF32rm": _instruction()}, exempt)
    stale = exempt | {"RET64": []}
    with pytest.raises(ValueError, match="RET64"):
        apply_llvm_effects({}, stale)


def test_generated_memory_instructions_have_state() -> None:
    # Unset in the JSON dump, inferred by LLVM from patterns or guessed.
    for op in (
        ins.I_REP_MOVSQ_64,
        ins.I_LCMPXCHG32,
        ins.I_XCHG32rm,
        ins.I_MFENCE,
        ins.I_BSF32rm,
    ):
        assert hasattr(op, "OP_state"), op.name
    assert not hasattr(ins.I_RET64, "OP_state")
