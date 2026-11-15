"""Opcode-object classifications retain conservative x86 policy boundaries."""

from __future__ import annotations

import builtins

from ir.ir import Operation
from x86.division import (
    I_DIV64r_FAST32,
    I_DIV64r_GUARDED,
    I_DIV64r_SHORT_DIVIDEND,
    I_IDIV64r_GUARDED,
)
from x86.frozendict_compat import frozendict
from x86.gen.instructions import (
    CARRY_FLAG_USERS,
    FMA_COMMUTED,
    FMA_ENCODINGS,
    INTEGER_COMPARISONS,
    MACRO_FUSION_KINDS,
    RELOAD_VECTOR_FORMS,
    I_ADC64rr,
    I_ADD64mr,
    I_AND64rr,
    I_CMP64mi32,
    I_CMP64rr,
    I_INC64r,
    I_MOV64rm,
    I_MULSSrm,
    I_SBB32rr,
    I_TEST64mr,
    I_VFMADD132PDm,
    I_VFMADD213PDr,
    I_VFMADD213SSr,
    I_VFMADD213SSr_Int,
    I_VFMADD231PDm,
    I_VFMADD231PDr,
    I_VMOVUPSYrm,
    I_VPMULLQZ128rr,
    I_VPMULLQZ256rr,
    I_VPMULLQZrr,
)
from x86.latency import instruction_latency


def test_fusion_classification_keeps_its_encoding_boundaries() -> None:
    assert MACRO_FUSION_KINDS[I_AND64rr] == "test"
    assert MACRO_FUSION_KINDS[I_CMP64rr] == "cmp"
    assert MACRO_FUSION_KINDS[I_INC64r] == "inc"
    assert I_TEST64mr in MACRO_FUSION_KINDS
    assert I_CMP64mi32 not in MACRO_FUSION_KINDS
    assert I_ADD64mr not in MACRO_FUSION_KINDS
    assert I_CMP64mi32 in INTEGER_COMPARISONS
    assert I_ADC64rr in CARRY_FLAG_USERS
    assert I_SBB32rr in CARRY_FLAG_USERS
    assert I_CMP64rr not in CARRY_FLAG_USERS


def test_latency_keeps_load_and_manual_pseudo_estimates() -> None:
    for opcode, expected in (
        (I_MOV64rm, 5),
        (I_VMOVUPSYrm, 6),
        (I_MULSSrm, 9),
        (I_DIV64r_FAST32, 25),
        (I_DIV64r_GUARDED, 25),
        (I_DIV64r_SHORT_DIVIDEND, 25),
        (I_IDIV64r_GUARDED, 25),
    ):
        assert instruction_latency(Operation(name=opcode)) == expected


def test_vector_and_fma_relations_use_opcodes() -> None:
    assert RELOAD_VECTOR_FORMS[I_VPMULLQZ128rr, 128] is I_VPMULLQZ128rr
    assert RELOAD_VECTOR_FORMS[I_VPMULLQZ128rr, 256] is I_VPMULLQZ256rr
    assert RELOAD_VECTOR_FORMS[I_VPMULLQZ128rr, 512] is I_VPMULLQZrr
    assert (I_VFMADD213SSr, 256) not in RELOAD_VECTOR_FORMS
    assert FMA_COMMUTED[I_VFMADD213PDr] is I_VFMADD231PDr
    assert FMA_COMMUTED[I_VFMADD231PDr] is I_VFMADD213PDr
    assert FMA_COMMUTED[I_VFMADD132PDm] is I_VFMADD231PDm


def test_fma_encoding_metadata_keeps_intrinsic_upper_lane_contract() -> None:
    assert not FMA_ENCODINGS[I_VFMADD213SSr][-1]
    assert FMA_ENCODINGS[I_VFMADD213SSr_Int][-1]


def test_shared_frozendict_uses_the_available_builtin() -> None:
    assert frozendict is getattr(builtins, "frozendict", dict)
    assert type(MACRO_FUSION_KINDS) is frozendict
