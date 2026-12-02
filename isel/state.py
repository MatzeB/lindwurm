"""Plan basic-block state dependencies before instruction selection.

Ordinary loads share a base state until an ordered effect or terminator joins
their outputs. Pure data operations do not close the group. References are
LLVM instructions (their output state), LLVM blocks (their incoming state),
or StateJoinRef nodes. This side table does not mutate LLVM IR or select MIR.
Build it after preparation has finished editing the instruction lists.

The target can keep selected blocks serial, for example around dynamic stack
adjustments with a separate register-state model. `previous` retains textual
ordered predecessors for conservative instruction-pattern matching; it must
not be used to wire state inputs. See doc/state_dag.md.

A load that `unordered` accepts reads bytes nothing writes: it takes the
block's incoming state, and no join waits for its output, so the effects
of its block do not order it, while the state keeps it in its block.

`contract_load_state` computes the external inputs for a compound effect,
retaining sibling loads and rejecting newly introduced state/data cycles.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
from dataclasses import dataclass, field

from llvm_ir import instructions as llvm
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.function import Function
from llvm_ir.types import PointerType


@dataclass(slots=True, frozen=True, eq=False)
class StateJoinRef:
    block: BasicBlock = field(repr=False)
    inputs: tuple[StateRef, ...] = field(repr=False)


type StateRef = BasicBlock | Instruction | StateJoinRef


def llvm_instruction_needs_state(instruction: Instruction) -> bool:
    """Ordered effects, including unsupported ones which must not disappear."""
    return isinstance(
        instruction,
        (
            llvm.CallBase,
            llvm.Load,
            llvm.Store,
            llvm.SDiv,
            llvm.SRem,
            llvm.UDiv,
            llvm.URem,
            llvm.VAArg,
            llvm.AtomicCmpXchg,
            llvm.AtomicRMW,
            llvm.Fence,
            llvm.CatchPad,
            llvm.CleanupPad,
        ),
    )


def is_parallel_load(instruction: Instruction) -> bool:
    if not isinstance(instruction, llvm.Load):
        return False
    pointer_type = instruction.operands[llvm.Load.OP_ptr].type
    return (
        not instruction.volatile
        and instruction.ordering is None
        and not instruction.elementwise
        and isinstance(pointer_type, PointerType)
        and pointer_type.address_space_id == 0
    )


def _is_pure(instruction: Instruction) -> bool:
    # An explicit allowlist prevents a newly introduced effectful opcode from
    # silently becoming transparent to memory ordering. Check effects first:
    # integer division is a BinOp but participates in the state chain.
    return isinstance(
        instruction,
        (
            llvm.Alloca,
            llvm.BinOp,
            llvm.CastInst,
            llvm.ComparisonOp,
            llvm.DbgRecord,
            llvm.ExtractElement,
            llvm.ExtractValue,
            llvm.FNeg,
            llvm.Freeze,
            llvm.GetElementPtr,
            llvm.InsertElement,
            llvm.InsertValue,
            llvm.LandingPad,
            llvm.Phi,
            llvm.PtrAdd,
            llvm.Select,
            llvm.ShuffleVector,
        ),
    )


@dataclass(slots=True)
class StatePlan:
    inputs: dict[Instruction, StateRef] = field(default_factory=dict, repr=False)
    independent: set[Instruction] = field(default_factory=set, repr=False)
    transparent: set[Instruction] = field(default_factory=set, repr=False)
    # State immediately before control transfer. Stateful terminators consume
    # it themselves and supply their own outgoing states through target hooks.
    ends: dict[BasicBlock, StateRef] = field(default_factory=dict, repr=False)
    previous: dict[Instruction, Instruction | None] = field(
        default_factory=dict, repr=False
    )


def _flush(block: BasicBlock, base: StateRef, pending: list[StateRef]) -> StateRef:
    if not pending:
        return base
    if len(pending) == 1:
        return pending[0]
    return StateJoinRef(block, tuple(pending))


def contract_load_state(
    plan: StatePlan, load: llvm.Load, consumer: Instruction
) -> StateRef | None:
    """Incoming state for folding the last ordered load into an effect.

    Preserve sibling outputs and the load's incoming state, removing the
    internal load-to-consumer edge. Reject retained state/data dependencies
    on either folded effect. This does not mutate the plan or select MIR.
    Patterns must also validate data uses, addresses and target constraints.
    The textual-adjacency gate remains: this is not general load motion.
    """
    block = load.parent
    if (
        consumer.parent is not block
        or plan.previous.get(consumer) is not load
        or not is_parallel_load(load)
        or load not in plan.inputs
        or consumer not in plan.inputs
    ):
        return None

    inputs: list[StateRef] = []
    seen: set[StateRef] = set()
    pending = [plan.inputs[consumer]]
    removed = False
    while pending:
        reference = pending.pop()
        if reference in seen:
            continue
        seen.add(reference)
        if reference is load:
            removed = True
            # Added separately below: it must itself be checked for dependence
            # on the folded effects, not treated as another internal edge.
        elif isinstance(reference, StateJoinRef):
            if reference.block is not block:
                return None
            pending.extend(reversed(reference.inputs))
        else:
            inputs.append(reference)
    if not removed:
        return None
    inputs.append(plan.inputs[load])

    # Follow both state and SSA data edges. Phi results represent incoming
    # block arguments: following their backedge operands would confuse a
    # legal loop-carried dependence with an intra-block dependency cycle.
    # The load already depends on its input in the original DAG. Stop there:
    # traversing earlier state history cannot reveal a newly introduced cycle
    # and would make a sequence of independent contractions quadratic.
    base = plan.inputs[load]
    pending = inputs.copy()
    seen = set()
    while pending:
        reference = pending.pop()
        if reference is load or reference is consumer:
            return None
        if reference is base:
            continue
        if reference in seen:
            continue
        seen.add(reference)
        if isinstance(reference, StateJoinRef):
            pending.extend(reference.inputs)
        elif (
            isinstance(reference, Instruction)
            and reference.parent is block
            and not isinstance(reference, llvm.Phi)
        ):
            pending.extend(
                operand
                for operand in reference.operands
                if isinstance(operand, Instruction)
            )
            state = plan.inputs.get(reference)
            if state is not None:
                pending.append(state)

    # Flatten only joins, not ordinary effect outputs. Redundant transitive
    # edges (e.g. a sibling already depending on the base) are harmless.
    pending = list(reversed(inputs))
    inputs = []
    seen = set()
    while pending:
        reference = pending.pop()
        if reference in seen:
            continue
        seen.add(reference)
        if isinstance(reference, StateJoinRef):
            if reference.block is not block:
                return None
            pending.extend(reversed(reference.inputs))
        else:
            inputs.append(reference)
    return _flush(block, plan.inputs[load], inputs)


def compute_state_plan(
    function: Function,
    *,
    parallel_loads: bool = True,
    serial_blocks: Iterable[BasicBlock] = (),
    independent: Callable[[Instruction], bool] | None = None,
    unordered: Callable[[Instruction], bool] | None = None,
    transparent: Callable[[Instruction], bool] | None = None,
    parallel_read: Callable[[Instruction], bool] | None = None,
    extra_ordered: Callable[[Instruction], bool] | None = None,
    extra_pure: Callable[[Instruction], bool] | None = None,
) -> StatePlan:
    """Linear-time plan; require explicit target handling of unknown effects."""
    plan = StatePlan()
    serial = set(serial_blocks)
    for block in function:
        base: StateRef = block
        pending: list[StateRef] = []
        previous: Instruction | None = None

        for instruction in block:
            plan.previous[instruction] = previous
            if instruction.is_terminator:
                state = _flush(block, base, pending)
                plan.inputs[instruction] = state
                plan.ends[block] = state
            elif transparent is not None and transparent(instruction):
                plan.transparent.add(instruction)
            elif independent is not None and independent(instruction):
                plan.independent.add(instruction)
            elif (
                unordered is not None
                and block not in serial
                and is_parallel_load(instruction)
                and unordered(instruction)
            ):
                # It reads at the block's incoming state, and nothing waits
                # for its output: no effect of the block orders it.
                plan.inputs[instruction] = block
            elif (
                parallel_loads
                and block not in serial
                and (
                    is_parallel_load(instruction)
                    or (parallel_read is not None and parallel_read(instruction))
                )
            ):
                plan.inputs[instruction] = base
                pending.append(instruction)
            elif llvm_instruction_needs_state(instruction) or (
                extra_ordered is not None and extra_ordered(instruction)
            ):
                plan.inputs[instruction] = _flush(block, base, pending)
                base = instruction
                pending = []
            elif not _is_pure(instruction) and not (
                extra_pure is not None and extra_pure(instruction)
            ):
                raise NotImplementedError(
                    f"No state classification for {type(instruction).__name__}"
                )
            if llvm_instruction_needs_state(instruction) or (
                extra_ordered is not None and extra_ordered(instruction)
            ):
                previous = instruction
        assert block in plan.ends, "State planning requires a block terminator"
    return plan
