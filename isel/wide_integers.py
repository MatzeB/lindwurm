"""Lower i65..i128 register computations to i64 words before scalar legalization.

Wider integers are lowered only in equality comparisons of loads and
constants, word by word; anything else wider than 128 bits is rejected.

Join/extract operations retain logical values at CFG and ABI boundaries; a target
must select those boundaries as two words, low first. Memory is little-endian,
with serial state edges and the original access attributes. Atomic accesses are
not split. Poison-producing arithmetic flags may be dropped, but all generated
shifts have counts below the word width, including the zero-count case.
"""

from __future__ import annotations

from math import gcd
from typing import Any

from ir.ir import Operation, OperationName, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import LLVMValueType
from isel.rewrite import as_value, emit_before, input_state, replace_pure
from llvm_ir.constants import (
    Constant,
    ConstantExpr,
    ConstantExprOpcode,
    ConstantInt,
    PoisonValue,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType, Type, VectorType, typ_void
from mir.mifunction import MIFunction
from mir.mistate import type_state

I1 = IntegerType(1)
I64 = IntegerType(64)
I128 = IntegerType(128)


def _wide(value: Value) -> bool:
    return (
        value.type is not type_state
        and isinstance(typ := g.value_type(value), IntegerType)
        and 64 < typ.bits <= 128
    )


def _constant(anchor: Operation, value: int) -> Value:
    value &= (1 << 64) - 1
    if value >= 1 << 63:
        value -= 1 << 64
    return as_value(anchor.block, ConstantInt(I64, value))


def _emit(
    anchor: Operation,
    name: OperationName,
    *inputs: Value,
    typ: Type = I64,
    **attrs: Any,
) -> Value:
    operation = emit_before(anchor, name, typ, inputs, **attrs)
    # A word does not inherit the wide operation's flags or value facts.
    operation.properties = ops.GenericAttributes(attributes=attrs, kind=name)
    return operation.results[0]


def _parts(anchor: Operation, value: Value) -> tuple[Value, Value]:
    if value.owner.name is ops.I_JoinIntegers:
        assert isinstance(value.owner, Operation)
        low, high = g.data_inputs(value.owner)
        return low, high
    low = _emit(anchor, ops.I_ExtractInteger, value, indices=(0,))
    high = _emit(anchor, ops.I_ExtractInteger, value, indices=(1,))
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType) and 64 < typ.bits <= 128
    return low, _mask_high(anchor, high, typ)


def _mask_high(anchor: Operation, high: Value, typ: IntegerType) -> Value:
    if typ.bits == 128:
        return high
    return _emit(anchor, ops.I_And, high, _constant(anchor, (1 << (typ.bits - 64)) - 1))


def _signed_high(anchor: Operation, high: Value, value: Value) -> Value:
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType) and 64 < typ.bits <= 128
    if typ.bits == 128:
        return high
    count = _constant(anchor, 128 - typ.bits)
    return _emit(anchor, ops.I_AShr, _emit(anchor, ops.I_Shl, high, count), count)


def _join(anchor: Operation, low: Value, high: Value) -> Value:
    typ = g.value_type(anchor.results[0])
    assert isinstance(typ, IntegerType) and 64 < typ.bits <= 128
    return _emit(
        anchor, ops.I_JoinIntegers, low, _mask_high(anchor, high, typ), typ=typ
    )


def lower_wide_integer_bitcasts(function: MIFunction, layout: DataLayout) -> bool:
    """Bridge i128 and vectors through two i64 lanes before vector legalization.

    Keeping the vector-to-vector bitcast lets that legalizer regroup unusual
    lanes and masks. Packed vectors can keep their representation while the
    scalar words pass through the ordinary integer legalization later.
    """
    changed = False
    words = VectorType(I64, 2)
    pending = [operation for block in function for operation in block]
    while pending:
        operation = pending.pop()
        block = operation.block
        constant = (
            g.payload(operation.results[0])
            if operation.name is ops.I_Constant
            else None
        )
        if (
            isinstance(constant, ConstantExpr)
            and constant.opcode is ConstantExprOpcode.BITCAST
        ):
            operand = constant.operands[0]
            assert isinstance(operand, Constant)
            source_type = operand.type
        elif operation.name is ops.I_BitCast:
            source_type = g.value_type(operation.operands[0].value)
        else:
            continue
        typ = g.value_type(operation.results[0])
        to_vector = source_type == I128 and isinstance(typ, VectorType)
        from_vector = typ == I128 and isinstance(source_type, VectorType)
        if not (to_vector or from_vector):
            continue
        if not layout.little_endian:
            raise ValueError("Wide integer/vector bitcasts require little endian")
        if isinstance(constant, ConstantExpr):
            source = as_value(block, operand)
            assert isinstance(source.owner, Operation)
            pending.append(source.owner)
        else:
            source = operation.operands[0].value
        if to_vector:
            low, high = _parts(operation, source)
            result = as_value(block, PoisonValue(words))
            for index, part in enumerate((low, high)):
                result = _emit(
                    operation,
                    ops.I_InsertElement,
                    result,
                    part,
                    _constant(operation, index),
                    typ=words,
                )
            if typ != words:
                result = _emit(operation, ops.I_BitCast, result, typ=typ)
        else:
            if source_type != words:
                source = _emit(operation, ops.I_BitCast, source, typ=words)
            parts = [
                _emit(
                    operation,
                    ops.I_ExtractElement,
                    source,
                    _constant(operation, index),
                )
                for index in range(2)
            ]
            result = _join(operation, parts[0], parts[1])
        replace_pure(operation, result)
        changed = True
    return changed


def _cmp(anchor: Operation, pred: Predicate, lhs: Value, rhs: Value) -> Value:
    return _emit(anchor, ops.I_ICmp, lhs, rhs, typ=I1, pred=pred)


def _select(anchor: Operation, cond: Value, yes: Value, no: Value) -> Value:
    return _emit(anchor, ops.I_Select, cond, yes, no)


def _arithmetic(operation: Operation, lhs: Value, rhs: Value) -> Value:
    lo, hi = _parts(operation, lhs)
    rlo, rhi = _parts(operation, rhs)
    name = operation.name
    low = _emit(operation, name, lo, rlo)
    high = hi if name is ops.I_Mul else _emit(operation, name, hi, rhi)
    if name in (ops.I_Add, ops.I_Sub):
        carry = _cmp(
            operation,
            Predicate.ULT,
            low if name is ops.I_Add else lo,
            lo if name is ops.I_Add else rlo,
        )
        carry = _emit(operation, ops.I_ZExt, carry)
        high = _emit(operation, name, high, carry)
    elif name is ops.I_Mul:
        # Only the low 128 bits matter: the high*high product falls outside.
        high = _emit(operation, ops.I_UMulHigh, lo, rlo)
        cross1 = _emit(operation, ops.I_Mul, lo, rhi)
        cross2 = _emit(operation, ops.I_Mul, hi, rlo)
        high = _emit(operation, ops.I_Add, high, cross1)
        high = _emit(operation, ops.I_Add, high, cross2)
    return _join(operation, low, high)


def _shift(operation: Operation, value: Value, amount: Value) -> Value:
    low, high = _parts(operation, value)
    if operation.name is ops.I_AShr:
        high = _signed_high(operation, high, value)
    count, _ = _parts(operation, amount)
    zero = _constant(operation, 0)
    count = _emit(operation, ops.I_And, count, _constant(operation, 127))
    small = _cmp(operation, Predicate.ULT, count, _constant(operation, 64))
    within = _emit(operation, ops.I_And, count, _constant(operation, 63))
    inverse = _emit(operation, ops.I_Sub, zero, within)
    inverse = _emit(operation, ops.I_And, inverse, _constant(operation, 63))
    nonzero = _cmp(operation, Predicate.NE, within, zero)
    left = operation.name is ops.I_Shl
    outgoing = low if left else high
    incoming = high if left else low
    shifted_out = _emit(operation, operation.name, outgoing, within)
    shifted_in = _emit(operation, ops.I_Shl if left else ops.I_LShr, incoming, within)
    crossed = _emit(operation, ops.I_LShr if left else ops.I_Shl, outgoing, inverse)
    crossed = _select(operation, nonzero, crossed, zero)
    joined = _emit(operation, ops.I_Or, shifted_in, crossed)
    fill = (
        _emit(operation, ops.I_AShr, high, _constant(operation, 63))
        if operation.name is ops.I_AShr
        else zero
    )
    out = _select(operation, small, shifted_out, fill)
    into = _select(operation, small, joined, shifted_out)
    return _join(operation, out, into) if left else _join(operation, into, out)


def _compare(operation: Operation, lhs: Value, rhs: Value) -> Value:
    low, high = _parts(operation, lhs)
    rlow, rhigh = _parts(operation, rhs)
    pred = g.attr(operation, "pred")
    if pred in (Predicate.EQ, Predicate.NE):
        lo = _cmp(operation, pred, low, rlow)
        hi = _cmp(operation, pred, high, rhigh)
        return _emit(
            operation, ops.I_And if pred is Predicate.EQ else ops.I_Or, lo, hi, typ=I1
        )
    if pred in (Predicate.SLT, Predicate.SLE, Predicate.SGT, Predicate.SGE):
        high = _signed_high(operation, high, lhs)
        rhigh = _signed_high(operation, rhigh, rhs)
    strict = {
        Predicate.SLT: Predicate.SLT,
        Predicate.SLE: Predicate.SLT,
        Predicate.SGT: Predicate.SGT,
        Predicate.SGE: Predicate.SGT,
        Predicate.ULT: Predicate.ULT,
        Predicate.ULE: Predicate.ULT,
        Predicate.UGT: Predicate.UGT,
        Predicate.UGE: Predicate.UGT,
    }[pred]
    unsigned = {
        Predicate.SLT: Predicate.ULT,
        Predicate.SLE: Predicate.ULE,
        Predicate.SGT: Predicate.UGT,
        Predicate.SGE: Predicate.UGE,
    }.get(pred, pred)
    hi = _cmp(operation, strict, high, rhigh)
    equal = _cmp(operation, Predicate.EQ, high, rhigh)
    lo = _cmp(operation, unsigned, low, rlow)
    tied = _emit(operation, ops.I_And, equal, lo, typ=I1)
    return _emit(operation, ops.I_Or, hi, tied, typ=I1)


def _memory(operation: Operation, layout: DataLayout) -> None:
    words, state = _split_memory(operation, layout)
    replacement = None
    if words is not None:
        low, high = words
        replacement = _join(operation, low, high)
    for result in operation.results:
        value = state if result.type is type_state else replacement
        assert value is not None
        replace_uses_with(result, value)
    invalidate_operation(operation)


def _split_memory(
    operation: Operation, layout: DataLayout
) -> tuple[list[Value] | None, Value]:
    """Emit the word accesses of a wide load or store in front of it: the
    loaded words, low first, or None for a store, and the last state."""
    inputs = g.data_inputs(operation)
    load = operation.name is ops.I_Load
    typ = g.value_type(operation.results[0] if load else inputs[0])
    assert isinstance(typ, IntegerType)
    if g.attr(operation, "ordering") is not None:
        raise ValueError(
            f"Atomic i{typ.bits} accesses require atomic wide-integer lowering"
        )
    if not layout.little_endian:
        raise ValueError("Wide integer memory legalization requires little endian")
    pointer = inputs[0] if load else inputs[1]
    words = None if load else _parts(operation, inputs[0])
    state = input_state(operation)
    results: list[Value | None] = [None] * -(-typ.bits // 64)
    alignment = g.attr(operation, "align", 0) or layout.abi_alignment(typ)
    size = layout.store_size(typ)
    offset = 0
    while offset < size:
        # One full low word, then power-of-two pieces of the partial high
        # word. Never read or write the padding of the type's allocation.
        piece_size = min(8, 1 << ((size - offset).bit_length() - 1))
        piece_type = IntegerType(piece_size * 8)
        index, shift = offset // 8, (offset % 8) * 8
        address = (
            pointer
            if offset == 0
            else _emit(
                operation,
                ops.I_PtrAdd,
                pointer,
                _constant(operation, offset),
                typ=g.value_type(pointer),
            )
        )
        if load:
            operands = [address, state]
        else:
            assert words is not None
            word = words[index]
            if shift:
                word = _emit(operation, ops.I_LShr, word, _constant(operation, shift))
            if piece_type != I64:
                word = _emit(operation, ops.I_Trunc, word, typ=piece_type)
            operands = [word, address, state]
        part = emit_before(
            operation,
            operation.name,
            piece_type if load else typ_void,
            operands,
            align=gcd(alignment, offset),
            volatile=g.attr(operation, "volatile", False),
        )
        assert isinstance(part.properties, ops.GenericAttributes)
        part.properties.source = None
        part.properties.kind = part.name
        state = part.add_result(type_state)
        if load:
            word = part.results[0]
            if piece_type != I64:
                word = _emit(operation, ops.I_ZExt, word)
            if shift:
                word = _emit(operation, ops.I_Shl, word, _constant(operation, shift))
            previous = results[index]
            results[index] = (
                word if previous is None else _emit(operation, ops.I_Or, previous, word)
            )
        offset += piece_size
    if not load:
        return None, state
    words = [word for word in results if word is not None]
    assert len(words) == len(results)
    return words, state


def _wide_equality(operation: Operation) -> bool:
    """Whether `operation` is an equality comparison of integers of whole
    words wider than 128 bits: what clang's memcmp expansion leaves for 32
    or 64 bytes with AVX, two loads compared."""
    if operation.name is not ops.I_ICmp or g.attr(operation, "pred") not in (
        Predicate.EQ,
        Predicate.NE,
    ):
        return False
    typ = g.value_type(g.data_inputs(operation)[0])
    return isinstance(typ, IntegerType) and typ.bits > 128 and typ.bits % 64 == 0


def _equality_words(
    operation: Operation,
    value: Value,
    layout: DataLayout,
    loaded: dict[Value, list[Value]],
) -> list[Value]:
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    constant = g.int_constant(value)
    if constant is not None:
        return [_constant(operation, constant >> s) for s in range(0, typ.bits, 64)]
    owner = value.owner
    if owner.name is not ops.I_Load or not all(
        isinstance(use, OpOperand) and _wide_equality(use.owner) for use in value.uses
    ):
        raise ValueError(
            f"Unsupported i{typ.bits} value: only loads and constants compared "
            "for equality are lowered beyond 128 bits"
        )
    assert isinstance(owner, Operation)
    words = loaded.get(value)
    if words is None:
        words, state = _split_memory(owner, layout)
        assert words is not None
        for result in owner.results:
            if result.type is type_state:
                replace_uses_with(result, state)
        loaded[value] = words
    return words


def _lower_wide_equalities(function: MIFunction, layout: DataLayout) -> None:
    """Compare integers wider than 128 bits for equality word by word: the
    differences of the i64 words or-ed together against zero."""
    loaded: dict[Value, list[Value]] = {}
    for block in function:
        for operation in tuple(block.operations):
            if not _wide_equality(operation):
                continue
            lhs, rhs = g.data_inputs(operation)
            difference: Value | None = None
            for left, right in zip(
                _equality_words(operation, lhs, layout, loaded),
                _equality_words(operation, rhs, layout, loaded),
                strict=True,
            ):
                word = _emit(operation, ops.I_Xor, left, right)
                difference = (
                    word
                    if difference is None
                    else _emit(operation, ops.I_Or, difference, word)
                )
            assert difference is not None
            pred = g.attr(operation, "pred")
            replace_pure(
                operation, _cmp(operation, pred, difference, _constant(operation, 0))
            )
    for value in loaded:
        if not value.uses:
            assert isinstance(value.owner, Operation)
            invalidate_operation(value.owner)


def _rewrite(operation: Operation, layout: DataLayout) -> None:
    name = operation.name
    inputs = g.data_inputs(operation)
    if name in (ops.I_Load, ops.I_Store):
        _memory(operation, layout)
        return
    if name in (
        ops.I_Call,
        ops.I_Invoke,
        ops.I_Return,
        ops.I_JoinIntegers,
        ops.I_ExtractInteger,
    ):
        return
    if name in (ops.I_Constant, ops.I_IConst):
        constant = g.int_constant(operation.results[0])
        if constant is None:
            raise ValueError(
                "Unsupported wide integer constant expression; a target expands "
                "constant expressions before lower_wide_integers (x86: "
                "lower_x86_mir)"
            )
        result = _join(
            operation,
            _constant(operation, constant),
            _constant(operation, constant >> 64),
        )
    elif name in (ops.I_UndefValue, ops.I_PoisonValue):
        result = _join(operation, _constant(operation, 0), _constant(operation, 0))
    elif name in (ops.I_Add, ops.I_Sub, ops.I_Mul, ops.I_And, ops.I_Or, ops.I_Xor):
        result = _arithmetic(operation, *inputs)
    elif name in (ops.I_Shl, ops.I_LShr, ops.I_AShr):
        result = _shift(operation, *inputs)
    elif name is ops.I_ICmp:
        result = _compare(operation, *inputs)
    elif name is ops.I_Select:
        cond, yes, no = inputs
        yl, yh = _parts(operation, yes)
        nl, nh = _parts(operation, no)
        result = _join(
            operation,
            _select(operation, cond, yl, nl),
            _select(operation, cond, yh, nh),
        )
    elif name is ops.I_Freeze:
        low, high = _parts(operation, inputs[0])
        result = _join(
            operation, _emit(operation, name, low), _emit(operation, name, high)
        )
    elif name in (ops.I_ZExt, ops.I_SExt) and _wide(inputs[0]):
        low, high = _parts(operation, inputs[0])
        if name is ops.I_SExt:
            high = _signed_high(operation, high, inputs[0])
        result = _join(operation, low, high)
    elif name in (ops.I_ZExt, ops.I_SExt, ops.I_PtrToInt, ops.I_PtrToAddr):
        low = (
            inputs[0]
            if name in (ops.I_ZExt, ops.I_SExt) and g.value_type(inputs[0]) == I64
            else _emit(operation, name, inputs[0])
        )
        high = (
            _emit(operation, ops.I_AShr, low, _constant(operation, 63))
            if name is ops.I_SExt
            else _constant(operation, 0)
        )
        result = _join(operation, low, high)
    elif name in (ops.I_Trunc, ops.I_IntToPtr):
        low, high = _parts(operation, inputs[0])
        typ = g.value_type(operation.results[0])
        if _wide(operation.results[0]):
            result = _join(operation, low, high)
        else:
            result = low if typ == I64 else _emit(operation, name, low, typ=typ)
    elif name is ops.I_GetElementPtr:
        raise ValueError(
            "A wide GEP index: rewrite_generic_mir lowers GEPs, truncating "
            "their indices, before lower_wide_integers"
        )
    elif name is ops.I_BitCast:
        raise ValueError(
            "A wide integer bitcast: lower_wide_integer_bitcasts() bridges them "
            "before vector legalization, which runs before lower_wide_integers"
        )
    else:
        raise ValueError(f"Unsupported wide integer operation: {name.name}")
    replace_pure(operation, result)


# What may still read or make an i65..i128 value once lower_wide_integers()
# has run: the boundaries a target selects as two words, and the pairs.
_WIDE_BOUNDARIES = frozenset(
    (ops.I_Call, ops.I_Invoke, ops.I_Return, ops.I_JoinIntegers, ops.I_ExtractInteger)
)


def check_wide_integers_lowered(function: MIFunction, before: str) -> None:
    """Raise if an i65..i128 computation is left for `before`, a pass that
    has to run after lower_wide_integers(): unlowered, such values would keep
    their LLVM types through scalar legalization and leave their calls out
    of the ABI plan."""
    for block in function:
        for operation in block:
            if operation.name in _WIDE_BOUNDARIES:
                continue
            if any(
                isinstance(value.type, LLVMValueType)
                and isinstance(typ := value.type.llvm_type, IntegerType)
                and 64 < typ.bits <= 128
                for value in (*operation.results, *g.data_inputs(operation))
            ):
                raise AssertionError(
                    f"@{function.name}: {operation.name.name} on a wide integer "
                    f"reached {before}; lower_wide_integers has to run first"
                )


def lower_wide_integers(function: MIFunction, layout: DataLayout) -> None:
    """Expand i65..i128 computations; leave pairs for target boundaries.
    Wider integers are lowered only where loads or constants are compared
    for equality."""
    _lower_wide_equalities(function, layout)
    for block in function:
        for operation in tuple(block.operations):
            if any(
                _wide(value)
                for value in (*operation.results, *g.data_inputs(operation))
            ):
                _rewrite(operation, layout)
    # A producer need not precede its consumer in unscheduled MIR. Resolve
    # extractions after every producer has acquired its explicit pair.
    for block in function:
        for operation in tuple(block.operations):
            if operation.name is ops.I_ExtractInteger:
                value = operation.operands[0].value
                if value.owner.name is ops.I_JoinIntegers:
                    assert isinstance(value.owner, Operation)
                    index = g.attr(operation, "indices")[0]
                    replace_pure(operation, value.owner.operands[index].value)
