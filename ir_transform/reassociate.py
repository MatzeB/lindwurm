"""Reassociate scheduled sums for the critical path, as LLVM's MachineCombiner
does for associative operations.

`reassociate_scheduled(function, target)` rewrites `t = a op b; s = t op c`
into `t = a op c; s = t op b` where `b` is ready later than `a` and `c` and
the change shortens the chain to `s`: the inner operation then runs while
`b` is still being computed, and `b` waits for one operation instead of
two. BLAKE2b's `a = a + b + m` is the case, with `b` from the previous
step's rotation and `a` and the message word `m` long ready:

    %t = LEA64r [(#0,#1)] %a, %b          %t = LEA64r [(#0,#1)] %a, %m
    %s = LEA64r [(#0,#1)] %t, %m    ->    %s = LEA64r [(#0,#1)] %t, %b

It runs on the blocks of loops, where a cycle on a chain repeats, in scheduled
machine MIR before register allocation, and only swaps
two operands, so the schedule, the instructions and the register pressure
stay as they are: `c`'s read moves up to the inner operation and `b`'s down
to the outer one. Reassociating before scheduling would hand the scheduler
other trees, and its register-need order turns them into another schedule
with other spills.

Depth is the longest path from the block's inputs (block arguments and
values of other blocks, depth 0) through register operands, each operation
adding the latency `target.latency` gives; state operands order memory and
add nothing. Operations are visited in schedule order, so a late value moves
outwards along a chain one step per operation.

`target.family(operation)` names the associative and commutative kind of an
operation, with the indices of its two operands, or None: operations of one
family compute the same function of their operand pair, as an x86 LEA of
base plus index and an ADD do. Conditions: the inner operation is in the
outer one's block, of the same family, and read by nothing else; neither
operation's other results (flags) are read; the swapped operands are not
tied and take the same register class; the two operations can read as many
loads from memory as before (`target.folded_load`), one each; and `b` lives
across nothing new: the two are adjacent, `b` lives on anyway, or `c` stops
living at the inner operation in exchange. Where the schedule computes `c`
between the two, the inner operation moves down to the outer one if it
writes nothing but its result: its inputs are ready earlier, only the outer
operation reads it, and it can land inside no other value's flags.

With `lengthen` (`--reassociate-lengthen`, on by default) a block outside
an accumulator chain takes the swaps that keep a register busy longer as
well, where its peak pressure afterwards stays within the bank, or does not
rise where it exceeded it already; else the block is reassociated without
them. CPython's `k_mul` is the case: `carry = (carry + z[i]) + a[i] * f`,
the product computed between the two sums, so that adding the carry last
keeps `z[i]` and the carry live across the multiply, and takes one sum off
the carry's chain per digit, as LLVM's MachineCombiner does.
"""

from __future__ import annotations

from collections.abc import Callable, Hashable
from dataclasses import dataclass

from analysis.register_pressure import PressureBank, block_pressure
from graph.loops import compute_loopinfo
from ir.ir import (
    Block,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from mir import analyses
from mir.mifunction import SCHEDULED, MIFunction
from mir.mioperation import MI_CLOBBERS, RegisterClassOperand, operand_constraints
from mir.mistate import StateType
from passes.analysis import AnalysisManager
from passes.run import managed_pass
from regalloc.liveness import LivenessInfo, compute_liveness

Family = tuple[Hashable, int, int]


@dataclass(frozen=True, slots=True)
class ReassociationTarget:
    """What reassociation needs of a target."""

    family: Callable[[Operation], Family | None]
    latency: Callable[[Operation], int]
    # Whether the one reader of a value may read it from memory instead, a
    # load that selection left for allocation to fold. An operation reads at
    # most one operand of its pair from memory.
    folded_load: Callable[[Value], bool]
    banks: Callable[[MIFunction], tuple[PressureBank, ...]]


@managed_pass
def reassociate_scheduled(
    function: MIFunction,
    target: ReassociationTarget,
    enabled: bool = True,
    lengthen: bool = False,
    *,
    am: AnalysisManager[MIFunction] | None = None,
) -> bool:
    """Reassociate the sums of every block (see the module docstring);
    return whether any changed. With `lengthen`, a block may also take
    swaps that keep a register busy longer where its pressure still fits
    the registers afterwards."""
    analyses.preserve_flow(am)
    if not enabled:
        return False
    assert function.has_property(SCHEDULED)
    info = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    changed = False
    liveness: LivenessInfo | None = None
    banks: tuple[PressureBank, ...] | None = None
    for block in function.blocks:
        loop = info.node2loop.get(block)
        if loop is None or loop.depth == 0:
            continue
        chain = _carried_chain(block, target)
        if not chain and lengthen:
            if liveness is None:
                liveness = compute_liveness(set(), function)
            if banks is None:
                banks = target.banks(function)
            live_out = liveness[block].live_out
            before = block_pressure(block, banks, live_out)
            original_order = list(block.operations)
            original_values = _operand_values(original_order, target)
            if not _reassociate_block(block, target, chain, lengthen=True):
                continue
            # Busy registers may rise to the bank's size, or not at all in a
            # block whose pressure exceeds it already.
            peaks = block_pressure(block, banks, live_out)
            if all(
                peaks[bank.name].count
                <= max(len(bank.registers), before[bank.name].count)
                for bank in banks
            ):
                changed = True
                continue
            _restore(block, original_order, original_values)
        if not chain:
            changed |= _reassociate_block(block, target, chain)
            continue
        # Try the recurrence-biased schedule as a block. All operands stay
        # in the same block, so its change in order preserves edge liveness.
        original_order = list(block.operations)
        original_values = _operand_values(original_order, target)
        length = len(chain)
        trial_changed = _reassociate_block(block, target, chain)
        if len(chain) == length:
            changed |= trial_changed
            continue
        if liveness is None:
            liveness = compute_liveness(set(), function)
        if banks is None:
            banks = target.banks(function)
        live_out = liveness[block].live_out
        peaks = block_pressure(block, banks, live_out)
        if all(peaks[bank.name].count <= len(bank.registers) for bank in banks):
            changed = True
            continue
        new_order = list(block.operations)
        new_values = [(operand, operand.value) for operand, _ in original_values]
        _restore(block, original_order, original_values)
        before = block_pressure(block, banks, live_out)
        # Moving a sum to its late input keeps its two inputs live briefly
        # in place of its single result. Bound that increase even when the
        # block already exceeds the bank's estimated capacity.
        if all(
            peaks[bank.name].count
            <= max(len(bank.registers), before[bank.name].count + 1)
            for bank in banks
        ):
            _restore(block, new_order, new_values)
            changed = True
            continue
        changed |= _reassociate_block(block, target, {})
    return changed


def _operand_values(
    operations: list[Operation], target: ReassociationTarget
) -> list[tuple[OpOperand, Value]]:
    """The operands of the associative operations of `operations` with their
    values, which reassociation may swap."""
    return [
        (operand, operand.value)
        for operation in operations
        if target.family(operation) is not None
        for operand in operation.operands
    ]


def _restore(
    block: Block,
    order: list[Operation],
    values: list[tuple[OpOperand, Value]],
) -> None:
    """Put `block` back into `order` with the operand `values`."""
    block.operations[:] = order
    for operand, value in values:
        if operand.value is not value:
            operand.set(value)


def _carried_chain(block: Block, target: ReassociationTarget) -> dict[Value, Value]:
    """The carried operand for each two-operation accumulator update.

    Follow a direct backedge or a single-entry latch. Only associative
    operations of the same family may link the loop argument to its update.
    Track all local data dependencies to reject a pair whose other operand
    depends on that argument as well.
    """
    updates: list[tuple[Value, ...]] = []
    for edge in block.outs:
        latch = edge.dest
        if latch is block:
            updates.append(tuple(operand.value for operand in edge.operands))
        elif len(latch.ins) == len(latch.outs) == 1 and latch.outs[0].dest is block:
            updates.append(
                tuple(
                    edge.operands[operand.value.number].value
                    if operand.value.owner is latch
                    else operand.value
                    for operand in latch.outs[0].operands
                )
            )
    if len(updates) != 1:
        return {}
    roots = [
        (argument, result, family[0])
        for argument, result in zip(block.arguments, updates[0], strict=True)
        if isinstance(result.owner, Operation)
        and result.owner.block is block
        and result is result.owner.results[0]
        and (family := target.family(result.owner)) is not None
    ]
    if not roots:
        return {}
    dependencies = {root: 1 << i for i, (root, _, _) in enumerate(roots)}
    for operation in block.operations:
        bits = 0
        for operand in operation.operands:
            if not isinstance(operand.value.type, StateType):
                bits |= dependencies.get(operand.value, 0)
        if bits:
            for result in operation.results:
                if not isinstance(result.type, StateType):
                    dependencies[result] = bits
    chain: dict[Value, Value] = {}
    for root, update, kind in roots:
        bit = dependencies[root]
        path: dict[Value, Value] = {}
        value = update
        while value is not root and dependencies.get(value) == bit:
            operation = value.owner
            if not isinstance(operation, Operation) or operation.block is not block:
                break
            family = target.family(operation)
            if family is None or family[0] != kind or value is not operation.results[0]:
                break
            _, i, j = family
            first, second = operation.operands[i].value, operation.operands[j].value
            first_dep = bool(dependencies.get(first, 0) & bit)
            second_dep = bool(dependencies.get(second, 0) & bit)
            if first_dep == second_dep:
                break
            carried = first if first_dep else second
            path[value] = carried
            value = carried
        if value is root:
            for result, intermediate in path.items():
                carried = path.get(intermediate)
                if carried is None:
                    continue
                # Each interior sum already has one reader on the path.
                # Another use observes a partial accumulator. Rebalance
                # one two-operation update, leaving unobserved runs of
                # many sums in their established accumulator register.
                begins_update = carried is root or len(carried.uses) > 1
                ends_update = result is update or len(result.uses) > 1
                if begins_update and ends_update:
                    chain[result] = carried
    return chain


def _reassociate_block(
    block: Block,
    target: ReassociationTarget,
    chain: dict[Value, Value],
    lengthen: bool = False,
) -> bool:
    position = {operation: index for index, operation in enumerate(block.operations)}
    depth: dict[Value, int] = {}
    changed = False
    for operation in list(block.operations):
        family = target.family(operation)
        if family is not None and _reassociate(
            operation, family, block, position, depth, target, chain, lengthen
        ):
            changed = True
        ready = max(
            (
                depth.get(operand.value, 0)
                for operand in operation.operands
                if not isinstance(operand.value.type, StateType)
            ),
            default=0,
        )
        own = ready + target.latency(operation)
        for result in operation.results:
            depth[result] = own
    return changed


def _reassociate(
    outer: Operation,
    family: Family,
    block: Block,
    position: dict[Operation, int],
    depth: dict[Value, int],
    target: ReassociationTarget,
    chain: dict[Value, Value],
    lengthen: bool = False,
) -> bool:
    """Swap an operand of `outer` with one of the operation computing its
    other operand where that shortens the chain to `outer`'s result; with
    `lengthen` also where a register is then busy longer."""
    if not _only_first_result_read(outer):
        return False
    kind, first, second = family
    step = target.latency(outer)
    best: tuple[tuple[bool, int], Operation, int, int] | None = None
    for inside, outside in ((first, second), (second, first)):
        inner = _inner(outer, inside, kind, block, position, target)
        if inner is None or not _replaceable(outer, outside):
            continue
        inner_family = target.family(inner)
        assert inner_family is not None
        _, x, y = inner_family
        c = outer.operands[outside].value
        dx, dy, dc = (
            depth.get(value, 0)
            for value in (inner.operands[x].value, inner.operands[y].value, c)
        )
        carried = chain.get(outer.results[0])
        if carried is inner.operands[x].value:
            late, early = x, y
        elif carried is inner.operands[y].value or dy >= dx:
            late, early = y, x
        else:
            late, early = x, y
        late_value = inner.operands[late].value
        early_value = inner.operands[early].value
        recurrence = late_value is carried
        move = not _defined_before(c, inner, block, position)
        if (
            not _replaceable(inner, late)
            or not _same_slots(inner, late, outer, outside)
            or (move and not _movable(inner))
        ):
            continue
        before = max(max(dx, dy) + step, dc) + step
        after = (
            max(
                max(depth.get(early_value, 0), dc) + step,
                depth.get(late_value, 0),
            )
            + step
        )
        if _memory_reads(target, early_value, c, late_value) < _memory_reads(
            target, inner.operands[x].value, inner.operands[y].value, c
        ):
            continue
        if recurrence:
            # Pure address sums can move down to a late operand, within a
            # bank-checked block. Avoid extending the accumulator across a
            # clobber (which may require extra saves even below peak demand).
            if any(
                operation.has_trait(MI_CLOBBERS)
                for operation in block.operations[position[inner] + 1 : position[outer]]
            ):
                continue
        elif after >= before or (
            not lengthen and _lengthens(inner, outer, late_value, c, block, position)
        ):
            continue
        score = (not recurrence, after)
        if best is None or score < best[0]:
            best = (score, inner, late, outside)
    if best is None:
        return False
    (ordinary, _), inner, late, outside = best
    c = outer.operands[outside].value
    if not _defined_before(c, inner, block, position):
        # The schedule computes c between the two: the inner operation,
        # which only the outer one reads, follows it to the outer one.
        operations = block.operations
        start, end = position[inner], position[outer]
        operations.pop(start)
        operations.insert(end - 1, inner)
        for index in range(start, end):
            position[operations[index]] = index
    late_value = inner.operands[late].value
    inner.operands[late].set(c)
    outer.operands[outside].set(late_value)
    if not ordinary:
        # Prefer the previous accumulator as the destination where the
        # target can use either operand in place.
        if (
            outside == second
            and _replaceable(outer, first)
            and _same_slots(outer, first, outer, second)
        ):
            value = outer.operands[first].value
            outer.operands[first].set(late_value)
            outer.operands[second].set(value)
        del chain[outer.results[0]]
    inner_family = target.family(inner)
    assert inner_family is not None
    _, x, y = inner_family
    own = max(
        depth.get(inner.operands[x].value, 0), depth.get(inner.operands[y].value, 0)
    ) + target.latency(inner)
    for result in inner.results:
        depth[result] = own
    return True


def _inner(
    outer: Operation,
    index: int,
    kind: Hashable,
    block: Block,
    position: dict[Operation, int],
    target: ReassociationTarget,
) -> Operation | None:
    """The operation of the same family that only `outer` reads, at operand
    `index`."""
    value = outer.operands[index].value
    inner = value.owner
    if (
        not isinstance(inner, Operation)
        or inner.block is not block
        or value is not inner.results[0]
        or len(value.uses) != 1
        or not _only_first_result_read(inner)
        or position[inner] > position[outer]
    ):
        return None
    family = target.family(inner)
    if family is None or family[0] != kind:
        return None
    return inner


def _lengthens(
    inner: Operation,
    outer: Operation,
    late: Value,
    c: Value,
    block: Block,
    position: dict[Operation, int],
) -> bool:
    """Whether the swap keeps a register busy longer: `late`, read at the
    outer operation instead of the inner one, lives across what the schedule
    puts between them, unless it lives on anyway, or `c`, read at the inner
    operation instead, stops living there. Where the inner operation moves
    down, its other input takes over the lifetime of its result."""
    if position[outer] - position[inner] <= 1 or _lives_past(
        late, outer, block, position
    ):
        return False
    if not _defined_before(c, inner, block, position):
        return True
    return _lives_past(c, outer, block, position) or any(
        isinstance(use, OpOperand)
        and use.owner is not outer
        and position[use.owner] > position[inner]
        for use in c.uses
    )


def _lives_past(
    value: Value, operation: Operation, block: Block, position: dict[Operation, int]
) -> bool:
    """Whether `value` lives on after `operation`: something after it or
    outside its block reads it, or another block defines it, which in a
    loop keeps it for every iteration."""
    owner = value.owner
    if (owner.block if isinstance(owner, Operation) else owner) is not block:
        return True
    return any(
        not isinstance(use, OpOperand)
        or use.owner.block is not block
        or position[use.owner] > position[operation]
        for use in value.uses
    )


def _memory_reads(
    target: ReassociationTarget, first: Value, second: Value, outside: Value
) -> int:
    """The loads that `inner = first op second; outer = inner op outside`
    can read from memory, one per operation."""
    return min(1, target.folded_load(first) + target.folded_load(second)) + int(
        target.folded_load(outside)
    )


def _movable(operation: Operation) -> bool:
    """Whether `operation` may move down to its reader: it writes nothing
    but its one result, no flags another value might hold in between."""
    return len(operation.results) == 1 and not operation.has_trait(MI_CLOBBERS)


def _only_first_result_read(operation: Operation) -> bool:
    return bool(operation.results) and not any(
        result.uses for result in operation.results[1:]
    )


def _replaceable(operation: Operation, index: int) -> bool:
    constraint = operand_constraints(operation)[index]
    return isinstance(constraint, RegisterClassOperand) and constraint.tied_to is None


def _same_slots(inner: Operation, late: int, outer: Operation, outside: int) -> bool:
    """Whether the two operands take values of the same register class, so
    that their values can trade places."""
    one = operand_constraints(inner)[late]
    other = operand_constraints(outer)[outside]
    assert isinstance(one, RegisterClassOperand)
    assert isinstance(other, RegisterClassOperand)
    return (
        one.register_class is other.register_class
        and one.subregister_index is other.subregister_index
        and one.outer_class is other.outer_class
    )


def _defined_before(
    value: Value, operation: Operation, block: Block, position: dict[Operation, int]
) -> bool:
    owner = value.owner
    if not isinstance(owner, Operation) or owner.block is not block:
        return True
    return position[owner] < position[operation]
