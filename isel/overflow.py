"""`llvm.{s,u}{add,sub,mul}.with.overflow` in the widths a target selects.

`widened_overflow()` computes one of a width the target has no
instruction for, such as i4 or an i8 multiplication, in a wider integer:
it overflowed if the wider arithmetic does or extending the narrowed
result does not give the wide one. `widths` names, per kind (`add` and
`sub` for both signs, `smul`, `umul`), the widths the target selects;
`widen_overflow_arithmetic()` puts the two together into the pair.

`expand_wide_overflow()` expands one of 65 to 128 bits into limbs of an
i128 (`i128_overflow_parts()` of isel/wide_integers.py), a narrower one
extended to i128 first. Both rewrite the intrinsic's `extractvalue` users.
"""

from __future__ import annotations

from collections.abc import Mapping

from ir.ir import Block, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import callee_name
from isel.generic_build import build_poison, build_value, function_of
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    IndicesProperties,
)
from isel.rewrite_utils import replace_pure
from isel.wide_integers import i128_overflow_parts
from llvm_ir.instructions import Predicate
from llvm_ir.types import FunctionType, IntegerType, StructType
from mir.mioperation import MIOperationName
from mir.mistate import input_state, type_state

OVERFLOW_OPERATIONS = {"add": ops.I_Add, "sub": ops.I_Sub, "mul": ops.I_Mul}
OVERFLOW_PREFIXES = tuple(
    f"llvm.{sign}{arithmetic}.with.overflow."
    for sign in "su"
    for arithmetic in OVERFLOW_OPERATIONS
)


def narrow_overflow_result(
    block: Block,
    typ: IntegerType,
    result: Value,
    overflow: Value | None,
    extend: MIOperationName,
) -> tuple[Value, Value]:
    """Detect overflow of the original width as well as the carrier width."""
    narrow = build_value(block, ops.I_Trunc, typ, (result,), CastProperties())
    extended = build_value(
        block, extend, g.value_type(result), (narrow,), CastProperties()
    )
    flag_type = IntegerType(1)
    lost = build_value(
        block,
        ops.I_ICmp,
        flag_type,
        (extended, result),
        CompareProperties(pred=Predicate.NE),
    )
    if overflow is not None:
        lost = build_value(
            block, ops.I_Or, flag_type, (overflow, lost), BinOpProperties()
        )
    return narrow, lost


def native_overflow(
    block: Block, kind: str, typ: IntegerType, first: Value, second: Value
) -> tuple[Value, Value]:
    """The intrinsic `kind` of `typ` on `first` and `second`, its result and
    its overflow bit, for a width the target selects."""
    flag_type = IntegerType(1)
    pair_type = StructType((typ, flag_type))
    pair = build_value(
        block,
        ops.I_BuiltinCall,
        pair_type,
        (first, second),
        BuiltinCallProperties(
            callee_name=f"llvm.{kind}.with.overflow.i{typ.bits}",
            function_type=FunctionType(pair_type, (typ, typ), False),
            num_arguments=2,
            attributes=UNORDERED_ATTRIBUTES,
        ),
    )
    return (
        build_value(block, ops.I_ExtractValue, typ, (pair,), IndicesProperties((0,))),
        build_value(
            block, ops.I_ExtractValue, flag_type, (pair,), IndicesProperties((1,))
        ),
    )


def widened_overflow(
    operation: Operation,
    widths: Mapping[str, tuple[int, ...]],
    carriers: tuple[int, ...] = (8, 16, 32, 64),
) -> tuple[Value, Value] | None:
    """The result and the overflow bit of `llvm.{s,u}{add,sub,mul}.with.overflow`
    of a width without an instruction that reports the overflow, such as
    i4, which clang makes of a switch on a narrow field, or an i8
    multiplication: the arithmetic in a wider type. It overflowed if the
    carrier overflows or extending the narrowed result does not give the
    wide one, the narrowest of `carriers` that holds the arithmetic. None
    for a width in `widths`, which leaves `operation`."""
    name = callee_name(operation)
    kind = name.removeprefix("llvm.").split(".")[0]
    signed, arithmetic = kind[0] == "s", kind[1:]
    pair_type = g.call_properties(operation).function_type.return_type
    if (
        arithmetic not in OVERFLOW_OPERATIONS
        or not isinstance(pair_type, StructType)
        or len(pair_type.contained_types) != 2
    ):
        return None
    typ = pair_type.contained_types[0]
    if not isinstance(typ, IntegerType):
        return None
    supported = widths[kind if arithmetic == "mul" else arithmetic]
    if typ.bits in supported:
        return None
    # A sum or difference needs one more bit, a product twice as many.
    needed = 2 * typ.bits if arithmetic == "mul" else typ.bits + 1
    bits = next((n for n in carriers if n >= needed), None)
    if bits is None and not (arithmetic == "mul" and typ.bits < 64):
        return None
    wide = IntegerType(bits or 64)
    block = operation.block
    extend = ops.I_SExt if signed else ops.I_ZExt
    first, second = (
        build_value(block, extend, wide, (argument,), CastProperties())
        for argument in g.call_arguments(operation)
    )
    if bits is None:
        result, carrier_overflow = native_overflow(block, kind, wide, first, second)
    else:
        result = build_value(
            block,
            OVERFLOW_OPERATIONS[arithmetic],
            wide,
            (first, second),
            BinOpProperties(),
        )
        carrier_overflow = None
    return narrow_overflow_result(block, typ, result, carrier_overflow, extend)


def widen_overflow_arithmetic(
    operation: Operation, widths: Mapping[str, tuple[int, ...]]
) -> bool:
    """`widened_overflow()`, put together into the intrinsic's pair."""
    parts = widened_overflow(operation, widths)
    if parts is None:
        return False
    pair = _pair(operation, parts)
    for result in operation.results:
        replace_uses_with(
            result,
            input_state(operation) if result.type is type_state else pair,
        )
    invalidate_operation(operation)
    return True


def _pair(operation: Operation, parts: tuple[Value, Value]) -> Value:
    """The intrinsic's struct result of its result and overflow bit."""
    block = operation.block
    pair_type = g.call_properties(operation).function_type.return_type
    pair = build_value(
        block,
        ops.I_InsertValue,
        pair_type,
        (build_poison(function_of(block), pair_type), parts[0]),
        IndicesProperties(indices=(0,)),
    )
    return build_value(
        block,
        ops.I_InsertValue,
        pair_type,
        (pair, parts[1]),
        IndicesProperties(indices=(1,)),
    )


def overflow_extracts(operation: Operation) -> list[Operation] | None:
    """The `extractvalue` users of an overflow intrinsic, or None where
    something else reads the pair, or it has operand bundles."""
    if g.call_properties(operation).bundles:
        return None
    extracts: list[Operation] = []
    for use in g.result_value(operation).uses:
        if not isinstance(use, OpOperand) or use.owner.name is not ops.I_ExtractValue:
            return None
        extracts.append(use.owner)
    return extracts


def replace_extracts(
    operation: Operation, extracts: list[Operation], parts: tuple[Value, Value]
) -> None:
    """Give each `extractvalue` of `extracts` its part and retire the
    intrinsic `operation`."""
    for extract in extracts:
        (index,) = extract.props(IndicesProperties).indices
        replace_pure(extract, parts[index])
    replace_pure(operation, parts[0])


def expand_wide_overflow(operation: Operation, kind: str, typ: IntegerType) -> bool:
    """The intrinsic `kind` of `typ`, of 65 to 128 bits, in i128 limbs: an
    `extractvalue` takes its part, another reader, as a return or a call
    of the whole pair, the pair built again."""
    if g.call_properties(operation).bundles:
        return False
    extracts = [
        use.owner
        for use in g.result_value(operation).uses
        if isinstance(use, OpOperand) and use.owner.name is ops.I_ExtractValue
    ]
    first, second = g.call_arguments(operation)
    if typ.bits < 128:
        block = operation.block
        carrier = IntegerType(128)
        extend = ops.I_SExt if kind.startswith("s") else ops.I_ZExt
        first, second = (
            build_value(block, extend, carrier, (operand,), CastProperties())
            for operand in (first, second)
        )
        result, overflow = i128_overflow_parts(operation, kind, first, second)
        parts = narrow_overflow_result(block, typ, result, overflow, extend)
    else:
        parts = i128_overflow_parts(operation, kind, first, second)
    for extract in extracts:
        (index,) = extract.props(IndicesProperties).indices
        replace_pure(extract, parts[index])
    result = g.result_value(operation)
    if result.uses:
        replace_uses_with(result, _pair(operation, parts))
    replace_pure(operation, parts[0])
    return True
