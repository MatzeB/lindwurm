"""x86 compilation pipeline, execution options, and target pass adapters.

pipeline_stages() describes LLVM preparation through assembly emission using
passes.pipeline's generic descriptors. StageContext carries only compilation
state and options; the driver supplies emission and owns capture, output and
verification hooks. configured_policy() applies the same overrides to LLVM and
standalone MIR input. See doc/passes.md for boundary and verification behavior.
"""

from __future__ import annotations

from collections.abc import Callable, Mapping
from dataclasses import dataclass, field, replace
from functools import partial
from math import inf
from typing import Literal, cast

from analysis.block_frequency import BlockFrequencyInfo, compute_block_frequencies
from asm_emit.elf_sections import SectionOptions, function_section_prefix
from graph.loops import LoopInfo, compute_loopinfo
from ir.ir import (
    Block,
    BlockEdge,
    Operation,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir_transform.placement import place_operations
from ir_transform.reassociate import reassociate_scheduled
from isel.aggregates import split_aggregates
from isel.cse import cse_constants
from isel.debug_records import detach_debug_records
from isel.generic_simplify import simplify_legalized_mir
from isel.guarded_loads import sink_guarded_loads
from isel.legalize import legalize_scalar_operations, legalize_scalar_types
from isel.llvm2mir import llvm2mir
from isel.memory_disambiguate import DisambiguationPolicy
from isel.metadata import MetadataValueIndex
from isel.phases import GenericPhase
from isel.pseudo_probes import detach_pseudo_probes
from isel.tail_returns import duplicate_returns_for_tail_calls
from isel.unread_loads import remove_unread_loads
from isel.vector_constants import expand_vector_constants
from isel.wide_integers import lower_wide_integers
from llvm_ir.basic_block import BasicBlock
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function as LLVMFunction
from llvm_ir.target import ObjectFormat
from llvm_ir.transform import strip_definition
from mir import analyses
from mir.arbitrary import localize_unallocated_arbitrary
from mir.branch_probability import mir_branch_probabilities
from mir.critical_edges import split_critical_edges, split_edges
from mir.emitted_blocks import emits_nothing
from mir.mifunction import COLD, REGISTERS_ASSIGNED, FunctionDebug, MIFunction
from mir.mimodule import MIModule
from mir.mioperation import IS_CALL, ControlFlowShape, MIOperationName
from mir.pseudo_probe import PseudoProbe
from passes.analysis import AnalysisManager
from passes.pipeline import Stage, number_stages, phase_stages
from passes.run import (
    PassRunContext,
    managed_pass,
    run_named_pass,
    run_pass_transform,
)
from regalloc.stack_ssa import remove_stack_contents
from scheduler.block_layout import LayoutTies, layout_blocks
from scheduler.block_merging import CommonTails, merge_identical_blocks
from scheduler.edge_moves import hoist_edge_moves
from scheduler.flag_producers import hoist_flag_producers
from scheduler.pressure import PressureScheduleStatistics, schedule_pressure
from scheduler.schedule import (
    check_unspillable_register_lifetimes,
    schedule_function,
)
from scheduler.tail_duplication import (
    duplicate_branch_tails,
    duplicate_indirect_branches,
    duplicate_jump_targets,
    duplicate_return_blocks,
    duplicate_return_targets,
)
from x86.cmov_conversion import x86_convert_cmovs
from x86.combine import x86_combine
from x86.cse import X86CSE
from x86.emit import x86_emit_function
from x86.entry_alignment import x86_align_hot_entry
from x86.evex import x86_use_evex_forms
from x86.false_dependencies import x86_break_false_dependencies
from x86.flags import (
    fold_compared_loads,
    recompute_flags,
    x86_prepare_flag_rematerialization,
)
from x86.frame import x86_layout_frame
from x86.gen.instructions import (
    I_JCC_1,
    I_RET64,
    I_CALL64pcrel32,
    I_CALL64pcrel32_INVOKE,
    I_TEST8ri,
    I_TEST16ri,
    I_TEST32ri,
    I_TEST64ri32,
)
from x86.gen.registers import R_RBP, R_RSP
from x86.instruction_lists import REGISTER_EXTENSIONS
from x86.isel import x86_select_instructions
from x86.isel.abi_phases import materialize_x86_abi, plan_x86_abi
from x86.isel.boundary_values import legalize_boundary_values
from x86.isel.branch_conditions import split_x86_conditions
from x86.isel.call_rewrites import x86_rewrite_libcalls, x86_rewrite_memory_calls
from x86.isel.legalize import (
    X86_SCALAR_LEGALIZATION,
    X86_WIDE_INTEGERS,
)
from x86.isel.lower_generic import lower_x86_mir
from x86.isel.lower_selects import lower_x86_selects
from x86.isel.lower_switch import lower_x86_switches
from x86.isel.vector_legalize import legalize_x86_vectors
from x86.isel.wide_intrinsics import parallel_wide_intrinsics
from x86.late_combine import x86_late_combine
from x86.latency import instruction_latency
from x86.loop_alignment import small_loop_size
from x86.loop_order import x86_order_loop_bodies
from x86.macro_fusion import X86MacroFusion
from x86.mutate import can_commute, fold_constant_loads, make_jump
from x86.operands import DirectCallProperties
from x86.placement import clone_properties, localize_fixed_addresses
from x86.policy import X86Policy, cold_policy, function_policy, policy_attribute
from x86.prologue_epilogue import x86_prologue_epilogue
from x86.reassociation import X86_REASSOCIATION
from x86.regalloc import UNSPILLABLE_REGISTERS, x86_allocate_registers
from x86.register_pressure import x86_pressure_banks
from x86.setcc import widen_setcc
from x86.setcc_spill import store_spilled_setcc
from x86.stack_protector import x86_protect_stack
from x86.stack_ssa import x86_reconstruct_stack_contents
from x86.strength_reduction import x86_strength_reduce
from x86.unwind import unwind_entry_states, unwind_state_after
from x86.vzeroupper import x86_insert_vzeroupper
from x86.zero_call_used_regs import x86_zero_call_used_registers


def x86_split_critical_edges(function: MIFunction) -> None:
    """Give edge transfers room, including after invoke clobbers."""
    blocks = split_critical_edges(function)
    invoke_edges: list[BlockEdge] = []
    for block in function:
        if not block.operations:
            continue
        name = block.terminator().name
        if not isinstance(name, MIOperationName):
            continue
        if name.control_flow is ControlFlowShape.INVOKE and block.outs[0].operands:
            # Edge copies run before their source terminator. A normal invoke
            # edge needs its own block even with a single predecessor, so a
            # copy into a caller-saved register runs after the call clobbers it.
            # An already split edge has no operands left on the invoke itself.
            invoke_edges.append(block.outs[0])
        elif name.control_flow is ControlFlowShape.ASM_GOTO:
            # The same for every edge of inline assembly that may jump: its
            # results and clobbers are behind the template.
            invoke_edges.extend(edge for edge in block.outs if edge.operands)
    blocks.extend(split_edges(function, invoke_edges))
    for block in blocks:
        make_jump(block)


@managed_pass
def x86_duplicate_return_blocks(
    function: MIFunction,
    limit: int,
    frame_frequency: float = 0.0,
    *,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    """Copy small blocks that leave the function into the predecessors that
    jump to them: before register allocation those with several such
    predecessors, whose copies return what each path brings in place; after
    it any, through the jump-only blocks that layout forwards."""
    if function.has_property(REGISTERS_ASSIGNED):
        if not duplicate_return_blocks(function, clone_properties, limit, am=am):
            analyses.preserve_flow(am)
        localize_unallocated_arbitrary(function)
        return
    # A function with calls most likely saves registers, and each copy of
    # a return gets its own epilogue then.
    calls = any(
        operation.name.has_trait(IS_CALL)
        for block in function.blocks
        for operation in block.operations
    )
    changed = duplicate_return_blocks(
        function,
        clone_properties,
        limit,
        min_predecessors=2,
        min_frequency=frame_frequency if calls else 0.0,
        calls=False,
        am=am,
    )
    if not changed:
        analyses.preserve_flow(am)


def _visits(
    loops: LoopInfo[Block], frequencies: BlockFrequencyInfo[Block], block: Block
) -> float:
    loop = loops.node2loop.get(block)
    if loop is None or loop.depth:
        return inf
    return frequencies.frequency(block)


def _block_visits(function: MIFunction) -> Callable[[Block], float]:
    """How often each block runs per call of `function` by the static
    frequencies: at most once outside loops, and unknown in them, where the
    estimate may be off by a trip count."""
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    frequencies = compute_block_frequencies(loops, mir_branch_probabilities(loops))
    return partial(_visits, loops, frequencies)


@managed_pass
def x86_merge_identical_blocks(
    function: MIFunction,
    enabled: bool = True,
    common_tails: int = 0,
    common_tail_frequency: float = 0.0,
    *,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    """Keep one copy of the blocks that emit the same instructions, lead to
    the same blocks and are described the same to the unwinder; of blocks
    that only end the same, one copy of at least `common_tails` such
    instructions for those that run at most `common_tail_frequency` times
    per call."""
    if not enabled:
        if am is not None:
            am.mark_all_analyses_preserved()
        return
    tails = None
    if common_tails > 0:
        tails = CommonTails(
            common_tails,
            common_tail_frequency,
            partial(_block_visits, function),
            unwind_state_after,
            make_jump,
        )
    removed = merge_identical_blocks(
        function, partial(unwind_entry_states, function), tails, make_jump=make_jump
    )
    if not removed:
        analyses.preserve_flow(am)


def x86_duplicate_branch_tails(function: MIFunction, limit: int, share: float) -> None:
    """After layout, copy each small block in a loop that ends in a
    conditional branch into the predecessors that jump to it and run at
    least `share` times as often.

    The contents of stack slots end here (mir/stack_model.py): late combining
    and block merging, which read them, have run. Copying a loop header makes
    its values, one per slot the loop stores to, need an argument in every
    join behind it."""
    remove_stack_contents(function)
    duplicate_branch_tails(function, clone_properties, limit, share)
    localize_unallocated_arbitrary(function)


def x86_duplicate_jump_targets(function: MIFunction, limit: int) -> None:
    """After layout, copy each small block that jumps on in place of a jump
    to it that layout left taken."""
    duplicate_jump_targets(function, clone_properties, limit)
    localize_unallocated_arbitrary(function)


def _bare_return(block: Block) -> bool:
    """Whether `block` emits nothing but a `ret`: one byte, where a jump
    takes two or five, and nothing the unwinder needs a row for."""
    emitted = [
        operation for operation in block.operations if not emits_nothing(operation)
    ]
    return len(emitted) == 1 and emitted[0].name is I_RET64


def x86_duplicate_bare_returns(function: MIFunction, enabled: bool) -> None:
    """After layout, copy a block of a lone `ret` in place of each jump to
    it that layout left taken, in code compiled for size."""
    if enabled:
        duplicate_return_targets(function, clone_properties, _bare_return)


@managed_pass
def x86_duplicate_indirect_branches(
    function: MIFunction,
    limit: int = 10,
    *,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    """Copy computed-goto tails once their register and frame work is fixed."""
    if not duplicate_indirect_branches(function, clone_properties, limit):
        analyses.preserve_flow(am)
    localize_unallocated_arbitrary(function)


# Register sign extensions: what placement's CSE offers again to the copies it
# declined to merge with before (doc/x86_placement.md).
_SIGN_EXTENSIONS = frozenset(
    name for name, (_, signed, _) in REGISTER_EXTENSIONS.items() if signed
)


def _is_sign_extension(operation: Operation) -> bool:
    return operation.name in _SIGN_EXTENSIONS


# The folds after placement that `--no-place-fold` can turn off one by one
# (doc/x86_placement.md): a vector pool constant's sole reader in its block,
# a scalar one's, the readers of a scalar one in loops with XMM clobbers, and
# a comparison that alone reads a load.
PLACE_FOLDS = ("vector", "scalar-local", "scalar-loop", "compare")


# Division and square root: what stays above a call to overlap with it.
_LONG_LATENCY = 10


def _is_long_latency(operation: Operation) -> bool:
    return instruction_latency(operation) >= _LONG_LATENCY


@managed_pass
def x86_place_operations(
    function: MIFunction,
    demand_placement: bool = False,
    disabled_folds: frozenset[str] = frozenset(),
    merge_arguments: bool = False,
    *,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    """Place operations (ir_transform/placement.py), then fold the vector
    constants that ended up next to their only user into it
    (`fold_constant_loads()`, doc/x86_placement.md), and the loads whose
    only reader is a comparison there (`fold_compared_loads()`).
    `disabled_folds` names those of `PLACE_FOLDS` not to make."""
    analyses.preserve_flow(am)
    place_operations(
        function,
        UNSPILLABLE_REGISTERS,
        X86CSE(),
        am=am,
        demand_placement=demand_placement,
        clone_properties=clone_properties,
        reconsider=_is_sign_extension,
        merge_arguments=merge_arguments,
        long_latency=_is_long_latency,
    )
    fold_constant_loads(
        function,
        vector="vector" not in disabled_folds,
        scalar_local="scalar-local" not in disabled_folds,
        scalar_loop="scalar-loop" not in disabled_folds,
    )
    if "compare" not in disabled_folds:
        fold_compared_loads(function)
    localize_fixed_addresses(function)


@managed_pass
def x86_schedule(
    function: MIFunction,
    scheduler: Literal["current", "pressure"] = "pressure",
    policy: X86Policy | None = None,
    statistics: PressureScheduleStatistics | None = None,
    carried_readers_unreached: bool = True,
    *,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    """Schedule each block: libfirm's normal scheduler, then, by default, the
    pressure scheduler on its result (doc/scheduling.md); what that did is
    added to `statistics` where given. `carried_readers_unreached` is that of
    schedule_function()."""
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
        am=am,
        prepare_rematerialization=x86_prepare_flag_rematerialization,
        across_edges=True,
        single_registers=reserved,
        # The pressure scheduler clusters the requested pairs itself, before
        # and after its search.
        should_schedule_adjacent=adjacency if scheduler == "current" else None,
        pressure_banks=banks,
        carried_readers_unreached=carried_readers_unreached,
        clone_properties=clone_properties,
    )
    if scheduler == "pressure":
        schedule_pressure(
            function,
            banks,
            UNSPILLABLE_REGISTERS | reserved,
            should_schedule_adjacent=adjacency,
            can_commute=can_commute,
            rebase_read=fusion.rebase_read if fusion.enabled else None,
            statistics=statistics,
        )
    else:
        assert scheduler == "current"
    hoist_flag_producers(function, UNSPILLABLE_REGISTERS, adjacency)
    if scheduler == "pressure":
        check_unspillable_register_lifetimes(
            function, UNSPILLABLE_REGISTERS, across_edges=True
        )
    analyses.preserve_flow(am)


def x86_calls_itself(function: MIFunction, operation: Operation) -> bool:
    """Whether `operation` is a direct call of `function`."""
    name = operation.name
    if name is not I_CALL64pcrel32 and name is not I_CALL64pcrel32_INVOKE:
        return False
    destination = cast(DirectCallProperties, operation.properties).dst
    return destination.symbol_or_stackaddress == function.name


_MASK_TESTS = frozenset((I_TEST8ri, I_TEST16ri, I_TEST32ri, I_TEST64ri32))


def x86_tested_value(block: Block) -> Value | None:
    """The register whose bits `block`'s conditional branch tests with a
    mask (`TEST reg, imm`), for block layout's test chains; None otherwise."""
    terminator = block.terminator()
    if terminator.name is not I_JCC_1:
        return None
    producer = terminator.operands[0].value.owner
    if not isinstance(producer, Operation) or producer.name not in _MASK_TESTS:
        return None
    return producer.operands[0].value


@dataclass(slots=True, kw_only=True)
class X86PipelineOptions:
    """Driver overrides and execution options shared by LLVM and MIR input."""

    demand_placement: bool = False
    # Replace block arguments that hold what another value holds, after
    # placement's CSE (mir/equal_arguments.py).
    merge_equal_arguments: bool = True
    # Folds after placement to leave out, of PLACE_FOLDS.
    disabled_place_folds: frozenset[str] = frozenset()
    carry_loop_invariants: bool = True
    check_regalloc: bool = False
    verify_each: bool = False
    # Default-off allocator alternatives (doc/regalloc_ideas.md).
    regalloc_experiments: frozenset[str] = frozenset()
    scheduler: Literal["current", "pressure"] = "pressure"
    # Leave readers of a carried value that its next value depends on, and
    # that would leave more values waiting than a register bank holds, where
    # the normal scheduler's own order puts them (scheduler/schedule.py).
    carried_readers_unreached: bool = True
    # Where the pressure scheduler adds what it did.
    schedule_statistics: PressureScheduleStatistics | None = None
    parallel_loads: bool = True
    remove_unread: bool = True
    constant_load_state: bool = True
    pure_call_state: bool = True
    safe_div_state: bool = True
    fixed_alloca_state: bool = True
    no_code_intrinsic_state: bool = True
    parallel_read_calls: bool = True
    select_diamonds: bool = True
    x86_isel_am_protect: bool = True
    x86_isel_am_latency_folds: bool = True
    x86_stack_argument_homes: bool = False
    # None: the policy's choice for the tuning CPU.
    loop_latency_order: bool | None = None
    cmov_conversion: bool = True
    merge_blocks: bool = True
    layout_ties: LayoutTies = LayoutTies.LADDERS
    align_loops: int = 0
    line_run_rounds: int | None = None
    line_run_entry_jump: int | None = None
    trap_unreachable: bool = False
    prologue_spill_pushes: bool = True
    compact_frame: bool = False
    # Reassociate scheduled sums for the critical path
    # (ir_transform/reassociate.py).
    reassociate: bool = True
    # Also swaps that keep a register busy longer, where the block's
    # pressure fits (ir_transform/reassociate.py).
    reassociate_lengthen: bool = True
    tls_descriptors: bool = False
    static_relocation: bool = False
    section_options: SectionOptions = field(default_factory=SectionOptions)
    early_tail_duplication: int | None = None
    tail_duplication: int | None = None
    branch_tail_duplication: int | None = None
    early_tail_duplication_frame_frequency: float | None = None
    common_tails: int | None = None
    common_tail_frequency: float | None = None
    stack_coloring: bool = True
    # Replaces the policy's memory query proofs and limits when given.
    disambiguation: DisambiguationPolicy | None = None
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
    # What the debug records said, which the first stage takes off the
    # LLVM function and the transfer puts on the MIR function.
    debug: FunctionDebug | None = None
    detached_debug: bool = False
    # The blocks' pseudo probes, which the first stage takes off the IR.
    probes: Mapping[BasicBlock, tuple[PseudoProbe, ...]] | None = None
    metadata_index: MetadataValueIndex | None = field(default=None, repr=False)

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
        parallel_memory_free_intrinsics=parallel_wide_intrinsics(state.policy.features),
        section_prefix=(
            function_section_prefix
            if state.options.section_options.enabled
            and state.policy.object_format is ObjectFormat.ELF
            else None
        ),
        simplify=True,
        probes=state.probes,
    )
    if state.mir().has_property(COLD):
        state.policy = cold_policy(state.policy)
    state.mir().policy = state.policy
    state.mir().phase_stages = PHASE_STAGES
    if state.detached_debug:
        state.mir().debug = state.debug
    if state.options.strip_definitions:
        # What follows reads MIR: whatever still reaches the LLVM function
        # finds a declaration (doc/mir_self_contained.md).
        strip_definition(state.llvm())


def _detach_debug(ctx: PassRunContext, state: StageContext) -> None:
    run_named_pass(
        ctx, detach_debug_records, state.llvm(), partial(_store_debug, state)
    )


def _store_debug(state: StageContext) -> None:
    # Before the debug records: a probe's location alone does not put a
    # function into the debug information.
    state.probes = detach_pseudo_probes(state.llvm())
    state.debug = detach_debug_records(state.llvm())
    state.detached_debug = True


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
    *,
    full_before: bool = False,
    full_after: bool = False,
    phase: GenericPhase | None = None,
) -> Stage[StageContext]:
    return Stage(
        function,
        StageContext.mir,
        arguments=arguments,
        keywords=keywords,
        full_before=full_before,
        full_after=full_after,
        phase=phase,
    )


def pipeline_stages() -> tuple[Stage[StageContext], ...]:
    """Ordered, named stages; repeated passes retain their normal hook names."""
    return _PIPELINE


_PIPELINE: tuple[Stage[StageContext], ...] = number_stages(
    (
        Stage(detach_debug_records, StageContext.llvm, execute=_detach_debug),
        Stage(x86_protect_stack, StageContext.llvm),
        Stage(
            x86_strength_reduce,
            StageContext.llvm,
            arguments=lambda state: (state.policy, state.metadata_index),
        ),
        Stage(
            llvm2mir,
            StageContext.llvm,
            execute=_transfer,
            full_after=True,
            phase=GenericPhase.TRANSFERRED,
        ),
        _mir_stage(
            x86_rewrite_libcalls,
            arguments=lambda state: (state.policy,),
        ),
        _mir_stage(expand_vector_constants),
        _mir_stage(duplicate_returns_for_tail_calls),
        _mir_stage(legalize_boundary_values, arguments=lambda state: (state.policy,)),
        _mir_stage(
            split_aggregates,
            keywords=lambda state: {"parallel_loads": state.options.parallel_loads},
            phase=GenericPhase.AGGREGATES_SPLIT,
        ),
        _mir_stage(
            x86_rewrite_memory_calls,
            arguments=lambda state: (state.policy, state.options.parallel_loads),
        ),
        _mir_stage(
            legalize_x86_vectors,
            arguments=lambda state: (state.policy,),
            keywords=lambda state: {"parallel_loads": state.options.parallel_loads},
            phase=GenericPhase.VECTOR_PIECES,
        ),
        _mir_stage(
            remove_unread_loads,
            keywords=lambda state: {"enabled": state.options.remove_unread},
        ),
        _mir_stage(cse_constants),
        _mir_stage(lower_x86_switches, arguments=lambda state: (state.policy,)),
        _mir_stage(lower_x86_mir, arguments=lambda state: (state.policy,)),
        _mir_stage(
            lower_wide_integers,
            arguments=lambda _state: (X86_WIDE_INTEGERS,),
            keywords=lambda state: {"parallel_loads": state.options.parallel_loads},
            phase=GenericPhase.WIDE_INTEGERS_LOWERED,
        ),
        _mir_stage(lower_x86_selects, arguments=lambda state: (state.policy,)),
        _mir_stage(split_x86_conditions),
        _mir_stage(plan_x86_abi),
        _mir_stage(
            legalize_scalar_types,
            arguments=lambda _state: (X86_SCALAR_LEGALIZATION,),
            phase=GenericPhase.SCALAR_CARRIERS,
        ),
        _mir_stage(materialize_x86_abi),
        _mir_stage(
            legalize_scalar_operations,
            arguments=lambda _state: (X86_SCALAR_LEGALIZATION,),
        ),
        _mir_stage(
            sink_guarded_loads,
            arguments=lambda state: (state.policy.disambiguation,),
        ),
        _mir_stage(
            simplify_legalized_mir,
            arguments=lambda _state: (X86_SCALAR_LEGALIZATION,),
            keywords=lambda state: {"remove_unread": state.options.remove_unread},
        ),
        Stage(
            x86_select_instructions, StageContext.mir, execute=_select, full_after=True
        ),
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
            arguments=lambda state: (
                state.options.demand_placement,
                state.options.disabled_place_folds,
                state.options.merge_equal_arguments,
            ),
        ),
        _mir_stage(
            x86_convert_cmovs,
            arguments=lambda state: (state.policy.cmov_conversion,),
        ),
        _mir_stage(
            x86_schedule,
            full_before=True,
            full_after=True,
            arguments=lambda state: (
                state.options.scheduler,
                state.policy,
                state.options.schedule_statistics,
                state.options.carried_readers_unreached,
            ),
        ),
        _mir_stage(
            reassociate_scheduled,
            arguments=lambda state: (
                X86_REASSOCIATION,
                state.options.reassociate,
                state.options.reassociate_lengthen,
            ),
        ),
        _mir_stage(widen_setcc),
        _mir_stage(
            x86_allocate_registers,
            full_after=True,
            arguments=lambda state: (
                state.policy,
                state.options.carry_loop_invariants,
                state.options.regalloc_experiments,
                state.options.check_regalloc or state.options.verify_each,
            ),
        ),
        _mir_stage(x86_reconstruct_stack_contents),
        _mir_stage(hoist_edge_moves, keywords=_edge_move_keywords),
        _mir_stage(store_spilled_setcc),
        _mir_stage(
            x86_layout_frame,
            arguments=lambda state: (state.policy,),
            keywords=lambda state: {"stack_coloring": state.options.stack_coloring},
        ),
        _mir_stage(
            x86_prologue_epilogue,
            full_after=True,
            arguments=lambda state: (state.policy,),
        ),
        _mir_stage(
            x86_duplicate_indirect_branches,
            arguments=lambda state: (state.policy.indirect_tail_duplication,),
        ),
        _mir_stage(x86_late_combine, arguments=lambda state: (state.policy,)),
        _mir_stage(
            x86_duplicate_return_blocks,
            arguments=lambda state: (state.policy.tail_duplication,),
        ),
        _mir_stage(x86_insert_vzeroupper),
        _mir_stage(
            x86_merge_identical_blocks,
            arguments=lambda state: (
                state.policy.merge_blocks,
                state.policy.common_tails,
                state.policy.common_tail_frequency,
            ),
        ),
        _mir_stage(
            layout_blocks,
            arguments=lambda state: (
                state.policy.loop_alignment,
                partial(x86_calls_itself, state.mir()),
                state.policy.small_loop_alignment,
                small_loop_size,
                state.policy.layout_ties,
                x86_tested_value,
                state.policy.line_runs,
                state.policy.line_run_rounds,
            ),
        ),
        _mir_stage(
            x86_duplicate_branch_tails,
            arguments=lambda state: (
                state.policy.branch_tail_duplication,
                state.policy.branch_tail_share,
            ),
        ),
        _mir_stage(
            x86_duplicate_jump_targets,
            arguments=lambda state: (state.policy.tail_duplication,),
        ),
        _mir_stage(
            x86_duplicate_bare_returns,
            arguments=lambda state: (state.policy.bare_return_copies,),
        ),
        _mir_stage(x86_order_loop_bodies, arguments=lambda state: (state.policy,)),
        _mir_stage(x86_break_false_dependencies),
        _mir_stage(x86_zero_call_used_registers),
        _mir_stage(x86_use_evex_forms, arguments=lambda state: (state.policy,)),
        _mir_stage(
            x86_align_hot_entry,
            full_after=True,
            arguments=lambda state: (state.policy.function_alignment,),
        ),
        Stage(x86_emit_function, StageContext.mir, execute=_emit, full_before=True),
    )
)

# The stage that establishes each phase of generic MIR, by its short name,
# for the messages of the phase checks.
PHASE_STAGES = phase_stages(_PIPELINE)


def configured_policy(ctx: X86PipelineOptions, policy: X86Policy) -> X86Policy:
    """Apply explicit driver policy overrides to LLVM or captured MIR input."""

    if not ctx.x86_isel_am_protect:
        policy = replace(policy, isel_am_protect=False)
    if not ctx.x86_isel_am_latency_folds:
        policy = replace(policy, isel_am_latency_folds=False)
    if ctx.x86_stack_argument_homes:
        policy = replace(policy, stack_argument_homes=True)
    if ctx.loop_latency_order is not None:
        policy = replace(policy, loop_latency_order=ctx.loop_latency_order)
    if not ctx.select_diamonds:
        policy = replace(policy, select_diamonds=False)
    if not ctx.cmov_conversion:
        policy = replace(policy, cmov_conversion=False)
    if not ctx.merge_blocks:
        policy = replace(policy, merge_blocks=False)
    if ctx.layout_ties is not LayoutTies.LADDERS:
        policy = replace(policy, layout_ties=ctx.layout_ties)
    if ctx.align_loops and policy.loop_alignment > 1:
        policy = replace(
            policy,
            loop_alignment=ctx.align_loops,
            small_loop_alignment=ctx.align_loops,
            line_runs=False,
        )
    if ctx.line_run_rounds is not None:
        policy = replace(policy, line_run_rounds=ctx.line_run_rounds)
    if ctx.line_run_entry_jump is not None:
        policy = replace(policy, line_run_entry_jump=ctx.line_run_entry_jump)
    if ctx.trap_unreachable:
        policy = replace(policy, trap_unreachable=True)
    if not ctx.prologue_spill_pushes:
        policy = replace(policy, prologue_spill_pushes=False)
    if ctx.compact_frame:
        policy = replace(policy, compact_frame=True)
    if ctx.tls_descriptors:
        policy = replace(policy, tls_descriptors=True)
    if ctx.static_relocation and policy.object_format is ObjectFormat.ELF:
        policy = replace(policy, static_relocation=True)
    if ctx.early_tail_duplication is not None:
        policy = replace(policy, early_tail_duplication=ctx.early_tail_duplication)
    if ctx.tail_duplication is not None:
        policy = replace(policy, tail_duplication=ctx.tail_duplication)
    if ctx.branch_tail_duplication is not None:
        policy = replace(policy, branch_tail_duplication=ctx.branch_tail_duplication)
    if ctx.early_tail_duplication_frame_frequency is not None:
        policy = replace(
            policy,
            early_tail_duplication_frame_frequency=(
                ctx.early_tail_duplication_frame_frequency
            ),
        )
    if ctx.common_tails is not None:
        policy = replace(policy, common_tails=ctx.common_tails)
    if ctx.common_tail_frequency is not None:
        policy = replace(policy, common_tail_frequency=ctx.common_tail_frequency)
    if ctx.disambiguation is not None:
        policy = replace(policy, disambiguation=ctx.disambiguation)
    return policy
