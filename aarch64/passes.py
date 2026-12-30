"""Numbered integer pipeline. No strength reduction before transfer."""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import Operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.aggregates import split_aggregates
from isel.cse import cse_constants
from isel.expand import (
    build_constant_operation,
    expand_constant_expression,
    expand_funnel_shift,
    expand_integer_intrinsic,
    expand_minmax,
)
from isel.generic_build import build_constant
from isel.generic_rewrite import R_GEP, R_RELATIVE_LOAD, GenericRewriteContext
from isel.generic_simplify import simplify_legalized_mir
from isel.legalize import legalize_scalar_operations, legalize_scalar_types
from isel.lower_switch import lower_switches
from isel.odd_memory import R_SPLIT_ODD_MEMORY
from isel.phases import GenericPhase
from isel.rewrite import RewriteRule, apply_rewrites, rewrites_of
from isel.rewrite_utils import replace_pure
from isel.switch import SwitchLoweringPolicy
from isel.wide_integers import WideIntegerPolicy, lower_wide_integers
from llvm_ir.constants import Constant, GetElementPtrConstantExpr
from llvm_ir.types import IntegerType
from mir.critical_edges import split_critical_edges
from mir.mifunction import MIFunction
from mir.mioperation import new_mi_operation
from passes.pipeline import Stage, StageRole, number_stages, phase_stages
from passes.refusal import RefusedInputError
from passes.stages import (
    StageContext,
    detach_stage,
    emit_stage,
    select_stage,
    transfer_stage,
)
from regalloc.check import ValueFlowSnapshot
from scheduler.block_layout import layout_blocks
from scheduler.edge_moves import hoist_edge_moves
from scheduler.schedule import schedule_function

from .atomics import ATOMIC_REWRITES
from .boundary import split_aarch64_boundaries
from .emit import aarch64_emit_function
from .flags import reuse_aarch64_flags
from .frame import lower_aarch64_frame
from .gen import instructions as i
from .gen import registers as r
from .leaf import CARRIERS, plan_aarch64_abi
from .memory_calls import lower_aarch64_memory_calls
from .merging import merge_aarch64_blocks
from .moves import expand_aarch64_moves
from .overflow import OVERFLOW_REWRITES
from .pairs import neighbour_key, pair_aarch64_accesses
from .placement import aarch64_place_operations
from .policy import AArch64Policy
from .regalloc import aarch64_allocate_registers, aarch64_pressure_banks
from .select import aarch64_select_instructions, check_aarch64_leaf, native_funnel


@dataclass(slots=True)
class AArch64Options:
    check_regalloc: bool = False
    strip_definitions: bool = False
    value_flow: ValueFlowSnapshot | None = field(default=None, repr=False)


type State = StageContext[AArch64Options, AArch64Policy]


def _policy(function: MIFunction) -> AArch64Policy:
    assert isinstance(function.policy, AArch64Policy)
    return function.policy


def _constant_expression(ctx: GenericRewriteContext, op: Operation) -> bool:
    expr = g.payload(op.results[0])
    if not isinstance(expr, GetElementPtrConstantExpr):
        replacement = expand_constant_expression(op)
        if replacement is None:
            return False
        replace_pure(op, replacement)
        return True
    operands = []
    for value in expr.operands:
        assert isinstance(value, Constant)
        operands.append(build_constant(ctx.function, value))
    replace_pure(op, build_constant_operation(op.block, expr, operands))
    return True


def _split_memory(ctx: GenericRewriteContext, op: Operation) -> bool:
    data = op.results[0] if op.name is ops.I_Load else op.operands[0].value
    typ = g.value_type(data)
    if (
        not isinstance(typ, IntegerType)
        or typ.bits > 64
        or CARRIERS.memory_bits(typ.bits) is not None
    ):
        return False
    access = op.props(ops.MemoryAccessProperties)
    if access.volatile or access.ordering is not None:
        kind = "atomic" if access.ordering is not None else "volatile"
        raise RefusedInputError(
            f"@{ctx.function.name}: cannot split {kind} i{typ.bits} {op.name.name}"
        )
    return R_SPLIT_ODD_MEMORY.callback(ctx, op)


R_CONSTANT_EXPRESSION = RewriteRule(_constant_expression, operations=(ops.I_Constant,))
_ADDRESSES = rewrites_of(
    R_CONSTANT_EXPRESSION,
    R_GEP,
    R_RELATIVE_LOAD,
    RewriteRule(_split_memory, operations=(ops.I_Load, ops.I_Store)),
)


def lower_aarch64_addresses(function: MIFunction) -> None:
    apply_rewrites(
        _ADDRESSES, GenericRewriteContext(function, function.data_layout), fixpoint=True
    )


def _integer_intrinsic(_ctx: GenericRewriteContext, op: Operation) -> bool:
    if g.call_properties(op).bundles:
        return False
    name = op.props(ops.BuiltinCallProperties).callee_name
    if name.startswith(("llvm.fshl.", "llvm.fshr.")):
        if native_funnel(op) is not None:
            return False
        replacement = expand_funnel_shift(op)
    else:
        replacement = expand_minmax(op) or expand_integer_intrinsic(
            op, use_signed_overflow=False
        )
    if replacement is None:
        return False
    replace_pure(op, replacement)
    return True


_INTRINSICS = rewrites_of(
    *ATOMIC_REWRITES,
    *OVERFLOW_REWRITES,
    RewriteRule(
        _integer_intrinsic,
        callee_prefixes=(
            "llvm.ctpop.",
            "llvm.fshl.",
            "llvm.fshr.",
            "llvm.sadd.sat.",
            "llvm.ssub.sat.",
            "llvm.uadd.sat.",
            "llvm.usub.sat.",
            "llvm.smin.",
            "llvm.smax.",
            "llvm.umin.",
            "llvm.umax.",
        ),
    ),
)


def lower_aarch64_intrinsics(function: MIFunction) -> None:
    apply_rewrites(
        _INTRINSICS,
        GenericRewriteContext(function, function.data_layout),
        fixpoint=True,
    )


# SMULH gives the high limb of a product of two sign-extended limbs.
_WIDE_INTEGERS = WideIntegerPolicy(carry_operations=True, signed_high=True)

_SWITCH_POLICY = SwitchLoweringPolicy(
    # Counted in clusters as LLVM does; llc makes a table of ten cases.
    min_jump_table_cases=10,
    allow_bit_tests=False,
    allow_value_tables=False,
    allow_packed_values=False,
    allow_affine_values=False,
    allow_constant_results=False,
)


def aarch64_split_critical_edges(function: MIFunction) -> None:
    for block in split_critical_edges(function):
        new_mi_operation(i.I_B, block)


def _compare_branch(_producer: Operation, branch: Operation) -> bool:
    # The sole operand of Bcc is the NZCV definition.
    return branch.name is i.I_Bcc


def _schedule_keywords(state: State) -> dict[str, object]:
    # The bank only budgets the neighbours; the walk ignores it, as before.
    return {
        "pressure_banks": aarch64_pressure_banks(state.mir()),
        "carried_readers_unreached": False,
        "neighbour_key": neighbour_key,
    }


def pipeline_stages() -> tuple[Stage[State], ...]:
    return _PIPELINE


_PIPELINE: tuple[Stage[State], ...] = number_stages(
    (
        detach_stage(),
        transfer_stage(
            lambda _: {"simplify": True},
            lambda _, p: p,
            lambda: PHASE_STAGES,
            lambda state: state.options.strip_definitions,
        ),
        Stage(split_aarch64_boundaries, StageContext.mir),
        Stage(split_aggregates, StageContext.mir, phase=GenericPhase.AGGREGATES_SPLIT),
        Stage(lower_aarch64_addresses, StageContext.mir),
        Stage(lower_aarch64_intrinsics, StageContext.mir),
        Stage(lower_switches, StageContext.mir, lambda _: (_SWITCH_POLICY,)),
        Stage(lower_aarch64_memory_calls, StageContext.mir),
        Stage(check_aarch64_leaf, StageContext.mir, phase=GenericPhase.VECTOR_PIECES),
        Stage(cse_constants, StageContext.mir),
        Stage(
            lower_wide_integers,
            StageContext.mir,
            lambda _: (_WIDE_INTEGERS,),
            phase=GenericPhase.WIDE_INTEGERS_LOWERED,
        ),
        Stage(plan_aarch64_abi, StageContext.mir, role=StageRole.PLAN_ABI),
        Stage(
            legalize_scalar_types,
            StageContext.mir,
            lambda _: (CARRIERS,),
            phase=GenericPhase.SCALAR_CARRIERS,
        ),
        Stage(legalize_scalar_operations, StageContext.mir, lambda _: (CARRIERS,)),
        Stage(simplify_legalized_mir, StageContext.mir, lambda _: (CARRIERS,)),
        select_stage(aarch64_select_instructions, _policy),
        Stage(aarch64_split_critical_edges, StageContext.mir),
        Stage(aarch64_place_operations, StageContext.mir),
        Stage(
            schedule_function,
            StageContext.mir,
            lambda _: (frozenset({r.R_NZCV}),),
            keywords=_schedule_keywords,
            full_after=True,
        ),
        Stage(reuse_aarch64_flags, StageContext.mir),
        Stage(
            aarch64_allocate_registers,
            StageContext.mir,
            role=StageRole.CLASSES_FINAL,
            full_after=True,
        ),
        Stage(
            hoist_edge_moves,
            StageContext.mir,
            keywords=lambda _: {"should_schedule_adjacent": _compare_branch},
        ),
        Stage(expand_aarch64_moves, StageContext.mir),
        Stage(lower_aarch64_frame, StageContext.mir, full_after=True),
        Stage(pair_aarch64_accesses, StageContext.mir),
        Stage(merge_aarch64_blocks, StageContext.mir),
        Stage(layout_blocks, StageContext.mir, full_after=True),
        emit_stage(aarch64_emit_function),
    )
)
PHASE_STAGES = phase_stages(_PIPELINE)
