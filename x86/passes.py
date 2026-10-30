"""x86 compilation pipeline, execution options, and target pass adapters.

pipeline_stages() describes LLVM preparation through assembly emission using
passes.pipeline's generic descriptors. StageContext carries only compilation
state and options; the driver supplies emission and owns capture, output and
verification hooks. configured_policy() applies the same overrides to LLVM and
standalone MIR input. See doc/passes.md for boundary and verification behavior.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field, replace
from functools import partial
from typing import Literal

from ir.ir import Operation
from ir_transform.placement import place_operations
from isel.cse import cse_constants
from isel.generic_rewrite import rewrite_generic_mir
from isel.infinite_loops import end_infinite_loops
from isel.legalize import legalize_scalar_operations, legalize_scalar_types
from isel.llvm2mir import llvm2mir
from isel.lower_memops import lower_memory_intrinsics
from isel.masked_memory import expand_masked_memory
from isel.memcmp import expand_memcmp
from isel.partial_libcalls import partially_inline_libcalls
from isel.tail_returns import duplicate_returns_for_tail_calls
from isel.unread_loads import remove_unread_loads
from isel.wide_integers import lower_wide_integers
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function as LLVMFunction
from llvm_ir.transform import strip_definition
from mir.critical_edges import split_critical_edges, split_edge
from mir.mifunction import REGISTERS_ASSIGNED, MIFunction
from mir.mimodule import MIModule
from mir.mioperation import IS_CALL, ControlFlowShape, MIOperationName
from passes.pipeline import Stage, merged, number_stages
from passes.run import (
    PassRunContext,
    run_named_pass,
    run_pass_transform,
)
from scheduler.block_layout import layout_blocks
from scheduler.edge_moves import hoist_edge_moves
from scheduler.pressure import schedule_pressure
from scheduler.schedule import (
    check_unspillable_register_lifetimes,
    schedule_function,
)
from scheduler.tail_duplication import duplicate_jump_targets, duplicate_return_blocks
from x86.cmov_conversion import x86_convert_cmovs
from x86.combine import x86_combine
from x86.cse import X86CSE
from x86.emit import x86_emit_function
from x86.false_dependencies import x86_break_false_dependencies
from x86.flags import (
    fold_compared_loads,
    recompute_flags,
    x86_prepare_flag_rematerialization,
)
from x86.frame import x86_layout_frame
from x86.gen.instructions import I_CALL64pcrel32, I_CALL64pcrel32_INVOKE
from x86.gen.registers import R_RBP, R_RSP
from x86.instruction_lists import REGISTER_EXTENSIONS
from x86.isel import x86_select_instructions
from x86.isel.abi_phases import materialize_x86_abi, plan_x86_abi
from x86.isel.branch_conditions import split_x86_conditions
from x86.isel.legalize import (
    X86_SCALAR_LEGALIZATION,
    X86_WIDE_INTEGERS,
)
from x86.isel.lower_generic import lower_x86_mir, x86_fast_sqrt
from x86.isel.lower_selects import lower_x86_selects
from x86.isel.lower_switch import lower_x86_switches
from x86.isel.memops import (
    masked_memory_legality,
    memcmp_policy,
    memory_lowering_policy,
)
from x86.isel.vector_legalize import legalize_x86_vectors
from x86.late_combine import x86_late_combine
from x86.macro_fusion import X86MacroFusion
from x86.mutate import can_commute, fold_constant_loads, make_jump
from x86.placement import clone_properties
from x86.policy import X86Policy, function_policy, policy_attribute
from x86.prologue_epilogue import x86_prologue_epilogue
from x86.regalloc import UNSPILLABLE_REGISTERS, x86_allocate_registers
from x86.register_pressure import x86_pressure_banks
from x86.setcc import widen_setcc
from x86.stack_ssa import x86_reconstruct_stack_contents
from x86.strength_reduction import x86_strength_reduce
from x86.vzeroupper import x86_insert_vzeroupper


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


@dataclass(slots=True, kw_only=True)
class X86PipelineOptions:
    """Driver overrides and execution options shared by LLVM and MIR input."""

    demand_placement: bool = False
    regalloc: Literal["current", "two-phase"] = "current"
    carry_loop_invariants: bool = True
    # Default-off allocator alternatives (doc/regalloc_ideas.md).
    regalloc_experiments: frozenset[str] = frozenset()
    scheduler: Literal["current", "pressure"] = "pressure"
    count_clobbers: bool = False
    parallel_loads: bool = True
    constant_load_state: bool = True
    pure_call_state: bool = True
    safe_div_state: bool = True
    fixed_alloca_state: bool = True
    no_code_intrinsic_state: bool = True
    parallel_read_calls: bool = True
    select_diamonds: bool = True
    x86_isel_am_protect: bool = True
    cmov_conversion: bool = True
    tls_descriptors: bool = False
    early_tail_duplication: int | None = None
    tail_duplication: int | None = None
    early_tail_duplication_frame_frequency: float | None = None
    stack_coloring: bool = True
    # CLI compilation strips LLVM bodies after transfer; repeated compilation
    # by library callers keeps them.
    strip_definitions: bool = False


@dataclass(slots=True)
class StageContext:
    """Shared configuration and the current IR at a pipeline boundary."""

    options: X86PipelineOptions
    pass_context: PassRunContext
    emit: Callable[[StageContext], None] = field(repr=False)
    # The LLVM function the stages before llvm2mir work on; None for MIR
    # input, and nothing after llvm2mir reads it.
    source: LLVMFunction | None
    module: MIModule
    policy: X86Policy
    value: LLVMFunction | MIFunction
    # The function's position among the module's definitions, which local
    # labels take, and whether its assembly ends the file.
    function_number: int = 0
    footer: bool = True
    # Whether the emission stage wrote the function's assembly.
    emitted: bool = False

    def llvm(self) -> LLVMFunction:
        assert self.source is not None, "MIR input has no LLVM function"
        return self.source

    @property
    def layout(self) -> DataLayout:
        return self.module.data_layout

    def mir(self) -> MIFunction:
        assert isinstance(self.value, MIFunction)
        return self.value


def _transfer(ctx: PassRunContext, state: StageContext) -> None:
    state.value = run_pass_transform(
        ctx,
        llvm2mir,
        state.llvm(),
        module=state.module,
        kept_attribute=policy_attribute,
        parallel_loads=state.options.parallel_loads,
        constant_load_state=state.options.constant_load_state,
        pure_call_state=state.options.pure_call_state,
        safe_div_state=state.options.safe_div_state,
        fixed_alloca_state=state.options.fixed_alloca_state,
        no_code_intrinsic_state=state.options.no_code_intrinsic_state,
        parallel_read_calls=state.options.parallel_read_calls,
    )
    if state.options.strip_definitions:
        # What follows reads MIR: whatever still reaches the LLVM function
        # finds a declaration (doc/mir_self_contained.md).
        strip_definition(state.llvm())


def _select(ctx: PassRunContext, state: StageContext) -> None:
    state.value = run_pass_transform(
        ctx, x86_select_instructions, state.mir(), state.policy
    )
    state.policy = function_policy(state.mir())


def _emit(ctx: PassRunContext, state: StageContext) -> None:
    run_named_pass(ctx, x86_emit_function, state.mir(), partial(state.emit, state))


def _edge_move_keywords(state: StageContext) -> dict[str, object]:
    fusion = X86MacroFusion(state.policy.features)
    return {
        "should_schedule_adjacent": fusion.should_schedule_adjacent
        if fusion.enabled
        else None
    }


def _mir_stage(
    function: Callable[..., object],
    arguments: Callable[[StageContext], tuple[object, ...]] | None = None,
    keywords: Callable[[StageContext], dict[str, object]] | None = None,
) -> Stage[StageContext]:
    return Stage(function, StageContext.mir, arguments=arguments, keywords=keywords)


def pipeline_stages() -> tuple[Stage[StageContext], ...]:
    """Ordered, named stages; repeated passes retain their normal hook names."""
    return _PIPELINE


_PIPELINE: tuple[Stage[StageContext], ...] = number_stages(
    (
        Stage(
            x86_strength_reduce,
            StageContext.llvm,
            arguments=lambda state: (state.layout, state.policy),
        ),
        Stage(llvm2mir, StageContext.llvm, execute=_transfer),
        *merged(
            _mir_stage(end_infinite_loops),
            _mir_stage(
                partially_inline_libcalls, arguments=lambda _state: (x86_fast_sqrt,)
            ),
            _mir_stage(
                expand_memcmp,
                arguments=lambda state: (state.layout, memcmp_policy(state.policy)),
            ),
            _mir_stage(duplicate_returns_for_tail_calls),
            _mir_stage(
                lower_memory_intrinsics,
                arguments=lambda state: (
                    state.layout,
                    memory_lowering_policy(state.policy),
                ),
                keywords=lambda state: {"parallel_loads": state.options.parallel_loads},
            ),
            _mir_stage(
                expand_masked_memory,
                arguments=lambda state: (
                    state.layout,
                    masked_memory_legality(state.policy),
                ),
            ),
        ),
        _mir_stage(
            legalize_x86_vectors,
            arguments=lambda state: (state.layout, state.policy),
            keywords=lambda state: {"parallel_loads": state.options.parallel_loads},
        ),
        *merged(_mir_stage(remove_unread_loads), _mir_stage(cse_constants)),
        _mir_stage(
            lower_x86_switches, arguments=lambda state: (state.layout, state.policy)
        ),
        *merged(
            _mir_stage(
                lower_x86_mir, arguments=lambda state: (state.layout, state.policy)
            ),
            _mir_stage(
                rewrite_generic_mir,
                arguments=lambda state: (state.layout,),
                keywords=lambda _state: {
                    "merge_store_bytes": 8,
                    "combine_access_bytes": 8,
                    "free_narrow_bits": 32,
                    "cheap_factors": (3, 5, 9),
                    "fold_constant_selects": True,
                    "extend_loads": True,
                    "fold_pointer_offsets": True,
                },
            ),
            _mir_stage(
                lower_wide_integers,
                arguments=lambda state: (state.layout, X86_WIDE_INTEGERS),
                keywords=lambda state: {"parallel_loads": state.options.parallel_loads},
            ),
            _mir_stage(lower_x86_selects, arguments=lambda state: (state.policy,)),
            _mir_stage(split_x86_conditions),
        ),
        *merged(
            _mir_stage(plan_x86_abi),
            _mir_stage(
                legalize_scalar_types,
                arguments=lambda state: (X86_SCALAR_LEGALIZATION, state.layout),
            ),
            _mir_stage(materialize_x86_abi),
            _mir_stage(
                legalize_scalar_operations,
                arguments=lambda _state: (X86_SCALAR_LEGALIZATION,),
            ),
        ),
        Stage(x86_select_instructions, StageContext.mir, execute=_select),
        _mir_stage(x86_combine),
        _mir_stage(x86_split_critical_edges),
        _mir_stage(
            x86_duplicate_return_blocks,
            arguments=lambda state: (
                state.policy.early_tail_duplication,
                state.policy.early_tail_duplication_frame_frequency,
            ),
        ),
        _mir_stage(
            x86_place_operations,
            arguments=lambda state: (state.options.demand_placement,),
        ),
        _mir_stage(
            x86_convert_cmovs,
            arguments=lambda state: (state.policy.cmov_conversion,),
        ),
        _mir_stage(
            x86_schedule,
            arguments=lambda state: (
                state.options.scheduler,
                state.policy,
                state.options.count_clobbers,
            ),
        ),
        _mir_stage(widen_setcc),
        _mir_stage(
            x86_allocate_registers,
            arguments=lambda state: (
                state.policy,
                state.options.regalloc,
                state.options.carry_loop_invariants,
                state.options.regalloc_experiments,
            ),
        ),
        _mir_stage(x86_reconstruct_stack_contents),
        _mir_stage(hoist_edge_moves, keywords=_edge_move_keywords),
        *merged(
            _mir_stage(
                x86_layout_frame,
                arguments=lambda state: (state.policy,),
                keywords=lambda state: {"stack_coloring": state.options.stack_coloring},
            ),
            _mir_stage(x86_prologue_epilogue, arguments=lambda state: (state.policy,)),
        ),
        *merged(
            _mir_stage(x86_late_combine, arguments=lambda state: (state.policy,)),
            _mir_stage(
                x86_duplicate_return_blocks,
                arguments=lambda state: (state.policy.tail_duplication,),
            ),
            _mir_stage(x86_insert_vzeroupper),
            _mir_stage(
                layout_blocks,
                arguments=lambda state: (
                    state.policy.loop_alignment,
                    partial(x86_calls_itself, state.mir()),
                ),
            ),
            _mir_stage(
                x86_duplicate_jump_targets,
                arguments=lambda state: (state.policy.tail_duplication,),
            ),
            _mir_stage(x86_break_false_dependencies),
        ),
        Stage(x86_emit_function, StageContext.mir, execute=_emit),
    )
)


def configured_policy(ctx: X86PipelineOptions, policy: X86Policy) -> X86Policy:
    """Apply explicit driver policy overrides to LLVM or captured MIR input."""

    if not ctx.x86_isel_am_protect:
        policy = replace(policy, isel_am_protect=False)
    if not ctx.select_diamonds:
        policy = replace(policy, select_diamonds=False)
    if not ctx.cmov_conversion:
        policy = replace(policy, cmov_conversion=False)
    if ctx.tls_descriptors:
        policy = replace(policy, tls_descriptors=True)
    if ctx.early_tail_duplication is not None:
        policy = replace(policy, early_tail_duplication=ctx.early_tail_duplication)
    if ctx.tail_duplication is not None:
        policy = replace(policy, tail_duplication=ctx.tail_duplication)
    if ctx.early_tail_duplication_frame_frequency is not None:
        policy = replace(
            policy,
            early_tail_duplication_frame_frequency=(
                ctx.early_tail_duplication_frame_frequency
            ),
        )
    return policy
