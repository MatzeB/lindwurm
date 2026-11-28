"""Operations on block arguments of loop invariants, copied into the edges.

LLVM's SimplifyCFG sinks the operations that two paths share into the block
where they join (`sinkCommonCodeFromPredecessors()`). What was

    ^then:  %a2 = add %a, %x          ^join(%s):
    ^else:  %a3 = add %a, %y            %a2 = add %a, %s

with `%x` fed to `%s` from `^then` and `%y` from `^else`. If `%x` and
`%y` are loop invariants, the argument can share a register with neither,
since both stay live through the whole loop, so every way in copies its
invariant into the argument's register. With more invariants than
registers they are spilled, and the copies go from one stack slot to
another through a scratch register; the `add` then reads the argument's
slot through a reload. LLVM's own backend pays a similar price.

`duplicate_over_invariant_phi()` undoes the sinking: where the operation is
the only user of such an argument, each edge into the block gets a copy of
it, computed at the end of the edge's source on the values the edge
brings, and the argument takes the copies and the operation's place. Each
path then runs one operation, which can take a spilled invariant from
memory, instead of a copy and the operation. The copy is placed before the
source's terminator; code placement moves it into the edge's own block
once critical edges are split, so that it runs on that edge only. The CFG
does not change.

It takes the integer operations `add`, `sub`, `mul`, `and`, `or`, `xor`
and the floating point `fadd`, `fsub`, `fmul`. None of them traps. On each
path the copy computes exactly the value that the operation did, so it
keeps the operation's properties, flags and value facts alike. The other
operand must be available on every edge: it is defined outside the block,
or it is an argument of the block, whose value on the edge the copy takes
instead. A value that the source's terminator defines is not available
before it. Where an edge brings integer constants for both operands, as
for the scaled index of an address whose index is a different constant
on each path, it takes the constant that the operation computes instead
of a copy. The copies are computed in the loop, so the rewrite does not
apply to the argument again, but it can be the other operand of a later
operation on such an argument, which then takes over its last use.
"""

from __future__ import annotations

import operator

from graph.loops import Loop, LoopInfo
from ir.ir import Block, Operation, OpOperand, Value, value_block
from isel.generic_build import build_constant, function_of
from llvm_ir.constants import ConstantInt
from llvm_ir.types import IntegerType

from . import generic_ops as ops
from . import matchers as g
from .generic_analysis.demanded_bits import signed_low_bits
from .rewrite_utils import append_operation

_DUPLICABLE = frozenset(
    (
        ops.I_Add,
        ops.I_Sub,
        ops.I_Mul,
        ops.I_And,
        ops.I_Or,
        ops.I_Xor,
        ops.I_FAdd,
        ops.I_FSub,
        ops.I_FMul,
    )
)

_FOLDS = {
    ops.I_Add: operator.add,
    ops.I_Sub: operator.sub,
    ops.I_Mul: operator.mul,
    ops.I_And: operator.and_,
    ops.I_Or: operator.or_,
    ops.I_Xor: operator.xor,
}


def _invariant(value: Value, loops: LoopInfo[Block], loop: Loop[Block]) -> bool:
    """Whether `value` is defined outside `loop`, or is a constant."""
    if g.int_constant(value) is not None or g.float_constant_bits(value) is not None:
        return True
    inner = loops.node2loop.get(value_block(value))
    while inner is not None:
        if inner is loop:
            return False
        inner = inner.parent
    return True


def _invariant_argument(
    operation: Operation, loops: LoopInfo[Block], loop: Loop[Block]
) -> Value | None:
    """An argument of the operation's block that only the operation reads
    and that every edge passes a loop invariant, not the same one each."""
    block = operation.block
    for operand in operation.operands:
        argument = operand.value
        if argument.owner is not block:
            continue
        if not all(
            isinstance(use, OpOperand) and use.owner is operation
            for use in argument.uses
        ):
            continue
        incoming = [edge.operands[argument.number].value for edge in block.ins]
        if len(dict.fromkeys(incoming)) < 2:
            continue
        if all(_invariant(value, loops, loop) for value in incoming):
            return argument
    return None


def _available(operation: Operation) -> bool:
    """Whether every operand of `operation` can be had at the end of each
    edge into its block."""
    block = operation.block
    for operand in operation.operands:
        value = operand.value
        if value.owner is block:
            continue
        if value_block(value) is block:
            return False
    for edge in block.ins:
        terminator = edge.source.terminator()
        for operand in operation.operands:
            value = operand.value
            if value.owner is block:
                value = edge.operands[value.number].value
            if value.owner is terminator:
                return False
    return True


def _folded(operation: Operation, operands: list[Value]) -> ConstantInt | None:
    """The constant that `operation` computes on the integer constants
    `operands`, or None."""
    fold = _FOLDS.get(operation.name)
    typ = operation.results[0].type
    if fold is None or not isinstance(typ, ops.LLVMValueType):
        return None
    lane = typ.llvm_type
    if not isinstance(lane, IntegerType):
        return None
    left, right = (g.int_constant(value) for value in operands)
    if left is None or right is None:
        return None
    return ConstantInt(type=lane, value=signed_low_bits(fold(left, right), lane.bits))


def duplicate_over_invariant_phi(
    operation: Operation, loops: LoopInfo[Block]
) -> Value | None:
    """Copy `operation` into the edges of its block where it is the only
    user of an argument of loop invariants; return that argument, which
    now carries the copies and replaces the operation's result, or None
    where nothing changed. The caller replaces the result and removes
    the operation."""
    if operation.name not in _DUPLICABLE:
        return None
    block = operation.block
    if not block.ins:
        return None
    loop = loops.node2loop.get(block)
    if loop is None or loop.depth == 0:
        return None
    argument = _invariant_argument(operation, loops, loop)
    if argument is None or not _available(operation):
        return None
    result_type = operation.results[0].type
    for edge in block.ins:
        source = edge.source
        operands = []
        for operand in operation.operands:
            value = operand.value
            if value.owner is block:
                value = edge.operands[value.number].value
            operands.append(value)
        constant = _folded(operation, operands)
        if constant is not None:
            edge.operands[argument.number].set(
                build_constant(function_of(source), constant)
            )
            continue
        copy = Operation(
            operation.name,
            source,
            ops.generic_properties(operation.name, {}, operation),
        )
        for value in operands:
            copy.add_operand(value)
        copied = copy.add_result(result_type)
        append_operation(source, copy)
        edge.operands[argument.number].set(copied)
    return argument
