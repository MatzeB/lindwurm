"""
Block merging: one copy of blocks that hold the same instructions and lead
to the same places.

## Interface

`merge_identical_blocks(function, entry_states)` runs after register
allocation, frame lowering and the last pass that adds instructions to
blocks, before `layout_blocks()`. Two blocks are the same when their
operations pair up in order with equal opcodes, properties and result
registers, read the same registers and stack contents, end in terminators
with the same successors and pass them the same registers:

    ^a_exit:                               ^b_exit:
      %9:x.gr64<sub_32bit>[x.rax] = x.MOV32ri [1]    %12:... [x.rax] = x.MOV32ri [1]
      x.JMP_1                                x.JMP_1
      > ^exit %5, %9                         > ^exit %8, %12

What they emit is the same text, so the predecessors of the second go to
the first and the second is removed. A value from outside that both read is
the same value, or two that share a home (register and subregister, a stack
object's contents, the state); for the latter the kept block gets an
argument, which each predecessor feeds with its own. Merging repeats until
nothing changes: blocks that led to merged blocks may have become the same.

`entry_states()` gives, per block, what else has to agree at its top before
two blocks may share their instructions, compared with `==`; a block it does
not list stays. x86 passes the unwinder's view of the frame and of the
callee-saved registers (`unwind_entry_states()`), without which two traps
that are reached with different registers saved would get one description.
It is called once, when the first pair of equal blocks turns up.

The entry, landing pads, blocks a `blockaddress` names, blocks that are
their own successor, and blocks whose values are used outside them stay as
they are; so does a block whose predecessor already leads to the kept one,
and the trap behind the never-taken exit of an infinite loop, which has to
be that exit's own and is not emitted (mir/infinite_loops.py).
Terminators are jumps, conditional branches, exits and traps; computed
jumps and invokes have targets of their own.

Why and where it runs: doc/block_merging.md.
"""

from __future__ import annotations

from collections.abc import Callable, Mapping
from copy import copy
from dataclasses import fields

from ir.ir import Block, BlockEdgeOperand, OpOperand, Type, Value
from ir.mutate import invalidate_operation, remove_edge, set_edge_destination
from mir.infinite_loops import never_reached
from mir.mifunction import (
    REGISTERS_ASSIGNED,
    MIFunction,
    block_address,
    is_landing_pad,
)
from mir.mioperation import (
    ControlFlowShape,
    FixedRegisterResult,
    MIOperationName,
    MIOperationProperties,
    RegisterClassResult,
)
from mir.registers import assigned_register
from mir.stack_model import StackContentsType

type EntryStates = Callable[[], Mapping[Block, object]]

_SHAPES = frozenset(
    (
        ControlFlowShape.JUMP,
        ControlFlowShape.CONDITIONAL,
        ControlFlowShape.EXIT,
        ControlFlowShape.NORETURN,
    )
)


def _home(value: Value) -> object:
    """Where `value` is: values with equal homes are the same bits in the
    same place, whatever defined them."""
    constraint = value.type
    register = assigned_register(value)
    if register is not None:
        assert isinstance(constraint, (FixedRegisterResult, RegisterClassResult))
        return (register, constraint.subregister_index)
    if isinstance(constraint, StackContentsType):
        return constraint.stack_object
    return constraint


def _same_constraint(a: object, b: object) -> bool:
    """Stack contents types compare by identity, and a parsed operation has
    a constraint object of its own; the operand's value says which object."""
    if isinstance(a, StackContentsType) and isinstance(b, StackContentsType):
        return True
    return a == b


def _same_type(a: Type, b: Type) -> bool:
    if isinstance(a, StackContentsType) and isinstance(b, StackContentsType):
        return a.stack_object is b.stack_object
    return a == b


def _same_properties(a: object, b: object) -> bool:
    """Whether two operations of one opcode emit the same, as far as their
    properties say."""
    if a == b:
        return True
    if type(a) is not type(b) or not isinstance(a, MIOperationProperties):
        return False
    assert isinstance(b, MIOperationProperties)
    for member in fields(a):
        if not member.compare or member.name == "operand_constraints":
            continue
        if getattr(a, member.name) != getattr(b, member.name):
            return False
    return len(a.operand_constraints) == len(b.operand_constraints) and all(
        map(_same_constraint, a.operand_constraints, b.operand_constraints)
    )


def _argument_type(value: Value) -> Type:
    """The type of a block argument that stands for `value` in its home."""
    constraint = copy(value.type)
    if isinstance(constraint, RegisterClassResult):
        # What its defining instruction asked of the register.
        constraint.tied_to = None
        constraint.early_clobber = False
    return constraint


def _local(use: object, block: Block) -> bool:
    if isinstance(use, BlockEdgeOperand):
        return use.owner.source is block
    return isinstance(use, OpOperand) and use.owner.block is block


def _self_contained(block: Block) -> bool:
    """Whether what `block` defines is read only in it and on its edges out."""
    for argument in block.arguments:
        if not all(_local(use, block) for use in argument.uses):
            return False
    for operation in block.operations:
        for result in operation.results:
            if not all(_local(use, block) for use in result.uses):
                return False
    return True


def _candidate(block: Block, entry: Block) -> bool:
    if block is entry or not block.operations or not block.ins:
        return False
    if is_landing_pad(block) or block_address(block) is not None:
        return False
    if never_reached(block):
        return False
    name = block.terminator().name
    if not isinstance(name, MIOperationName) or name.control_flow not in _SHAPES:
        return False
    if any(edge.dest is block for edge in block.outs):
        return False
    return _self_contained(block)


def _signature(block: Block) -> tuple[object, ...]:
    return (
        *(operation.name for operation in block.operations),
        None,
        *(edge.dest for edge in block.outs),
    )


def _same_value(
    a: Value,
    b: Value,
    positions_a: dict[Value, tuple[int, int]],
    positions_b: dict[Value, tuple[int, int]],
    outside: dict[Value, Value],
) -> bool:
    position_a = positions_a.get(a)
    position_b = positions_b.get(b)
    if position_a is not None or position_b is not None:
        return position_a == position_b
    known = outside.get(a)
    if known is not None:
        return known is b
    if a is not b and _home(a) != _home(b):
        return False
    outside[a] = b
    return True


def _match(a: Block, b: Block) -> dict[Value, Value] | None:
    """What `a` reads from outside, its arguments included, each mapped to
    what `b` reads in its place; None if the two do not emit the same."""
    positions_a: dict[Value, tuple[int, int]] = {}
    positions_b: dict[Value, tuple[int, int]] = {}
    outside: dict[Value, Value] = {}
    for index, (x, y) in enumerate(zip(a.operations, b.operations, strict=True)):
        if x.name is not y.name or not _same_properties(x.properties, y.properties):
            return None
        if len(x.operands) != len(y.operands) or len(x.results) != len(y.results):
            return None
        for p, q in zip(x.operands, y.operands, strict=True):
            if not _same_value(p.value, q.value, positions_a, positions_b, outside):
                return None
        for number, (r, s) in enumerate(zip(x.results, y.results, strict=True)):
            if not _same_type(r.type, s.type):
                return None
            positions_a[r] = positions_b[s] = (index, number)
    for e, f in zip(a.outs, b.outs, strict=True):
        if e.dest is not f.dest or len(e.operands) != len(f.operands):
            return None
        for p, q in zip(e.operands, f.operands, strict=True):
            if not _same_value(p.value, q.value, positions_a, positions_b, outside):
                return None
    return outside


def _unread_arguments(
    a: Block, b: Block, outside: dict[Value, Value]
) -> dict[Value, Value] | None:
    """For each argument of `a` that `a` does not read, an argument of `b`
    in the same home that `b` does not read either; None if one has none."""
    read = {value for value in outside.values() if value.owner is b}
    spare = [argument for argument in b.arguments if argument not in read]
    pairs: dict[Value, Value] = {}
    for argument in a.arguments:
        if argument in outside:
            continue
        home = _home(argument)
        partner = next((value for value in spare if _home(value) == home), None)
        if partner is None:
            return None
        spare.remove(partner)
        pairs[argument] = partner
    return pairs


def _remove_block(function: MIFunction, block: Block) -> None:
    assert not block.ins
    for edge in list(block.outs):
        remove_edge(edge)
    for operation in block.operations:
        for operand in operation.operands:
            operand.clear()
    for operation in list(block.operations):
        invalidate_operation(operation)
    for argument in block.arguments:
        assert not argument.uses
    block.arguments.clear()
    function.blocks.remove(block)
    block.parent = None


def _merge(
    function: MIFunction, a: Block, b: Block, outside: dict[Value, Value]
) -> None:
    """Send the predecessors of `b` to `a` and remove `b`."""
    # What an edge into `a` passes, per argument of `a`, as `b` names it.
    sources: list[Value] = [outside[argument] for argument in a.arguments]
    for value, partner in outside.items():
        if value is partner or value.owner is a:
            continue
        # Two values in one home: `a` reads whichever its predecessor has.
        argument = a.add_argument(_argument_type(value))
        for edge in a.ins:
            edge.add_operand(value)
        for use in list(value.uses):
            if _local(use, a):
                use.set(argument)
        sources.append(partner)
    for edge in list(b.ins):
        values = [
            edge.operands[source.number].value if source.owner is b else source
            for source in sources
        ]
        set_edge_destination(edge, a, values)
    _remove_block(function, b)


def merge_identical_blocks(function: MIFunction, entry_states: EntryStates) -> int:
    """Merge the blocks of `function` that emit the same instructions and
    lead to the same blocks; return how many went."""
    assert function.has_property(REGISTERS_ASSIGNED)
    entry = function.entry()
    states: Mapping[Block, object] | None = None
    removed = 0
    changed = True
    while changed:
        changed = False
        groups: dict[tuple[object, ...], list[Block]] = {}
        for block in function.blocks:
            if _candidate(block, entry):
                groups.setdefault(_signature(block), []).append(block)
        for group in groups.values():
            kept: list[Block] = []
            for block in group:
                for keeper in kept:
                    outside = _match(keeper, block)
                    if outside is None:
                        continue
                    unread = _unread_arguments(keeper, block, outside)
                    if unread is None:
                        continue
                    if any(
                        successor.dest is keeper
                        for edge in block.ins
                        for successor in edge.source.outs
                    ):
                        continue
                    if states is None:
                        states = entry_states()
                    state = states.get(keeper)
                    if state is None or block not in states or state != states[block]:
                        continue
                    outside.update(unread)
                    _merge(function, keeper, block, outside)
                    removed += 1
                    changed = True
                    break
                else:
                    kept.append(block)
    return removed
