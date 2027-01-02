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
argument, which each predecessor feeds with its own. Two `ARBITRARY`
instances without a register pair up without one: either read takes any
bits. Merging repeats until nothing changes: blocks that led to merged
blocks may have become the same. Reads of such instances that end up away
from their instance's block, as in a shared tail, get one of their own
(`localize_unallocated_arbitrary()`).

`entry_states()` gives, per block, what else has to agree at its top before
two blocks may share their instructions, compared with `==`; a block it does
not list stays. x86 passes the unwinder's view of the frame and of the
callee-saved registers (`unwind_entry_states()`), without which two traps
that are reached with different registers saved would get one description.
It is called once, when the first pair of equal blocks turns up.

The entry, landing pads, blocks a `blockaddress` names, blocks that are
their own successor, and blocks whose values are used outside them stay as
they are, as does the never-taken exit trap of an infinite loop
(mir/infinite_loops.py). A predecessor that reaches both blocks may use one
edge when both transfers carry values from the same homes. A jump table
remaps its entries to the kept edge, and an ordinary conditional can
become an unconditional jump; what only its condition read and has no
effect, the compare, goes with it. Indirect jumps without tables and
exception or abnormal dispatch edges keep their original targets.

With `tails` (`CommonTails`), blocks that only end the same share those
instructions as well, if there are at least `minimum` of them:

    ^fail1:                      ^fail1:
      store 1                      store 1
      call release; ret            jmp ^fail1_tail
    ^fail2:                      ^fail1_tail:
      store 2                      call release; ret
      call release; ret          ^fail2:
                                   store 2
                                   jmp ^fail1_tail

The tail goes into a block of its own behind the block of the group that
runs most often, and the others jump there: one instruction more on their
paths, unless layout lets one fall through. Only blocks that `visits()`
says run at most `frequency` times per call of the function take that
jump; a block that runs more often joins only where the whole of it is the
tail of the others, which changes nothing on its own paths. With `calls`,
blocks of one innermost loop also share a tail that holds a call at any
frequency, except in a function with a profile where `frequencies()` says
they run more than `frequency` times per call. `state_after()`
gives the entry state in front of a tail, and `make_jump()` ends the block
that lost its own. Whole blocks merge again afterwards, since blocks in
front of one tail may now be the same.

Why and where it runs: doc/block_merging.md.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable, Mapping, Sequence
from copy import copy
from dataclasses import dataclass, fields
from functools import partial
from math import inf

from analysis.block_frequency import BlockFrequencyInfo, compute_block_frequencies
from analysis.branch_probability import probabilities_from_weights
from graph.loops import Loop, LoopInfo, compute_loopinfo
from ir.ir import (
    INVALID_BLOCK,
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Type,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import (
    invalidate_operation,
    remove_edge,
    set_edge_destination,
    set_edge_source,
)
from mir.arbitrary import ARBITRARY, localize_unallocated_arbitrary
from mir.branch_probability import mir_branch_probabilities
from mir.dead_code import has_effect
from mir.infinite_loops import never_reached
from mir.jump_table import block_jump_table, remap_jump_table_edges
from mir.mifunction import (
    FRAME_LOWERED,
    PROFILED,
    REGISTERS_ASSIGNED,
    MIFunction,
    block_address,
    get_value_name,
    has_profiled_probabilities,
    is_abnormal_entry,
    is_landing_pad,
    set_successor_probabilities,
    set_value_name,
    successor_probabilities,
)
from mir.mioperation import (
    IS_CALL,
    ControlFlowShape,
    FixedRegisterResult,
    MIOperationName,
    MIOperationProperties,
    RegisterClassResult,
)
from mir.mistack import StackObject
from mir.pseudo_probe import merge_block_probes, merge_call_probes
from mir.registers import assigned_register
from mir.stack_model import StackContentsType
from mir.traits import NO_CODE, UNSCHEDULED
from mir.unreachable import remove_blocks

type EntryStates = Callable[[], Mapping[Block, object]]


@dataclass(slots=True, frozen=True)
class CommonTails:
    """What sharing common tails takes from its caller."""

    # The fewest instructions a shared tail has, its terminator included.
    minimum: int
    # A block that runs at most this often per call of the function may
    # end in a jump to a tail it used to hold.
    frequency: float
    # The expected visits of a block per call of the function; infinite
    # where the estimate has no bound, as in a loop.
    visits: Callable[[], Callable[[Block], float]]
    # An entry state as it is behind the given operations.
    state_after: Callable[[object, Sequence[Operation]], object]
    # Appends a jump to a block without a terminator.
    make_jump: Callable[[Block], object]
    # Nonzero: outside loops, tails of at least this many instructions
    # that end in an unconditional jump are shared at any frequency, at
    # most one more jump per call where the copy does not fall through to
    # the old target after layout; tails that end in a return, in a
    # function with a profile, by rare blocks. Other tails keep `minimum`.
    short_tails: int = 0
    # Whether blocks in loops share tails that hold a call (`IS_CALL`):
    # the jump one of them takes runs beside the call's two transfers. In a
    # function with a profile, a block that `frequencies` says runs more
    # than `frequency` times per call keeps the rules above.
    calls: bool = False
    # How often a block runs per call of the function by the static or
    # profiled frequencies, bounded or not; needed with `calls`.
    frequencies: Callable[[], Callable[[Block], float]] | None = None
    # Whether tails of `minimum` instructions that end in a return are
    # shared however often their blocks run, outside loops: where every return
    # repeats a long sequence, such as the zeroing of call-used registers,
    # one more jump costs less than another copy of it.
    returns_at_any_frequency: bool = False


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


def _same_colored_stack_result(a: Value, b: Value, left: Block, right: Block) -> bool:
    """Whether matched frame stores can use either private SSA slot."""
    first, second = a.type, b.type
    if not isinstance(first, StackContentsType) or not isinstance(
        second, StackContentsType
    ):
        return False
    function = left.parent
    assert isinstance(function, MIFunction)
    if not function.has_property(FRAME_LOWERED):
        return False
    x, y = first.stack_object, second.stack_object
    # At this point the paired instructions' concrete memory operands
    # already match. No use may take either logical slot version outside
    # its block.
    return (
        x.does_not_escape
        and y.does_not_escape
        and x.offset is not None
        and x.offset == y.offset
        and x.size_bytes == y.size_bytes
        and all(
            isinstance(use, OpOperand) and use.owner.block is left for use in a.uses
        )
        and all(
            isinstance(use, OpOperand) and use.owner.block is right for use in b.uses
        )
    )


def _matched_values(
    a: Block, b: Block, xs: Sequence[Operation], ys: Sequence[Operation]
) -> Iterable[tuple[Value, Value]]:
    for x, y in zip(xs, ys, strict=True):
        yield from zip(x.results, y.results, strict=True)
        yield from zip(
            (operand.value for operand in x.operands),
            (operand.value for operand in y.operands),
            strict=True,
        )
    yield from zip(
        (operand.value for edge in a.outs for operand in edge.operands),
        (operand.value for edge in b.outs for operand in edge.operands),
        strict=True,
    )


def _slot_mapping_agrees(
    a: Block, b: Block, xs: Sequence[Operation], ys: Sequence[Operation]
) -> bool:
    """Check a bijection over the whole matched suffix, including live-ins."""
    left: dict[StackObject, StackObject] = {}
    right: dict[StackObject, StackObject] = {}
    for x, y in _matched_values(a, b, xs, ys):
        if not isinstance(x.type, StackContentsType):
            continue
        if not isinstance(y.type, StackContentsType):
            return False
        first, second = x.type.stack_object, y.type.stack_object
        if left.setdefault(first, second) is not second:
            return False
        if right.setdefault(second, first) is not first:
            return False
    return True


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
    if isinstance(constraint, (FixedRegisterResult, RegisterClassResult)):
        constraint.early_clobber = False
    if isinstance(constraint, RegisterClassResult):
        # What its defining instruction asked of the register.
        constraint.tied_to = None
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


def _ends_alike(block: Block, entry: Block) -> bool:
    """Whether `block` ends the way another block may too."""
    if block is entry or not block.operations or not block.ins:
        return False
    if is_landing_pad(block) or block_address(block) is not None:
        return False
    if is_abnormal_entry(block) or never_reached(block):
        return False
    name = block.terminator().name
    if not isinstance(name, MIOperationName) or name.control_flow not in _SHAPES:
        return False
    return not any(edge.dest is block for edge in block.outs)


def _candidate(block: Block, entry: Block) -> bool:
    return _ends_alike(block, entry) and _self_contained(block)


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
    if _any_bits(a) and _any_bits(b):
        # Either read takes any bits: the kept block's own will do, and no
        # argument stands for them, which would need a register.
        return True
    known = outside.get(a)
    if known is not None:
        return known is b
    if a is not b and _home(a) != _home(b):
        return False
    outside[a] = b
    return True


def _any_bits(value: Value) -> bool:
    """Whether `value` is an `ARBITRARY` that allocation gave no register:
    uncommitted then, so its read takes any bits (mir/arbitrary.py)."""
    return value.owner.name is ARBITRARY and assigned_register(value) is None


def _match_tails(a: Block, b: Block, count: int) -> dict[Value, Value] | int:
    """What the last `count` operations of `a` and its edges out read from
    outside them, each mapped to what those of `b` read in its place; if the
    two do not emit the same, the number of operations behind the last pair
    that differs, which may still agree."""
    positions_a: dict[Value, tuple[int, int]] = {}
    positions_b: dict[Value, tuple[int, int]] = {}
    outside: dict[Value, Value] = {}
    xs = a.operations[len(a.operations) - count :]
    ys = b.operations[len(b.operations) - count :]
    colored = False
    for index, (x, y) in enumerate(zip(xs, ys, strict=True)):
        if x.name is not y.name or not _same_properties(x.properties, y.properties):
            return count - index - 1
        if len(x.operands) != len(y.operands) or len(x.results) != len(y.results):
            return count - index - 1
        for p, q in zip(x.operands, y.operands, strict=True):
            if not _same_value(p.value, q.value, positions_a, positions_b, outside):
                return count - index - 1
        for number, (r, s) in enumerate(zip(x.results, y.results, strict=True)):
            if not _same_type(r.type, s.type):
                if not _same_colored_stack_result(r, s, a, b):
                    return count - index - 1
                colored = True
            positions_a[r] = positions_b[s] = (index, number)
    for e, f in zip(a.outs, b.outs, strict=True):
        if e.dest is not f.dest or len(e.operands) != len(f.operands):
            return 0
        for p, q in zip(e.operands, f.operands, strict=True):
            if not _same_value(p.value, q.value, positions_a, positions_b, outside):
                return 0
    if colored and not _slot_mapping_agrees(a, b, xs, ys):
        return 0
    return outside


def _match(a: Block, b: Block) -> dict[Value, Value] | None:
    """What `a` reads from outside, its arguments included, each mapped to
    what `b` reads in its place; None if the two do not emit the same."""
    if len(a.operations) != len(b.operations):
        return None
    outside = _match_tails(a, b, len(a.operations))
    return None if isinstance(outside, int) else outside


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


def _incoming_value(edge: BlockEdge, block: Block, source: Value) -> Value:
    return edge.operands[source.number].value if source.owner is block else source


def _shared_predecessors(
    a: Block,
    b: Block,
    outside: dict[Value, Value],
    make_jump: Callable[[Block], object] | None,
) -> dict[BlockEdge, BlockEdge] | None:
    """Which edges into `b` duplicate edges into `a`, or None if they
    cannot be coalesced. Compare argument and new live-in homes in the order
    the merged block takes them."""
    duplicates: dict[BlockEdge, BlockEdge] = {}
    for edge in b.ins:
        source = edge.source
        choices = [candidate for candidate in source.outs if candidate.dest is a]
        if not choices:
            continue
        terminator = source.terminator()
        name = terminator.name
        if block_jump_table(source) is None and not (
            make_jump is not None
            and isinstance(name, MIOperationName)
            and name.control_flow is ControlFlowShape.CONDITIONAL
            and not terminator.results
        ):
            return None
        for kept in choices:
            if all(
                _home(_incoming_value(kept, a, left))
                == _home(_incoming_value(edge, b, right))
                for left, right in outside.items()
            ):
                duplicates[edge] = kept
                break
        else:
            return None
    return duplicates


def _coalesce_edges(
    source: Block,
    duplicates: dict[BlockEdge, BlockEdge],
    make_jump: Callable[[Block], object] | None,
) -> None:
    """Fold duplicate outgoing slots, preserving their mass and any table."""
    edges = tuple(source.outs)
    kept = [edge for edge in edges if edge not in duplicates]
    slots = {edge: index for index, edge in enumerate(kept)}
    mapping = tuple(slots[duplicates.get(edge, edge)] for edge in edges)
    table = block_jump_table(source)
    if table is not None:
        remap_jump_table_edges(source, mapping)
    if (probabilities := successor_probabilities(source)) is not None:
        if len(kept) == 1:
            set_successor_probabilities(source, None)
        else:
            merged = [0] * len(kept)
            for slot, probability in zip(mapping, probabilities, strict=True):
                merged[slot] += probability
            set_successor_probabilities(
                source,
                probabilities_from_weights(merged),
                has_profiled_probabilities(source),
            )
    for edge in duplicates:
        remove_edge(edge)
    if table is None:
        assert make_jump is not None and len(kept) == 1
        terminator = source.terminator()
        read = [operand.value for operand in terminator.operands]
        invalidate_operation(terminator)
        make_jump(source)
        _remove_unread(read)


def _remove_unread(values: list[Value]) -> None:
    """Remove the operations that defined `values` and that nothing reads
    any more and that have no effect, such as the compare of a conditional
    branch that became a jump, and so on for what they read."""
    while values:
        owner = values.pop().owner
        if (
            not isinstance(owner, Operation)
            or owner.block is INVALID_BLOCK
            or has_effect(owner)
            or any(result.uses for result in owner.results)
        ):
            continue
        values.extend(operand.value for operand in owner.operands)
        invalidate_operation(owner)


def _merge(
    function: MIFunction,
    a: Block,
    b: Block,
    outside: dict[Value, Value],
    duplicates: dict[BlockEdge, BlockEdge] | None = None,
    make_jump: Callable[[Block], object] | None = None,
    head: Block | None = None,
) -> None:
    """Send the predecessors of `b` to `a` and remove `b`, which is the end
    split off `head` if that is given."""
    merge_block_probes(a, b, head)
    for kept, removed in zip(a.operations, b.operations, strict=True):
        merge_call_probes(kept, removed)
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
    by_source: dict[Block, dict[BlockEdge, BlockEdge]] = {}
    for edge in list(b.ins):
        if duplicates and edge in duplicates:
            by_source.setdefault(edge.source, {})[edge] = duplicates[edge]
        else:
            values = [_incoming_value(edge, b, source) for source in sources]
            set_edge_destination(edge, a, values)
    for source, coalesced in by_source.items():
        _coalesce_edges(source, coalesced, make_jump)
    remove_blocks(function, [b])


def _emitted(operation: Operation) -> bool:
    return not operation.has_trait(UNSCHEDULED) and not operation.has_trait(NO_CODE)


def _tail_signature(block: Block, minimum: int) -> tuple[object, ...] | None:
    """What the tails of two blocks have in common at least if they are to
    be shared: the opcodes of the last `minimum` instructions and where the
    block leads. None if `block` has fewer."""
    names: list[object] = []
    count = 0
    for operation in reversed(block.operations):
        names.append(operation.name)
        count += _emitted(operation)
        if count == minimum:
            return (*names, None, *(edge.dest for edge in block.outs))
    return None


def _common_tail(a: Block, b: Block, minimum: int) -> int:
    """How many operations at the ends of `a` and `b` can be one block: 0,
    or those of at least `minimum` instructions."""
    count = 0
    for x, y in zip(reversed(a.operations), reversed(b.operations), strict=False):
        if x.name is not y.name:
            break
        count += 1
    while count:
        outside = _match_tails(a, b, count)
        if not isinstance(outside, int):
            break
        count = outside
    if not count:
        return 0
    for block in (a, b):
        tail = block.operations[len(block.operations) - count :]
        if sum(map(_emitted, tail)) < minimum:
            return 0
        if count == len(block.operations):
            if not _self_contained(block):
                return 0
            continue
        for operation in tail:
            for result in operation.results:
                if not all(_local(use, block) for use in result.uses):
                    return 0
    if count == len(a.operations):
        if count == len(b.operations):
            # Whole blocks, which stayed apart for a reason.
            return 0
        # Nothing feeds an argument that only the kept block has.
        assert not isinstance(outside, int)
        if not all(argument in outside for argument in a.arguments):
            return 0
    return count


def _split(function: MIFunction, block: Block, count: int, tails: CommonTails) -> Block:
    """Move the last `count` operations of `block` and its edges out into a
    new block behind it, to which `block` jumps."""
    tail = Block(parent=function)
    function.blocks.insert(function.blocks.index(block) + 1, tail)
    set_value_name(tail, f"{get_value_name(block)}_tail")
    start = len(block.operations) - count
    moved = block.operations[start:]
    del block.operations[start:]
    for operation in moved:
        operation.block = tail
    tail.operations.extend(moved)
    for edge in list(block.outs):
        set_edge_source(edge, tail)
    probabilities = successor_probabilities(block)
    if probabilities is not None:
        # They are those of the edges that moved.
        profiled = has_profiled_probabilities(block)
        set_successor_probabilities(tail, probabilities, profiled)
        set_successor_probabilities(block, None)
    tails.make_jump(block)
    block.add_successor(tail)
    return tail


@dataclass(slots=True)
class _Known:
    """What the caller says about the blocks, asked for when two blocks
    first look alike and kept up from there."""

    entry_states: EntryStates
    tails: CommonTails | None
    make_jump: Callable[[Block], object] | None
    states: dict[Block, object] | None = None
    visits: dict[Block, float] | None = None
    frequencies: dict[Block, float] | None = None
    loops: dict[Block, Loop[Block]] | None = None


def _states(known: _Known) -> dict[Block, object]:
    if known.states is None:
        known.states = dict(known.entry_states())
    return known.states


def _state_before_tail(
    states: dict[Block, object], block: Block, count: int, tails: CommonTails
) -> object:
    """The entry state in front of the last `count` operations of `block`."""
    state = states.get(block)
    if state is None or count == len(block.operations):
        return state
    return tails.state_after(state, block.operations[: len(block.operations) - count])


def _share_tails(function: MIFunction, known: _Known, tails: CommonTails) -> int:
    """Give blocks that end in the same instructions one copy of those: the
    block that runs most often keeps them in a block behind it, and the
    others, if they run rarely, jump there. Return how many tails went."""
    entry = function.entry()
    # Replacing a lone jump with a jump to a shared copy leaves the
    # original blocks eligible to share another copy in the next round.
    minimum = max(2, tails.minimum)
    short = max(2, tails.short_tails) if tails.short_tails else minimum
    lowest = min(minimum, short)
    groups: dict[tuple[object, ...], list[Block]] = {}
    for block in function.blocks:
        if _ends_alike(block, entry):
            signature = _tail_signature(block, lowest)
            if signature is not None:
                groups.setdefault(signature, []).append(block)
    shared = 0
    # Splits of the round before made blocks: their loops are found anew.
    known.loops = None
    for group in groups.values():
        if len(group) < 2:
            continue
        states = _states(known)
        if known.visits is None:
            visits_of = tails.visits()
            known.visits = {block: visits_of(block) for block in function.blocks}
        visits = known.visits
        frequencies = _frequencies(function, known, tails)
        rare = tails.frequency
        # By a profile, blocks in loops that run often keep the rules.
        hot = (
            {b for b, f in frequencies.items() if f > rare}
            if function.has_property(PROFILED)
            else set()
        )
        shape = _shape(group[0])
        jumps = bool(tails.short_tails) and shape is ControlFlowShape.JUMP
        # The block that keeps the tail falls into it; only its partners
        # take a jump, to the copy instead of their old target.
        # A partner that gives up its return for a jump must be rare by a
        # profile: the static estimate can call the hot return rare.
        any_return = tails.returns_at_any_frequency and shape is ControlFlowShape.EXIT
        returns = shape is ControlFlowShape.EXIT and (
            function.has_property(PROFILED) or any_return
        )
        splits = bool(tails.short_tails) and (jumps or returns)
        # Shared for their length alone, returns keep the longer minimum.
        length = short if jumps or (returns and not any_return) else minimum
        # The one that runs most often first: layout puts the tail behind
        # it if behind any. Among blocks in loops the frequencies tell.
        left = sorted(
            group, key=lambda b: (visits[b], frequencies.get(b, 0.0)), reverse=True
        )
        while len(left) > 1:
            keeper = left.pop(0)
            # One that runs often shares only what it holds as a whole:
            # nothing says that it would fall into a tail of its own.
            whole = visits[keeper] > rare and not (splits and visits[keeper] < inf)
            best = 0
            partners: list[Block] = []
            for block in left:
                rare_block = visits[block] <= rare or (
                    (jumps or any_return) and visits[block] < inf
                )
                if not rare_block and not (tails.calls and visits[block] == inf):
                    continue
                count = _common_tail(keeper, block, length)
                if count < best or not count:
                    continue
                # A tail with a call, in a loop: its jump runs beside the call.
                if not rare_block and not _beside_call(
                    tails, visits, hot, block, count
                ):
                    continue
                # Within one loop: a tail shared across loops would be a new
                # way into one of them.
                if not rare_block and _loops(function, known).get(block) is not (
                    _loops(function, known).get(keeper)
                ):
                    continue
                if (
                    whole
                    and count < len(keeper.operations)
                    and not (
                        _beside_call(tails, visits, hot, keeper, count)
                        and _loops(function, known).get(block)
                        is _loops(function, known).get(keeper)
                    )
                ):
                    continue
                state = _state_before_tail(states, keeper, count, tails)
                if state is None or state != _state_before_tail(
                    states, block, count, tails
                ):
                    continue
                if count > best:
                    best = count
                    partners.clear()
                partners.append(block)
            # A block that is the tail as a whole brings its predecessors
            # along, and none of them may lead to the tail twice.
            sources: set[Block] = set()
            if best == len(keeper.operations):
                sources.update(edge.source for edge in keeper.ins)
            for block in list(partners):
                if best < len(block.operations):
                    continue
                arriving = {edge.source for edge in block.ins}
                if len(arriving) < len(block.ins) or arriving & sources:
                    partners.remove(block)
                else:
                    sources |= arriving
            if not partners:
                continue
            state = _state_before_tail(states, keeper, best, tails)
            if best < len(keeper.operations):
                frequency = visits[keeper]
                static = frequencies.get(keeper, 0.0)
                keeper = _split(function, keeper, best, tails)
                states[keeper] = state
                visits[keeper] = frequency
                frequencies[keeper] = static
            for block in partners:
                left.remove(block)
                frequency = visits[block]
                head = None
                if best < len(block.operations):
                    head = block
                    block = _split(function, block, best, tails)
                outside = _match(keeper, block)
                assert outside is not None
                unread = _unread_arguments(keeper, block, outside)
                assert unread is not None
                outside.update(unread)
                _merge(function, keeper, block, outside, head=head)
                visits[keeper] += frequency
                shared += 1
    return shared


def _loops(function: MIFunction, known: _Known) -> dict[Block, Loop[Block]]:
    """The innermost loop of each block, once per function."""
    if known.loops is None:
        info = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
        known.loops = dict(info.node2loop)
    return known.loops


def _frequencies(
    function: MIFunction, known: _Known, tails: CommonTails
) -> dict[Block, float]:
    """The frequencies of `tails`, once per function; empty without `calls`."""
    if known.frequencies is None:
        known.frequencies = {}
        if tails.calls and tails.frequencies is not None:
            frequency_of = tails.frequencies()
            known.frequencies = {
                block: frequency_of(block) for block in function.blocks
            }
    return known.frequencies


def _beside_call(
    tails: CommonTails,
    visits: dict[Block, float],
    hot: set[Block],
    block: Block,
    count: int,
) -> bool:
    """Whether `block` is in a loop, not hot by a profile, and its last
    `count` operations hold a call, for `CommonTails.calls`."""
    return (
        tails.calls
        and visits[block] == inf
        and block not in hot
        and _holds_call(block, count)
    )


def _holds_call(block: Block, count: int) -> bool:
    return any(
        operation.has_trait(IS_CALL)
        for operation in block.operations[len(block.operations) - count :]
    )


def _shape(block: Block) -> ControlFlowShape | None:
    name = block.terminator().name
    return name.control_flow if isinstance(name, MIOperationName) else None


def _visits(
    loops: LoopInfo[Block], frequencies: BlockFrequencyInfo[Block], block: Block
) -> float:
    loop = loops.node2loop.get(block)
    if loop is None or loop.depth:
        return inf
    return frequencies.frequency(block)


def block_frequencies(function: MIFunction) -> Callable[[Block], float]:
    """How often each block runs per call of `function` by the static or
    profiled frequencies, in loops too, for `CommonTails.frequencies`."""
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    return compute_block_frequencies(loops, mir_branch_probabilities(loops)).frequency


def block_visits(function: MIFunction) -> Callable[[Block], float]:
    """How often each block runs per call of `function` by the static
    frequencies, for `CommonTails.visits`: at most once outside loops, and
    unknown in them, where the estimate may be off by a trip count."""
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    frequencies = compute_block_frequencies(loops, mir_branch_probabilities(loops))
    return partial(_visits, loops, frequencies)


def merge_identical_blocks(
    function: MIFunction,
    entry_states: EntryStates,
    tails: CommonTails | None = None,
    *,
    make_jump: Callable[[Block], object] | None = None,
) -> int:
    """Merge the blocks of `function` that emit the same instructions and
    lead to the same blocks, and with `tails` the ends of blocks that have
    those in common; return how many blocks and tails went."""
    assert function.has_property(REGISTERS_ASSIGNED)
    known = _Known(entry_states, tails, make_jump)
    removed = _merge_whole_blocks(function, known)
    if tails is not None and tails.minimum > 0:
        while True:
            shared = _share_tails(function, known, tails)
            if not shared:
                break
            removed += shared
            # The blocks in front of a shared tail may be the same now.
            removed += _merge_whole_blocks(function, known)
    if removed:
        _localize_any_bits(function)
    return removed


def _localize_any_bits(function: MIFunction) -> None:
    """A read of an `ARBITRARY` without a register that a tail took away
    from its instance's block, or that a kept block reads for others, gets
    an instance of its own; one that nothing reads any more goes."""
    localize_unallocated_arbitrary(function)
    for block in function.blocks:
        for operation in list(block.operations):
            if operation.name is ARBITRARY and not operation.results[0].uses:
                invalidate_operation(operation)


def _merge_whole_blocks(function: MIFunction, known: _Known) -> int:
    entry = function.entry()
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
                    outside.update(unread)
                    duplicates = _shared_predecessors(
                        keeper, block, outside, known.make_jump
                    )
                    if duplicates is None:
                        continue
                    states = _states(known)
                    state = states.get(keeper)
                    if state is None or block not in states or state != states[block]:
                        continue
                    _merge(
                        function, keeper, block, outside, duplicates, known.make_jump
                    )
                    removed += 1
                    changed = True
                    break
                else:
                    kept.append(block)
    return removed
