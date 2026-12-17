from __future__ import annotations

from llvm_ir.types import IntegerType
from llvm_transform.lsr_formula import Formula, UseKind
from llvm_transform.strength_reduction import LSRUse, _UnrolledUses


def test_unrolled_uses_track_formula_deletion_and_swap_removal() -> None:
    matching = Formula()
    distinct = Formula(unfolded_offset=1)
    uses = [
        LSRUse(UseKind.ADDRESS, IntegerType(32), formulae=[formula])
        for formula in (matching, matching, distinct, matching)
    ]
    candidates = _UnrolledUses(uses)
    assert candidates.find(0, uses[0], matching) == 1
    assert candidates.find(3, uses[3], matching) == 0

    candidates.swap_remove(0)
    uses[0] = uses.pop()
    assert candidates.find(1, uses[1], matching) == 0

    candidates.delete_formula(0, uses[0], matching)
    uses[0].delete_formula(0)
    assert candidates.find(0, uses[0], matching) == 1

    candidates.swap_remove(1)
    uses[1] = uses.pop()
    assert candidates.find(0, uses[0], matching) is None
    assert candidates.find(0, uses[0], distinct) == 1
