"""Expand vector intrinsics into other vector operations before vector
legalization, independent of how legalization then treats their types, as
LLVM expands them before type legalization:

- `llvm.vector.reduce.fadd` and `fmul` take a start value and become one
  `extractelement` and one `fadd` or `fmul` per lane, in lane order from
  the start value, as ExpandReductions' ordered reduction does. That is
  right whatever fast-math flags the call has.
- `llvm.experimental.vector.extract.last.active` selects each lane over the
  preceding result, in increasing lane order, starting from the fallback.
  The highest active lane wins; an all-false mask returns the fallback.
- `llvm.experimental.cttz.elts`, the number of the first set lane of a mask
  or the number of lanes if none is, becomes SelectionDAGBuilder's
  expansion: the lanes' numbers counted down from the number of lanes,
  selected under the mask, their unsigned maximum taken from the number of
  lanes.

The caller replaces nothing else; `expand_vector_intrinsics()` returns
whether it changed the function.
"""

from __future__ import annotations

from ir.ir import Operation, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.rewrite import emit_before, replace_pure
from llvm_ir.constants import ConstantAggregateZero, ConstantInt, ConstantVector
from llvm_ir.types import FunctionType, IntegerType, VectorType
from mir.mifunction import MIFunction

from .rewrite import declare_function

# Floating-point reductions with a start value, by the step of each lane.
_ORDERED_REDUCTIONS = {"fadd": ops.I_FAdd, "fmul": ops.I_FMul}


def _call_name(operation: Operation) -> str:
    return g.attr(operation.operands[0].value, "name", "") or ""


def _ordered_reduction(operation: Operation) -> Operation:
    name = _call_name(operation)
    step = _ORDERED_REDUCTIONS[name.split(".")[3]]
    arguments = g.call_arguments(operation)
    vector_type = g.value_type(arguments[1]) if len(arguments) == 2 else None
    if not isinstance(vector_type, VectorType) or vector_type.scalable:
        raise ValueError(f"Invalid vector reduction {name}")
    start, vector = arguments
    element = vector_type.element_type
    result: Operation | None = None
    for n in range(vector_type.num_elements):
        lane = emit_before(
            operation,
            ops.I_ExtractElement,
            element,
            (vector, ConstantInt(IntegerType(64), n)),
        )
        result = emit_before(
            operation, step, element, (start if result is None else result, lane)
        )
    assert result is not None
    return result


def _first_set_lane(operation: Operation) -> Operation:
    name = _call_name(operation)
    arguments = g.call_arguments(operation)
    mask_type = g.value_type(arguments[0]) if len(arguments) == 2 else None
    typ = g.value_type(operation.results[0])
    if (
        not isinstance(mask_type, VectorType)
        or mask_type.scalable
        or mask_type.element_type != IntegerType(1)
        or not isinstance(typ, IntegerType)
    ):
        raise ValueError(f"Invalid {name}")
    lanes = mask_type.num_elements
    counts_type = VectorType(typ, lanes)
    counts = ConstantVector(
        counts_type, [ConstantInt(typ, lanes - n) for n in range(lanes)]
    )
    selected = emit_before(
        operation,
        ops.I_Select,
        counts_type,
        (arguments[0], counts, ConstantAggregateZero(counts_type)),
    )
    reduction_type = FunctionType(typ, (counts_type,), False)
    reduction = declare_function(
        operation, f"llvm.vector.reduce.umax.v{lanes}i{typ.bits}", reduction_type
    )
    maximum = emit_before(
        operation,
        ops.I_Call,
        typ,
        (reduction, selected),
        function_type=reduction_type,
        num_arguments=1,
        argument_attributes=(),
    )
    return emit_before(operation, ops.I_Sub, typ, (ConstantInt(typ, lanes), maximum))


def _last_active_lane(operation: Operation) -> Operation:
    name = _call_name(operation)
    arguments = g.call_arguments(operation)
    typ = g.value_type(arguments[0]) if len(arguments) == 3 else None
    if not isinstance(typ, VectorType) or typ.scalable:
        raise ValueError(f"Invalid {name}")
    vector, mask, fallback = arguments
    element = typ.element_type
    if (
        g.value_type(mask) != VectorType(IntegerType(1), typ.num_elements)
        or g.value_type(fallback) != element
        or g.attr(operation, "function_type").return_type != element
    ):
        raise ValueError(f"Invalid {name}")
    result: Value | Operation = fallback
    for n in range(typ.num_elements):
        index = ConstantInt(IntegerType(64), n)
        lane = emit_before(operation, ops.I_ExtractElement, element, (vector, index))
        active = emit_before(
            operation, ops.I_ExtractElement, IntegerType(1), (mask, index)
        )
        result = emit_before(operation, ops.I_Select, element, (active, lane, result))
    assert isinstance(result, Operation)
    return result


def expand_vector_intrinsics(function: MIFunction) -> bool:
    """Expand the vector intrinsics the module documentation lists."""
    changed = False
    for block in function:
        for operation in list(block.operations):
            if operation.name is not ops.I_Call:
                continue
            name = _call_name(operation)
            if name.startswith("llvm.vector.reduce.") and (
                name.split(".")[3] in _ORDERED_REDUCTIONS
            ):
                replace_pure(operation, _ordered_reduction(operation))
            elif name.startswith("llvm.experimental.vector.extract.last.active."):
                replace_pure(operation, _last_active_lane(operation))
            elif name.startswith("llvm.experimental.cttz.elts."):
                replace_pure(operation, _first_set_lane(operation))
            else:
                continue
            changed = True
    return changed
