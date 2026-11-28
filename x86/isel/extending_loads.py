"""Form native scalar extending loads at the x86 selection boundary.

The earlier generic passes can still build or inspect a load and its cast.
Selection contracts the mixed-width sharing idiom once that work is done.
"""

from __future__ import annotations

from dataclasses import replace

from ir.ir import OpOperand
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.extension import ExtensionKind
from isel.generic_analysis.demanded_bits import demanded_low_bits
from llvm_ir.types import IntegerType
from mir.mifunction import MIFunction, inherit_value_name
from x86.gen.instructions import (
    I_MOV32rm,
    I_MOVSX32rm8,
    I_MOVSX32rm16,
    I_MOVSX64rm8,
    I_MOVSX64rm16,
    I_MOVSX64rm32,
    I_MOVZX32rm8,
    I_MOVZX32rm16,
)

_SIGNED = ExtensionKind.SIGN
_ZERO = ExtensionKind.ZERO
EXTENDING_LOAD_FORMS = {
    (_SIGNED, 8, 32): I_MOVSX32rm8,
    (_SIGNED, 8, 64): I_MOVSX64rm8,
    (_SIGNED, 16, 32): I_MOVSX32rm16,
    (_SIGNED, 16, 64): I_MOVSX64rm16,
    (_SIGNED, 32, 64): I_MOVSX64rm32,
    (_ZERO, 8, 32): I_MOVZX32rm8,
    (_ZERO, 8, 64): I_MOVZX32rm8,
    (_ZERO, 16, 32): I_MOVZX32rm16,
    (_ZERO, 16, 64): I_MOVZX32rm16,
    (_ZERO, 32, 64): I_MOV32rm,
}


def form_extending_loads(function: MIFunction) -> None:
    """Merge the cast when its narrow users already read through a truncation."""
    for block in function:
        for cast in list(block.operations):
            if cast.name not in (ops.I_SExt, ops.I_ZExt):
                continue
            source = cast.operands[0].value
            load = g.defining_op(source)
            if (
                load is None
                or load.name is not ops.I_Load
                or load.block is not block
                or len(source.uses) != 1
            ):
                continue
            result = cast.results[0]
            narrow, wide = g.value_type(source), g.value_type(result)
            if not isinstance(narrow, IntegerType) or not isinstance(wide, IntegerType):
                continue
            access = load.props(ops.LoadProperties)
            kind = _SIGNED if cast.name is ops.I_SExt else _ZERO
            if (
                (kind, narrow.bits, wide.bits) not in EXTENDING_LOAD_FORMS
                or access.extension is not None
                or access.memory_bits not in (None, narrow.bits)
                or access.ordering is not None
                or access.volatile
                or access.elementwise
                or cast.props(ops.CastProperties).flags
                or not any(
                    isinstance(use, OpOperand)
                    and use.owner.name is ops.I_Trunc
                    and g.value_type(use.owner.results[0]) == narrow
                    for use in result.uses
                )
                or demanded_low_bits(result) <= narrow.bits
            ):
                continue
            # Keep the original address, state edges and access metadata.
            # Narrow range bounds do not describe the extended result.
            load.properties = replace(
                access, memory_bits=narrow.bits, extension=kind, range=None
            )
            source.type = result.type
            replace_uses_with(result, source)
            inherit_value_name(result, source)
            invalidate_operation(cast)
