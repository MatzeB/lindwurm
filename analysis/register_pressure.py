"""Register demand of scheduled SSA MIR, grouped by target-defined banks.

Compute before allocation; fixed constraints apply at instruction endpoints,
not throughout an SSA value's lifetime. The analysis does not mutate MIR.
Results snapshot block/function maxima and an instruction attaining each peak.
See doc/register_pressure.md for the counting model and its limits.
"""

from __future__ import annotations

from collections.abc import Collection, Iterable, Iterator, Sequence
from dataclasses import dataclass, field
from typing import TextIO, cast

from ir.ir import Block, Operation, Type, Value
from mir.arbitrary import is_arbitrary
from mir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction, get_value_name
from mir.mioperation import (
    MI_CLOBBERS,
    ClobberProperties,
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterClassOperand,
    RegisterClassResult,
    operand_constraints,
)
from mir.registers import Register, RegisterUnits
from mir.traits import UNSCHEDULED
from regalloc.liveness import LivenessInfo, LiveValues, compute_liveness


@dataclass(slots=True, frozen=True)
class PressureBank:
    """Disjoint whole registers; aliases map to the same bank position."""

    name: str
    registers: tuple[Register, ...]
    _masks: dict[int, int] = field(
        init=False, default_factory=dict, compare=False, hash=False, repr=False
    )

    def mask(self, units: RegisterUnits) -> int:
        cached = self._masks.get(units)
        if cached is not None:
            return cached
        result = sum(
            1 << i
            for i, register in enumerate(self.registers)
            if register.register_units & units
        )
        self._masks[units] = result
        return result

    def domain(self, constraint: Type | None) -> int:
        match constraint:
            case FixedRegisterResult(register=register):
                return self.mask(register.register_units)
            case FixedRegisterOperand(expected_register=register):
                return self.mask(register.register_units)
            case (
                RegisterClassResult(register_class=cls)
                | RegisterClassOperand(register_class=cls)
            ):
                return self.mask(cls.register_units)
        return 0


@dataclass(slots=True, frozen=True)
class PressurePeak:
    count: int = 0
    # None denotes the block-exit boundary (including an empty block).
    operation: Operation | None = field(default=None, repr=False)
    operation_index: int | None = None


@dataclass(slots=True)
class RegisterPressure:
    banks: tuple[PressureBank, ...]
    blocks: dict[Block, dict[str, PressurePeak]] = field(repr=False)
    maximum: dict[str, int]

    def refresh(
        self, changed: set[Block], before: LivenessInfo, after: LivenessInfo
    ) -> None:
        """Recount edited blocks and those whose outgoing live values changed.

        The CFG, banks and types of existing values must be unchanged.
        The backwards walk sees only the instructions and live-out membership.
        """
        for block in self.blocks:
            live_out = after[block].live_out
            if block in changed or live_out.keys() != before[block].live_out.keys():
                self.blocks[block] = block_pressure(block, self.banks, live_out)
        for name in self.maximum:
            self.maximum[name] = max(
                (peaks[name].count for peaks in self.blocks.values()), default=0
            )


@dataclass(slots=True)
class _Read:
    value: Value = field(repr=False)
    domain: int
    tied_to: int | None


def _match_count(reads: Sequence[int], writes: Sequence[int]) -> int:
    """Maximum compatible read/write pairs, using augmenting paths."""
    if not reads or not writes:
        return 0
    owners: dict[int, int] = {}

    def augment(read: int, seen: set[int]) -> bool:
        for write, domain in enumerate(writes):
            if write in seen or not reads[read] & domain:
                continue
            seen.add(write)
            if write not in owners or augment(owners[write], seen):
                owners[write] = read
                return True
        return False

    return sum(augment(read, set()) for read in range(len(reads)))


def instruction_pressure(
    bank: PressureBank, operation: Operation, live_after: Iterable[Value]
) -> int:
    """Demand at one instruction, including its footprint and crossing values."""
    through = {
        value
        for value in live_after
        if value not in operation.results and bank.domain(value.type)
    }
    return _pressure(bank, operation, through)


def _pressure(bank: PressureBank, operation: Operation, through: set[Value]) -> int:
    """Charge the instruction footprint against the bank's crossing values."""
    writes = {
        i: domain
        for i, result in enumerate(operation.results)
        if (domain := bank.domain(result.type)) and not is_arbitrary(result)
    }
    clobbers = (
        bank.mask(cast(ClobberProperties, operation.properties).clobbers)
        if operation.has_trait(MI_CLOBBERS)
        else 0
    )
    destroyed = clobbers
    for domain in writes.values():
        if domain.bit_count() == 1:
            destroyed |= domain

    reads: list[_Read] = []
    for operand, constraint in zip(
        operation.operands, operand_constraints(operation), strict=True
    ):
        value = operand.value
        if is_arbitrary(value):
            continue
        domain = bank.domain(constraint)
        if not domain:
            continue
        tied = (
            constraint.tied_to if isinstance(constraint, RegisterClassOperand) else None
        )
        if tied is not None:
            domain &= writes[tied]
            assert domain, "incompatible tied register constraints"
        # A crossing value already pays for its read, unless that read must
        # use a location destroyed by the instruction. Then retain the value
        # elsewhere and count a transient copy as well.
        if value in through and tied is None and domain & ~destroyed:
            continue
        for read in reads:
            if (
                read.value is value
                and read.domain & domain
                and (read.tied_to is None or tied is None or read.tied_to == tied)
            ):
                read.domain &= domain
                if tied is not None:
                    read.tied_to = tied
                break
        else:
            reads.append(_Read(value, domain, tied))
    if not reads and not writes and not clobbers:
        return len(through)

    # Ties force a particular reuse; they cannot be consumed by the general
    # matching below. The resulting write still occupies one register.
    tied_writes: list[int] = []
    untied_reads: list[int] = []
    for read in reads:
        if read.tied_to is None:
            untied_reads.append(read.domain)
        else:
            tied_writes.append(writes.pop(read.tied_to) & read.domain)

    # Clobbers and outputs are one write footprint. Fixed return registers
    # commonly occur in both. Flexible outputs can occupy clobbered registers
    # too: the mask forbids crossing values, not this instruction's results.
    clobber_writes = [1 << i for i in range(len(bank.registers)) if clobbers >> i & 1]
    result_writes = [*tied_writes, *writes.values()]
    write_count = (
        len(result_writes)
        + len(clobber_writes)
        - _match_count(result_writes, clobber_writes)
    )
    # For input/output reuse, retain only clobbers not already represented by
    # a fixed result. Flexible-result/clobber overlap is handled separately
    # by the write-side lower bound, avoiding an arbitrary physical choice.
    fixed_results = 0
    for domain in result_writes:
        if domain.bit_count() == 1:
            fixed_results |= domain
    reuse_writes = [*writes.values()] + [
        domain for domain in clobber_writes if not domain & fixed_results
    ]
    footprint = (
        len(tied_writes)
        + len(untied_reads)
        + len(reuse_writes)
        - _match_count(untied_reads, reuse_writes)
    )
    # Flexible outputs overlapping clobbers can make the pairwise footprint
    # too large; each such overlap can eliminate one additional write slot.
    flexible_overlap = (
        len(result_writes)
        + len(clobber_writes)
        - sum(bool(domain & fixed_results) for domain in clobber_writes)
        - write_count
    )
    return len(through) + max(len(reads), write_count, footprint - flexible_overlap)


def compute_register_pressure(
    function: MIFunction,
    banks: Sequence[PressureBank],
    only: Collection[Block] | None = None,
    *,
    liveness: LivenessInfo | None = None,
) -> RegisterPressure:
    """Snapshot per-bank maxima in each block and across the whole function.

    Includes all stored blocks, even unreachable blocks and closed loops,
    or with `only` just those blocks, and the maxima over them.
    A caller may supply current liveness excluding only registers outside
    the pressure banks. Requires scheduled, unallocated SSA MIR.
    Counts may exceed bank capacity.
    """
    if not function.has_property(SCHEDULED) or function.has_property(
        REGISTERS_ASSIGNED
    ):
        raise ValueError("register pressure requires scheduled MIR before allocation")
    if len({bank.name for bank in banks}) != len(banks):
        raise ValueError("pressure bank names must be unique")
    occupied = 0
    for bank in banks:
        for register in bank.registers:
            if occupied & register.register_units:
                raise ValueError("pressure banks must contain disjoint whole registers")
            occupied |= register.register_units

    if liveness is None:
        liveness = compute_liveness(set(), function)
    blocks: dict[Block, dict[str, PressurePeak]] = {}
    maximum = dict.fromkeys((bank.name for bank in banks), 0)
    for block in function.blocks:
        if only is not None and block not in only:
            continue
        peaks = block_pressure(block, banks, liveness[block].live_out)
        blocks[block] = peaks
        for name, peak in peaks.items():
            maximum[name] = max(maximum[name], peak.count)
    return RegisterPressure(tuple(banks), blocks, maximum)


def block_pressure(
    block: Block, banks: Sequence[PressureBank], live_out: LiveValues
) -> dict[str, PressurePeak]:
    """Demand of a scheduled block with a known set of live-out values."""
    steps = pressure_steps(block, banks, live_out)
    _, exit_counts = next(steps)
    peaks = {
        bank.name: PressurePeak(count)
        for bank, count in zip(banks, exit_counts, strict=True)
    }
    for index, counts in steps:
        for bank, count in zip(banks, counts, strict=True):
            if count >= peaks[bank.name].count:
                peaks[bank.name] = PressurePeak(count, block.operations[index], index)
    return peaks


def pressure_steps(
    block: Block, banks: Sequence[PressureBank], live_out: LiveValues
) -> Iterator[tuple[int, list[int]]]:
    """Yield the exit boundary, then scheduled instructions in reverse order.

    Each bank's live set supplies both the count and the membership test
    for crossing reads. Remove results before measuring, then add inputs.
    Unscheduled operations still change liveness.
    """
    live = [(bank, {v for v in live_out if bank.domain(v.type)}) for bank in banks]
    yield len(block.operations), [len(values) for _, values in live]
    for index in range(len(block.operations) - 1, -1, -1):
        operation = block.operations[index]
        for _, values in live:
            values.difference_update(operation.results)
        if not operation.has_trait(UNSCHEDULED):
            yield index, [_pressure(bank, operation, values) for bank, values in live]
        for operand in operation.operands:
            value = operand.value
            if not isinstance(value, Value) or is_arbitrary(value):
                continue
            for bank, values in live:
                if value not in values and bank.domain(value.type):
                    values.add(value)


def print_register_pressure(
    function_name: str, pressure: RegisterPressure, out: TextIO
) -> None:
    """Print counts/capacities and zero-based instruction peak locations."""
    out.write(f"Register pressure before allocation for {function_name}:\n")
    out.write(
        "  function: "
        + " ".join(
            f"{bank.name}={pressure.maximum[bank.name]}/{len(bank.registers)}"
            for bank in pressure.banks
        )
        + "\n"
    )
    for index, (block, peaks) in enumerate(pressure.blocks.items()):
        details: list[str] = []
        for bank in pressure.banks:
            peak = peaks[bank.name]
            where = (
                f"{peak.operation_index}:{peak.operation.name.name}"
                if peak.operation is not None
                else "exit"
            )
            details.append(f"{bank.name}={peak.count} at {where}")
        out.write(
            f"  {get_value_name(block) or f'block{index}'}: "
            + "; ".join(details)
            + "\n"
        )
