"""Sparse SSA liveness compared with an independent dense fixed-point oracle."""

from __future__ import annotations

import random

import pytest

from ir.ir import Block, Operation, OperationName, Type, Value
from mir.arbitrary import ARBITRARY, is_arbitrary
from mir.mifunction import MIFunction, set_value_name
from mir.mioperation import FixedRegisterOperand
from mir.registers import Register
from regalloc import stack_coloring
from regalloc.liveness import compute_liveness
from regalloc.liveness_query import SSALivenessQuery

OP = OperationName("op")
TYPE = Type()


def _graph(edges: list[tuple[int, ...]]) -> tuple[MIFunction, list[Block]]:
    function = MIFunction(container=None)
    blocks = [Block(parent=function) for _ in edges]
    function.blocks.extend(blocks)
    for index, successors in enumerate(edges):
        set_value_name(blocks[index], f"b{index}")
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
    query = SSALivenessQuery(function, frozenset(exclude))
    values = {
        value
        for block in function.blocks
        for value in (
            *block.arguments,
            *(v for op in block.operations for v in op.results),
            *(o.value for op in block.operations for o in op.operands),
            *(o.value for edge in block.outs for o in edge.operands),
        )
    }
    for block, (live_in, live_out) in dense.items():
        for value in values:
            assert query.live_in(value, block) is (value in live_in)
            assert query.live_out(value, block) is (value in live_out)


def _conflicts(function: MIFunction) -> set[frozenset[Value]]:
    """Dense point liveness plus definition writes, independent of queries."""
    dense = _dense(function, set())
    conflicts: set[frozenset[Value]] = set()
    for block in function.blocks:
        live = dense[block][1].copy()
        for operation in reversed(block.operations):
            definitions = {v for v in operation.results if not is_arbitrary(v)}
            for defined in definitions:
                conflicts.update(
                    frozenset((defined, other))
                    for other in live | definitions
                    if other is not defined
                )
            live.difference_update(operation.results)
            live.update(
                o.value for o in operation.operands if not is_arbitrary(o.value)
            )
        for argument in block.arguments:
            conflicts.update(
                frozenset((argument, other))
                for other in live | set(block.arguments)
                if other is not argument
            )
    return conflicts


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
    external = entry.add_argument(FixedRegisterOperand(register))
    # One uncommitted instance per read, in the reader's block: never live.
    instances = [Operation(ARBITRARY, use) for _ in range(2)]
    use.operations[:0] = instances
    read, passed = (instance.add_result(TYPE) for instance in instances)
    _op(use, external, read)
    exit_block.add_argument(TYPE)
    use.outs[0].add_operand(passed)
    flow = compute_liveness({register}, fn)
    assert all(not i.live_in and not i.live_out for i in flow.values())
    # Exclusions apply to instruction uses, not explicit edge obligations.
    use.outs[0].operands[0].set(external)
    flow = compute_liveness({register}, fn)
    assert external in flow[entry].live_out
    assert external not in flow[entry].live_in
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
    query = SSALivenessQuery(fn)
    assert query.live_in(value, blocks[-1])
    assert query.live_out(value, blocks[0])
    assert not query.live_in(value, blocks[0])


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


def test_interference_queries_include_unused_writes_and_simultaneous_definitions() -> (
    None
):
    fn, (block,) = _graph([()])
    argument = block.add_argument(TYPE)
    unused_argument = block.add_argument(TYPE)
    first = _op(block, argument)
    assert isinstance(first.owner, Operation)
    unused_result = first.owner.add_result(TYPE)
    last_use = _op(block, first)
    assert isinstance(last_use.owner, Operation)
    query = SSALivenessQuery(fn)
    assert query.live_before(first, last_use.owner)
    assert not query.live_after(first, last_use.owner)
    assert not query.interferes(first, last_use)
    assert query.interferes(first, unused_result)
    assert query.interferes(argument, unused_argument)
    assert not query.interferes(first, first)
    assert not query.live_before(first, first.owner)
    assert query.live_after(first, first.owner)
    # A later use keeps first live across an otherwise dead result's write.
    _op(block, first)
    assert query.interferes(first, last_use)
    assert not query.interferes(argument, last_use)


def test_query_survives_instruction_and_edge_operand_changes() -> None:
    fn, (entry, end) = _graph([(1,), ()])
    first, second = _op(entry), _op(entry)
    use = _op(end, first)
    assert isinstance(use.owner, Operation)
    end.add_argument(TYPE)
    edge_operand = entry.outs[0].add_operand(first)
    query = SSALivenessQuery(fn)
    assert query.live_in(first, end)
    assert not query.live_in(second, end)
    use.owner.operands[0].set(second)
    assert not query.live_in(first, end)
    assert query.live_in(second, end)
    assert query.live_out(first, entry)
    edge_operand.set(second)
    assert not query.live_out(first, entry)
    # Queries read the current schedule, rather than caching stale positions.
    assert isinstance(first.owner, Operation) and isinstance(second.owner, Operation)
    reader = _op(entry, first)
    assert isinstance(reader.owner, Operation)
    assert query.interferes(first, second)
    entry.operations.remove(reader.owner)
    entry.operations.insert(1, reader.owner)
    assert not query.interferes(first, second)
    reader.owner.operands[0].clear()
    entry.operations.remove(reader.owner)
    assert not query.live_after(first, first.owner)


def test_reentering_definition_does_not_keep_the_old_instance_alive() -> None:
    fn, (_entry, header, consume, latch) = _graph([(1,), (2, 3), (3,), (1,)])
    value = _op(header)
    _op(consume, value)
    query = SSALivenessQuery(fn)
    assert query.live_out(value, header)
    assert not query.live_in(value, header)
    assert not query.live_out(value, consume)
    assert not query.live_in(value, latch)
    _compare(fn)


def test_query_handles_irreducible_and_disconnected_cycles() -> None:
    fn, blocks = _graph([(1, 2), (3,), (3,), (1, 2), (5,), (4,)])
    entry, left, right, body, dead, dead_body = blocks
    live = entry.add_argument(TYPE)
    _op(left, live)
    a, b = left.add_argument(TYPE), right.add_argument(TYPE)
    body.outs[0].add_operand(live)
    body.outs[1].add_operand(live)
    entry.outs[0].add_operand(live)
    entry.outs[1].add_operand(live)
    _op(left, a)
    _op(right, b)
    outside = dead.add_argument(TYPE)
    inner = _op(dead_body, outside)
    _op(dead_body, outside, inner)
    query = SSALivenessQuery(fn)
    assert query.live_out(live, right)
    assert query.interferes(outside, inner)
    assert not query.interferes(a, b)
    _compare(fn)


@pytest.mark.parametrize("seed", range(12))
def test_interference_matches_dense_definition_conflicts(seed: int) -> None:
    rng = random.Random(seed)  # noqa: S311 -- reproducible CFGs
    count = 10
    fn, blocks = _graph(
        [(i + 1, rng.randrange(1, count)) for i in range(count - 1)] + [(1,)]
    )
    roots = [blocks[0].add_argument(TYPE) for _ in range(3)]
    arguments = [block.add_argument(TYPE) for block in blocks]
    for block, argument in zip(blocks, arguments, strict=True):
        available: list[Value] = [*roots, argument]
        for _ in range(3):
            value = _op(block, rng.choice(available), rng.choice(available))
            available.append(value)
            assert isinstance(value.owner, Operation)
            value.owner.add_result(TYPE)  # unused simultaneous definition
        for edge in block.outs:
            edge.add_operand(rng.choice(available))
    values = [
        value
        for block in blocks
        for value in (
            *block.arguments,
            *(v for op in block.operations for v in op.results),
        )
    ]
    conflicts = _conflicts(fn)
    query = SSALivenessQuery(fn)
    boundaries = _dense(fn, set())
    for block in blocks:
        live = boundaries[block][1].copy()
        for operation in reversed(block.operations):
            for value in values:
                assert query.live_after(value, operation) is (value in live)
            live.difference_update(operation.results)
            live.update(operand.value for operand in operation.operands)
            for value in values:
                assert query.live_before(value, operation) is (value in live)
    for index, first in enumerate(values):
        for second in values[index + 1 :]:
            expected = frozenset((first, second)) in conflicts
            assert query.interferes(first, second) is expected
            assert query.interferes(second, first) is expected
    # Stack coloring finds the same conflicts in one scan, as bits of either.
    numbers = {value: index for index, value in enumerate(values)}
    bits = stack_coloring._conflicts(fn, numbers, len(values))
    for index, first in enumerate(values):
        for other, second in enumerate(values[:index]):
            found = bits[index] >> other & 1 or bits[other] >> index & 1
            assert bool(found) is (frozenset((first, second)) in conflicts)


def test_query_repr_does_not_walk_function() -> None:
    fn, (block,) = _graph([()])
    query = SSALivenessQuery(fn)
    _op(block, block.add_argument(TYPE))
    assert len(repr(query)) < 200
