"""Sparse SSA liveness compared with an independent dense fixed-point oracle."""

from __future__ import annotations

import random

import pytest

from ir.ir import Block, Operation, OperationName, Type, Value
from mir.arbitrary import ARBITRARY, is_arbitrary
from mir.mifunction import MIFunction
from mir.mioperation import FixedRegisterOperand
from regalloc.liveness import compute_liveness
from target.registers import Register

OP = OperationName("op")
TYPE = Type()


def _graph(edges: list[tuple[int, ...]]) -> tuple[MIFunction, list[Block]]:
    function = MIFunction(container=None)
    blocks = [Block(parent=function) for _ in edges]
    function.blocks.extend(blocks)
    for index, successors in enumerate(edges):
        blocks[index].name = f"b{index}"
        for successor in successors:
            blocks[index].add_successor(blocks[successor])
    return function, blocks


def _op(block: Block, *operands: Value) -> Value:
    operation = Operation(OP, block)
    for value in operands:
        operation.add_operand(value)
    block.operations.append(operation)
    return operation.add_result(TYPE)


def _dense(
    function: MIFunction, exclude: set[Register]
) -> dict[Block, tuple[set[Value], set[Value]]]:
    facts: dict[Block, tuple[set[Value], set[Value]]] = {
        block: (set(), set()) for block in function.blocks
    }
    changed = True
    while changed:
        changed = False
        for block in reversed(function.blocks):
            out = set()
            for edge in block.outs:
                out.update(facts[edge.dest][0])
                out.update(o.value for o in edge.operands if not is_arbitrary(o.value))
            live = out.copy()
            for operation in reversed(block.operations):
                live.difference_update(operation.results)
                for operand in operation.operands:
                    value = operand.value
                    if is_arbitrary(value):
                        continue
                    if (
                        isinstance(value.type, FixedRegisterOperand)
                        and value.type.expected_register in exclude
                    ):
                        continue
                    live.add(value)
            live.difference_update(block.arguments)
            if facts[block] != (live, out):
                facts[block] = (live, out)
                changed = True
    return facts


def _compare(function: MIFunction, exclude: set[Register] | None = None) -> None:
    exclude = exclude or set()
    sparse = compute_liveness(exclude, function)
    dense = _dense(function, exclude)
    assert {b: (set(i.live_in), set(i.live_out)) for b, i in sparse.items()} == dense


def test_local_uses_and_unused_results_do_not_cross_boundaries() -> None:
    fn, (entry, exit_block) = _graph([(1,), ()])
    argument = entry.add_argument(TYPE)
    local = _op(entry, argument)
    _op(entry, local, local)
    flow = compute_liveness(set(), fn)
    assert not flow[entry].live_in
    assert not flow[entry].live_out
    assert not flow[exit_block].live_in
    _compare(fn)


def test_diamond_does_not_make_a_value_live_on_the_other_arm() -> None:
    fn, (entry, left, right, join) = _graph([(1, 2), (3,), (3,), ()])
    value = _op(entry)
    _op(left, value)
    flow = compute_liveness(set(), fn)
    assert set(flow[entry].live_out) == {value}
    assert set(flow[left].live_in) == {value}
    assert not flow[right].live_in
    assert not flow[join].live_in
    _compare(fn)


def test_edge_uses_follow_terminator_results_and_keep_unused_arguments() -> None:
    fn, (entry, header, body) = _graph([(1,), (2,), (1,)])
    initial = _op(entry)
    argument = header.add_argument(TYPE)
    entry.outs[0].add_operand(initial)
    next_value = _op(body, argument)
    body.outs[0].add_operand(next_value)
    flow = compute_liveness(set(), fn)
    assert set(flow[entry].live_out) == {initial}
    assert not flow[header].live_in
    assert set(flow[header].live_out) == {argument}
    assert set(flow[body].live_in) == {argument}
    assert set(flow[body].live_out) == {next_value}
    # An unused destination argument still requires its incoming edge value.
    unused = header.add_argument(TYPE)
    entry.outs[0].add_operand(initial)
    body.outs[0].add_operand(next_value)
    assert not unused.uses
    _compare(fn)


def test_closed_loop_trap_and_disconnected_component() -> None:
    fn, (entry, loop, trap, dead, dead_use) = _graph([(1, 2), (1,), (), (4,), (3,)])
    value = entry.add_argument(TYPE)
    _op(loop, value)
    _op(trap, value)
    disconnected = dead.add_argument(TYPE)
    _op(dead_use, disconnected)
    flow = compute_liveness(set(), fn)
    assert value in flow[loop].live_in and value in flow[loop].live_out
    assert value in flow[trap].live_in and not flow[trap].live_out
    assert disconnected in flow[dead].live_out
    assert disconnected not in flow[dead].live_in
    _compare(fn)


def test_arbitrary_values_and_excluded_instruction_uses() -> None:
    fn, (entry, use, exit_block) = _graph([(1,), (2,), ()])
    register = Register("fixed", 1, "fixed", {})
    external = Value(FixedRegisterOperand(register))
    arbitrary = Operation(ARBITRARY, entry)
    entry.operations.append(arbitrary)
    unknown = arbitrary.add_result(TYPE)
    _op(use, external, unknown)
    exit_block.add_argument(TYPE)
    use.outs[0].add_operand(unknown)
    flow = compute_liveness({register}, fn)
    assert all(not i.live_in and not i.live_out for i in flow.values())
    # Exclusions apply to instruction uses, not explicit edge obligations.
    use.outs[0].operands[0].set(external)
    assert external in compute_liveness({register}, fn)[entry].live_in
    _compare(fn, {register})


def test_long_predecessor_chain_is_iterative() -> None:
    count = 3000
    fn, blocks = _graph([(i + 1,) for i in range(count - 1)] + [()])
    value = _op(blocks[0])
    _op(blocks[-1], value)
    flow = compute_liveness(set(), fn)
    assert all(value in flow[b].live_in for b in blocks[1:])
    assert all(value in flow[b].live_out for b in blocks[:-1])
    assert not flow[blocks[0]].live_in
    assert not flow[blocks[-1]].live_out


@pytest.mark.parametrize("seed", range(50))
def test_generated_ssa_graphs_match_dense_analysis(seed: int) -> None:
    rng = random.Random(seed)  # noqa: S311 -- reproducible CFGs
    count = 20
    edges = [
        tuple(dict.fromkeys((i + 1, *(rng.randrange(1, count) for _ in range(2)))))
        for i in range(count - 1)
    ] + [()]
    fn, blocks = _graph(edges)
    roots = [blocks[0].add_argument(TYPE) for _ in range(4)]
    arguments = [block.add_argument(TYPE) for block in blocks]
    for index, block in enumerate(blocks):
        available = [*roots, arguments[index]]
        for _ in range(rng.randrange(1, 8)):
            available.append(_op(block, *(rng.choice(available) for _ in range(3))))
        for edge in block.outs:
            edge.add_operand(rng.choice(available))
    _compare(fn)
    first = compute_liveness(set(), fn)
    # Use-list insertion order must not affect the order of live values.
    for block in blocks:
        for value in (
            *block.arguments,
            *(r for op in block.operations for r in op.results),
        ):
            rng.shuffle(value.uses)
    second = compute_liveness(set(), fn)
    assert all(
        list(first[b].live_in) == list(second[b].live_in)
        and list(first[b].live_out) == list(second[b].live_out)
        for b in blocks
    )
