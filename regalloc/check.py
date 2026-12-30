"""Check that register allocation preserved value flow; a debugging aid.

`snapshot_value_flow()` records, before allocation, which value every register
operand and every block-argument edge operand refers to. After allocation,
`check_value_flow()` proves that each of those operands still receives the
same value, however it travelled: through copies, swaps, spill slots,
rematerializations and block arguments the allocator added or removed.

The check reads only the snapshot and the allocated MIR, never the
allocator's own bookkeeping, so it checks any allocator. It requires that
the allocator keeps the identity of the operations, blocks and edges it
found. It may commute operands (`ValueFlowHooks.commutable`), add
operations and block arguments, split edges, and remove block arguments and
operations that neither read registers nor order side effects. The target
recognizes the operations it inserts with `ValueFlowHooks.classify`.
Anything unrecognized that produces a register is taken as a
rematerialization if an original operation with the same name and
properties and no register operands exists, and holds no known value
otherwise.
Equal original operations without effect in sibling blocks, entered
from one predecessor alone, stand for each other: edge moves merge them.

What it does not check: register assignments and lifetimes (the MIR
verifier does), but for one rule it shares with the verifier: no operand or
result of inline assembly lies in its explicit clobbers unless fixed there
(`clobber_overlaps()`). Nor the semantics of rewritten instructions (a
commuted `cmov` or `cmp` keeps the checker quiet whether or not its
condition codes were adjusted), nor memory other than the spill slots. See
doc/regalloc_check.md.
"""

from __future__ import annotations

import sys
from collections import deque
from collections.abc import Callable, Iterable, Sequence
from dataclasses import dataclass, field, fields
from typing import Protocol

from ir.ir import (
    INVALID_BLOCK,
    Block,
    BlockEdge,
    Operation,
    OperationName,
    Value,
    successor_blocks,
)
from ir.verify import describe_operation
from mir.arbitrary import is_arbitrary
from mir.dead_code import has_effect
from mir.equal_arguments import equal_arguments
from mir.mifunction import (
    REGISTERS_ASSIGNED,
    MIFunction,
    get_value_name,
    prepare_value_names,
)
from mir.mioperation import FixedRegisterResult, RegisterClassResult
from mir.mistack import is_frame_ready
from mir.registers import assigned_register
from mir.stack_model import StackContentsType
from mir.traits import DISTINCT
from mir.verify_registers import clobber_overlaps
from passes.run import PassRunContext, pass_name


@dataclass(slots=True, frozen=True)
class Truncated:
    """The low `bits` bits of `value`, which is wider: what a transfer of
    `bits` bits leaves of it. Only a read of at most `bits` bits finds
    `value` in it."""

    value: Value
    bits: int


type Contents = frozenset[Value | Truncated]
type Location = Value | object
type FlowState = dict[Location, Contents]

_UNKNOWN: Contents = frozenset()


@dataclass(slots=True, frozen=True)
class Move:
    """Results receive operands: `(operand index, result index)` pairs.

    All operands are read before any result is written, so a swap is a
    `Move` with two crossed pairs. With `bits`, only the low `bits` bits of
    each register arrive, as with every transfer below.
    """

    pairs: tuple[tuple[int, int], ...]
    bits: int | None = None


@dataclass(slots=True, frozen=True)
class SlotStore:
    """Store operand `operand` into the spill slot `slot` (any hashable key)."""

    slot: object
    operand: int
    bits: int | None = None


@dataclass(slots=True, frozen=True)
class SlotLoad:
    """Result `result` receives the contents of the spill slot `slot`."""

    slot: object
    result: int
    bits: int | None = None


@dataclass(slots=True, frozen=True)
class SlotConstant:
    """Store `constant`, an immediate, into the spill slot `slot`: its low
    `bits` bits, or the contents of a whole register, as an unsigned number.
    What an invariant operation computes may arrive in a slot this way
    (`ValueFlowHooks.register_constant`)."""

    slot: object
    constant: int
    bits: int | None = None


type Transfer = Move | SlotStore | SlotConstant | SlotLoad


@dataclass(slots=True, frozen=True)
class SlotRead:
    """A replacement operation reading an operand from the spill slot `slot`:
    its low `bits` bits, or all of it."""

    slot: object
    bits: int | None = None


@dataclass(slots=True, frozen=True)
class ConstantRead:
    """A replacement operation reading an operand from constant memory, such
    as the constant pool, that an invariant operation loads whole: `key` is
    the `ValueFlowHooks.constant_read` of that load."""

    key: object


# Where a replacement operation reads an operand of the operation it replaced:
# its own operand at that index, a spill slot, constant memory, or nowhere
# (not a register).
type OperandSource = int | SlotRead | ConstantRead | None


@dataclass(slots=True)
class ValueFlowHooks:
    # What an operation the allocator inserted does with values; None for
    # anything else, such as a rematerialization.
    classify: Callable[[Operation], Transfer | None]
    # The pairs of operand positions allocation may swap in an operation,
    # taken before allocation.
    commutable: Callable[[Operation], tuple[tuple[int, int], ...]] = field(
        default=lambda _: ()
    )
    # Given the name an operation had before allocation and the operation
    # the allocator replaced it with, such as a memory form reading an operand
    # from its spill slot: where the replacement may read each of the original
    # operands, one tuple per possibility.
    replacement_operands: Callable[
        [OperationName, Operation], Sequence[tuple[OperandSource, ...]]
    ] = field(default=lambda *_: ())
    # The names of other operations whose register results an inserted
    # operation recreates, leaving out the rest: x86 recreates the
    # flag-clobbering `xor` zeroing as `mov $0`.
    recreates: Callable[[Operation], tuple[OperationName, ...]] = field(
        default=lambda _: ()
    )
    # How many low bits of its register a value is, and how many an operand
    # of an operation reads; None for all of them. A narrow transfer of a
    # wider value only satisfies the narrow reads and arguments.
    value_bits: Callable[[Value], int | None] = field(default=lambda _: None)
    operand_bits: Callable[[Operation, int], int | None] = field(
        default=lambda *_: None
    )
    # What an invariant operation loads whole from constant memory, as a
    # hashable key a ConstantRead names; None for anything else. A memory
    # form may read the constant where a rematerialization of the load
    # would have been.
    constant_read: Callable[[Operation], object | None] = field(default=lambda _: None)
    # The whole contents, as an unsigned number, of the register an invariant
    # operation writes an integer to; None for anything else. A SlotConstant
    # may store it.
    register_constant: Callable[[Operation], int | None] = field(default=lambda _: None)


@dataclass(slots=True, frozen=True)
class _Recipe:
    """An operation's name, properties and results, kept apart from the
    operation itself: removing an unused one invalidates it."""

    name: OperationName
    properties: object
    results: tuple[Value, ...]


@dataclass(slots=True)
class ValueFlowSnapshot:
    """Register value flow of a function before allocation."""

    function: MIFunction = field(repr=False)

    # Per operation, the value each operand refers to; None where the operand
    # is not a register (state) or ARBITRARY.
    operands: dict[Operation, tuple[Value | None, ...]] = field(default_factory=dict)
    # An allocated copy can move from a jump block to its sole predecessor.
    hoisted: dict[tuple[Operation, Block], tuple[Value | None, ...]] = field(
        default_factory=dict
    )
    commutable: dict[Operation, tuple[tuple[int, int], ...]] = field(
        default_factory=dict
    )
    # The operation and name that define each register result: the allocator
    # may replace an operation, moving its results to the replacement.
    definitions: dict[Value, Operation] = field(default_factory=dict)
    # The same for other results, such as state, which find the replacement
    # of an operation without register results.
    producers: dict[Value, Operation] = field(default_factory=dict)
    operation_names: dict[Operation, OperationName] = field(default_factory=dict)
    # Per edge, the value it feeds into each register argument of its target,
    # where that is not ARBITRARY.
    incoming: dict[BlockEdge, dict[Value, Value]] = field(default_factory=dict)
    arguments: dict[Block, tuple[Value, ...]] = field(default_factory=dict)
    # Where each of them was: allocation may remove one.
    argument_blocks: dict[Value, Block] = field(default_factory=dict)
    # Operations without register operands or ordering: their results are the
    # same every time they execute, and they may be rematerialized.
    invariant: dict[OperationName, list[_Recipe]] = field(default_factory=dict)
    # Operations that may disappear, being invariant, and what they were
    # called: removal invalidates them.
    removable: dict[Operation, str] = field(default_factory=dict)
    invariant_values: set[Value] = field(default_factory=set)
    # The register results of the invariant loads from constant memory, by
    # their ValueFlowHooks.constant_read key.
    constant_reads: dict[object, set[Value]] = field(default_factory=dict)
    # The register results of the invariant operations that make an integer,
    # by their ValueFlowHooks.register_constant.
    register_constants: dict[int, set[Value]] = field(default_factory=dict)
    # The results of original narrow moves, by what they move, how many bits
    # and the operation's name: an inserted move of the same bits with the
    # same name computes the same, and edge moves may merge the two.
    narrow_moves: dict[tuple[Value, int, OperationName], list[Value]] = field(
        default_factory=dict
    )
    # Names as printed before allocation; removed values lose theirs.
    names: dict[Value, str] = field(default_factory=dict)
    # The block arguments that always hold what another value holds, with
    # that value (mir/equal_arguments.py).
    leaders: dict[Value, Value] = field(default_factory=dict)
    # The register results of equal operations on sibling edges: what each
    # computes, the others compute too (`_sibling_twins()`).
    twins: dict[Value, frozenset[Value]] = field(default_factory=dict)


def _is_register_value(value: Value) -> bool:
    return isinstance(
        value.type, (FixedRegisterResult, RegisterClassResult)
    ) and not is_arbitrary(value)


def _still_argument(argument: Value, block: Block) -> bool:
    arguments = block.arguments
    return argument.number < len(arguments) and arguments[argument.number] is argument


def _is_invariant(operation: Operation) -> bool:
    """No register operand and no ordering: state operands are ARBITRARY or
    the frame-ready state, which holds everywhere (a stack slot's LEA). A
    DISTINCT operation, such as a committed ARBITRARY, is not: another one
    may produce other bits."""
    return not operation.has_trait(DISTINCT) and all(
        is_arbitrary(operand.value) or is_frame_ready(operand.value)
        for operand in operation.operands
    )


def snapshot_value_flow(
    function: MIFunction, hooks: ValueFlowHooks
) -> ValueFlowSnapshot:
    prepare_value_names(function)
    snapshot = ValueFlowSnapshot(function)
    allocated = function.has_property(REGISTERS_ASSIGNED)
    names = snapshot.names
    # Name blocks and values in the order the MIR printer mentions them, so
    # that messages use the names of a printout made before allocation.
    for block in function.blocks:
        get_value_name(block)
        for argument in block.arguments:
            names[argument] = str(argument)
        for operation in block.operations:
            for result in operation.results:
                names[result] = str(result)
            for operand in operation.operands:
                names[operand.value] = str(operand.value)
        for edge in block.outs:
            get_value_name(edge.dest)
            for edge_operand in edge.operands:
                names[edge_operand.value] = str(edge_operand.value)

    for block in function.blocks:
        arguments = tuple(
            argument for argument in block.arguments if _is_register_value(argument)
        )
        snapshot.arguments[block] = arguments
        for argument in arguments:
            snapshot.argument_blocks[argument] = block
        for edge in block.ins:
            snapshot.incoming[edge] = {
                argument: value
                for argument in arguments
                if _is_register_value(value := edge.operands[argument.number].value)
            }
        for operation in block.operations:
            snapshot.operands[operation] = tuple(
                operand.value if _is_register_value(operand.value) else None
                for operand in operation.operands
            )
            snapshot.operation_names[operation] = operation.name
            for result in operation.results:
                if _is_register_value(result):
                    snapshot.definitions[result] = operation
                else:
                    snapshot.producers[result] = operation
            if swaps := hooks.commutable(operation):
                snapshot.commutable[operation] = swaps
            kind = hooks.classify(operation)
            if isinstance(kind, Move) and kind.bits is not None:
                for operand, result in kind.pairs:
                    key = (operation.operands[operand].value, kind.bits, operation.name)
                    snapshot.narrow_moves.setdefault(key, []).append(
                        operation.results[result]
                    )
            elif allocated and isinstance(kind, Move) and len(block.ins) == 1:
                edge = block.ins[0]
                if len(kind.pairs) == 1 and edge.source is not block:
                    index = kind.pairs[0][0]
                    source = operation.operands[index].value
                    if source in snapshot.incoming[edge]:
                        inputs = list(snapshot.operands[operation])
                        inputs[index] = snapshot.incoming[edge][source]
                        snapshot.hoisted[operation, edge.source] = tuple(inputs)
            # Without an effect an operation may go once nothing reads it,
            # as mir/dead_code.py removes it; a read that needed it would
            # find the wrong value.
            if _is_invariant(operation) or not has_effect(operation):
                snapshot.removable[operation] = describe_operation(operation)
            if _is_invariant(operation) and any(
                _is_register_value(result) for result in operation.results
            ):
                results = tuple(operation.results)
                snapshot.invariant.setdefault(operation.name, []).append(
                    _Recipe(operation.name, operation.properties, results)
                )
                snapshot.invariant_values.update(results)
                key = hooks.constant_read(operation)
                if key is not None:
                    snapshot.constant_reads.setdefault(key, set()).update(
                        result for result in results if _is_register_value(result)
                    )
                constant = hooks.register_constant(operation)
                if constant is not None:
                    snapshot.register_constants.setdefault(constant, set()).update(
                        result for result in results if _is_register_value(result)
                    )
    leaders = snapshot.leaders = equal_arguments(function)
    if leaders:
        # Locations hold leaders, and so the moves are looked up by them.
        moves: dict[tuple[Value, int, OperationName], list[Value]] = {}
        for (value, bits, name), results in snapshot.narrow_moves.items():
            moves.setdefault((leaders.get(value, value), bits, name), []).extend(
                results
            )
        snapshot.narrow_moves = moves
    snapshot.twins = _sibling_twins(function, leaders)
    return snapshot


def _sibling_twins(
    function: MIFunction, leaders: dict[Value, Value]
) -> dict[Value, frozenset[Value]]:
    """The register results of operations without effect that compute the
    same from the same: of equal name and properties, reading the same
    values (by leader), in blocks entered from one predecessor alone, the
    same one. Placement leaves such twins in the blocks of an indirect
    branch's edges, and `hoist_edge_moves` keeps one for all of them.

    A twin's result is read only behind its own block, which runs right after
    the shared predecessor, so it equals what any of them computed there: the
    values they read stay the same in between. Elsewhere a new instance of
    the twin's block removes it again, as any redefinition does."""
    allocated = function.has_property(REGISTERS_ASSIGNED)
    groups: dict[tuple[object, ...], list[list[Operation]]] = {}
    for block in function.blocks:
        if len(block.ins) != 1:
            continue
        source = block.ins[0].source
        for operation in block.operations:
            if (
                has_effect(operation)
                or operation.has_trait(DISTINCT)
                or _is_invariant(operation)
                or not any(_is_register_value(r) for r in operation.results)
                or not all(_is_register_value(o.value) for o in operation.operands)
            ):
                continue
            read = tuple(leaders.get(o.value, o.value) for o in operation.operands)
            # After a reparse, a single source may have copies to several
            # registers on each edge. Match the destinations, just as
            # _merge_duplicates does, regardless of the order of the copies.
            writes = (
                tuple(assigned_register(r) for r in operation.results)
                if allocated
                else ()
            )
            candidates = groups.setdefault((source, operation.name, read, writes), [])
            group = next(
                (
                    group
                    for group in candidates
                    if group[0].block is not block
                    and _same_properties(group[0].properties, operation.properties)
                ),
                None,
            )
            if group is None:
                candidates.append([operation])
            else:
                group.append(operation)
    twins: dict[Value, frozenset[Value]] = {}
    for candidates in groups.values():
        for group in candidates:
            if len(group) < 2:
                continue
            for number in range(len(group[0].results)):
                results = frozenset(operation.results[number] for operation in group)
                for result in results:
                    if _is_register_value(result):
                        twins[result] = results
    return twins


def _same_properties(first: object, second: object) -> bool:
    """Equal properties, apart from the operand constraints that come with the
    operands."""
    if type(first) is not type(second):
        return False
    if first is None or not hasattr(first, "__dataclass_fields__"):
        return first == second
    return all(
        getattr(first, f.name) == getattr(second, f.name)
        for f in fields(first)  # ty: ignore[invalid-argument-type]
        if f.name != "operand_constraints"
    )


def _live_ins(function: MIFunction) -> dict[Block, set[Value]]:
    """Register values of the allocated function live into each block."""
    uses: dict[Block, set[Value]] = {}
    definitions: dict[Block, set[Value]] = {}
    for block in function.blocks:
        defined: set[Value] = set(block.arguments)
        used: set[Value] = set()
        for operation in block.operations:
            for operand in operation.operands:
                value = operand.value
                if value not in defined and _is_register_value(value):
                    used.add(value)
            defined.update(operation.results)
        for edge in block.outs:
            for edge_operand in edge.operands:
                value = edge_operand.value
                if value not in defined and _is_register_value(value):
                    used.add(value)
        uses[block] = used
        definitions[block] = defined
    live_in: dict[Block, set[Value]] = {block: set() for block in function.blocks}
    worklist = deque(reversed(function.blocks))
    queued = set(worklist)
    while worklist:
        block = worklist.popleft()
        queued.remove(block)
        live = set(uses[block])
        for successor in successor_blocks(block):
            live.update(live_in[successor] - definitions[block])
        if live == live_in[block]:
            continue
        live_in[block] = live
        for edge in block.ins:
            if edge.source not in queued:
                worklist.append(edge.source)
                queued.add(edge.source)
    return live_in


@dataclass(slots=True, frozen=True)
class _Moved:
    source: Value


@dataclass(slots=True, frozen=True)
class _Loaded:
    slot: object
    block: Block


@dataclass(slots=True, frozen=True)
class _Joined:
    block: Block
    index: int


type _Source = _Moved | _Loaded | _Joined

# How far a lost value is traced back, in steps.
_TRACE_LIMIT = 12


@dataclass(slots=True)
class _Checker:
    function: MIFunction
    snapshot: ValueFlowSnapshot
    hooks: ValueFlowHooks
    live_ins: dict[Block, set[Value]]
    exit_states: dict[Block, FlowState] = field(default_factory=dict)
    errors: list[str] = field(default_factory=list)
    # Where each value that holds no known value came from, for messages.
    origins: dict[Value, str] = field(default_factory=dict)
    # The state being checked, for messages.
    current: FlowState = field(default_factory=dict)
    # Original operations a replacement took the place of.
    replaced: set[Operation] = field(default_factory=set)
    # How each inserted value got its contents, to trace a loss back with.
    sources: dict[Value, _Source] = field(default_factory=dict)
    # The error reported for each wrong value, and how many more reads of it
    # there were.
    reported: dict[Value, int] = field(default_factory=dict)
    repeats: dict[Value, int] = field(default_factory=dict)
    traced: set[Value] = field(default_factory=set)
    # Every spill slot the function stores to.
    slots: set[object] = field(default_factory=set)
    # The widths of the narrow transfers that left a `Truncated` value.
    truncations: set[int] = field(default_factory=set)
    # What any location of the block being transferred held at its entry or
    # was given since: a value outside it is nowhere for `kill()` to find.
    present: set[Value | Truncated] = field(default_factory=set)
    # The values that each inserted operation's register results recreate.
    recreated: dict[Operation, tuple[Contents, ...]] = field(default_factory=dict)

    def name(self, value: Value | Truncated) -> str:
        if isinstance(value, Truncated):
            return f"{self.name(value.value)} (low {value.bits} bits)"
        name = self.snapshot.names.get(value)
        return name if name is not None else str(value)

    def truncate(self, contents: Contents, bits: int | None) -> Contents:
        """What a transfer of the low `bits` bits leaves of `contents`."""
        if bits is None or not contents:
            return contents
        return frozenset(self._truncated(item, bits) for item in contents)

    def _truncated(self, item: Value | Truncated, bits: int) -> Value | Truncated:
        if isinstance(item, Truncated):
            return item if item.bits <= bits else Truncated(item.value, bits)
        width = self.hooks.value_bits(item)
        if width is not None and width <= bits:
            return item
        self.truncations.add(bits)
        return Truncated(item, bits)

    def _narrow_moved(
        self, contents: Contents, bits: int | None, name: OperationName
    ) -> Contents:
        """`contents` that an inserted move `name` of `bits` bits left, with
        the results of the original moves of the same bits and name of each
        of them: these compute the same, and `hoist_edge_moves` may keep the
        inserted one for both."""
        moves = self.snapshot.narrow_moves
        if bits is None or not moves:
            return contents
        same = [
            result
            for item in contents
            if not isinstance(item, Truncated) or item.bits == bits
            for result in moves.get(
                (item.value if isinstance(item, Truncated) else item, bits, name), ()
            )
        ]
        return contents | frozenset(same) if same else contents

    def _with_low_bits(self, contents: Contents) -> Contents:
        """`contents` and the truncations of each of them it implies."""
        implied = set(contents)
        for item in contents:
            for bits in self.truncations:
                if isinstance(item, Truncated):
                    if bits < item.bits:
                        implied.add(Truncated(item.value, bits))
                else:
                    implied.add(self._truncated(item, bits))
        return frozenset(implied)

    def leader(self, value: Value) -> Value:
        """The value locations hold where they hold `value`: itself, unless
        it is a block argument equal to another value
        (mir/equal_arguments.py)."""
        return self.snapshot.leaders.get(value, value)

    def holds(self, contents: Contents, value: Value, bits: int | None) -> bool:
        """Whether a read of the low `bits` bits (all, for None) of a
        location holding `contents` finds `value`."""
        value = self.leader(value)
        if value in contents:
            return True
        return bits is not None and any(
            Truncated(value, width) in contents
            for width in self.truncations
            if width >= bits
        )

    def describe(self, contents: Contents) -> str:
        if not contents:
            return "nothing known"
        return "{" + ", ".join(sorted(self.name(value) for value in contents)) + "}"

    def kill(self, state: FlowState, value: Value) -> None:
        """A new instance of `value` makes every copy of the old one stale."""
        if value in self.snapshot.invariant_values:
            return
        stale = {value, *(Truncated(value, bits) for bits in self.truncations)}
        if stale.isdisjoint(self.present):
            return
        for location, contents in state.items():
            if not stale.isdisjoint(contents):
                state[location] = contents - stale

    def join(
        self,
        block: Block,
        contents: Callable[[BlockEdge], Contents | None],
    ) -> Contents:
        """What a location holds at the top of `block`, given what it holds at
        the end of each incoming edge (None where that is not known yet).

        What every edge agrees on, less this block's own original arguments:
        an argument reaching its own block again is a previous instance.
        Plus each original argument whose incoming value every edge carries.
        An edge that carries a value carries its low bits too, so where one
        edge has only those of it, the location holds them.
        """
        own = self.snapshot.arguments.get(block, ())
        result: Contents | None = None
        matched = set(own)
        for edge in block.ins:
            incoming = contents(edge)
            if incoming is None:
                continue
            if self.truncations:
                incoming = self._with_low_bits(incoming)
            result = incoming if result is None else result & incoming
            expected = self.snapshot.incoming.get(edge)
            if expected is None:
                matched.clear()
                continue
            # An ARBITRARY incoming value leaves the argument undefined on
            # that edge: whatever the edge carries will do.
            matched = {
                argument
                for argument in matched
                if argument not in expected
                or self.holds(
                    incoming, expected[argument], self.hooks.value_bits(argument)
                )
            }
        held = {self.leader(argument) for argument in matched}
        if result is None:
            return frozenset(held)
        return (result - set(own)) | held

    def entry_state(self, block: Block) -> FlowState:
        states = {edge: self.exit_states.get(edge.source) for edge in block.ins}
        state: FlowState = {}
        if block is self.function.entry():
            for argument in self.snapshot.arguments.get(block, ()):
                state[argument] = frozenset((argument,))
            return state
        known = [s for s in states.values() if s is not None]
        if not known:
            return state
        locations: set[Location] = set(self.live_ins[block])
        if self.snapshot.arguments.get(block):
            # A slot no predecessor has filled so far may still hold one of
            # this block's arguments: the edges not seen yet may fill it.
            locations.update(self.slots)
        else:
            for exit_state in known:
                locations.update(
                    location
                    for location in exit_state
                    if not isinstance(location, Value)
                )
        for location in locations:
            contents = self.join(
                block,
                lambda edge, location=location: (
                    None
                    if (exit_state := states[edge]) is None
                    else exit_state.get(location, _UNKNOWN)
                ),
            )
            if contents:
                state[location] = contents
        own = set(self.snapshot.arguments.get(block, ()))
        for argument in block.arguments:
            if not _is_register_value(argument):
                continue
            if argument in own:
                state[argument] = frozenset((self.leader(argument),))
                continue
            index = argument.number
            state[argument] = self.join(
                block,
                lambda edge, index=index: (
                    None
                    if (exit_state := states[edge]) is None
                    else exit_state.get(edge.operands[index].value, _UNKNOWN)
                ),
            )
            self.origins[argument] = f"argument of {get_value_name(block)}"
            self.sources[argument] = _Joined(block, index)
        return state

    def transfer(self, block: Block, state: FlowState, check: bool) -> None:
        snapshot = self.snapshot
        self.present = set().union(*state.values())
        for operation in block.operations:
            expected = snapshot.operands.get(operation)
            if expected is not None:
                if check:
                    expected = snapshot.hoisted.get((operation, block), expected)
                    self.check_operation(operation, expected, state)
                if any(
                    result in snapshot.invariant_values for result in operation.results
                ):
                    # Equal invariant operations compute equal values, and
                    # one may stand in for others that edge moves merged.
                    self.rematerialized(operation, state)
                    continue
                for result in operation.results:
                    # Not _is_register_value(): an ARBITRARY read in several
                    # places looks uncommitted once only its spill store,
                    # beside it, reads it.
                    if result in snapshot.definitions:
                        self.kill(state, result)
                        self.put(
                            state,
                            result,
                            snapshot.twins.get(result) or frozenset((result,)),
                        )
                continue
            replaced = next(
                (
                    snapshot.definitions.get(result) or snapshot.producers[result]
                    for result in operation.results
                    if result in snapshot.definitions or result in snapshot.producers
                ),
                None,
            )
            if replaced is not None:
                self.replaced.add(replaced)
                if check:
                    self.check_replacement(operation, replaced, state)
                for result in operation.results:
                    if result in snapshot.definitions:
                        self.kill(state, result)
                        self.put(state, result, frozenset((result,)))
                continue
            kind = self.hooks.classify(operation)
            if isinstance(kind, Move):
                moved = [
                    (
                        operation.results[result],
                        state.get(operation.operands[operand].value, _UNKNOWN),
                    )
                    for operand, result in kind.pairs
                ]
                for (operand, _), (result, contents) in zip(
                    kind.pairs, moved, strict=True
                ):
                    self.put(
                        state,
                        result,
                        self._narrow_moved(
                            self.truncate(contents, kind.bits),
                            kind.bits,
                            operation.name,
                        ),
                    )
                    self.origins[result] = describe_operation(operation)
                    self.sources[result] = _Moved(operation.operands[operand].value)
            elif isinstance(kind, SlotStore):
                value = operation.operands[kind.operand].value
                self.put(
                    state,
                    kind.slot,
                    self.truncate(state.get(value, _UNKNOWN), kind.bits),
                )
            elif isinstance(kind, SlotConstant):
                self.put(state, kind.slot, self.stored_constant(kind))
            elif isinstance(kind, SlotLoad):
                result = operation.results[kind.result]
                self.put(
                    state,
                    result,
                    self.truncate(state.get(kind.slot, _UNKNOWN), kind.bits),
                )
                self.origins[result] = f"reload by {describe_operation(operation)}"
                self.sources[result] = _Loaded(kind.slot, block)
            else:
                self.rematerialized(operation, state)

    def stored_constant(self, store: SlotConstant) -> Contents:
        """The values whose register holds what `store` writes, as far as it
        writes it."""
        bits = store.bits
        mask = -1 if bits is None else (1 << bits) - 1
        values = frozenset(
            value
            for constant, results in self.snapshot.register_constants.items()
            if constant & mask == store.constant
            for value in results
        )
        return self.truncate(values, bits)

    def put(self, state: FlowState, location: Location, contents: Contents) -> None:
        state[location] = contents
        self.present.update(contents)

    def rematerialized(self, operation: Operation, state: FlowState) -> None:
        recreated = self.recreated.get(operation)
        if recreated is None:
            recreated = self.recreated[operation] = self._recreated(operation)
        for number, result in enumerate(operation.results):
            if _is_register_value(result):
                self.put(state, result, recreated[number])
                self.origins[result] = f"inserted {describe_operation(operation)}"

    def _recreated(self, operation: Operation) -> tuple[Contents, ...]:
        """For each result of an inserted operation, the original values its
        register holds: those of the invariant operations it recreates."""
        candidates = []
        if _is_invariant(operation):
            candidates = [
                recipe
                for recipe in self.snapshot.invariant.get(operation.name, ())
                if _same_properties(recipe.properties, operation.properties)
                and len(recipe.results) == len(operation.results)
            ]
            for name in self.hooks.recreates(operation):
                candidates.extend(self.snapshot.invariant.get(name, ()))
        return tuple(
            frozenset(recipe.results[number] for recipe in candidates)
            for number in range(len(operation.results))
        )

    def check_operation(
        self,
        operation: Operation,
        expected: tuple[Value | None, ...],
        state: FlowState,
    ) -> None:
        operands = operation.operands
        where = f"{get_value_name(operation.block)}: {describe_operation(operation)}"
        # Reconstruction may append non-register stack-contents dependencies
        # after allocation. Original machine operand indices remain unchanged.
        if len(operands) < len(expected) or any(
            not isinstance(operand.value.type, StackContentsType)
            for operand in operands[len(expected) :]
        ):
            self.errors.append(
                f"{where} has {len(operands)} operands, {len(expected)} before "
                "allocation"
            )
            return
        actual = [state.get(operand.value, _UNKNOWN) for operand in operands]
        bits = [
            self.hooks.operand_bits(operation, index) for index in range(len(expected))
        ]

        def holds(order: Iterable[int]) -> bool:
            return all(
                value is None or self.holds(actual[index], value, bits[index])
                for value, index in zip(expected, order, strict=True)
            )

        straight = range(len(expected))
        if holds(straight):
            return
        for first, second in self.snapshot.commutable.get(operation, ()):
            order = list(straight)
            order[first], order[second] = second, first
            if holds(order):
                return
        for index, value in enumerate(expected):
            if value is not None and not self.holds(actual[index], value, bits[index]):
                self.mismatch(f"{where} operand {index}", value, operands[index].value)

    def check_replacement(
        self, operation: Operation, replaced: Operation, state: FlowState
    ) -> None:
        """`operation` took the place of `replaced`, reading its operands
        from registers or spill slots."""
        expected = self.snapshot.operands[replaced]
        name = self.snapshot.operation_names[replaced]
        operands = operation.operands

        def contents(source: OperandSource) -> Contents:
            if isinstance(source, SlotRead):
                return state.get(source.slot, _UNKNOWN)
            if isinstance(source, ConstantRead):
                return frozenset(self.snapshot.constant_reads.get(source.key, ()))
            if source is None or source >= len(operands):
                return _UNKNOWN
            return state.get(operands[source].value, _UNKNOWN)

        def read_bits(source: OperandSource) -> int | None:
            if isinstance(source, SlotRead):
                return source.bits
            if isinstance(source, ConstantRead):
                return None
            if source is None or source >= len(operands):
                return None
            return self.hooks.operand_bits(operation, source)

        def found(value: Value | None, source: OperandSource) -> bool:
            return value is None or self.holds(
                contents(source), value, read_bits(source)
            )

        mappings = self.hooks.replacement_operands(name, operation)

        def source(mapping: tuple[OperandSource, ...], index: int) -> OperandSource:
            return mapping[index] if index < len(mapping) else None

        for mapping in mappings:
            if all(
                found(value, source(mapping, index))
                for index, value in enumerate(expected)
            ):
                return
        where = (
            f"{get_value_name(operation.block)}: {describe_operation(operation)} "
            f"replacing {name.name}"
        )
        if not mappings:
            self.errors.append(f"{where} is not a known replacement")
            return
        for index, value in enumerate(expected):
            read = source(mappings[0], index)
            if value is None or found(value, read):
                continue
            if isinstance(read, SlotRead):
                self.errors.append(
                    "\n    ".join(
                        [
                            f"{where} operand {index}: expected {self.name(value)}, "
                            f"read from a slot holding {self.describe(contents(read))}",
                            *self.trace_slot(read.slot, operation.block, value),
                        ]
                    )
                )
            elif read is None:
                self.errors.append(
                    f"{where} operand {index}: expected {self.name(value)}, not read"
                )
            elif isinstance(read, ConstantRead):
                self.errors.append(
                    f"{where} operand {index}: expected {self.name(value)}, "
                    f"read from constant memory holding "
                    f"{self.describe(contents(read))}"
                )
            else:
                self.mismatch(f"{where} operand {index}", value, operands[read].value)

    def value_story(self, value: Value, contents: Contents) -> str:
        """A value that did not hold what it should, with what it holds."""
        origin = self.origins.get(value)
        text = self.name(value)
        if origin is not None:
            text += f" ({origin})"
        return f"{text} holding {self.describe(contents)}"

    def mismatch(
        self,
        where: str,
        expected: Value,
        actual: Value,
        contents: Contents | None = None,
    ) -> None:
        """Report that `actual` does not hold `expected`, with how it lost it:
        once per wrong value, counting the other reads of it."""
        if actual in self.reported:
            self.repeats[actual] = self.repeats.get(actual, 0) + 1
            return
        if contents is None:
            contents = self.current.get(actual, _UNKNOWN)
        self.reported[actual] = len(self.errors)
        leader = self.leader(expected)
        equal = "" if leader is expected else f" (equal to {self.name(leader)})"
        lines = [
            f"{where}: expected {self.name(expected)}{equal}, got "
            f"{self.value_story(actual, contents)}",
            *self.trace(actual, expected),
        ]
        self.errors.append("\n    ".join(lines))

    def trace(self, value: Value, expected: Value) -> list[str]:
        """Where `value` should have received `expected` and did not."""
        expected = self.leader(expected)
        lines: list[str] = []
        for _ in range(_TRACE_LIMIT):
            if value in self.traced:
                lines.append(f"{self.name(value)}: traced above")
                break
            self.traced.add(value)
            source = self.sources.get(value)
            if isinstance(source, _Moved):
                value = source.source
            elif isinstance(source, _Loaded):
                lines.append(
                    f"{self.name(value)} is reloaded in {get_value_name(source.block)}"
                )
                lines.extend(self.trace_slot(source.slot, source.block, expected))
                break
            elif isinstance(source, _Joined):
                block = source.block
                parts = []
                lost: Value | None = None
                for edge in block.ins:
                    incoming = edge.operands[source.index].value
                    contents = self.exit_states.get(edge.source, {}).get(
                        incoming, _UNKNOWN
                    )
                    parts.append(
                        f"from {get_value_name(edge.source)} "
                        f"{self.name(incoming)} {self.describe(contents)}"
                    )
                    if lost is None and expected not in contents:
                        lost = incoming
                lines.append(
                    f"{self.name(value)} joins at {get_value_name(block)}: "
                    + ", ".join(parts)
                )
                if lost is None or lost is value:
                    break
                value = lost
            else:
                break
        return lines

    def trace_slot(self, slot: object, block: Block, expected: Value) -> list[str]:
        """A path on which the slot read in `block` does not receive
        `expected`: back from `block` over predecessors that do not supply it,
        to where `expected` is defined or the function is entered."""
        expected = self.leader(expected)
        if expected in self.entry_state(block).get(slot, _UNKNOWN):
            return [
                f"the slot holds it at the top of {get_value_name(block)} "
                "and is overwritten before the read"
            ]
        definition = self.definition_block(expected)
        previous: dict[Block, Block | None] = {block: None}
        worklist = deque((block,))
        start: Block | None = None
        while worklist:
            current = worklist.popleft()
            if current is definition or not current.ins:
                start = current
                break
            for edge in current.ins:
                source = edge.source
                exit_state = self.exit_states.get(source)
                if source in previous or exit_state is None:
                    continue
                if expected in exit_state.get(slot, _UNKNOWN):
                    continue
                previous[source] = current
                worklist.append(source)
        if start is None:
            return ["the slot loses it around a cycle"]
        path = [start]
        while (following := previous[path[-1]]) is not None:
            path.append(following)
        names = [get_value_name(b) for b in path]
        if len(names) > 8:
            names = [*names[:4], "...", *names[-3:]]
        where = (
            f"from its definition in {names[0]}"
            if start is definition
            else f"from function entry {names[0]}"
        )
        return [f"no store to the slot on the path {where}: " + " -> ".join(names)]

    def definition_block(self, value: Value) -> Block | None:
        if isinstance(value.owner, Block):
            return self.snapshot.argument_blocks.get(value)
        definition = self.snapshot.definitions.get(value)
        if definition is None or definition.block is INVALID_BLOCK:
            return None
        return definition.block

    def check_edges(self, block: Block, state: FlowState) -> None:
        """Each original argument receives its original incoming value."""
        for edge in block.outs:
            expected = self.snapshot.incoming.get(edge)
            target = edge.dest
            for argument in self.snapshot.arguments.get(target, ()):
                if not _still_argument(argument, target):
                    continue  # removed: its uses are checked instead
                if expected is None:
                    self.errors.append(
                        f"edge {get_value_name(block)} -> {get_value_name(target)}"
                        f" is new and feeds original argument {self.name(argument)}"
                    )
                    continue
                if argument not in expected:
                    continue  # ARBITRARY
                value = edge.operands[argument.number].value
                if not self.holds(
                    state.get(value, _UNKNOWN),
                    expected[argument],
                    self.hooks.value_bits(argument),
                ):
                    self.mismatch(
                        f"edge {get_value_name(block)} -> {get_value_name(target)}"
                        f" argument {self.name(argument)}",
                        expected[argument],
                        value,
                        state.get(value, _UNKNOWN),
                    )

    def run(self) -> None:
        function = self.function
        for block in function.blocks:
            for operation in block.operations:
                if operation not in self.snapshot.operands and isinstance(
                    kind := self.hooks.classify(operation), (SlotStore, SlotConstant)
                ):
                    self.slots.add(kind.slot)
        order = _reverse_postorder(function)
        worklist = deque(order)
        queued = set(order)
        while worklist:
            block = worklist.popleft()
            queued.discard(block)
            state = self.entry_state(block)
            self.transfer(block, state, check=False)
            if self.exit_states.get(block) == state:
                continue
            self.exit_states[block] = state
            for successor in successor_blocks(block):
                if successor not in queued:
                    worklist.append(successor)
                    queued.add(successor)
        for block in order:
            state = self.entry_state(block)
            self.current = state
            self.transfer(block, state, check=True)
            self.check_edges(block, state)
        for value, repeats in self.repeats.items():
            index = self.reported[value]
            first, _, rest = self.errors[index].partition("\n")
            more = f"  ({repeats} more read{'s' if repeats > 1 else ''} of it)"
            self.errors[index] = first + more + ("\n" + rest if rest else "")
        live = {
            operation for block in function.blocks for operation in block.operations
        }
        for operation in self.snapshot.operands:
            if (
                operation not in live
                and operation not in self.snapshot.removable
                and operation not in self.replaced
            ):
                name = self.snapshot.operation_names[operation].name
                self.errors.append(
                    f"{name}, reading registers or ordered by state, was removed"
                )


def _reverse_postorder(function: MIFunction) -> list[Block]:
    entry = function.entry()
    seen = {entry}
    order: list[Block] = []
    stack = [(entry, iter(successor_blocks(entry)))]
    while stack:
        block, successors = stack[-1]
        for successor in successors:
            if successor not in seen:
                seen.add(successor)
                stack.append((successor, iter(successor_blocks(successor))))
                break
        else:
            stack.pop()
            order.append(block)
    order.reverse()
    return order


def check_value_flow(
    function: MIFunction, snapshot: ValueFlowSnapshot, hooks: ValueFlowHooks
) -> list[str]:
    """Differences in value flow from `snapshot`, as messages; empty if none."""
    checker = _Checker(function, snapshot, hooks, _live_ins(function))
    checker.run()
    for block in function.blocks:
        for operation in block.operations:
            checker.errors.extend(
                f"{describe_operation(operation)}: {message}"
                for message in clobber_overlaps(operation)
            )
    return checker.errors


class ValueFlowOptions(Protocol):
    value_flow: ValueFlowSnapshot | None


@dataclass(slots=True)
class _ValueFlowObserver:
    options: ValueFlowOptions
    hooks: ValueFlowHooks
    first: str
    last: str

    def before(self, _ctx: PassRunContext, name: str, value: object) -> None:
        if name not in (self.first, self.last):
            return
        assert isinstance(value, MIFunction)
        # Reparse replaces the whole function after the first check. A
        # standalone edge pass also has no snapshot of this function.
        # Always retain the original snapshot for edits within it.
        prior = self.options.value_flow
        if name == self.first or prior is None or prior.function is not value:
            self.options.value_flow = snapshot_value_flow(value, self.hooks)

    def after(self, _ctx: PassRunContext, name: str, value: object) -> None:
        if name not in (self.first, self.last):
            return
        assert isinstance(value, MIFunction)
        snapshot = self.options.value_flow
        assert snapshot is not None
        errors = check_value_flow(value, snapshot, self.hooks)
        if name == self.last:
            self.options.value_flow = None
        if errors:
            print(
                f"Value flow check failed after {name} in {value.name}:",
                file=sys.stderr,
            )
            for error in errors:
                print(f"  {error}", file=sys.stderr)
            sys.exit(1)


def observe_value_flow(
    run: PassRunContext,
    options: ValueFlowOptions,
    hooks: ValueFlowHooks,
    allocate: Callable[..., object],
    edge_moves: Callable[..., object],
) -> None:
    """Check both passes against the same pre-allocation value flow.

    Keep the snapshot in the driver's options when stopping after allocation.
    The verifier runs before the check, so the checker sees well-formed MIR.
    """
    observer = _ValueFlowObserver(
        options, hooks, pass_name(allocate), pass_name(edge_moves)
    )
    run.hooks_before.append(observer.before)
    run.hooks_after.insert(1, observer.after)
