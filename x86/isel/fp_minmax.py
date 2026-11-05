"""Exact x86 MIN/MAX matches, including operand order for NaNs and zeros."""

from __future__ import annotations

from ir.ir import Operation, Value
from isel import matchers as g
from isel.generic_ops import CompareProperties
from llvm_ir.instructions import Predicate

# Normalize the predicate to compare the selected true arm against the false.
_SWAPPED = {
    Predicate.OLT: Predicate.OGT,
    Predicate.OGT: Predicate.OLT,
    Predicate.ULE: Predicate.UGE,
    Predicate.UGE: Predicate.ULE,
}


def minmax_operands(
    compare: Operation, true: Value, false: Value
) -> tuple[bool, Value, Value] | None:
    """MIN or MAX and its ordered inputs, or None for a different select.

    MIN/MAX return their second input for unordered or equal operands. Only
    these four predicates choose one arm for both cases; OLE/OGE and ULT/UGT
    would change NaN payloads or the sign of zero for one of them.
    """
    lhs, rhs = g.data_inputs(compare)
    pred = compare.props(CompareProperties).pred
    if pred not in _SWAPPED:
        return None
    if lhs is false and rhs is true:
        pred = _SWAPPED[pred]
    elif lhs is not true or rhs is not false:
        return None
    minimum = pred in (Predicate.OLT, Predicate.ULE)
    if pred in (Predicate.ULE, Predicate.UGE):
        true, false = false, true
    return minimum, true, false
