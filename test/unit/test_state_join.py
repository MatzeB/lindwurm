"""State joins preserve every dependency without acting like instructions."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path
from typing import Literal

import pytest

from graph.loops import compute_loopinfo
from ir.ir import Block, Operation, predecessor_blocks, successor_blocks
from mir.mifunction import SCHEDULED, MIFunction
from mir.mioperation import (
    FixedRegisterResult,
    MIOperationProperties,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    clobbered_register_units,
    mioperation_name,
    operand_constraints,
)
from mir.mistate import type_state
from mir.print import print_function
from mir.state_join import STATE_JOIN, join_states
from mir.traits import NO_CODE, UNSCHEDULED
from mir.verify import MIVerifyContext, check_function
from regalloc.flow import compute_flow
from regalloc.liveness import compute_liveness
from regalloc.nextuse import compute_next_uses
from scheduler.block_layout import layout_blocks
from scheduler.false_dependencies import distance_to_last_write
from scheduler.pressure import _problem
from test.mir.fixtures import parse_mir_fragment
from x86.cost import X86CostModel
from x86.emit import x86_emit_function
from x86.false_dependencies import x86_break_false_dependencies
from x86.frame import x86_layout_frame
from x86.gen.instructions import I_MOV64mr, I_MOV64rm, I_SUB64rr
from x86.gen.registers import CLS_GR64, R_EFLAGS, R_RAX
from x86.late_combine import x86_late_combine
from x86.passes import x86_place_operations, x86_schedule
from x86.policy import DEFAULT_POLICY, decide_frame_pointer
from x86.print import print_context
from x86.prologue_epilogue import x86_prologue_epilogue
from x86.regalloc import x86_allocate_registers
from x86.register_pressure import x86_pressure_banks, x86_register_pressure

READ = mioperation_name("read", "", MIOperationProperties, ())

# Both loads must precede the store, including when its address aliases q.
# The subtraction depends on both loaded values but not on the store's state.
MIR = (Path(__file__).parents[1] / "mir/state_join.mi").read_text()


def _parse(text: str = MIR) -> MIFunction:
    (function,) = parse_mir_fragment(StringIO(text))
    return function


def _errors(function: MIFunction) -> list[str]:
    context = MIVerifyContext()
    check_function(context, function)
    return context.errors


def _check(function: MIFunction) -> None:
    assert not (errors := _errors(function)), "\n".join(errors)


def _print(function: MIFunction) -> str:
    out = StringIO()
    print_function(print_context(out), function)
    return out.getvalue()


def test_join_builder_normalizes_and_requires_an_empty_fallback() -> None:
    block = Block()
    a, b, c = (block.add_argument(type_state) for _ in range(3))
    assert join_states(block, [], fallback=a) is a
    assert join_states(block, [a, a]) is a
    assert not block.operations
    with pytest.raises(ValueError, match="fallback"):
        join_states(block, [])
    register = block.add_argument(RegisterClassResult(CLS_GR64))
    with pytest.raises(ValueError, match="state inputs"):
        join_states(block, [register])
    with pytest.raises(ValueError, match="fallback"):
        join_states(block, [], fallback=register)
    first = join_states(block, [a, b])
    joined = join_states(block, [first, c, b, first])
    assert isinstance(joined.owner, Operation)
    assert [operand.value for operand in joined.owner.operands] == [a, b, c]
    assert operand_constraints(joined.owner) == [type_state] * 3
    assert block.operations[-1] is joined.owner
    assert joined.owner.has_trait(NO_CODE)
    assert not joined.owner.has_trait(UNSCHEDULED)
    assert clobbered_register_units(joined.owner) == 0
    assert X86CostModel(instruction=7)(joined.owner) == 0


def test_join_builder_keeps_cross_block_joins_and_inserts_before_terminator() -> None:
    function = _parse()
    entry = function.entry()
    original = entry.operations[2].results[0]
    same = join_states(entry, [original, entry.operations[0].results[0]])
    assert isinstance(same.owner, Operation)
    assert entry.operations[-2] is same.owner
    exit_block = function.exit()
    joined = join_states(exit_block, [original, exit_block.arguments[0]])
    assert isinstance(joined.owner, Operation)
    assert joined.owner.operands[0].value is original


def test_large_shared_join_graph_is_flattened_without_recursion() -> None:
    block = Block()
    a, b = block.add_argument(type_state), block.add_argument(type_state)
    state = a
    for _ in range(1500):
        operation = Operation(STATE_JOIN, block, MIOperationProperties())
        block.operations.append(operation)
        add_mi_operand(operation, type_state, state)
        add_mi_operand(operation, type_state, state)
        state = operation.add_result(type_state)
    result = join_states(block, [state, b])
    assert isinstance(result.owner, Operation)
    assert [operand.value for operand in result.owner.operands] == [a, b]


@pytest.mark.parametrize(
    ("replacement", "error"),
    [
        ("%joined:state = g.state_join", "at least one state input"),
        (
            "%joined:state = g.state_join %p:x.gr64, %right:state",
            "state operand constraints",
        ),
        ("%joined:state = g.state_join %p:state, %right:state", "Expected state"),
        ("g.state_join %left:state, %right:state", "exactly one state result"),
        (
            "%joined:state, %extra:state = g.state_join %left:state, %right:state",
            "exactly one state result",
        ),
        (
            "%joined:x.gr64 = g.state_join %left:state, %right:state",
            "exactly one state result",
        ),
    ],
)
def test_verifier_rejects_malformed_joins(replacement: str, error: str) -> None:
    text = MIR.replace(
        "%joined:state = g.state_join %left:state, %right:state", replacement
    )
    # A result-less operation cannot be referenced by the following store.
    if replacement.startswith("g.state_join"):
        text = text.replace("] %joined:state,", "] %left:state,")
    assert any(error in message for message in _errors(_parse(text)))


def test_verifier_checks_join_definition_order() -> None:
    function = _parse()
    function.add_property(SCHEDULED)
    _check(function)
    entry = function.entry()
    join = entry.operations.pop(2)
    entry.operations.insert(0, join)
    assert _errors(function)


def test_parse_print_roundtrip_including_noncanonical_joins() -> None:
    for inputs in (
        "%left:state",
        "%left:state, %left:state",
        "%left:state, %right:state",
    ):
        function = _parse(MIR.replace("%left:state, %right:state", inputs))
        _check(function)
        printed = _print(function)
        assert _print(_parse(printed)) == printed


@pytest.mark.parametrize("scheduler", ["current", "pressure"])
@pytest.mark.parametrize("allocator", ["current", "two-phase"])
def test_join_pipeline_and_execution(
    tmp_path: Path,
    scheduler: Literal["current", "pressure"],
    allocator: Literal["current", "two-phase"],
) -> None:
    function = _parse()
    _check(function)
    join = function.entry().operations[2]
    x86_place_operations(function)
    _check(function)
    # Deliberately destroy list order: scheduling must follow both join edges.
    entry = function.entry()
    entry.operations[:-1] = reversed(entry.operations[:-1])
    x86_schedule(function, scheduler)
    _check(function)
    assert join in entry.operations
    store = next(op for op in entry.operations if op.name is I_MOV64mr)
    for load in (op for op in entry.operations if op.name is I_MOV64rm):
        assert entry.operations.index(load) < entry.operations.index(join)
    assert entry.operations.index(join) < entry.operations.index(store)
    assert x86_register_pressure(function).maximum["GPR"] > 0
    x86_allocate_registers(function, allocator=allocator)
    _check(function)
    for run in (
        x86_late_combine,
        x86_layout_frame,
        x86_prologue_epilogue,
        layout_blocks,
        x86_break_false_dependencies,
    ):
        run(function)
        _check(function)
    printed = _print(function)
    assert "g.state_join" in printed
    reparsed = _parse(printed)
    _check(reparsed)
    assert _print(reparsed) == printed
    out = StringIO()
    x86_emit_function(out, "joined", function)
    assembly = out.getvalue()
    assert "g.state_join" not in assembly
    assert "\n\t\n" not in assembly

    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("execution requires Linux x86-64 and a C toolchain")
    source, library = tmp_path / "joined.s", tmp_path / "joined.so"
    source.write_text(assembly)
    subprocess.run(
        [cc, "-shared", "-fPIC", str(source), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    compiled = ctypes.CDLL(str(library))
    run = compiled.joined
    run.argtypes = [ctypes.POINTER(ctypes.c_int64)] * 2
    run.restype = ctypes.c_int64
    for a, b in ((23, 7), (-11, 19), (0, -9)):
        left, right = ctypes.c_int64(a), ctypes.c_int64(b)
        assert run(ctypes.byref(left), ctypes.byref(right)) == a - b
        assert right.value == a
        assert run(ctypes.byref(left), ctypes.byref(left)) == 0


def test_join_has_no_pressure_area_even_when_registers_are_overfull() -> None:
    function = MIFunction(None)
    function.policy = decide_frame_pointer(function, DEFAULT_POLICY)
    block = Block(parent=function)
    function.blocks.append(block)
    states = [block.add_argument(type_state) for _ in range(2)]
    join_states(block, states)
    live = [block.add_argument(RegisterClassResult(CLS_GR64)) for _ in range(20)]
    # Values that only pass through the block do not count; these are read
    # below the join.
    reader = Operation(READ, block, MIOperationProperties())
    block.operations.append(reader)
    for value in live:
        add_mi_operand(reader, RegisterClassOperand(CLS_GR64), value)
    live.append(block.add_argument(FixedRegisterResult(R_EFLAGS)))
    problem, initial = _problem(
        block, dict.fromkeys(live), x86_pressure_banks(function), frozenset({R_EFLAGS})
    )
    below = problem.step(initial, 1)
    assert below is not None
    after = problem.step(below, 0)
    assert after is not None
    assert after.peaks == (20, 0)
    assert after.live == below.live
    assert after.excess_area == below.excess_area
    assert after.live_area == below.live_area
    assert after.unspillable_area == below.unspillable_area
    assert after.remaining == 0


def test_instruction_distances_ignore_joins() -> None:
    # Put the uses in a successor, so next-use analysis reports distances for
    # live-through values instead of removing them as this block's definitions.
    function = _parse(
        MIR.replace(
            "    %joined:state = g.state_join",
            "    x.JMP_1\n    > ^body\n  ^body:\n    %joined:state = g.state_join",
        )
    )
    _check(function)
    block = function.blocks[1]
    states = [op.results[0] for op in function.entry().operations[:2]]
    a = function.entry().operations[0].results[1]
    sub = next(op for op in block.operations if op.name is I_SUB64rr)
    assert isinstance(sub.results[0].type, RegisterClassResult)
    sub.results[0].type._register = R_RAX
    end = block.terminator()
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)

    def distances() -> tuple[int, int, int]:
        flow = compute_flow(function, compute_liveness(set(), function), loops)
        cursor = flow.cursor(block)
        distance = cursor.lookahead(a).next_use
        next_use = compute_next_uses(function, loops)
        return (
            distance,
            next_use.block_entry_distances[block][a],
            distance_to_last_write(function, end, R_RAX.register_units, 64),
        )

    before = distances()
    for _ in range(80):
        joined = join_states(block, states)
        assert isinstance(joined.owner, Operation)
        block.operations.remove(joined.owner)
        block.operations.insert(0, joined.owner)
    # Also put joins between the register definition and the distance query.
    for _ in range(80):
        join_states(block, states)
    assert distances() == before
    assert before[-1] == 1
