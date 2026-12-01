"""A flag producer moves ahead of the conversions its reader waits for,
unless its register result is read too (scheduler/flag_producers.py)."""

from __future__ import annotations

from pathlib import Path

from ir.ir import Operation
from mir.mifunction import MIFunction
from scheduler.flag_producers import hoist_flag_producers
from x86.parse import parse_mir
from x86.regalloc import UNSPILLABLE_REGISTERS

INPUT = Path(__file__).parent.parent / "x86/schedule/flag_producers.mi"


def _function(name: str) -> MIFunction:
    with INPUT.open(encoding="utf-8") as stream:
        module = parse_mir(stream)
    return next(function for function in module.functions if function.name == name)


def _names(function: MIFunction) -> list[str]:
    return [operation.name.name for operation in function.blocks[0].operations]


_STEP = ["arbitrary", "VCVTSI2SSrr", "VFMADD213SSr", "VCVTTSS2SIrr"]


def test_producers_move_ahead_of_the_chain() -> None:
    function = _function("chain")
    hoist_flag_producers(function, UNSPILLABLE_REGISTERS)
    assert _names(function) == [
        "arbitrary_state",
        "VMOVSSrm",
        "ANDN64rr",
        *_STEP,
        "CMOV32rr",
        "ANDN64rr",
        *_STEP,
        "CMOV32rr",
        "ANDN64rr",
        *_STEP,
        "CMOV32rr",
        "RET64",
    ]


def test_used_results_keep_their_place() -> None:
    function = _function("used")
    hoist_flag_producers(function, UNSPILLABLE_REGISTERS)
    # The first ANDN moves; the two whose results the ADD reads stay in
    # front of their CMOVs.
    assert _names(function) == [
        "arbitrary_state",
        "VMOVSSrm",
        "ANDN64rr",
        *_STEP,
        "CMOV32rr",
        *_STEP,
        "ANDN64rr",
        "CMOV32rr",
        *_STEP,
        "ANDN64rr",
        "CMOV32rr",
        "ADD64rr",
        "RET64",
    ]


def _always_adjacent(_producer: Operation, _reader: Operation) -> bool:
    return True


def test_adjacent_pairs_stay() -> None:
    function = _function("chain")
    before = _names(function)
    hoist_flag_producers(function, UNSPILLABLE_REGISTERS, _always_adjacent)
    assert _names(function) == before
