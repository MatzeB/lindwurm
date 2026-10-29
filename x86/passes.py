"""x86 pass adapters with the target policies needed by generic passes."""

from __future__ import annotations

from typing import Literal

from ir.ir import Operation
from ir_transform.placement import place_operations
from mir.critical_edges import split_critical_edges, split_edge
from mir.mifunction import REGISTERS_ASSIGNED, MIFunction
from mir.mioperation import IS_CALL, ControlFlowShape, MIOperationName
from scheduler.pressure import schedule_pressure
from scheduler.schedule import (
    check_unspillable_register_lifetimes,
    schedule_function,
)
from scheduler.tail_duplication import duplicate_jump_targets, duplicate_return_blocks
from x86.cse import X86CSE
from x86.flags import (
    fold_compared_loads,
    recompute_flags,
    x86_prepare_flag_rematerialization,
)
from x86.gen.instructions import I_CALL64pcrel32, I_CALL64pcrel32_INVOKE
from x86.gen.registers import R_RBP, R_RSP
from x86.instruction_lists import REGISTER_EXTENSIONS
from x86.macro_fusion import X86MacroFusion
from x86.mutate import can_commute, fold_constant_loads, make_jump
from x86.placement import clone_properties
from x86.policy import X86Policy, function_policy
from x86.regalloc import UNSPILLABLE_REGISTERS
from x86.register_pressure import x86_pressure_banks


def x86_split_critical_edges(function: MIFunction) -> None:
    """Give edge transfers room, including after invoke clobbers."""
    blocks = split_critical_edges(function)
    for block in tuple(function):
        if not block.operations:
            continue
        name = block.terminator().name
        if (
            isinstance(name, MIOperationName)
            and name.control_flow is ControlFlowShape.INVOKE
            and block.outs[0].operands
        ):
            # Edge copies run before their source terminator. A normal invoke
            # edge needs its own block even with a single predecessor, so a
            # copy into a caller-saved register runs after the call clobbers it.
            # An already split edge has no operands left on the invoke itself.
            blocks.append(split_edge(function, block.outs[0]))
    for block in blocks:
        make_jump(block)


def x86_duplicate_return_blocks(
    function: MIFunction, limit: int, frame_frequency: float = 0.0
) -> None:
    """Copy small blocks that leave the function into the predecessors that
    jump to them: before register allocation only joins of values with
    several such predecessors, whose copies need no join copies; after it
    any, through the jump-only blocks that layout forwards."""
    if function.has_property(REGISTERS_ASSIGNED):
        duplicate_return_blocks(function, clone_properties, limit)
        return
    # A function with calls most likely saves registers, and each copy of
    # a return gets its own epilogue then.
    calls = any(
        operation.name.has_trait(IS_CALL)
        for block in function.blocks
        for operation in block.operations
    )
    duplicate_return_blocks(
        function,
        clone_properties,
        limit,
        min_predecessors=2,
        min_frequency=frame_frequency if calls else 0.0,
        with_arguments=True,
        calls=False,
    )


def x86_duplicate_jump_targets(function: MIFunction, limit: int) -> None:
    """After layout, copy each small block that jumps on in place of a jump
    to it that layout left taken."""
    duplicate_jump_targets(function, clone_properties, limit)


# Register sign extensions: what placement's CSE offers again to the copies it
# declined to merge with before (doc/x86_placement.md).
_SIGN_EXTENSIONS = frozenset(
    name for name, (_, signed, _) in REGISTER_EXTENSIONS.items() if signed
)


def _is_sign_extension(operation: Operation) -> bool:
    return operation.name in _SIGN_EXTENSIONS


def x86_place_operations(function: MIFunction, demand_placement: bool = False) -> None:
    """Place operations (ir_transform/placement.py), then fold the vector
    constants that ended up next to their only user into it
    (`fold_constant_loads()`, doc/x86_placement.md), and the loads whose
    only reader is a comparison there (`fold_compared_loads()`)."""
    place_operations(
        function,
        UNSPILLABLE_REGISTERS,
        X86CSE(),
        demand_placement=demand_placement,
        clone_properties=clone_properties,
        reconsider=_is_sign_extension,
    )
    fold_constant_loads(function)
    fold_compared_loads(function)


def x86_schedule(
    function: MIFunction,
    scheduler: Literal["current", "pressure"] = "pressure",
    policy: X86Policy | None = None,
    count_clobbers: bool = False,
) -> None:
    """Schedule each block: libfirm's normal scheduler, then, by default, the
    pressure scheduler on its result (doc/scheduling.md). `count_clobbers` is
    the normal scheduler's experimental need estimate."""
    # The stack and frame pointers are not allocated: their values must not
    # overlap, as those of EFLAGS.
    if policy is None:
        policy = function_policy(function)
    reserved = frozenset({R_RSP})
    if policy.reserve_frame_pointer:
        reserved |= {R_RBP}
    fusion = X86MacroFusion(policy.features)
    adjacency = fusion.should_schedule_adjacent if fusion.enabled else None
    banks = x86_pressure_banks(function, policy)
    schedule_function(
        function,
        UNSPILLABLE_REGISTERS,
        recompute_flags,
        prepare_rematerialization=x86_prepare_flag_rematerialization,
        across_edges=True,
        single_registers=reserved,
        count_clobbers=count_clobbers,
        should_schedule_adjacent=adjacency,
        pressure_banks=banks,
    )
    if scheduler == "pressure":
        schedule_pressure(
            function,
            banks,
            UNSPILLABLE_REGISTERS | reserved,
            should_schedule_adjacent=adjacency,
            can_commute=can_commute,
        )
        check_unspillable_register_lifetimes(
            function, UNSPILLABLE_REGISTERS, across_edges=True
        )
    else:
        assert scheduler == "current"


def x86_calls_itself(function: MIFunction, operation: Operation) -> bool:
    """Whether `operation` is a direct call of `function`."""
    name = operation.name
    if name is not I_CALL64pcrel32 and name is not I_CALL64pcrel32_INVOKE:
        return False
    destination = operation.properties.dst
    return destination.symbol_or_stackaddress == function.name
