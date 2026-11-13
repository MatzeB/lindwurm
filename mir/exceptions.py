"""What a function's exception table says (doc/x86_unwind.md, "The LSDA").

Each landing pad block records what the `landingpad` it leads to catches
(`LandingPadActions` in `MIBlockProperties.actions`), and the function its
personality and the type infos its landing pads name, numbered as
`llvm.eh.typeid.for` numbers them (`FunctionExceptions` in
`MIFunction.exceptions`). From these, `action_table()` builds the parts of
the language-specific data area that do not depend on addresses, as LLVM's
`EHStreamer::computeActionsTable()` and `emitTypeInfos()` do: the action
records of each landing pad, the type table and the exception
specifications of filters. The call-site table, which needs the code's
addresses, is the emitter's.

Type infos are named by their symbols; None stands for a catch-all's null.
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass, field
from enum import Enum


class ClauseKind(Enum):
    CATCH = "catch"
    FILTER = "filter"


@dataclass(slots=True, frozen=True)
class LandingPadClause:
    """A `catch` of one type info, or a `filter` of a list of them."""

    kind: ClauseKind
    type_infos: tuple[str | None, ...]


@dataclass(slots=True, frozen=True)
class LandingPadActions:
    """The clauses of a `landingpad`, in its order, and whether it cleans up."""

    cleanup: bool
    clauses: tuple[LandingPadClause, ...]


@dataclass(slots=True)
class FunctionExceptions:
    """The personality, and the type infos by type ID: the one at index i
    has ID i + 1, the selector a landing pad compares with."""

    personality: str
    type_infos: tuple[str | None, ...]


def exception_type_ids(pads: Iterable[LandingPadActions]) -> dict[str | None, int]:
    """The type ID of each type info that `pads` catch or filter, the
    actions of a function's landing pads in the order of its blocks: its
    position, from 1, in their first appearance, each pad's clauses from the
    last, as LLVM's addLandingPadInfo() and MachineFunction::getTypeIDFor()
    number them. `llvm.eh.typeid.for` is that number, and the type table of
    the LSDA follows it. A catch-all clause catches null, which takes a
    number too."""
    ids: dict[str | None, int] = {}
    for actions in pads:
        for clause in reversed(actions.clauses):
            for type_info in clause.type_infos:
                ids.setdefault(type_info, len(ids) + 1)
    return ids


@dataclass(slots=True, frozen=True)
class ActionRecord:
    """An action record: the filter value, a type ID for a catch, a negative
    offset into the exception specifications for a filter, 0 for a cleanup,
    and the self-relative offset of the next record, 0 for none."""

    filter: int
    next: int


@dataclass(slots=True)
class ActionTable:
    records: list[ActionRecord] = field(default_factory=list)
    # Per landing pad, one plus the byte offset of its first record, or 0 for
    # a landing pad that only cleans up.
    first_actions: list[int] = field(default_factory=list)
    # The exception specifications: type ID lists, each ended by 0.
    filters: list[int] = field(default_factory=list)


def _sleb128_size(value: int) -> int:
    size = 1
    while not -64 <= value < 64:
        value >>= 7
        size += 1
    return size


def _uleb128_size(value: int) -> int:
    size = 1
    while value >= 128:
        value >>= 7
        size += 1
    return size


def _type_id(exceptions: FunctionExceptions, type_info: str | None) -> int:
    return exceptions.type_infos.index(type_info) + 1


def _filter_id(filters: list[int], ends: list[int], type_ids: list[int]) -> int:
    """LLVM's MachineFunction::getFilterIDFor(): a filter coinciding with
    the tail of an existing one reuses it."""
    for end in ends:
        if end >= len(type_ids) and filters[end - len(type_ids) : end] == type_ids:
            return -(1 + end - len(type_ids))
    filter_id = -(1 + len(filters))
    filters.extend(type_ids)
    ends.append(len(filters))
    filters.append(0)
    return filter_id


def type_ids(
    exceptions: FunctionExceptions,
    actions: LandingPadActions,
    filters: list[int],
    ends: list[int],
) -> list[int]:
    """The landing pad's type IDs as LLVM's MachineFunction::addLandingPad()
    lists them: 0 for a cleanup that comes with clauses, then the clauses
    from the last, catches by type ID, filters by negative filter ID."""
    result = [0] if actions.cleanup and actions.clauses else []
    for clause in reversed(actions.clauses):
        if clause.kind is ClauseKind.CATCH:
            (type_info,) = clause.type_infos
            result.append(_type_id(exceptions, type_info))
        else:
            ids = [_type_id(exceptions, info) for info in clause.type_infos]
            result.append(_filter_id(filters, ends, ids))
    return result


def _shared(left: list[int], right: list[int]) -> int:
    """How many type IDs two landing pads have in common at the start."""
    count = 0
    for a, b in zip(left, right, strict=False):
        if a != b:
            break
        count += 1
    return count


def action_table(
    exceptions: FunctionExceptions, pads: list[LandingPadActions]
) -> ActionTable:
    """The action records, the first action of each of `pads` and the
    exception specifications, as LLVM's computeActionsTable() builds them.

    Each landing pad's records chain from its last type ID back to its first,
    so landing pads whose type IDs start alike share the tail of the chain:
    LLVM visits them sorted by their type IDs, and each one reuses what it
    has in common with the one before."""
    table = ActionTable()
    ends: list[int] = []
    pad_ids = [type_ids(exceptions, pad, table.filters, ends) for pad in pads]
    offsets: list[int] = []
    offset = -1
    for type_id in table.filters:
        offsets.append(offset)
        offset -= _uleb128_size(type_id)
    # The record before each record in its chain, by index; -1 for none.
    previous_records: list[int] = []
    first_actions = [0] * len(pads)
    size_actions = 0
    first_action = 0
    previous: list[int] | None = None
    for index in sorted(range(len(pads)), key=lambda i: pad_ids[i]):
        ids = pad_ids[index]
        shared = _shared(ids, previous) if previous is not None else 0
        site_size = 0
        if shared < len(ids):
            size_action = 0
            previous_action = -1
            if shared:
                assert previous is not None
                previous_action = len(table.records) - 1
                record = table.records[previous_action]
                size_action = _sleb128_size(record.next) + _sleb128_size(record.filter)
                for _ in range(shared, len(previous)):
                    record = table.records[previous_action]
                    size_action -= _sleb128_size(record.filter)
                    size_action += -record.next
                    previous_action = previous_records[previous_action]
            for type_id in ids[shared:]:
                value = offsets[-1 - type_id] if type_id < 0 else type_id
                value_size = _sleb128_size(value)
                next_action = -(size_action + value_size) if size_action else 0
                size_action = value_size + _sleb128_size(next_action)
                site_size += size_action
                table.records.append(ActionRecord(value, next_action))
                previous_records.append(previous_action)
                previous_action = len(table.records) - 1
            first_action = size_actions + site_size - size_action + 1
        first_actions[index] = first_action
        size_actions += site_size
        previous = ids
    table.first_actions = first_actions
    return table
