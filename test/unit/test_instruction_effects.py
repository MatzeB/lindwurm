"""LLVM's inferred memory and side effects as the floor of the generated
instructions' state (x86/llvmtables/instruction_flags.py and
`apply_llvm_effects()` in make_instruction_defs.py)."""

from __future__ import annotations

import pytest

from mir.mioperation import (
    AntiDependencyState,
    MIOperationName,
    ReadState,
    WriteRegister,
    WriteState,
)
from x86.gen import instructions as ins
from x86.llvmtables.instruction_flags import parse
from x86.llvmtables.make_instruction_defs import (
    LOAD_ONLY,
    NO_STATE,
    apply_llvm_effects,
    check_omitted_results,
)
from x86.traits import HAS_SIDEEFFECTS, MAY_LOAD, MAY_STORE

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
    flags = (
        parse(_INC.splitlines())
        | {name: ["MayLoad"] for name in NO_STATE}
        | {name: ["MayLoad", "UnmodeledSideEffects"] for name in LOAD_ONLY}
    )
    apply_llvm_effects(data, flags)
    assert data["MFENCE"] | {} == {
        "!superclasses": ["X86Inst"],
        "mayLoad": 1,
        "mayStore": 1,
        "hasSideEffects": 1,
    }
    assert data["BSF32rr"] == _instruction()


def test_load_only_instructions_lose_the_guessed_side_effects() -> None:
    flags = {name: ["UnmodeledSideEffects"] for name in NO_STATE} | {
        name: ["MayLoad", "UnmodeledSideEffects"] for name in LOAD_ONLY
    }
    data = {name: _instruction() for name in LOAD_ONLY}
    apply_llvm_effects(data, flags)
    for instance in data.values():
        assert instance == _instruction() | {"mayLoad": 1}
    # MULX64Hrm takes a load's state, not a store's.
    assert isinstance(ins.I_MULX64Hrm.RES_state, AntiDependencyState)
    stale = flags | {next(iter(LOAD_ONLY)): ["MayLoad"]}
    with pytest.raises(ValueError, match="LOAD_ONLY"):
        apply_llvm_effects({}, stale)


def test_missing_descriptions_and_stale_exemptions_fail() -> None:
    exempt = {name: ["UnmodeledSideEffects"] for name in NO_STATE} | {
        name: ["MayLoad", "UnmodeledSideEffects"] for name in LOAD_ONLY
    }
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


def test_every_effect_has_state_and_nothing_else_does() -> None:
    # The verifier holds each instruction to the state its opcode declares
    # (mir/verify.py), so an effect without one would go unordered: a load,
    # a store or a side effect reads and writes a state, and an instruction
    # with none of them takes no state at all.
    effects = (MAY_LOAD, MAY_STORE, HAS_SIDEEFFECTS)
    for name, op in vars(ins).items():
        if not isinstance(op, MIOperationName) or not name.startswith("I_"):
            continue
        specs = op.operands_results
        reads = any(isinstance(spec, ReadState) for spec in specs)
        writes = any(
            isinstance(spec, (WriteState, AntiDependencyState)) for spec in specs
        )
        effect = any(op.has_trait(trait) for trait in effects)
        assert (reads, writes) == (effect, effect) or op.name in NO_STATE, op.name


def test_omitted_results_are_marked_and_checked() -> None:
    # VZEROUPPER may go without its YMM results; nothing else may drop one.
    for spec in ins.I_VZEROUPPER.operands_results:
        assert isinstance(spec, WriteRegister) and spec.omissible, spec
    assert not any(
        isinstance(spec, WriteRegister) and spec.omissible
        for spec in ins.I_DIV32r.operands_results
    )
    with pytest.raises(ValueError, match="OMITTED_RESULTS lists VZEROUPPER"):
        check_omitted_results({"VZEROUPPER": _instruction()})
