"""Read only the low bytes of a load whose readers need no more, also where
block arguments, selects and freezes stand between the load and them.

A struct of a value and a one-byte type that is passed by value is loaded
as two words. Where a path replaces the word by a constant, the word is an
input of a block argument or a select, and only what reads that truncates
it. LLVM's CodeGenPrepare narrows such a load through phis
(`optimizeLoadExt()`), once a select that a profile predicts has become a
branch. It matters where the program has just stored that byte alone: the
store is not forwarded to a load of the whole word.

`merged_low_bits()` follows the loaded value to its readers, and
`narrow_merged_load()` then changes the load alone, to a zero extension of
its low bytes. Above the bits read, the merged values differ from before
where they hold the load, which no reader sees. So the other inputs of the
merges may be anything, and no edge gets a new operation.

Requires a little-endian layout, and runs before scalar legalization. See
doc/isel.md.
"""

from __future__ import annotations

from ir.ir import Block, BlockEdgeOperand, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from llvm_ir.types import IntegerType
from mir.mistate import type_state

from . import generic_ops as ops
from . import matchers as g
from .generic_analysis.demanded_bits import (
    POISON_FLAGS,
    drop_poison_flags,
    value_bits,
)
from .generic_analysis.known_bits import known_bits
from .generic_build import build_value, build_values
from .generic_ops import (
    BuiltinCallProperties,
    CastProperties,
    LLVMValueType,
    LoadProperties,
)

# How many uses merged_low_bits() looks at before it gives up.
MAX_USES = 64


def _assumptions(comparison: Operation) -> list[Operation] | None:
    """The `llvm.assume` calls that alone read `comparison`, or None where
    anything else reads it too."""
    calls: list[Operation] = []
    for use in comparison.results[0].uses:
        if not isinstance(use, OpOperand):
            return None
        call = use.owner
        if (
            call.name is not ops.I_BuiltinCall
            or call.results
            or len(g.data_inputs(call)) != 1
            or call.props(BuiltinCallProperties).callee_name != "llvm.assume"
        ):
            return None
        calls.append(call)
    return calls


def merged_low_bits(
    value: Value,
    limit: int,
    exit_block: Block,
    flagged: list[Operation],
    assumptions: list[Operation],
) -> int | None:
    """How many low bits of integer `value` its readers can tell apart, or
    None where that is more than `limit` or the walk gets too long.

    A block argument, a select's result or a freeze holds `value` or
    something else, whose bits do not matter here: if no reader looks above
    the returned bits, `value` may change there without touching the other
    inputs. A zero extension passes the same bits on. The arguments of
    `exit_block` are the function's results, read in full. Truncations and
    `and` bound the bits on the way to their own users; of an `and`, the
    bits the other operand is known to have zero do not count, without any
    fact about `value` itself.

    The caller drops the poison flags of the operations in `flagged`
    (`drop_poison_flags()`) and removes the `llvm.assume` calls in
    `assumptions`: their comparisons read all of `value` and may not hold
    for the changed one."""
    # The bits each value reached passes on; a value reached again with more
    # bits is walked again, so a loop settles.
    followed: dict[Value, int] = {}
    pending = [(value, value_bits(value))]
    demanded = 0
    seen = 0
    while pending:
        source, bits = pending.pop()
        if followed.get(source, 0) >= bits:
            continue
        followed[source] = bits
        for use in source.uses:
            seen += 1
            if seen > MAX_USES:
                return None
            if isinstance(use, BlockEdgeOperand):
                dest = use.owner.dest
                if dest is not exit_block:
                    pending.append((dest.arguments[use.number], bits))
                elif bits > limit:
                    return None
                else:
                    demanded = max(demanded, bits)
                continue
            assert isinstance(use, OpOperand)
            user = use.owner
            name = user.name
            if name in (ops.I_Freeze, ops.I_ZExt) or (
                name is ops.I_Select and use.number != 0
            ):
                # Above its source's bits, an extension reads nothing.
                pending.append((user.results[0], bits))
                continue
            if name is ops.I_Trunc:
                read = min(bits, value_bits(user.results[0]))
                if user.props(CastProperties).flags & POISON_FLAGS:
                    flagged.append(user)
            elif name is ops.I_And:
                other = user.operands[1 - use.number].value
                known = known_bits(other, unknown_value=value)
                read = min(
                    bits, bits if known is None else known.count_max_active_bits()
                )
            elif bits > limit and name is ops.I_ICmp and (calls := _assumptions(user)):
                assumptions.extend(calls)
                continue
            elif bits > limit:
                return None
            else:
                demanded = max(demanded, bits)
                continue
            if read <= 8:
                # No load reads less.
                demanded = max(demanded, read)
            else:
                pending.append((user.results[0], read))
    return demanded


def load_low_bits(load: Operation, bits: int) -> None:
    """Replace a simple integer load by the zero extension of one of its low
    `bits` bits, at its state position."""
    block = load.block
    loaded = load.results[0]
    typ = g.value_type(loaded)
    value, state = build_values(
        block,
        ops.I_Load,
        (LLVMValueType(IntegerType(bits)), type_state),
        (operand.value for operand in load.operands),
        LoadProperties(align=load.props(LoadProperties).align),
    )
    extended = build_value(block, ops.I_ZExt, typ, (value,), CastProperties())
    replace_uses_with(loaded, extended)
    replace_uses_with(load.results[1], state)
    invalidate_operation(load)


def _folds_into_and(load: Operation) -> bool:
    """Whether the load's only reader is an `and` of its block with a
    variable, which can read it from memory as it is."""
    (use, *others) = load.results[0].uses
    return (
        not others
        and isinstance(use, OpOperand)
        and use.owner.name is ops.I_And
        and use.owner.block is load.block
        and g.int_constant(use.owner.operands[1 - use.number].value) is None
    )


def _has_equal_load(load: Operation) -> bool:
    """Whether another load reads the same value at the same state: CSE
    makes one of both as long as their widths agree."""
    inputs = [operand.value for operand in load.operands]
    return any(
        isinstance(use, OpOperand)
        and use.owner is not load
        and use.owner.name is ops.I_Load
        and use.owner.results[0].type == load.results[0].type
        and [operand.value for operand in use.owner.operands] == inputs
        for use in inputs[0].uses
    )


def narrow_merged_load(load: Operation, exit_block: Block) -> bool:
    """Narrow `load` to the bytes its readers need, if those are fewer."""
    properties = load.props(LoadProperties)
    if (
        properties.volatile
        or properties.ordering is not None
        or properties.memory_bits is not None
        or properties.extension is not None
    ):
        return False
    loaded = load.results[0]
    typ = g.value_type(loaded)
    if not isinstance(typ, IntegerType) or typ.bits not in (16, 32, 64):
        return False
    if not loaded.uses or _folds_into_and(load) or _has_equal_load(load):
        return False
    flagged: list[Operation] = []
    assumptions: list[Operation] = []
    demanded = merged_low_bits(loaded, typ.bits // 2, exit_block, flagged, assumptions)
    if not demanded:
        return False
    drop_poison_flags(flagged)
    for assumption in dict.fromkeys(assumptions):
        (condition,) = g.data_inputs(assumption)
        invalidate_operation(assumption)
        if not condition.uses:
            invalidate_operation(g.operation(condition))
    load_low_bits(load, next(n for n in (8, 16, 32) if demanded <= n))
    return True
