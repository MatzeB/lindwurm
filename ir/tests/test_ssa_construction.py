from __future__ import annotations

from collections import Counter
from itertools import pairwise

import pytest

from ir.ir import (
    Block,
    BlockEdgeOperand,
    Operation,
    OperationName,
    Region,
    Type,
    Value,
)
from ir.ssa_construction import (
    SSAConstruct,
    ssa_arguments,
    ssa_read,
    ssa_seal_all,
    ssa_seal_predecessors,
    ssa_share_definitions,
    ssa_values,
    ssa_write,
)
from ir.tests.helpers import make_block, verify_region


def define(block: Block, type: Type, *inputs: Value) -> Value:
    operation = Operation(OperationName("value"), block)
    for value in inputs:
        operation.add_operand(value)
    block.operations.insert(-1, operation)
    return operation.add_result(type)


def test_local_reads_and_writes() -> None:
    region = Region(None)
    block = make_block(region)
    type = Type()
    first, second = define(block, type), define(block, type)
    bv = ssa_values(SSAConstruct(), block)
    assert ssa_values(bv.construct, block) is bv
    ssa_write(bv, 3, first)
    use = block.terminator().add_operand(ssa_read(bv, 3, type))
    ssa_write(bv, 3, second)
    ssa_seal_predecessors(bv)
    assert use.value is first
    assert ssa_read(bv, 3, type) is second
    assert not block.arguments
    assert not verify_region(region)


def test_read_after_sealing_without_pending_arguments() -> None:
    region = Region(None)
    entry, dest = make_block(region), make_block(region)
    edge = entry.add_successor(dest)
    value = define(entry, Type())
    construct = SSAConstruct()
    ssa_write(ssa_values(construct, entry), 0, value)
    bv = ssa_values(construct, dest)
    ssa_seal_predecessors(bv)
    assert bv.predecessors_sealed
    assert ssa_read(bv, 0, value.type) is value
    assert not dest.arguments and not edge.operands
    ssa_seal_predecessors(bv)
    assert ssa_read(bv, 0, value.type) is value
    assert not verify_region(region)


@pytest.mark.parametrize("sealed_first", [False, True])
def test_diamond_distinct_inputs(sealed_first: bool) -> None:
    region = Region(None)
    entry, left, right, join = [make_block(region) for _ in range(4)]
    entry.add_successor(left)
    entry.add_successor(right)
    edges = [left.add_successor(join), right.add_successor(join)]
    type = Type()
    values = [define(left, type), define(right, type)]
    construct = SSAConstruct()
    for block, value in zip((left, right), values, strict=True):
        ssa_write(ssa_values(construct, block), 7, value)
    bv = ssa_values(construct, join)
    if sealed_first:
        ssa_seal_predecessors(bv)
    argument = ssa_read(bv, 7, type)
    use = join.terminator().add_operand(argument)
    ssa_seal_predecessors(bv)
    assert join.arguments == [argument]
    assert use.value is argument and ssa_read(bv, 7, type) is argument
    assert [edge.operands[0].value for edge in edges] == values
    assert not verify_region(region)


def test_parallel_edges_existing_arguments_and_renumbering() -> None:
    region = Region(None)
    entry, left, right, join = [make_block(region) for _ in range(4)]
    entry.add_successor(left)
    entry.add_successor(right)
    type = Type()
    common = define(entry, type)
    left_value, right_value = define(left, type), define(right, type)
    existing = join.add_argument(type)
    edges = [
        left.add_successor(join, [left_value]),
        left.add_successor(join, [right_value]),
        right.add_successor(join, [right_value]),
    ]
    # Instruction operands and existing edge operands must not be reshuffled.
    branch_operand = left.terminator().add_operand(common)
    existing_operands = [edge.operands[0] for edge in edges]
    construct = SSAConstruct()
    for block, value in ((left, left_value), (right, right_value)):
        bv = ssa_values(construct, block)
        for index, definition in enumerate((common, value, common)):
            ssa_write(bv, index, definition)
    bv = ssa_values(construct, join)
    arguments = [ssa_read(bv, index, type) for index in range(3)]
    uses = [join.terminator().add_operand(arg) for arg in arguments]
    ssa_seal_predecessors(bv)

    kept = arguments[1]
    assert isinstance(kept.owner, Block)
    assert join.arguments == [existing, kept] and kept.number == 1
    assert uses[0].value is common and uses[2].value is common
    assert uses[1].value is kept
    assert [edge.operands[1].value for edge in edges] == [
        left_value,
        left_value,
        right_value,
    ]
    assert [edge.operands[0] for edge in edges] == existing_operands
    assert left.terminator().operands == [branch_operand]
    assert ssa_read(bv, 0, type) is common
    assert ssa_read(bv, 1, type) is kept
    assert ssa_read(bv, 2, type) is common
    assert_bookkeeping(construct)
    assert not verify_region(region)


@pytest.mark.parametrize("self_edge_first", [False, True])
def test_loop_invariant_and_edges_added_after_read(self_edge_first: bool) -> None:
    region = Region(None)
    entry, loop = make_block(region), make_block(region)
    value = define(entry, Type())
    construct = SSAConstruct()
    ssa_write(ssa_values(construct, entry), 0, value)
    bv = ssa_values(construct, loop)
    argument = ssa_read(bv, 0, value.type)
    use = loop.terminator().add_operand(argument)
    sources = (loop, entry) if self_edge_first else (entry, loop)
    for source in sources:
        source.add_successor(loop)
    ssa_seal_predecessors(bv)
    assert use.value is value and ssa_read(bv, 0, value.type) is value
    assert not loop.arguments
    assert all(not edge.operands for edge in loop.ins)
    assert not argument.uses
    assert not verify_region(region)


def test_loop_update_preserves_the_read_before_the_write() -> None:
    region = Region(None)
    entry, loop = make_block(region), make_block(region)
    initial = define(entry, Type())
    first_edge = entry.add_successor(loop)
    back_edge = loop.add_successor(loop)
    construct = SSAConstruct()
    ssa_write(ssa_values(construct, entry), 0, initial)
    bv = ssa_values(construct, loop)
    previous = ssa_read(bv, 0, initial.type)
    updated = define(loop, initial.type, previous)
    ssa_write(bv, 0, updated)
    ssa_seal_predecessors(bv)
    assert loop.arguments == [previous]
    assert first_edge.operands[0].value is initial
    assert back_edge.operands[0].value is updated
    assert loop.operations[0].operands[0].value is previous
    assert ssa_read(bv, 0, initial.type) is updated
    assert not verify_region(region)


def test_late_sealing_simplifies_users_and_cached_aliases() -> None:
    region = Region(None)
    entry, left, right, join, exit = [make_block(region) for _ in range(5)]
    entry.add_successor(left)
    entry.add_successor(right)
    left.add_successor(join)
    right.add_successor(join)
    join.add_successor(exit)
    value = define(entry, Type())
    construct = SSAConstruct()
    ssa_write(ssa_values(construct, entry), 0, value)
    bv = ssa_values(construct, join)
    argument = ssa_read(bv, 0, value.type)
    use = exit.terminator().add_operand(argument)
    exit_values = ssa_values(construct, exit)
    ssa_write(exit_values, 1, argument)
    for block in (join, exit, left, right, entry):
        ssa_seal_predecessors(ssa_values(construct, block))
    assert use.value is value
    assert all(not block.arguments for block in region.blocks)
    assert ssa_read(exit_values, 1, value.type) is value
    # A saved Python reference can also be canonicalized by writing it again.
    ssa_write(exit_values, 2, argument)
    assert ssa_read(exit_values, 2, value.type) is value
    assert not verify_region(region)


def test_trivial_read_does_not_overwrite_a_later_local_write() -> None:
    region = Region(None)
    entry, block = make_block(region), make_block(region)
    entry.add_successor(block)
    first = define(entry, Type())
    construct = SSAConstruct()
    ssa_write(ssa_values(construct, entry), 0, first)
    bv = ssa_values(construct, block)
    previous = ssa_read(bv, 0, first.type)
    updated = define(block, first.type, previous)
    ssa_write(bv, 0, updated)
    ssa_seal_predecessors(bv)
    assert not block.arguments
    assert block.operations[0].operands[0].value is first
    assert ssa_read(bv, 0, first.type) is updated
    assert not verify_region(region)


@pytest.mark.parametrize("self_loop", [False, True])
def test_missing_definition_keeps_argument(self_loop: bool) -> None:
    region = Region(None)
    block = make_block(region)
    if self_loop:
        block.add_successor(block)
    bv = ssa_values(SSAConstruct(), block)
    ssa_seal_predecessors(bv)
    argument = ssa_read(bv, 0, Type())
    block.terminator().add_operand(argument)
    assert block.arguments == [argument]
    if self_loop:
        assert block.ins[0].operands[0].value is argument
    assert not verify_region(region)


def test_irreducible_loop_has_one_input_per_edge() -> None:
    region = Region(None)
    entry, left, right, a, b = [make_block(region) for _ in range(5)]
    entry.add_successor(left)
    entry.add_successor(right)
    la, rb = left.add_successor(a), right.add_successor(b)
    ab, ba = a.add_successor(b), b.add_successor(a)
    type = Type()
    x, y = define(left, type), define(right, type)
    construct = SSAConstruct()
    ssa_write(ssa_values(construct, left), 0, x)
    ssa_write(ssa_values(construct, right), 0, y)
    a_values, b_values = ssa_values(construct, a), ssa_values(construct, b)
    a_arg, b_arg = ssa_read(a_values, 0, type), ssa_read(b_values, 0, type)
    ssa_seal_predecessors(a_values)
    ssa_seal_predecessors(b_values)
    assert a.arguments == [a_arg] and b.arguments == [b_arg]
    assert la.operands[0].value is x and rb.operands[0].value is y
    assert ab.operands[0].value is a_arg and ba.operands[0].value is b_arg
    assert_bookkeeping(construct)
    assert not verify_region(region)


def test_long_sealed_chain_is_iterative() -> None:
    region = Region(None)
    blocks = [make_block(region) for _ in range(1500)]
    for source, dest in pairwise(blocks):
        source.add_successor(dest)
    value = define(blocks[0], Type())
    construct = SSAConstruct()
    ssa_write(ssa_values(construct, blocks[0]), 0, value)
    for block in blocks:
        ssa_seal_predecessors(ssa_values(construct, block))
    assert ssa_read(ssa_values(construct, blocks[-1]), 0, value.type) is value
    assert all(not block.arguments for block in blocks)
    assert not verify_region(region)


def assert_bookkeeping(construct: SSAConstruct) -> None:
    """The incoming counts are those of the edges, and the users each value
    feeds are in the order of its use list."""
    incoming = construct._incoming
    for argument, counts in incoming.items():
        assert isinstance(argument.owner, Block)
        scanned = Counter(
            value
            for edge in argument.owner.ins
            if (value := edge.operands[argument.number].value) is not argument
        )
        assert counts == scanned
    for value, fed in construct._feeds.items():
        users = list(
            dict.fromkeys(
                use.owner.dest.arguments[use.number]
                for use in value.uses
                if isinstance(use, BlockEdgeOperand)
                and use.owner.dest.arguments[use.number] in incoming
            )
        )
        assert [user for user in fed if user in incoming] == users


def test_chain_trivial_from_its_end_feeding_one_cleanup() -> None:
    """Each block of a chain also branches to one cleanup block, as invokes
    unwind to one landing pad; sealing from the chain's end makes its
    arguments trivial one by one, each the replacement of the one before."""
    region = Region(None)
    entry, cleanup = make_block(region), make_block(region)
    blocks = [make_block(region) for _ in range(40)]
    entry.add_successor(blocks[0])
    for source, dest in pairwise(blocks):
        source.add_successor(dest)
        source.add_successor(cleanup)
    type = Type()
    value = define(entry, type)
    written = define(blocks[20], type)
    construct = SSAConstruct()
    ssa_write(ssa_values(construct, entry), 0, value)
    ssa_write(ssa_values(construct, blocks[20]), 0, written)
    cleanup_values = ssa_values(construct, cleanup)
    merged = ssa_read(cleanup_values, 0, type)
    use = cleanup.terminator().add_operand(merged)
    last = ssa_values(construct, blocks[-1])
    tail_use = blocks[-1].terminator().add_operand(ssa_read(last, 0, type))
    ssa_seal_predecessors(cleanup_values)
    assert_bookkeeping(construct)
    for block in reversed([entry, *blocks]):
        ssa_seal_predecessors(ssa_values(construct, block))
        assert_bookkeeping(construct)
    assert tail_use.value is written
    assert use.value is merged and cleanup.arguments == [merged]
    assert [edge.operands[0].value for edge in cleanup.ins] == [value] * 20 + [
        written
    ] * 19
    assert all(not block.arguments for block in blocks)
    assert not verify_region(region)


def test_construction_reprs_do_not_follow_graph_links() -> None:
    block = Block()
    construct = SSAConstruct()
    bv = ssa_values(construct, block)
    ssa_read(bv, 0, Type())
    assert len(repr(construct)) < 100
    assert len(repr(bv)) < 100
    assert len(repr(bv.block_arguments[0])) < 100


def test_negative_variable_indices_are_rejected_without_mutation() -> None:
    bv = ssa_values(SSAConstruct(), Block())
    type = Type()
    with pytest.raises(AssertionError):
        ssa_read(bv, -1, type)
    with pytest.raises(AssertionError):
        ssa_write(bv, -1, Block().add_argument(type))
    assert not bv.values and not bv.block.arguments


def test_sparse_variable_indices_store_only_touched_values() -> None:
    block = Block()
    values = ssa_values(SSAConstruct(), block)
    value = block.add_argument(Type())
    ssa_write(values, 10_000, value)
    incoming = ssa_read(values, 20_000, value.type)
    ssa_seal_predecessors(values)
    assert values.values == {10_000: value, 20_000: incoming}


def test_sealed_construction_leaves_other_blocks_alone() -> None:
    region = Region(None)
    entry, left, right, join, after = [make_block(region) for _ in range(5)]
    entry.add_successor(left)
    entry.add_successor(right)
    edges = [left.add_successor(join), right.add_successor(join)]
    join.add_successor(after)
    type = Type()
    one, two = define(entry, type), define(right, type)
    construct = SSAConstruct(sealed=True)
    ssa_write(ssa_values(construct, entry), 0, one)
    ssa_write(ssa_values(construct, right), 0, two)

    merged = ssa_read(ssa_values(construct, join), 0, type)

    assert merged.owner is join
    assert [edge.operands[0].value for edge in edges] == [one, two]
    assert ssa_arguments(construct) == [merged]
    assert after not in construct.block_values
    assert not verify_region(region)


def test_seal_all_after_reads_of_entry_versions() -> None:
    region = Region(None)
    entry, loop, after = [make_block(region) for _ in range(3)]
    entering, again = entry.add_successor(loop), loop.add_successor(loop)
    loop.add_successor(after)
    type = Type()
    first, second = define(entry, type), define(loop, type)
    construct = SSAConstruct()
    # The read comes before the write that the next iteration sees.
    argument = ssa_read(ssa_values(construct, loop), 0, type)
    ssa_write(ssa_values(construct, entry), 0, first)
    ssa_write(ssa_values(construct, loop), 0, second)

    ssa_seal_all(construct)

    assert ssa_arguments(construct) == [argument]
    assert entering.operands[0].value is first
    assert again.operands[0].value is second
    assert after not in construct.block_values
    assert ssa_read(ssa_values(construct, after), 0, type) is second
    assert not verify_region(region)


def test_shared_definitions_need_arguments_only_where_they_meet() -> None:
    """Two definitions of each of two variables meet in front of a loop with a
    diamond in it; no block behind gets an argument."""
    region = Region(None)
    entry, left, right, join, header, arm, latch, after = (
        make_block(region) for _ in range(8)
    )
    entry.add_successor(left)
    entry.add_successor(right)
    edges = [left.add_successor(join), right.add_successor(join)]
    join.add_successor(header)
    header.add_successor(arm)
    header.add_successor(latch)
    arm.add_successor(latch)
    latch.add_successor(header)
    latch.add_successor(after)
    type = Type()
    written = [[define(block, type) for _ in range(2)] for block in (left, right)]
    construct = SSAConstruct(sealed=True)
    for block, values in zip((left, right), written, strict=True):
        for index, value in enumerate(values):
            ssa_write(ssa_values(construct, block), index, value)
    ssa_share_definitions(construct, (left, right), (arm, after))

    merged = [
        ssa_read(ssa_values(construct, reader), index, type)
        for reader in (arm, after)
        for index in range(2)
    ]

    assert merged[:2] == merged[2:] == join.arguments
    assert [[o.value for o in edge.operands] for edge in edges] == written
    assert set(construct.block_values) == {left, right, join, arm, after}
    assert not verify_region(region)


def test_shared_definitions_around_a_loop() -> None:
    """A definition in a loop and one in front of it meet at the header, and
    the header's argument serves the rest of the loop."""
    region = Region(None)
    entry, header, middle, latch = [make_block(region) for _ in range(4)]
    edges = [entry.add_successor(header)]
    header.add_successor(middle)
    middle.add_successor(latch)
    edges.append(latch.add_successor(header))
    type = Type()
    first, second = define(entry, type), define(latch, type)
    construct = SSAConstruct(sealed=True)
    ssa_write(ssa_values(construct, entry), 0, first)
    ssa_write(ssa_values(construct, latch), 0, second)
    ssa_share_definitions(construct, (entry, latch), (middle, latch))

    argument = ssa_read(ssa_values(construct, middle), 0, type)

    assert argument.owner is header
    assert [edge.operands[0].value for edge in edges] == [first, second]
    assert not middle.arguments and not latch.arguments
    assert not verify_region(region)
