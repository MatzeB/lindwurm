"""Upper bounds of unsigned integer values, for cheaper code where a value
is known to be small.

`unsigned_upper_bound(value)` returns a number no unsigned value of `value`
exceeds, at most `2^bits - 1` for an `iN`. It looks through constants,
`urem`, `udiv`, `and`, `lshr` by constants, `zext`, and through `add`, `mul`
and `shl` where the bounds of their operands rule out wrapping; `select` and
`phi` take the largest bound of their inputs. A cycle through phis, and
anything else, is unbounded. The walk is limited in depth.

Instruction selection divides by a constant with a shorter multiplication
where the dividend is bounded (`isel/magic_division.py`), as LLVM uses the
dividend's known leading zeros.
"""

from __future__ import annotations

from llvm_ir.basic_block import Instruction
from llvm_ir.constants import ConstantInt
from llvm_ir.instructions import (
    Add,
    And,
    LShr,
    Mul,
    Phi,
    Select,
    Shl,
    UDiv,
    URem,
    ZExt,
)
from llvm_ir.types import IntegerType
from llvm_ir.values import Value

_DEPTH = 12


def _unsigned_constant(value: Value) -> int | None:
    if not isinstance(value, ConstantInt):
        return None
    typ = value.type
    assert isinstance(typ, IntegerType)
    return value.value & ((1 << typ.bits) - 1)


def unsigned_upper_bound(value: Value) -> int:
    typ = value.type
    assert isinstance(typ, IntegerType)
    return _bound(value, typ.bits, _DEPTH, set())


def _bound(value: Value, bits: int, depth: int, visiting: set[int]) -> int:
    full = (1 << bits) - 1
    constant = _unsigned_constant(value)
    if constant is not None:
        return constant
    # id-ok: Ancestor recursion frames keep all visited values alive.
    if depth == 0 or id(value) in visiting:
        return full
    # id-ok: Ancestor recursion frames keep all visited values alive.
    visiting = visiting | {id(value)}
    depth -= 1

    if not isinstance(value, Instruction):
        return full

    def operand(index: int) -> int:
        assert isinstance(value, Instruction)
        inner = value.operands[index]
        inner_type = inner.type
        if not isinstance(inner_type, IntegerType):
            return full
        return _bound(inner, inner_type.bits, depth, visiting)

    if isinstance(value, URem):
        divisor = _unsigned_constant(value.operands[1])
        if divisor:
            return min(operand(0), divisor - 1)
    elif isinstance(value, UDiv):
        divisor = _unsigned_constant(value.operands[1])
        if divisor:
            return operand(0) // divisor
    elif isinstance(value, And):
        return min(operand(0), operand(1))
    elif isinstance(value, LShr):
        amount = _unsigned_constant(value.operands[1])
        if amount is not None and amount < bits:
            return operand(0) >> amount
    elif isinstance(value, ZExt):
        return operand(0)
    elif isinstance(value, Add):
        total = operand(0) + operand(1)
        if total <= full:
            return total
    elif isinstance(value, Mul):
        product = operand(0) * operand(1)
        if product <= full:
            return product
    elif isinstance(value, Shl):
        amount = _unsigned_constant(value.operands[1])
        if amount is not None and amount < bits:
            shifted = operand(0) << amount
            if shifted <= full:
                return shifted
    elif isinstance(value, Select):
        return max(operand(1), operand(2))
    elif isinstance(value, Phi):
        incoming = [
            _bound(inner, bits, depth, visiting)
            for inner in value.operands
            if isinstance(inner.type, IntegerType)
        ]
        if incoming:
            return max(incoming)
    return full
