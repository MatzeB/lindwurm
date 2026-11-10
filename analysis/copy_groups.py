"""Whether the two sides of a register copy could have had one register.

`group_outcomes()` looks at allocated code as a colouring. Every value in a
register is a node. Two values conflict when both are live at once and hold
different contents; a value and its copy hold the same. Values that share
their register form a group: an operand and the result tied to it, and
what an edge passes to a block argument without a copy. A copy between two
registers connects two groups.

With the passes of today kept, the copies are taken by falling weight and
each gets one of `OUTCOMES`:

- `holds another value`: a value of one group is live with other contents
  while one of the other is. The copy stays unless a pass that is free
  today takes a copy in its place.
- `fixed apart`: the groups are bound to different fixed registers, or
  one is bound to a register that is overwritten, or holds another value
  bound to it, while a value of the other lives: a call argument that is
  read again after the call.
- `joinable`: a register the function uses already is free of all other
  values, and not overwritten, wherever a value of either group lives. The
  groups are joined there, for the copies that follow.
- `no free register`: nothing keeps the groups apart, but other values
  would have to move first.
- `extends`: the copy brings the low half of its source and its result is
  read whole, so the instruction clears the upper half and stays in any
  register.

Whether giving up passes of today would pay is a second count,
`GroupOutcomes.anew`: the weight of the copies left when every home is
chosen anew with any number of registers, the passes and copies of today
taken together by falling weight and joined unless their groups conflict
or are bound apart. Below `GroupOutcomes.today`, the copies of today, it
shows a better choice of homes; above, only that taking them by weight is
no good order for the function.

Both are greedy, neither orders the transfers of an edge, and the first
counts no register the function does not use, which would cost a save. The
reasons of analysis/copy_inventory.py look at one value, these at all the
values its register is shared with.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from operator import itemgetter

from ir.ir import Block, BlockEdgeOperand, Operation, OpOperand, Value
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    RegisterClassResult,
    clobbered_register_units,
    operand_constraints,
)
from mir.register import RegisterClass, RegisterUnits
from mir.registers import assigned_register
from regalloc.check import Move
from regalloc.liveness import compute_liveness
from x86.mutate import classify_transfer, operand_bits, value_bits

OUTCOMES = (
    "joinable",
    "no free register",
    "fixed apart",
    "holds another value",
    "extends",
)


@dataclass(slots=True)
class GroupOutcomes:
    # One of `OUTCOMES` per copy.
    copies: dict[Operation, str] = field(default_factory=dict)
    # The weight and number of the copies.
    today: float = 0.0
    today_count: int = 0
    # The same with every home chosen anew.
    anew: float = 0.0
    anew_count: int = 0


@dataclass(slots=True)
class _Values:
    """What holds of the values in registers whatever their groups."""

    units: dict[Value, RegisterUnits] = field(default_factory=dict)
    # The value a chain of copies started from.
    content: dict[Value, Value] = field(default_factory=dict)
    # The values live with other contents while this one is.
    conflicts: dict[Value, set[Value]] = field(default_factory=dict)
    # What operations overwrite while the value is live across them.
    clobbered: dict[Value, RegisterUnits] = field(default_factory=dict)
    # Each register in use, as the units of its widest value.
    homes: list[RegisterUnits] = field(default_factory=list)
    admitted: dict[tuple[RegisterClass, RegisterUnits], bool] = field(
        default_factory=dict
    )


@dataclass(slots=True, eq=False)
class _Group:
    """Values that share a register."""

    home: RegisterUnits
    members: list[Value]
    conflicts: set[Value]
    clobbered: RegisterUnits
    # Whether a member is bound to the home.
    fixed: bool
    classes: list[RegisterClass]


type _Groups = dict[Value, _Group]


def _units(value: Value) -> RegisterUnits:
    register = assigned_register(value)
    return 0 if register is None else register.register_units


def _single_copy(operation: Operation) -> tuple[Value, Value, bool] | None:
    """The source and the result of an operation that copies one register
    to another, and whether the result holds what the source holds as far
    as anything reads it. A narrow copy whose result is read beyond the
    bits it brings is an extension: the instruction clears the rest."""
    transfer = classify_transfer(operation)
    if not isinstance(transfer, Move) or len(transfer.pairs) != 1:
        return None
    ((operand, result),) = transfer.pairs
    source = operation.operands[operand].value
    target = operation.results[result]
    if not _units(source) or not _units(target):
        return None
    bits = transfer.bits
    return source, target, bits is None or _read_within(target, bits)


def _read_within(value: Value, bits: int) -> bool:
    """Whether every reader of `value` reads its low `bits` bits at most."""
    for use in value.uses:
        if isinstance(use, OpOperand):
            read = operand_bits(use.owner, use.number)
        elif isinstance(use, BlockEdgeOperand):
            read = value_bits(use.owner.dest.arguments[use.number])
        else:
            return False
        if read is None or read > bits:
            return False
    return True


def _is_fixed(value: Value) -> bool:
    if not isinstance(value.type, RegisterClassResult):
        return True
    for use in value.uses:
        if isinstance(use, OpOperand) and isinstance(
            operand_constraints(use.owner)[use.number], FixedRegisterOperand
        ):
            return True
    return False


def _add(values: _Values, value: Value, content: Value) -> None:
    units = _units(value)
    if not units:
        return
    values.units[value] = units
    values.content[value] = content
    values.conflicts[value] = set()
    values.clobbered[value] = 0
    for index, home in enumerate(values.homes):
        if home & units:
            values.homes[index] = home | units
            return
    values.homes.append(units)


def _conflict(values: _Values, first: Value, second: Value) -> None:
    if values.content[first] is not values.content[second]:
        values.conflicts[first].add(second)
        values.conflicts[second].add(first)


def _collect(function: MIFunction) -> _Values:
    """The values in registers, their contents, which of them are live at
    once (found at each definition) and what is overwritten under each."""
    values = _Values()
    for block in function.blocks:
        for argument in block.arguments:
            _add(values, argument, argument)
        for operation in block.operations:
            copy = _single_copy(operation)
            for result in operation.results:
                content = result
                if copy is not None and result is copy[1] and copy[2]:
                    # A source not seen yet leaves the copy a content of
                    # its own, which can only add a conflict.
                    content = values.content.get(copy[0], result)
                _add(values, result, content)
    liveness = compute_liveness(set(), function)
    known = values.units
    for block in function.blocks:
        live: dict[Value, None] = {
            value: None for value in liveness[block].live_out if value in known
        }
        for edge in block.outs:
            for operand in edge.operands:
                if operand.value in known and not is_arbitrary(operand.value):
                    live[operand.value] = None
        for operation in reversed(block.operations):
            for result in operation.results:
                live.pop(result, None)
            for result in operation.results:
                if result in known:
                    for other in live:
                        _conflict(values, result, other)
            clobbered = clobbered_register_units(operation)
            if clobbered:
                for other in live:
                    values.clobbered[other] |= clobbered
            for operand in operation.operands:
                value = operand.value
                if value in known and not is_arbitrary(value):
                    live[value] = None
        for argument in block.arguments:
            if argument in known:
                for other in live:
                    if other is not argument:
                        _conflict(values, argument, other)
    return values


def _alone(values: _Values) -> _Groups:
    """Every value in a group of its own."""
    groups: _Groups = {}
    for value, units in values.units.items():
        constraint = value.type
        classes = (
            [constraint.register_class]
            if isinstance(constraint, RegisterClassResult)
            else []
        )
        groups[value] = _Group(
            units,
            [value],
            set(values.conflicts[value]),
            values.clobbered[value],
            _is_fixed(value),
            classes,
        )
    return groups


def _join(groups: _Groups, first: _Group, second: _Group, home: RegisterUnits) -> None:
    if len(first.members) < len(second.members):
        first, second = second, first
    for member in second.members:
        groups[member] = first
    first.members += second.members
    first.conflicts |= second.conflicts
    first.clobbered |= second.clobbered
    first.fixed = first.fixed or second.fixed
    first.classes += [c for c in second.classes if c not in first.classes]
    first.home = home


def _conflicting(groups: _Groups, first: _Group, second: _Group) -> bool:
    smaller, larger = (
        (first, second)
        if len(first.conflicts) < len(second.conflicts)
        else (second, first)
    )
    return any(groups[value] is larger for value in smaller.conflicts)


def _wide(values: _Values, home: RegisterUnits) -> RegisterUnits:
    return next((known for known in values.homes if known & home), home)


def _admits(values: _Values, group: _Group, home: RegisterUnits) -> bool:
    for register_class in group.classes:
        key = register_class, home
        known = values.admitted.get(key)
        if known is None:
            known = any(
                register.register_units & home == register.register_units
                for register in register_class
            )
            values.admitted[key] = known
        if not known:
            return False
    return True


def _tie_operands(function: MIFunction, groups: _Groups) -> None:
    """Join each operand with the result tied to it."""
    for block in function.blocks:
        for operation in block.operations:
            for result in operation.results:
                constraint = result.type
                if (
                    isinstance(constraint, RegisterClassResult)
                    and constraint.tied_to is not None
                ):
                    _share(groups, operation.operands[constraint.tied_to].value, result)


def _share(groups: _Groups, first: Value, second: Value) -> None:
    """Join two values that are in one register."""
    if first not in groups or second not in groups:
        return
    a, b = groups[first], groups[second]
    if a is not b and a.home & b.home:
        _join(groups, a, b, a.home | b.home)


def _passes(
    function: MIFunction, values: _Values, block_weight: dict[Block, float]
) -> list[tuple[float, Value, Value]]:
    """Each edge operand that reaches its block argument in the argument's
    register, with the weight of the edge. Critical edges are split, so one
    end of an edge runs as often as the edge."""
    passes: list[tuple[float, Value, Value]] = []
    units = values.units
    for block in function.blocks:
        for edge in block.ins:
            source = edge.source
            weight = block_weight[source if len(source.outs) == 1 else block]
            for operand in edge.operands:
                value = operand.value
                argument = block.arguments[operand.number]
                if (
                    not is_arbitrary(value)
                    and units.get(value, 0) & units.get(argument, 0)
                    and value is not argument
                ):
                    passes.append((weight, value, argument))
    return passes


def _grant(values: _Values, groups: _Groups, first: Value, second: Value) -> bool:
    """Join the groups of two values if any choice of registers lets them
    share one; return whether it does."""
    a, b = groups[first], groups[second]
    if a is b:
        return True
    if _conflicting(groups, a, b):
        return False
    if a.fixed and b.fixed and not a.home & b.home:
        return False
    home = a.home
    if a.fixed or b.fixed:
        home = _wide(values, a.home if a.fixed else b.home)
        if home & (a.clobbered | b.clobbered):
            return False
        if not _admits(values, a, home) or not _admits(values, b, home):
            return False
        for conflicts in (a.conflicts, b.conflicts):
            for value in conflicts:
                other = groups[value]
                if other.fixed and other.home & home:
                    return False
    _join(groups, a, b, home)
    return True


def _now(values: _Values, groups: _Groups, first: Value, second: Value) -> str:
    """Join the groups of today of two values in a register that is free
    for both, if there is one; return the outcome."""
    a, b = groups[first], groups[second]
    if a is b:
        # An earlier copy brought the two together.
        return "joinable"
    if _conflicting(groups, a, b):
        return "holds another value"
    if a.fixed and b.fixed:
        return "fixed apart"
    # What no other value can make room in, and what one could.
    taken = a.clobbered | b.clobbered
    held: RegisterUnits = 0
    for conflicts in (a.conflicts, b.conflicts):
        for value in conflicts:
            other = groups[value]
            if other.fixed:
                taken |= other.home
            else:
                held |= other.home
    if a.fixed or b.fixed:
        bound = _wide(values, a.home if a.fixed else b.home)
        if bound & taken or not (
            _admits(values, a, bound) and _admits(values, b, bound)
        ):
            return "fixed apart"
        candidates = [bound]
    else:
        candidates = [a.home, b.home, *values.homes]
    for candidate in candidates:
        home = _wide(values, candidate)
        if (
            not home & (taken | held)
            and _admits(values, a, home)
            and _admits(values, b, home)
        ):
            _join(groups, a, b, home)
            return "joinable"
    return "no free register"


def group_outcomes(
    function: MIFunction,
    weights: dict[Operation, float],
    block_weight: dict[Block, float],
) -> GroupOutcomes:
    """For each register copy of allocated `function` in `weights`, whether
    the groups of its two sides could share a register, and what the copies
    weigh today and with every home chosen anew. `block_weight` weighs the
    edges."""
    values = _collect(function)
    result = GroupOutcomes()
    copies: list[tuple[float, int, int, Value, Value, Operation | None]] = []
    for block in function.blocks:
        for operation in block.operations:
            if operation in weights:
                copy = _single_copy(operation)
                assert copy is not None, operation
                weight = weights[operation]
                result.today += weight
                result.today_count += 1
                if copy[2]:
                    copies.append(
                        (-weight, 1, len(copies), copy[0], copy[1], operation)
                    )
                else:
                    result.copies[operation] = "extends"
                    result.anew += weight
                    result.anew_count += 1
    passes = _passes(function, values, block_weight)
    # The registers of today.
    groups = _alone(values)
    _tie_operands(function, groups)
    for _, value, argument in passes:
        _share(groups, value, argument)
    copies.sort(key=itemgetter(0, 2))
    for _, _, _, first, second, operation in copies:
        assert operation is not None
        result.copies[operation] = _now(values, groups, first, second)
    # Any registers: at equal weight a pass that is free today goes first.
    wishes = copies + [
        (-weight, 0, index, value, argument, None)
        for index, (weight, value, argument) in enumerate(passes)
    ]
    wishes.sort(key=itemgetter(0, 1, 2))
    groups = _alone(values)
    _tie_operands(function, groups)
    for weight, _, _, first, second, _ in wishes:
        if not _grant(values, groups, first, second):
            result.anew -= weight
            result.anew_count += 1
    return result
