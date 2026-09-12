"""Check physical-register lifetimes using only the final MIR.

No allocator snapshots, original-value maps, or pre-allocation liveness are
consulted. The backward dataflow starts at every block, so closed cycles and
unreachable components are checked too. Block arguments are local definitions;
their incoming values are uses on predecessor terminators.

An assigned register owns all of its register units. Subregister selectors
choose the part accessed by an instruction; they do not split that allocation
into independently allocated values. Distinct physical registers with disjoint
units can coexist, while aliases with intersecting units cannot.
"""

from __future__ import annotations

from collections import deque

from ir.ir import Block, OpOperand, Value, successor_blocks
from ir.verify import VerifyContext, context_block, context_operation
from target.registers import Register

from .mifunction import MIFunction, get_value_name
from .mioperation import (
    MI_CLOBBERS,
    FixedRegisterResult,
    RegisterClassResult,
    is_forwarded_result,
)


def assigned_register(value: Value) -> Register | None:
    """The base allocation, without applying a use's subregister selector."""
    constraint = value.type
    if isinstance(constraint, FixedRegisterResult):
        return constraint.register
    if isinstance(constraint, RegisterClassResult):
        return constraint._register
    return None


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
                if isinstance(operand, OpOperand) and not is_forwarded_result(operand):
                    value = operand.value
                    if value in registers and value not in defined:
                        used.add(value)
            defined.update(operation.results)
        uses[block] = used
        definitions[block] = defined

    live_in: dict[Block, set[Value]] = {block: set() for block in function.blocks}
    live_out: dict[Block, set[Value]] = {block: set() for block in function.blocks}
    worklist = deque(reversed(function.blocks))
    queued = set(worklist)
    while worklist:
        block = worklist.popleft()
        queued.remove(block)
        outgoing: set[Value] = set()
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
                        f"Register overlap {phase}: {get_value_name(other)} "
                        f"({other_register.name}) and {get_value_name(value)} "
                        f"({register.name})"
                    )
        occupied |= register.register_units
        seen.append(value)


def check_register_lifetimes(ctx: VerifyContext, function: MIFunction) -> None:
    """Check an allocated function after structural/constraint checks succeed.

    Reads happen before writes. Killing results before adding inputs permits
    a dying operand to share its result's register. All results are writes,
    including unused results; an unused output must not overwrite a crossing
    value. Explicit clobber masks apply to crossing values, not to results
    produced by the same instruction (e.g. a call's return value).

    An edge forwarding a result of its own terminator uses the newly written
    output. Do not count it as an input: a tail call's return register may
    overlap its argument registers, including the SysV variadic AL input.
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
    live_out = _live_outs(function, registers)
    for block in function.blocks:
        with context_block(ctx, block):
            live = set(live_out[block])
            _check_overlap(ctx, live, registers, order, "at block exit")
            for operation in reversed(block.operations):
                with context_operation(ctx, operation):
                    defined = {
                        value for value in operation.results if value in registers
                    }
                    _check_overlap(ctx, live | defined, registers, order, "at outputs")
                    live.difference_update(defined)
                    if operation.has_trait(MI_CLOBBERS):
                        clobbers = operation.properties.clobbers
                        for value in sorted(live, key=order.__getitem__):
                            register = registers[value]
                            if clobbers & register.register_units:
                                ctx.error(
                                    "Clobber overwrites live value "
                                    f"{get_value_name(value)} in {register.name}"
                                )
                    for operand in operation.operands:
                        if (
                            isinstance(operand, OpOperand)
                            and operand.value in registers
                            and not is_forwarded_result(operand)
                        ):
                            live.add(operand.value)
                    _check_overlap(ctx, live, registers, order, "at inputs")
            _check_overlap(ctx, live, registers, order, "at block entry")
