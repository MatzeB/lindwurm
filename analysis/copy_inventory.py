"""Count the register copies of allocated code that a different register
for the copied value would have saved.

    python -m analysis.copy_inventory FILE.ll... [--function NAME]

For each function it stops after register allocation and looks at every
register copy the target recognizes (`classify_transfer`). A copy `d = s` is
*avoidable* here when `s` could have been in `d`'s register from its
definition on: `s` dies at the copy, an operation defines it whose result is
neither tied nor fixed and whose class has the register, no reader of `s`
wants it in a fixed register, and the register is free wherever `s` lives,
from its definition to the copy. Otherwise the first of those that fails is
the copy's reason. Weights are static block frequencies per function entry.

This bounds what recolouring single values after allocation could remove
(TODO.md, "Register allocation: direction and next steps"); it does
not say that all of them can go at once, and it does not look at copies whose
source lives on, which another order of operations might still avoid. One
line per function with a copy, tab separated: the file, the function, the
weight and number of all copies, of the avoidable ones, and the weight per
reason.

`--readers` splits each reason by what reads the copy (`reader_kind()`): an
operand or block argument in a fixed register, an operand its instruction
overwrites, a block argument, another copy, or a plain operand. One line
per function, reason and reader with the weight and the number of copies.

`--groups` splits further by whether the values that share a register with
the source and those that share one with the copy could all have had one
(`group_outcomes()` of analysis/copy_groups.py), with the outcome in front
of the weight. A last line per function (`ANEW`) has the weight and number
of the copies there would be with every home chosen anew by weight, to set
against the sum of the lines before it.
"""

from __future__ import annotations

import argparse
import sys
from collections.abc import Iterator
from dataclasses import dataclass, field
from io import StringIO
from pathlib import Path

from analysis.block_frequency import BlockFrequencyInfo, compute_block_frequencies
from analysis.copy_groups import OUTCOMES, GroupOutcomes, group_outcomes
from graph.loops import compute_loopinfo
from ir.ir import (
    Block,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from llvm_parse.parser import parse
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    RegisterClassResult,
    clobbered_register_units,
    operand_constraints,
)
from mir.registers import Register, RegisterUnits, assigned_register, step_backward
from passes.driver import cg_function
from passes.run import PassRunContext, pass_name
from regalloc.check import Move
from regalloc.liveness import LivenessInfo, compute_liveness
from x86.driver import context as x86_context
from x86.mutate import classify_transfer
from x86.regalloc import x86_allocate_registers

REASONS = (
    "avoidable",
    "source lives on",
    "source is an argument",
    "tied or fixed definition",
    "class lacks the register",
    "fixed reader",
    "register busy",
)

# What reads a copy, the most constraining reader first.
READERS = (
    "fixed operand",
    "fixed argument",
    "tied operand",
    "block argument",
    "copy",
    "plain operand",
    "unread",
)

# The line of `--groups` for the copies there would be with every home
# chosen anew.
ANEW = ("any", "any", "chosen anew")


@dataclass(slots=True)
class _Registers:
    """Which register units are live into and out of each block, and which
    a block writes at all."""

    live_in: dict[Block, RegisterUnits] = field(default_factory=dict)
    live_out: dict[Block, RegisterUnits] = field(default_factory=dict)
    written: dict[Block, RegisterUnits] = field(default_factory=dict)


def _units(value: Value) -> RegisterUnits:
    register = assigned_register(value)
    return 0 if register is None else register.register_units


def _register_liveness(function: MIFunction) -> _Registers:
    registers = _Registers()
    for block in function.blocks:
        written: RegisterUnits = 0
        for argument in block.arguments:
            written |= _units(argument)
        for operation in block.operations:
            written |= clobbered_register_units(operation)
            for result in operation.results:
                written |= _units(result)
        registers.written[block] = written
        registers.live_in[block] = 0
        registers.live_out[block] = 0
    pending = list(function.blocks)
    queued = set(pending)
    while pending:
        block = pending.pop()
        queued.discard(block)
        live: RegisterUnits = 0
        for edge in block.outs:
            live |= registers.live_in[edge.dest]
            for operand in edge.operands:
                live |= _units(operand.value)
        registers.live_out[block] = live
        for operation in reversed(block.operations):
            live = step_backward(operation, live)
        for argument in block.arguments:
            live &= ~_units(argument)
        if live != registers.live_in[block]:
            registers.live_in[block] = live
            for predecessor in predecessor_blocks(block):
                if predecessor not in queued:
                    queued.add(predecessor)
                    pending.append(predecessor)
    return registers


def _busy_between(
    registers: _Registers,
    block: Block,
    first: Operation | None,
    last: Operation | None,
    units: RegisterUnits,
) -> bool:
    """Whether `units` hold something, or are written, in `block` after
    `first` (from the top with None) and before `last` (to the end with
    None)."""
    operations = block.operations
    start = 0 if first is None else operations.index(first) + 1
    end = len(operations) if last is None else operations.index(last)
    live = registers.live_out[block]
    for index in range(len(operations) - 1, start - 1, -1):
        operation = operations[index]
        if index < end:
            # After this operation, and what it writes itself.
            if live & units:
                return True
            written = clobbered_register_units(operation)
            for result in operation.results:
                written |= _units(result)
            if written & units:
                return True
        live = step_backward(operation, live)
    if first is None:
        for argument in block.arguments:
            live |= _units(argument)
    # Right behind `first`, or at the top of the block.
    return bool(live & units)


def _reason(
    registers: _Registers,
    liveness: LivenessInfo,
    blocks: list[Block],
    copy: Operation,
    source: Value,
    target: Register,
) -> str:
    block = copy.block
    if source in liveness[block].live_out:
        return "source lives on"
    later = block.operations[block.operations.index(copy) + 1 :]
    for use in source.uses:
        if isinstance(use, OpOperand) and use.owner in later:
            return "source lives on"
        if isinstance(use, BlockEdgeOperand) and use.owner.source is block:
            return "source lives on"
    definition = source.owner
    if not isinstance(definition, Operation):
        return "source is an argument"
    constraint = source.type
    if (
        not isinstance(constraint, RegisterClassResult)
        or constraint.tied_to is not None
    ):
        return "tied or fixed definition"
    if target not in constraint.register_class:
        return "class lacks the register"
    for use in source.uses:
        if isinstance(use, OpOperand) and isinstance(
            operand_constraints(use.owner)[use.number], FixedRegisterOperand
        ):
            return "fixed reader"
    units = target.register_units
    if clobbered_register_units(definition) & units:
        return "register busy"
    home = definition.block
    if home is block:
        busy = _busy_between(registers, block, definition, copy, units)
    else:
        busy = _busy_between(registers, home, definition, None, units) or _busy_between(
            registers, block, None, copy, units
        )
        for other in blocks:
            if busy:
                break
            if other is home or other is block:
                continue
            if source in liveness[other].live_in:
                busy = bool(
                    (registers.live_in[other] | registers.written[other]) & units
                )
    return "register busy" if busy else "avoidable"


def copies(
    function: MIFunction, frequencies: BlockFrequencyInfo[Block]
) -> Iterator[tuple[Operation, float, str]]:
    """Each register copy of allocated `function` with its weight and reason."""
    registers = _register_liveness(function)
    liveness = compute_liveness(set(), function)
    for block in function.blocks:
        weight = frequencies.bounded_weight(block)
        for operation in tuple(block.operations):
            transfer = classify_transfer(operation)
            if not isinstance(transfer, Move) or len(transfer.pairs) != 1:
                continue
            ((operand, result),) = transfer.pairs
            target = assigned_register(operation.results[result])
            source = operation.operands[operand].value
            if target is None or assigned_register(source) is target:
                continue
            yield (
                operation,
                weight,
                _reason(
                    registers, liveness, function.blocks, operation, source, target
                ),
            )


def _reads(use: OpOperand | BlockEdgeOperand) -> str:
    if isinstance(use, BlockEdgeOperand):
        argument = use.owner.dest.arguments[use.number]
        if isinstance(argument.type, RegisterClassResult):
            return "block argument"
        return "fixed argument"
    owner = use.owner
    if isinstance(operand_constraints(owner)[use.number], FixedRegisterOperand):
        return "fixed operand"
    for result in owner.results:
        constraint = result.type
        if (
            isinstance(constraint, RegisterClassResult)
            and constraint.tied_to == use.number
        ):
            return "tied operand"
    if isinstance(classify_transfer(owner), Move):
        return "copy"
    return "plain operand"


def reader_kind(copy: Operation) -> str:
    """What reads the result of register copy `copy`: the first of `READERS`
    among its readers."""
    kinds = {
        _reads(use)
        for result in copy.results
        for use in result.uses
        if isinstance(use, OpOperand | BlockEdgeOperand)
    }
    return next((kind for kind in READERS if kind in kinds), "unread")


def _allocated(path: Path, name: str | None) -> Iterator[MIFunction]:
    with path.open(encoding="utf-8") as source:
        module = parse(source)
    if module is None:
        raise ValueError(f"{path}: no module")
    for number, function in enumerate(module.functions):
        if not function.basic_blocks or (name is not None and function.name != name):
            continue
        captured: list[MIFunction] = []
        run = PassRunContext(stop_after=pass_name(x86_allocate_registers))
        run.hooks_after.append(_Capture(captured))
        cg_function(x86_context(StringIO(), {}, pass_context=run), function, number)
        yield from captured


@dataclass(slots=True)
class _Capture:
    captured: list[MIFunction]

    def __call__(self, _ctx: PassRunContext, name: str, value: object) -> None:
        if name == pass_name(x86_allocate_registers):
            assert isinstance(value, MIFunction)
            self.captured.append(value)


def _print_readers(
    path: Path,
    function: MIFunction,
    frequencies: BlockFrequencyInfo[Block],
    groups: bool,
) -> None:
    found = list(copies(function, frequencies))
    outcomes = GroupOutcomes()
    if groups:
        outcomes = group_outcomes(
            function,
            {operation: weight for operation, weight, _ in found},
            {block: frequencies.bounded_weight(block) for block in function.blocks},
        )
    weights: dict[tuple[str, ...], float] = {}
    counts: dict[tuple[str, ...], int] = {}
    for operation, weight, reason in found:
        key: tuple[str, ...] = reason, reader_kind(operation)
        if groups:
            key = *key, outcomes.copies[operation]
        weights[key] = weights.get(key, 0.0) + weight
        counts[key] = counts.get(key, 0) + 1
    for key in sorted(weights, key=_table_order):
        print(
            path.name, function.name, *key, f"{weights[key]:.3f}", counts[key], sep="\t"
        )
    if groups and found:
        print(
            path.name,
            function.name,
            *ANEW,
            f"{outcomes.anew:.3f}",
            outcomes.anew_count,
            sep="\t",
        )
    sys.stdout.flush()


def _table_order(key: tuple[str, ...]) -> tuple[int, ...]:
    return tuple(
        names.index(name)
        for names, name in zip((REASONS, READERS, OUTCOMES), key, strict=False)
    )


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", type=Path, nargs="+")
    parser.add_argument("--function")
    parser.add_argument(
        "--readers",
        action="store_true",
        help="one line per function, reason and reader of the copy",
    )
    parser.add_argument(
        "--groups",
        action="store_true",
        help="as --readers, and whether the groups of values on the two "
        "sides of the copy could share a register",
    )
    args = parser.parse_args(argv)
    if args.groups:
        print(
            "file",
            "function",
            "reason",
            "reader",
            "group",
            "weight",
            "copies",
            sep="\t",
        )
    elif args.readers:
        print("file", "function", "reason", "reader", "weight", "copies", sep="\t")
    else:
        print("file", "function", "weight", "copies", *REASONS, sep="\t")
    for path in args.inputs:
        for function in _allocated(path, args.function):
            loops = compute_loopinfo(
                function.entry(), predecessor_blocks, successor_blocks
            )
            frequencies = compute_block_frequencies(
                loops, mir_branch_probabilities(loops)
            )
            if args.readers or args.groups:
                _print_readers(path, function, frequencies, args.groups)
                continue
            weights = dict.fromkeys(REASONS, 0.0)
            count = 0
            for _, weight, reason in copies(function, frequencies):
                weights[reason] += weight
                count += 1
            if count:
                print(
                    path.name,
                    function.name,
                    f"{sum(weights.values()):.3f}",
                    count,
                    *(f"{weights[reason]:.3f}" for reason in REASONS),
                    sep="\t",
                )
                sys.stdout.flush()


if __name__ == "__main__":
    main()
