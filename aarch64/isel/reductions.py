"""NEON horizontal operations with a scalar result."""

from __future__ import annotations

from ir.ir import Operation, Value
from isel import matchers as g
from isel.generic_ops import BuiltinCallProperties
from llvm_ir.types import IntegerType, VectorType

from ..instruction_lists import LANE_FORMS, REDUCTIONS, VECTOR_ALU
from .context import Context, _instruction
from .vector_legalize import float_lane
from .vectors import vector_width

_FLOAT_REDUCTIONS = {
    "fmin": "fminnm",
    "fmax": "fmaxnm",
    "fminimum": "fmin",
    "fmaximum": "fmax",
}


def reduction(op: Operation) -> tuple[str, int, int] | None:
    name = op.props(BuiltinCallProperties).callee_name
    if not name.startswith("llvm.vector.reduce.") or g.call_properties(op).bundles:
        return None
    args = g.call_arguments(op)
    if len(args) != 1 or not (size := vector_width(args[0])):
        return None
    typ = g.value_type(args[0])
    assert isinstance(typ, VectorType)
    if bits := float_lane(typ):
        kind = name.split(".")[3]
        if (
            kind in _FLOAT_REDUCTIONS
            and name == f"llvm.vector.reduce.{kind}.v{typ.num_elements}f{bits}"
            and typ.num_elements in (2, 4)
        ):
            return _FLOAT_REDUCTIONS[kind], size, bits
        return None
    if not isinstance(typ.element_type, IntegerType):
        return None
    bits = typ.element_type.bits
    kind = name.split(".")[3]
    if name != f"llvm.vector.reduce.{kind}.v{typ.num_elements}i{bits}":
        return None
    if kind in ("or", "xor", "and") or (kind, size, bits) in REDUCTIONS:
        return kind, size, bits
    return None


def horizontal(ctx: Context, source: Value, kind: str, size: int, bits: int) -> Value:
    if kind.startswith("f"):
        return _instruction(ctx, REDUCTIONS[kind, size, bits], source)
    if kind in ("or", "and", "xor"):
        # Fold the high half into the low half, down to a single lane.
        # The unused high lanes of the EXT may wrap around.
        mnemonic = {"or": "orr", "and": "and", "xor": "eor"}[kind]
        distance = size // 2
        while distance >= bits:
            rotated = _instruction(
                ctx, VECTOR_ALU["ext", size, 8], source, source, imm=distance // 8
            )
            source = _instruction(ctx, VECTOR_ALU[mnemonic, size, 8], source, rotated)
            distance //= 2
    else:
        instruction = REDUCTIONS[kind, size, bits]
        if size == 64 and bits == 32:
            source = _instruction(ctx, instruction, source, source)
        else:
            source = _instruction(ctx, instruction, source)
        size = 64
    return _instruction(ctx, LANE_FORMS["umov", size, bits, 0], source, idx=0)
