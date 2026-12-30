"""Pressure counts live values and the registers an instruction reserves."""

from __future__ import annotations

from dataclasses import dataclass
from io import StringIO

import pytest

from analysis.register_pressure import (
    RegisterPressure,
    compute_register_pressure,
    instruction_pressure,
    pressure_steps,
)
from ir.ir import Block, Operation, Value
from llvm_parse.parser import parse
from mir.arbitrary import ARBITRARY, ArbitraryProperties
from mir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction, set_value_name
from mir.mioperation import (
    MI_CLOBBERS,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationProperties,
    OperandConstraintType,
    RegisterClassOperand,
    RegisterClassResult,
    ResultConstraintType,
    add_mi_operand,
    mioperation_name,
    operand_constraints,
)
from mir.mistate import type_state
from passes.driver import cg_function
from passes.run import PassRunContext, pass_name
from regalloc.liveness import LiveValues, liveness_step_backward
from scheduler.pressure import PressureScheduleStatistics
from x86.driver import context as x86_context
from x86.gen.instructions import I_CDQ
from x86.gen.registers import (
    CLS_FR32,
    CLS_FR64,
    CLS_GR8,
    CLS_GR32,
    CLS_GR64,
    CLS_VR128,
    R_EAX,
    R_EFLAGS,
    R_RAX,
    R_RCX,
    R_RDX,
    R_RSP,
)
from x86.operands import add_reg_op, add_reg_res
from x86.passes import x86_schedule
from x86.policy import DEFAULT_POLICY, decide_frame_pointer
from x86.register_pressure import x86_register_pressure


@dataclass(slots=True)
class _ClobberProperties(MIOperationProperties):
    clobbers: int = 0


OP = mioperation_name("op", "", _ClobberProperties, (MI_CLOBBERS,))


def _function(*names: str) -> tuple[MIFunction, list[Block]]:
    fn = MIFunction(None)
    fn.add_property(SCHEDULED)
    fn.policy = decide_frame_pointer(fn, DEFAULT_POLICY)
    for name in names:
        block = Block(parent=fn)
        set_value_name(block, name)
        fn.blocks.append(block)
    return fn, fn.blocks


def _op(
    block: Block,
    reads: tuple[tuple[Value, OperandConstraintType], ...] = (),
    results: tuple[ResultConstraintType, ...] = (),
    clobbers: int = 0,
) -> Operation:
    op = Operation(OP, block, _ClobberProperties(clobbers=clobbers))
    block.operations.append(op)
    for value, constraint in reads:
        add_mi_operand(op, constraint, value)
    for constraint in results:
        op.add_result(constraint)
    return op


def _use(block: Block, *values: Value) -> Operation:
    reads: list[tuple[Value, OperandConstraintType]] = []
    for value in values:
        match value.type:
            case FixedRegisterResult(register=register):
                constraint = FixedRegisterOperand(register)
            case RegisterClassResult(register_class=cls):
                constraint = RegisterClassOperand(cls)
            case _:
                constraint = type_state
        reads.append((value, constraint))
    return _op(block, tuple(reads))


def test_banks_combine_widths_and_ignore_state_flags_and_stack_pointer() -> None:
    fn, (block,) = _function("entry")
    values = [
        block.add_argument(RegisterClassResult(cls))
        for cls in (CLS_GR8, CLS_GR32, CLS_GR64, CLS_FR32, CLS_FR64, CLS_VR128)
    ]
    values.extend(
        block.add_argument(FixedRegisterResult(reg)) for reg in (R_EFLAGS, R_RSP)
    )
    values.append(block.add_argument(type_state))
    _use(block, *values)
    report = x86_register_pressure(fn)
    assert report.maximum == {"GPR": 3, "XMM": 3}
    assert [len(bank.registers) for bank in report.banks] == [15, 16]


@pytest.mark.parametrize("same_register,expected", [(True, 1), (False, 2)])
def test_dying_fixed_input_can_only_reuse_an_alias(
    same_register: bool, expected: int
) -> None:
    fn, (block,) = _function("entry")
    value = block.add_argument(RegisterClassResult(CLS_GR64))
    op = _op(
        block,
        ((value, FixedRegisterOperand(R_EAX)),),
        (FixedRegisterResult(R_RAX if same_register else R_RDX),),
    )
    # Even a dead output needs a register while the instruction executes.
    report = x86_register_pressure(fn)
    assert report.maximum["GPR"] == expected
    assert report.blocks[block]["GPR"].operation is op


def test_cdq_counts_eax_and_edx_even_with_dead_outputs() -> None:
    fn, (block,) = _function("entry")
    value = block.add_argument(RegisterClassResult(CLS_GR64))
    op = Operation(I_CDQ, block, MIOperationProperties())
    block.operations.append(op)
    add_reg_op(op, I_CDQ.OP_EAX, value)
    add_reg_res(op, I_CDQ.RES_EAX)
    add_reg_res(op, I_CDQ.RES_EDX)
    assert x86_register_pressure(fn).maximum == {"GPR": 2, "XMM": 0}


@pytest.mark.parametrize("survives,expected", [(False, 1), (True, 2)])
def test_tied_input_needs_a_copy_only_when_it_survives(
    survives: bool, expected: int
) -> None:
    fn, (block,) = _function("entry")
    value = block.add_argument(RegisterClassResult(CLS_GR64))
    op = _op(
        block,
        ((value, RegisterClassOperand(CLS_GR64, tied_to=0)),),
        (RegisterClassResult(CLS_GR64, tied_to=0),),
    )
    _use(block, op.results[0], *((value,) if survives else ()))
    assert x86_register_pressure(fn).maximum["GPR"] == expected


def test_repeated_reads_count_once_but_distinct_fixed_copies_count_twice() -> None:
    fn, (block,) = _function("entry")
    value = block.add_argument(RegisterClassResult(CLS_GR64))
    op = _use(block, value, value, value)
    assert x86_register_pressure(fn).maximum["GPR"] == 1
    operand_constraints(op)[:2] = [
        FixedRegisterOperand(R_RAX),
        FixedRegisterOperand(R_RDX),
    ]
    assert x86_register_pressure(fn).maximum["GPR"] == 2


@pytest.mark.parametrize("survives,expected", [(False, 2), (True, 3)])
def test_clobbers_merge_aliases_results_and_dying_arguments(
    survives: bool, expected: int
) -> None:
    fn, (block,) = _function("entry")
    value = block.add_argument(RegisterClassResult(CLS_GR64))
    _op(
        block,
        ((value, FixedRegisterOperand(R_RAX)),),
        (FixedRegisterResult(R_RAX),),
        R_RAX.register_units | R_EAX.register_units | R_RDX.register_units,
    )
    if survives:
        _use(block, value)
    assert x86_register_pressure(fn).maximum["GPR"] == expected


def test_disjoint_input_output_and_clobber_require_three_registers() -> None:
    fn, (block,) = _function("entry")
    value = block.add_argument(RegisterClassResult(CLS_GR64))
    _op(
        block,
        ((value, FixedRegisterOperand(R_RAX)),),
        (FixedRegisterResult(R_RDX),),
        R_RCX.register_units,
    )
    assert x86_register_pressure(fn).maximum["GPR"] == 3


def test_xmm_live_through_full_clobber_exceeds_capacity() -> None:
    fn, (block,) = _function("entry")
    value = block.add_argument(RegisterClassResult(CLS_VR128))
    _op(block, clobbers=CLS_VR128.register_units)
    _use(block, value)
    assert x86_register_pressure(fn).maximum == {"GPR": 0, "XMM": 17}


def test_flexible_output_can_occupy_a_clobbered_register() -> None:
    fn, (block,) = _function("entry")
    _op(block, results=(RegisterClassResult(CLS_GR64),), clobbers=R_RAX.register_units)
    assert x86_register_pressure(fn).maximum["GPR"] == 1


def test_edges_loops_and_function_maxima_use_liveness() -> None:
    fn, (entry, loop, exit_block, unreachable) = _function(
        "entry", "loop", "exit", "dead"
    )
    x = entry.add_argument(RegisterClassResult(CLS_GR64))
    y = entry.add_argument(RegisterClassResult(CLS_GR64))
    phi = loop.add_argument(RegisterClassResult(CLS_GR64))
    entry.add_successor(loop).add_operand(x)
    loop.add_successor(loop).add_operand(phi)
    loop.add_successor(exit_block)
    # y is live through the loop without being used there.
    _use(exit_block, y)
    # XMM and GPR maxima occur in different blocks; neither is a sum.
    vectors = [
        unreachable.add_argument(RegisterClassResult(CLS_VR128)) for _ in range(4)
    ]
    _use(unreachable, *vectors)
    report = x86_register_pressure(fn)
    assert report.blocks[entry]["GPR"].count == 2
    assert report.blocks[loop]["GPR"].count == 2
    assert report.blocks[exit_block]["GPR"].count == 1
    assert report.maximum == {"GPR": 2, "XMM": 4}
    # The allocator asks for the blocks of loops only: the same peaks, and
    # maxima over those blocks.
    loops_only = compute_register_pressure(fn, report.banks, {loop})
    assert loops_only.blocks == {loop: report.blocks[loop]}
    assert loops_only.maximum == {"GPR": 2, "XMM": 0}


def _undefined(block: Block) -> Value:
    """An uncommitted ARBITRARY for one read in `block`."""
    arbitrary = Operation(ARBITRARY, block, ArbitraryProperties(CLS_GR64))
    block.operations.insert(0, arbitrary)
    return arbitrary.add_result(RegisterClassResult(CLS_GR64))


def test_closed_loop_and_arbitrary_edge_values() -> None:
    fn, (entry, loop) = _function("entry", "loop")
    x = entry.add_argument(RegisterClassResult(CLS_GR64))
    entry.add_successor(loop).add_operand(_undefined(entry))
    loop.add_argument(RegisterClassResult(CLS_GR64))
    loop.add_successor(loop).add_operand(_undefined(loop))
    _use(loop, x, _undefined(loop))
    report = x86_register_pressure(fn)
    assert report.blocks[entry]["GPR"].count == 1
    assert report.blocks[loop]["GPR"].count == 1


def test_rejects_unscheduled_or_allocated_input() -> None:
    fn, _ = _function("entry")
    fn.properties.clear()
    with pytest.raises(ValueError, match="scheduled MIR before allocation"):
        compute_register_pressure(fn, ())
    fn.add_property(SCHEDULED)
    fn.add_property(REGISTERS_ASSIGNED)
    with pytest.raises(ValueError, match="scheduled MIR before allocation"):
        compute_register_pressure(fn, ())


def test_codegen_report_at_schedule_stop_and_numeric_snapshot() -> None:
    module = parse(
        StringIO("""
        declare double @callee()
        define double @f(double %x) {
          %w = fmul double %x, %x
          %y = call double @callee()
          %z = fadd double %w, %y
          ret double %z
        }
    """)
    )
    assert module is not None
    function = next(fn for fn in module.functions if fn.basic_blocks and fn.name == "f")
    out = StringIO()
    snapshots: dict[str, RegisterPressure] = {}
    cg_function(
        x86_context(
            StringIO(),
            {},
            pass_context=PassRunContext(stop_after=pass_name(x86_schedule)),
            register_pressure_out=out,
            register_pressures=snapshots,
            schedule_statistics=PressureScheduleStatistics(),
        ),
        function,
        0,
    )
    assert snapshots["f"].maximum["XMM"] == 17
    assert "Register pressure before allocation for f:" in out.getvalue()
    assert "XMM=17/16" in out.getvalue()
    assert "Pressure scheduler for f: 1 blocks searched, " in out.getvalue()


def test_incremental_pressure_matches_independent_steps() -> None:
    fn, (block,) = _function("entry")
    x = block.add_argument(RegisterClassResult(CLS_GR64))
    y = block.add_argument(RegisterClassResult(CLS_FR32))
    z = _op(block, results=(RegisterClassResult(CLS_GR32),)).results[0]
    _use(block, x, y, x, z)
    _use(block, y, z)
    banks = x86_register_pressure(fn).banks
    live: LiveValues = {x: None, z: None}
    expected = []
    for op in reversed(block.operations):
        expected.append([instruction_pressure(bank, op, live) for bank in banks])
        liveness_step_backward(set(), op, live)
    steps = list(pressure_steps(block, banks, {x: None, z: None}))
    assert steps[0] == (3, [2, 0])
    assert [counts for _, counts in steps[1:]] == expected
