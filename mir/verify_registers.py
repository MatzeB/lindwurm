"""Check physical-register lifetimes using only the final MIR.

No allocator snapshots, original-value maps, or pre-allocation liveness are
consulted. The backward dataflow starts at every block, so closed cycles and
unreachable components are checked too. Block arguments are local definitions;
their incoming values are uses on predecessor edges.

An assigned register owns all of its register units. Subregister selectors
choose the part accessed by an instruction; they do not split that allocation
into independently allocated values. Distinct physical registers with disjoint
units can coexist, while aliases with intersecting units cannot.

An ordinary result may take the register of an operand that dies there.
An early-clobber result is written first. Its register shares no unit with
any register operand of the instruction except its tied operand. Address
registers of memory operands count as reads.

An operation that clobbers registers without being a call, inline assembly,
may write its clobbers at any point: none of its register operands or
results shares a unit with them, unless its constraint fixes it to that
register (`clobber_overlaps()`). A call writes them after reading its
operands, and its results come back in them.
"""

from __future__ import annotations

from collections import deque
from typing import cast

from ir.ir import Block, Operation, OpOperand, Value, successor_blocks
from ir.verify import VerifyContext, context_block, context_operation
from mir.registers import Register
from mir.registers import assigned_register as assigned_register

from .arbitrary import is_arbitrary
from .mifunction import MIFunction
from .mioperation import (
    IS_CALL,
    MI_CLOBBERS,
    ClobberProperties,
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterClassResult,
    operand_constraints,
)
from .verify_quick import lifetimes_hold


def _live_outs(
    function: MIFunction, registers: dict[Value, Register]
) -> dict[Block, set[Value]]:
    """Solve register-value liveness afresh, without requiring an exit path."""
    uses: dict[Block, set[Value]] = {}
    definitions: dict[Block, set[Value]] = {}
    successors = {block: successor_blocks(block) for block in function.blocks}
    predecessors: dict[Block, list[Block]] = {block: [] for block in function.blocks}
    for block, targets in successors.items():
        for target in targets:
            predecessors[target].append(block)
    for block in function.blocks:
        defined: set[Value] = set(block.arguments)
        used: set[Value] = set()
        for operation in block.operations:
            for operand in operation.operands:
                if isinstance(operand, OpOperand):
                    value = operand.value
                    if value in registers and value not in defined:
                        used.add(value)
            defined.update(operation.results)
        for edge in block.outs:
            for operand in edge.operands:
                value = operand.value
                if (
                    value in registers
                    and value not in defined
                    and not is_arbitrary(value)
                ):
                    used.add(value)
        uses[block] = used
        definitions[block] = defined

    live_in: dict[Block, set[Value]] = {block: set() for block in function.blocks}
    live_out: dict[Block, set[Value]] = {block: set() for block in function.blocks}
    worklist = deque(reversed(function.blocks))
    queued = set(worklist)
    while worklist:
        block = worklist.popleft()
        queued.remove(block)
        outgoing: set[Value] = {
            operand.value
            for edge in block.outs
            for operand in edge.operands
            if operand.value in registers and not is_arbitrary(operand.value)
        }
        for successor in successors[block]:
            outgoing.update(live_in[successor])
        incoming = uses[block] | (outgoing - definitions[block])
        live_out[block] = outgoing
        if incoming == live_in[block]:
            continue
        live_in[block] = incoming
        for predecessor in predecessors[block]:
            if predecessor not in queued:
                worklist.append(predecessor)
                queued.add(predecessor)
    return live_out


def _check_overlap(
    ctx: VerifyContext,
    live: set[Value],
    registers: dict[Value, Register],
    order: dict[Value, int],
    phase: str,
) -> None:
    occupied = 0
    seen: list[Value] = []
    for value in sorted(live, key=order.__getitem__):
        register = registers[value]
        if occupied & register.register_units:
            for other in seen:
                other_register = registers[other]
                if register.register_units & other_register.register_units:
                    ctx.error(
                        f"Register overlap {phase}: {other} "
                        f"(${other_register.name}) and {value} "
                        f"(${register.name})"
                    )
        occupied |= register.register_units
        seen.append(value)


def _check_early_clobbers(
    ctx: VerifyContext, operation: Operation, registers: dict[Value, Register]
) -> None:
    for result in operation.results:
        constraint = result.type
        if (
            not isinstance(constraint, (FixedRegisterResult, RegisterClassResult))
            or not constraint.early_clobber
            or result not in registers
        ):
            continue
        register = registers[result]
        tied_to = constraint.tied_to
        for operand in operation.operands:
            if (
                operand.number == tied_to
                or not isinstance(operand, OpOperand)
                or operand.value not in registers
            ):
                continue
            other = registers[operand.value]
            if register.register_units & other.register_units:
                ctx.error(
                    f"Early-clobber result {result} (${register.name}) shares "
                    f"a register with operand {operand.number}, {operand.value} "
                    f"(${other.name})"
                )


def clobber_overlaps(operation: Operation) -> list[str]:
    """The register operands and results of `operation`, a non-call that
    clobbers registers, which lie in its explicit clobbers without being
    fixed to them, as messages; empty for any other operation. A class
    operand may share a fixed result's register, which is written after the
    operands are read."""
    name = operation.name
    if not name.has_trait(MI_CLOBBERS) or name.has_trait(IS_CALL):
        return []
    clobbers = cast(ClobberProperties, operation.properties).clobbers
    if not clobbers:
        return []
    messages: list[str] = []
    constraints = operand_constraints(operation)
    for index, constraint in enumerate(constraints):
        if isinstance(constraint, FixedRegisterOperand):
            continue
        operand = operation.operands[index]
        register = assigned_register(operand.value)
        if register is not None and register.register_units & clobbers:
            messages.append(
                f"Operand {index}, {operand.value}, in ${register.name}, "
                "which the operation clobbers"
            )
    for result in operation.results:
        if isinstance(result.type, FixedRegisterResult):
            continue
        register = assigned_register(result)
        if register is not None and register.register_units & clobbers:
            messages.append(
                f"Result {result} in ${register.name}, which the operation clobbers"
            )
    return messages


def check_register_lifetimes(ctx: VerifyContext, function: MIFunction) -> None:
    """Check an allocated function after structural/constraint checks succeed.

    Reads happen before writes. Killing results before adding inputs permits
    a dying operand to share its result's register. All results are writes,
    including unused results; an unused output must not overwrite a crossing
    value. Explicit clobber masks apply to crossing values, not to results
    produced by the same instruction (e.g. a call's return value).
    """
    registers: dict[Value, Register] = {}
    for block in function.blocks:
        values: list[Value] = list(block.arguments)
        for operation in block.operations:
            values.extend(operation.results)
        for value in values:
            register = assigned_register(value)
            if register is not None:
                registers[value] = register
    order = {value: index for index, value in enumerate(registers)}
    for block in function.blocks:
        with context_block(ctx, block):
            for operation in block.operations:
                if operation.name.has_trait(MI_CLOBBERS):
                    for message in clobber_overlaps(operation):
                        with context_operation(ctx, operation):
                            ctx.error(message)
    live_out = _live_outs(function, registers)
    for block in function.blocks:
        if lifetimes_hold(block, live_out[block], registers):
            continue
        with context_block(ctx, block):
            live = set(live_out[block])
            _check_overlap(ctx, live, registers, order, "at block exit")
            for operation in reversed(block.operations):
                with context_operation(ctx, operation):
                    _check_early_clobbers(ctx, operation, registers)
                    defined = {
                        value for value in operation.results if value in registers
                    }
                    _check_overlap(ctx, live | defined, registers, order, "at outputs")
                    live.difference_update(defined)
                    if operation.has_trait(MI_CLOBBERS):
                        clobbers = cast(
                            ClobberProperties, operation.properties
                        ).clobbers
                        for value in sorted(live, key=order.__getitem__):
                            register = registers[value]
                            if clobbers & register.register_units:
                                ctx.error(
                                    "Clobber overwrites live value "
                                    f"{value} in ${register.name}"
                                )
                    for operand in operation.operands:
                        if (
                            isinstance(operand, OpOperand)
                            and operand.value in registers
                        ):
                            live.add(operand.value)
                    _check_overlap(ctx, live, registers, order, "at inputs")
            _check_overlap(ctx, live, registers, order, "at block entry")
