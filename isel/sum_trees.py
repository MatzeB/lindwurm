"""Balance chains of floating-point additions and multiplications.

## Interface

`balance_sums(function, latencies, ports, registers)` turns a chain such as
`((s0 + s1) + s2) + s3` into the tree `(s0 + s1) + (s2 + s3)` where its
result is there earlier by the latencies of the CPU. It returns whether it
changed anything. A chain is made of `fadd`s, or of `fmul`s, of one block
and one type (`float`, `double` or vectors of them), each but the last read
by the next one only, and each with `reassoc` and `nsz`. Vectorized loops
leave such chains behind them, one operand per accumulator.

It runs once products are fused into their sums (isel/contraction.py): a
fused operation is one operand of a chain then and is not taken apart.

## The tree

Every operand has a time at which it is ready: zero if it comes from
another block, otherwise the longest way to it through its block. The two
that are ready first are joined, again and again, which gives the earliest
end and puts late operands near the root. Equal ones keep their order.

An operand that a loop carries from the result back to the chain goes to the
root, so that the recurrence goes through one operation of the chain. With
several, the one with the longest way around comes last. The tree replaces
the chain if the longest recurrence gets shorter, even where a single
iteration then takes longer, or if it stays and the result is ready earlier.

## What stays a chain

- One that reads a load of its own block, if nothing else reads that: the
  load is folded into its addition, and a chain needs one register for all
  of them, a tree several and more instructions.
- One that reads the result of a call of its block, which a tree would keep
  in a register across other calls.
- One of more than `_MAX_OPERANDS` operands, for the registers.
- One whose tree would shorten a recurrence that is no longer than the
  cycles the pipes of the CPU take for the additions, multiplications and
  fused operations of its block (`busy_cycles()`, from `ports`, the
  resources of the scheduling model): the loop waits for the pipes then,
  not for the chain, and the tree only needs more registers.
- One whose tree would only end earlier, without a shorter recurrence,
  where `registers` floating-point values or more are alive at once from
  its first operand to its root.

The new operations have the flags that all of the chain share, without
`nnan` and `ninf`, which were stated for sums that are gone.
"""

from __future__ import annotations

import heapq
from collections.abc import Sequence
from dataclasses import dataclass, field

from graph.loops import LoopInfo, compute_loopinfo
from ir.ir import (
    Block,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import invalidate_operation
from isel import matchers as g
from isel.generic_build import build_value
from isel.generic_ext_ops import I_FMA
from isel.generic_ops import BinOpProperties, I_FAdd, I_FMul, I_FSub, I_Load
from isel.recurrences import (
    FloatLatencies,
    WalkLimitError,
    operation_latencies,
    recurrence_cycles,
)
from isel.rewrite_utils import replace_pure
from llvm_ir.instructions import FLAG_NINF, FLAG_NNAN, FLAG_NSZ, FLAG_REASSOC
from llvm_ir.types import VectorType, typ_double, typ_float
from mir.definition_order import sort_into_definition_order
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName
from mir.mistate import type_state

_MAX_OPERANDS = 16
# For additions, multiplications and fused operations, the pipes each holds
# and for how many cycles: FLOAT_PORTS of x86/gen/features.py.
type Ports = tuple[tuple[tuple[int, int], ...], ...]
_NEEDED_FLAGS = FLAG_REASSOC | FLAG_NSZ
_LOAD = 5
# Which of the pipes of a CPU's ports (additions, multiplications, fused
# operations) each operation takes.
_PIPES = {I_FAdd: 0, I_FSub: 0, I_FMul: 1, I_FMA: 2}


def _is_balanceable(operation: Operation) -> bool:
    if (
        operation.name is not I_FAdd and operation.name is not I_FMul
    ) or operation.props(BinOpProperties).flags & _NEEDED_FLAGS != _NEEDED_FLAGS:
        return False
    typ = g.value_type(operation.results[0])
    element = typ.element_type if isinstance(typ, VectorType) else typ
    return element is typ_float or element is typ_double


def _next_link(operation: Operation) -> Operation | None:
    """The operation of the same chain that alone reads `operation`."""
    uses = operation.results[0].uses
    if len(uses) != 1:
        return None
    (use,) = uses
    if not isinstance(use, OpOperand):
        return None
    user = use.owner
    if (
        user.name is operation.name
        and user.block is operation.block
        and _is_balanceable(user)
    ):
        return user
    return None


@dataclass(slots=True)
class _Chain:
    root: Operation
    # The root first, every other one behind its reader.
    links: list[Operation] = field(default_factory=list)
    # From left to right, with the number of links each goes through.
    operands: list[tuple[Value, int]] = field(default_factory=list)


def _collect(root: Operation) -> _Chain:
    chain = _Chain(root, [root])
    pending = [(operand.value, 1) for operand in reversed(root.operands)]
    while pending:
        value, depth = pending.pop()
        link = g.defining_op(value)
        # What reads `value` is in the chain, so its only reader is.
        if link is not None and _is_balanceable(link) and _next_link(link) is not None:
            chain.links.append(link)
            pending.extend(
                (operand.value, depth + 1) for operand in reversed(link.operands)
            )
            continue
        chain.operands.append((value, depth))
    return chain


@dataclass(slots=True)
class _Balancer:
    function: MIFunction
    latencies: FloatLatencies
    ports: Ports
    registers: int
    loops: LoopInfo[Block] | None = None
    # When each value of the current block is ready.
    ready: dict[Value, int] = field(default_factory=dict)

    def ready_at(self, value: Value, block: Block) -> int:
        cycles = operation_latencies(self.latencies)
        pending = [value]
        while pending:
            current = pending[-1]
            owner = current.owner
            if current in self.ready:
                pending.pop()
                continue
            if not isinstance(owner, Operation) or owner.block is not block:
                self.ready[current] = 0
                continue
            inputs = [
                operand.value
                for operand in owner.operands
                if operand.value.type is not type_state
            ]
            missing = [i for i in inputs if i not in self.ready]
            if missing:
                pending.extend(missing)
                continue
            own = (
                0
                if not inputs
                else _LOAD
                if owner.name is I_Load
                else cycles.get(owner.name, 1)
            )
            self.ready[current] = own + max((self.ready[i] for i in inputs), default=0)
        return self.ready[value]

    def carried(self, chain: _Chain) -> dict[int, int]:
        """The operands, by position, that a loop carries from the result,
        with the cycles of the way."""
        if self.loops is None:
            self.loops = compute_loopinfo(
                self.function.entry(), predecessor_blocks, successor_blocks
            )
        found: dict[int, int] = {}
        for n, (value, _) in enumerate(chain.operands):
            cycles = recurrence_cycles(self.loops, chain.root, value, self.latencies)
            if cycles is not None:
                found[n] = cycles
        return found

    def balance(self, chain: _Chain) -> bool:
        root = chain.root
        if not 2 < len(chain.operands) <= _MAX_OPERANDS or any(
            _stays_at_its_reader(value, root.block) for value, _ in chain.operands
        ):
            return False
        step = self.latencies.add if root.name is I_FAdd else self.latencies.multiply
        try:
            carried = self.carried(chain)
        except WalkLimitError:
            return False
        # Operands and joins of them, by the time they are ready.
        times = [self.ready_at(value, root.block) for value, _ in chain.operands]
        heap = [(times[n], n) for n in range(len(times)) if n not in carried]
        heapq.heapify(heap)
        joins: list[tuple[int, int]] = []
        while len(heap) > 1:
            _, first = heapq.heappop(heap)
            time, second = heapq.heappop(heap)
            joins.append((first, second))
            heapq.heappush(heap, (time + step, len(times) + len(joins) - 1))
        order = sorted(carried, key=lambda n: (carried[n], n))
        end, top = heap[0] if heap else (times[order[0]], order.pop(0))
        # With every operand carried, the first join is of two of them.
        recurrence = 0
        if not heap and carried:
            first = top
            recurrence = carried[first] + step * max(len(order), 1)
        for n in order:
            joins.append((top, n))
            top = len(times) + len(joins) - 1
            end = max(end, times[n]) + step
        for position, n in enumerate(order):
            recurrence = max(recurrence, carried[n] + step * (len(order) - position))
        old_recurrence = max(
            (carried[n] + step * chain.operands[n][1] for n in carried), default=0
        )
        old_end = self.ready_at(root.results[0], root.block)
        if (recurrence, end) >= (old_recurrence, old_end):
            return False
        if recurrence < old_recurrence:
            if self._busy_cycles(root.block) >= old_recurrence:
                return False
        elif self._pressure(chain) >= self.registers:
            return False
        self._rebuild(chain, joins)
        return True

    def _busy_cycles(self, block: Block) -> int:
        """The cycles that the pipes take for the sums and products of
        `block`, however short its recurrences are."""
        counts = [0] * 3
        for operation in block.operations:
            kind = _PIPES.get(operation.name)
            if kind is not None:
                counts[kind] += 1
        return busy_cycles(self.ports, counts)

    def _pressure(self, chain: _Chain) -> int:
        """The most floating-point values alive at once from the first
        operand of `chain` on to its root, in definition order."""
        block = chain.root.block
        position = {operation: n for n, operation in enumerate(block.operations)}
        last = position[chain.root]
        first = min(
            (
                position[value.owner]
                for value, _ in chain.operands
                if isinstance(value.owner, Operation) and value.owner.block is block
            ),
            default=0,
        )
        change = [0] * (len(position) + 2)
        values = dict.fromkeys(
            value
            for operation in block.operations
            for value in (
                *(operand.value for operand in operation.operands),
                *operation.results,
            )
            if _is_float(value)
        )
        for value in values:
            owner = value.owner
            start = (
                position[owner]
                if isinstance(owner, Operation) and owner.block is block
                else 0
            )
            end = start
            for use in value.uses:
                if isinstance(use, OpOperand) and use.owner.block is block:
                    end = max(end, position[use.owner])
                else:
                    end = len(position)
            change[start] += 1
            change[end] -= 1
        alive = most = 0
        for n in range(last + 1):
            alive += change[n]
            if n >= first:
                most = max(most, alive)
        return most

    def _rebuild(self, chain: _Chain, joins: Sequence[tuple[int, int]]) -> None:
        root = chain.root
        assert isinstance(root.name, MIOperationName)
        flags = ~(FLAG_NNAN | FLAG_NINF)
        for link in chain.links:
            flags &= link.props(BinOpProperties).flags
        values = [value for value, _ in chain.operands]
        for left, right in joins:
            # The operand further left stays left.
            values.append(
                build_value(
                    root.block,
                    root.name,
                    g.value_type(root.results[0]),
                    (values[left], values[right]),
                    BinOpProperties(flags=flags),
                )
            )
        replace_pure(root, values[-1])
        for link in chain.links[1:]:
            if not link.results[0].uses:
                invalidate_operation(link)
        self.ready.clear()


def _is_float(value: Value) -> bool:
    if value.type is type_state:
        return False
    typ = g.value_type(value)
    element = typ.element_type if isinstance(typ, VectorType) else typ
    return element is typ_float or element is typ_double


def _stays_at_its_reader(value: Value, block: Block) -> bool:
    """Whether `value` is a load that its reader may fold, or the result of
    another operation of `block` with side effects, such as a call."""
    owner = g.defining_op(value)
    if owner is None or owner.block is not block:
        return False
    if owner.name is I_Load:
        return len(value.uses) == 1
    return any(operand.value.type is type_state for operand in owner.operands)


def busy_cycles(ports: Ports, counts: Sequence[int]) -> int:
    """The fewest cycles in which the pipes of `ports` run `counts[k]`
    operations of each kind `k`: the most that any set of pipes has to do
    for the operations that can use only them, by its number of pipes."""
    if not ports:
        return 0
    work: dict[int, int] = {}
    for uses, count in zip(ports, counts, strict=True):
        if count:
            for mask, cycles in uses:
                work[mask] = work.get(mask, 0) + count * cycles
    masks = list(work)
    unions = {0}
    for mask in masks:
        unions |= {union | mask for union in unions}
    most = 0
    for union in unions:
        if union:
            total = sum(work[mask] for mask in masks if mask & ~union == 0)
            most = max(most, -(-total // union.bit_count()))
    return most


def balance_sums(
    function: MIFunction,
    latencies: FloatLatencies,
    ports: Ports,
    registers: int,
) -> bool:
    if not any(
        _is_balanceable(operation)
        for block in function.blocks
        for operation in block.operations
    ):
        return False
    sort_into_definition_order(function.blocks)
    balancer = _Balancer(function, latencies, ports, registers)
    changed = False
    for block in function.blocks:
        roots = [
            operation
            for operation in block.operations
            if _is_balanceable(operation) and _next_link(operation) is None
        ]
        balancer.ready.clear()
        for root in roots:
            changed |= balancer.balance(_collect(root))
    return changed
