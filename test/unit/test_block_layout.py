from __future__ import annotations

import random
from io import StringIO
from itertools import pairwise

import pytest

from analysis.branch_probability import probabilities_from_weights
from ir.ir import TERMINATOR, Block, Operation
from mir.mifunction import (
    BLOCKS_LAYOUTED,
    REGISTERS_ASSIGNED,
    SCHEDULED,
    MIFunction,
    block_alignment,
    block_line_run,
    get_value_name,
    set_successor_probabilities,
    set_value_name,
)
from mir.mioperation import (
    IS_CALL,
    ControlFlowShape,
    MIOperationProperties,
    mioperation_name,
)
from mir.verify import MIVerifyContext, check_function
from mir_print.print import print_function
from scheduler.block_layout import forwarding_blocks, layout_blocks
from test.mir.fixtures import parse_mir_fragment
from x86.print import print_context

WORK = mioperation_name("WORK", "", MIOperationProperties, ())
CALL_WORK = mioperation_name("CALL_WORK", "", MIOperationProperties, (IS_CALL,))
SHAPES = {
    shape: mioperation_name(
        shape.name, "", MIOperationProperties, (TERMINATOR,), control_flow=shape
    )
    for shape in (
        ControlFlowShape.JUMP,
        ControlFlowShape.CONDITIONAL,
        ControlFlowShape.CONDITIONAL_FIXED,
        ControlFlowShape.EXIT,
    )
}


def _function(
    graph: dict[str, tuple[str, ...]], empty: tuple[str, ...] = ()
) -> MIFunction:
    """Blocks in the order given, the first the entry, plus an exit block.

    A block with one successor ends in a jump, with two in a conditional
    branch (taken target first), with none in a return. Every block does some
    work first, but those named in `empty`, which hold only their jump.
    """
    function = MIFunction(container=None)
    function.properties.update((SCHEDULED, REGISTERS_ASSIGNED))
    blocks: dict[str, Block] = {}
    for name in (*graph, "exit"):
        block = Block(parent=function)
        set_value_name(block, name)
        blocks[name] = block
        function.blocks.append(block)
    for name, successors in graph.items():
        block = blocks[name]
        if name not in empty:
            block.operations.append(Operation(WORK, block, MIOperationProperties()))
        shape = {
            0: ControlFlowShape.EXIT,
            1: ControlFlowShape.JUMP,
            2: ControlFlowShape.CONDITIONAL,
        }[len(successors)]
        block.operations.append(
            Operation(SHAPES[shape], block, MIOperationProperties())
        )
        for successor in successors or ("exit",):
            block.add_successor(blocks[successor])
    return function


def _order(function: MIFunction) -> list[str | None]:
    layout_blocks(function)
    assert function.has_property(BLOCKS_LAYOUTED)
    return [get_value_name(block) for block in function.blocks[:-1]]


def test_loop_is_rotated_and_exits_by_falling_through() -> None:
    function = _function(
        {
            "entry": ("header",),
            "header": ("done", "latch"),
            "latch": ("header",),
            "done": (),
        }
    )
    # The latch falls through into the header, and the header's exit falls
    # through into `done`: the only branch taken on every iteration is the
    # header's back into the latch.
    assert _order(function) == ["entry", "latch", "header", "done"]


@pytest.mark.parametrize("chain", [False, True])
def test_cold_forwarded_header_keeps_a_loop_member(chain: bool) -> None:
    graph = {
        "entry": ("header", "hot"),
        "hot": ("done",),
        "header": ("bridge" if chain else "body",),
        "body": ("header", "done"),
        "done": (),
    }
    if chain:
        graph["bridge"] = ("body",)
    function = _function(graph, empty=("header", "bridge"))
    set_successor_probabilities(function.entry(), probabilities_from_weights((1, 1000)))
    body = next(block for block in function.blocks if get_value_name(block) == "body")
    body.operations[0].name = CALL_WORK
    set_successor_probabilities(body, probabilities_from_weights((1, 1)))
    # Greedy placement leaves the rare loop behind the return. Its original
    # header forwards to body; outlining body would remove every retained
    # member of its scope and leave no insertion point for its cold suffix.
    assert _order(function) == ["entry", "hot", "done", "body"]


@pytest.mark.parametrize("reverse", [False, True])
def test_loop_with_triangle_takes_one_branch_per_iteration(reverse: bool) -> None:
    skip = ("latch", "then")
    back = ("body", "done")
    function = _function(
        {
            "entry": ("body",),
            "body": skip[::-1] if reverse else skip,
            "then": ("latch",),
            "latch": back[::-1] if reverse else back,
            "done": (),
        }
    )
    # Cut in front of the latch, not of the body: the body branches back to
    # the latch when it skips the arm, and the arm jumps there, but neither
    # path takes another branch. With the body first, skipping the arm takes
    # the branch to the latch and the back edge as well.
    assert _order(function) == ["entry", "latch", "body", "then", "done"]


def test_loop_around_recursive_call_is_not_rotated() -> None:
    graph: dict[str, tuple[str, ...]] = {
        "entry": ("body",),
        "body": ("latch", "then"),
        "then": ("latch",),
        "latch": ("body", "done"),
        "done": (),
    }
    function = _function(graph)
    then = function.blocks[2]
    layout_blocks(function, recursive_call=lambda operation: operation.block is then)
    # Each call enters the loop once, so entering and leaving it by falling
    # through counts as much as the iterations.
    assert [get_value_name(block) for block in function.blocks[:-1]] == [
        "entry",
        "body",
        "then",
        "latch",
        "done",
    ]


def test_rotation_puts_triangle_join_before_while_loop_header() -> None:
    function = _function(
        {
            "entry": ("header",),
            "header": ("done", "body"),
            "body": ("latch", "then"),
            "then": ("latch",),
            "latch": ("header",),
            "done": (),
        }
    )
    assert _order(function) == ["entry", "latch", "header", "body", "then", "done"]


@pytest.mark.parametrize("reverse", [False, True])
def test_nested_triangle_arms_stay_before_the_join(reverse: bool) -> None:
    first = ("outer", "join")
    second = ("inner", "join")
    function = _function(
        {
            "entry": first[::-1] if reverse else first,
            "outer": second[::-1] if reverse else second,
            "inner": ("join",),
            "join": (),
        }
    )
    assert _order(function) == ["entry", "outer", "inner", "join"]


@pytest.mark.parametrize("reverse", [False, True])
def test_diamond_likely_arm_falls_through_to_join(reverse: bool) -> None:
    branches = ("left", "right") if reverse else ("right", "left")
    function = _function(
        {
            "entry": branches,
            "left": ("join",),
            "right": ("join",),
            "join": (),
        }
    )
    assert _order(function) == ["entry", *branches, "join"]


def test_diamond_uses_frequency_before_original_branch_direction() -> None:
    function = _function(
        {"entry": ("hot", "cold"), "hot": ("join",), "cold": ("join",), "join": ()}
    )
    set_successor_probabilities(function.blocks[0], probabilities_from_weights((3, 1)))
    assert _order(function) == ["entry", "cold", "hot", "join"]


def test_strongly_cold_triangle_arm_can_still_be_outlined() -> None:
    function = _function({"entry": ("cold", "join"), "cold": ("join",), "join": ()})
    set_successor_probabilities(
        function.blocks[0], probabilities_from_weights((1, 100))
    )
    assert _order(function) == ["entry", "join", "cold"]


def test_many_exit_loop_keeps_arms_inline_and_latch_before_header() -> None:
    graph: dict[str, tuple[str, ...]] = {"entry": ("check0",)}
    for index in range(12):
        following = f"check{index + 1}" if index < 11 else "latch"
        graph[f"check{index}"] = ("done", f"branch{index}")
        graph[f"branch{index}"] = (f"arm{index}", following)
        graph[f"arm{index}"] = (following,)
    graph["latch"] = ("check0",)
    graph["done"] = ()
    order = _order(_function(graph))
    assert order[0] == "entry" and order[-1] == "done"
    assert order.index("latch") + 1 == order.index("check0")
    loop = order[1:-1]
    start = loop.index("check0")
    loop = loop[start:] + loop[:start]
    for index in range(12):
        following = f"check{index + 1}" if index < 11 else "latch"
        assert (
            loop.index(f"branch{index}")
            < loop.index(f"arm{index}")
            < loop.index(following)
        )


def test_complex_diamond_loop_keeps_frequent_join_and_back_edge_fallthroughs() -> None:
    function = _function(
        {
            "entry": ("header",),
            "header": ("short", "long"),
            "long": ("left", "right"),
            "left": ("long_join",),
            "right": ("long_join",),
            "long_join": ("join",),
            "short": ("join",),
            "join": ("header", "done"),
            "done": (),
        }
    )
    header = function.blocks[1]
    set_successor_probabilities(header, probabilities_from_weights((1, 2)))
    order = _order(function)
    # Rotation trades the loop exit's fall-through for the back edge's.
    start = order.index("long_join")
    assert order[start : start + 3] == ["long_join", "join", "header"]
    assert order[-1] == "done"


def _aligned(function: MIFunction) -> dict[str | None, int]:
    return {
        get_value_name(block): block_alignment(block)
        for block in function.blocks
        if block_alignment(block) != 1
    }


def test_loop_block_entered_by_a_jump_is_aligned() -> None:
    function = _function(
        {
            "entry": ("header",),
            "header": ("done", "latch"),
            "latch": ("header",),
            "done": (),
        }
    )
    layout_blocks(function, loop_alignment=16)
    assert [get_value_name(block) for block in function.blocks[:-1]] == [
        "entry",
        "latch",
        "header",
        "done",
    ]
    # The header branches back to the latch, and nothing falls into it, so
    # its padding never runs. The header is what the latch falls into.
    assert _aligned(function) == {"latch": 16}


def test_loop_block_mostly_entered_by_falling_through_is_aligned() -> None:
    function = _function({"entry": ("loop",), "loop": ("done", "loop"), "done": ()})
    layout_blocks(function, loop_alignment=16)
    # The entry falls into the loop once, its back edge far more often: the
    # padding runs once and the back edge lands aligned, as with llc.
    assert _aligned(function) == {"loop": 16}


def test_no_alignment_by_default() -> None:
    function = _function({"entry": ("loop",), "loop": ("done", "loop"), "done": ()})
    layout_blocks(function)
    assert _aligned(function) == {}


def test_nested_loop_with_frequent_fallthrough_is_not_aligned() -> None:
    function = _function(
        {
            "entry": ("outer",),
            "outer": ("done", "preheader"),
            "preheader": ("inner",),
            "inner": ("latch", "more"),
            "more": ("latch", "inner"),
            "latch": ("outer",),
            "done": (),
        }
    )
    # Each exit a tenth of the weight of staying.
    for block in function.blocks:
        if get_value_name(block) in ("outer", "inner", "more"):
            set_successor_probabilities(block, probabilities_from_weights((1, 10)))
    layout_blocks(function, loop_alignment=16)
    assert [get_value_name(block) for block in function.blocks[:-1]] == [
        "entry",
        "latch",
        "outer",
        "preheader",
        "inner",
        "more",
        "done",
    ]
    # The inner loop runs about six times per fall-through into it, ten
    # times per function entry. That passes the relative coldness test but
    # would execute padding repeatedly in the outer loop. The outer loop's
    # latch is a jump target.
    assert _aligned(function) == {"latch": 16}


def test_innermost_loop_running_often_per_fallthrough_is_aligned() -> None:
    function = _function(
        {
            "entry": ("outer",),
            "outer": ("done", "preheader"),
            "preheader": ("inner",),
            "inner": ("latch", "inner"),
            "latch": ("outer",),
            "done": (),
        }
    )
    layout_blocks(function, loop_alignment=16)
    assert [get_value_name(block) for block in function.blocks[:-1]] == [
        "entry",
        "preheader",
        "inner",
        "latch",
        "outer",
        "done",
    ]
    # 110 visits per function entry, ten of them falling through: eleven
    # iterations per execution of the padding.
    assert _aligned(function) == {"preheader": 16, "inner": 16}


def test_nested_loop_entered_only_by_jump_is_still_aligned() -> None:
    function = _function(
        {
            "entry": ("outer",),
            "outer": ("done", "inner"),
            "inner": ("latch", "inner"),
            "latch": ("outer",),
            "done": (),
        }
    )
    layout_blocks(function, loop_alignment=16)
    assert [get_value_name(block) for block in function.blocks[:-1]] == [
        "entry",
        "inner",
        "latch",
        "outer",
        "done",
    ]
    # The entry jumps past the inner loop to the outer header. Both the
    # outer header and the inner back edge jump into it, skipping padding.
    assert _aligned(function) == {"inner": 16}


def _line_runs(function: MIFunction) -> dict[str | None, int]:
    return {
        get_value_name(block): block_line_run(block)
        for block in function.blocks
        if block_line_run(block)
    }


def test_hot_innermost_loop_in_a_row_is_a_line_run() -> None:
    function = _function(
        {
            "entry": ("header",),
            "header": ("done", "latch"),
            "latch": ("header",),
            "done": (),
        }
    )
    layout_blocks(function, loop_alignment=16, line_runs=True)
    # Both loop blocks follow each other, the latch first.
    assert _line_runs(function) == {"latch": 2}
    function.properties.discard(BLOCKS_LAYOUTED)
    layout_blocks(function, loop_alignment=16)
    assert _line_runs(function) == {}


def test_side_path_behind_the_cycle_is_left_out_of_the_line_run() -> None:
    # The test is not the header's: a header branching to the latch and to
    # a side path would put the latch above itself.
    function = _function(
        {
            "entry": ("loop",),
            "loop": ("test",),
            "test": ("side", "rest"),
            "side": ("rest",),
            "rest": ("loop", "done"),
            "done": (),
        }
    )
    for block in function.blocks:
        if get_value_name(block) == "test":
            set_successor_probabilities(block, probabilities_from_weights((1, 30)))
        if get_value_name(block) == "rest":
            set_successor_probabilities(block, probabilities_from_weights((30, 1)))
    layout_blocks(function, loop_alignment=16, line_runs=True)
    assert [get_value_name(block) for block in function.blocks[:-1]] == [
        "entry",
        "loop",
        "test",
        "rest",
        "side",
        "done",
    ]
    # The side path follows the cycle and jumps back into its middle: the
    # run ends with `rest`, whose back edge closes the cycle.
    assert _line_runs(function) == {"loop": 3}


def test_loop_with_a_call_is_no_line_run() -> None:
    function = _function({"entry": ("loop",), "loop": ("done", "loop"), "done": ()})
    loop = function.blocks[1]
    loop.operations.insert(0, Operation(CALL_WORK, loop, MIOperationProperties()))
    layout_blocks(function, loop_alignment=16, line_runs=True)
    assert _line_runs(function) == {}


def test_loop_running_few_rounds_per_fallthrough_is_no_line_run() -> None:
    function = _function(
        {
            "entry": ("outer",),
            "outer": ("done", "preheader"),
            "preheader": ("inner",),
            "inner": ("latch", "inner"),
            "latch": ("outer",),
            "done": (),
        }
    )
    layout_blocks(function, loop_alignment=16, line_runs=True)
    # Eleven rounds per fall-through from the preheader.
    assert _line_runs(function)["inner"] == 1
    for block in function.blocks:
        if get_value_name(block) == "inner":
            # Back to itself once for every two exits: 1.5 rounds.
            set_successor_probabilities(block, probabilities_from_weights((2, 1)))
    function.properties.discard(BLOCKS_LAYOUTED)
    layout_blocks(function, loop_alignment=16, line_runs=True)
    assert "inner" not in _line_runs(function)


def test_alignment_survives_printing_and_parsing() -> None:
    text = """func @aligned scheduled registers_assigned blocks_layouted {
  ^entry(%s:state):
    x.JMP_1
    > ^loop %s
  ^loop(%s1:state) align=16 line_run=1:
    x.JMP_1
    > ^loop %s1
  ^exit(%end:state):
}
"""
    function = parse_mir_fragment(StringIO(text))[0]
    assert _aligned(function) == {"loop": 16}
    assert _line_runs(function) == {"loop": 1}
    output = StringIO()
    print_function(print_context(output), function)
    assert output.getvalue() == text
    with pytest.raises(Exception, match="not a power of 2"):
        parse_mir_fragment(StringIO(text.replace("align=16", "align=12")))


def test_fixed_conditional_keeps_its_not_taken_edge_as_fallthrough() -> None:
    function = _function(
        {
            "entry": ("header",),
            "header": ("body", "done"),
            "body": ("done", "header"),
            "done": (),
        }
    )
    assert _order(function) == ["entry", "header", "body", "done"]
    header = next(
        block for block in function.blocks if get_value_name(block) == "header"
    )
    header.terminator().name = SHAPES[ControlFlowShape.CONDITIONAL_FIXED]
    function.properties.discard(BLOCKS_LAYOUTED)
    # The header cannot fall through into its taken target, the body, so the
    # body falls into the header instead, which branches back to it.
    assert _order(function) == ["entry", "body", "header", "done"]


@pytest.mark.parametrize("empty", [False, True])
@pytest.mark.parametrize("ring", [False, True])
def test_long_chains(empty: bool, ring: bool) -> None:
    names = [f"b{index}" for index in range(2000)]
    graph: dict[str, tuple[str, ...]] = {"entry": (names[0],)}
    graph.update((name, (successor,)) for name, successor in pairwise(names))
    graph[names[-1]] = (names[0],) if ring else ()
    function = _function(graph, tuple(names) if empty else ())
    original = list(function.blocks)
    layout_blocks(function)
    if empty and not ring:
        assert function.blocks == [original[0], original[-2], original[-1]]
        assert function.entry().outs[0].dest is original[-2]
        assert all(block.parent is None for block in original[1:-2])
    else:
        assert set(function.blocks) == set(original)
        assert len(function.blocks) == len(names) + 2


@pytest.mark.parametrize("ring", [False, True])
@pytest.mark.parametrize("reverse", [False, True])
def test_forwarding_shared_tails(ring: bool, reverse: bool) -> None:
    graph = {
        "left": ("tail",),
        "right": ("tail",),
        "tail": ("end",),
        "end": ("tail",) if ring else (),
    }
    if reverse:
        graph = dict(reversed(graph.items()))
    function = _function({"entry": ("left", "right"), **graph}, tuple(graph))
    forward = forwarding_blocks(function)
    if ring:
        # Both the ring and paths entering it must stay, whichever is seen first.
        assert not forward
    else:
        blocks = {get_value_name(block): block for block in function.blocks}
        assert forward == {
            blocks[name]: blocks["end"] for name in ("left", "right", "tail")
        }


def test_empty_blocks_are_forwarded() -> None:
    function = _function(
        {
            "entry": ("split.a", "split.b"),
            "split.a": ("join",),
            "split.b": ("join",),
            "join": (),
        },
        empty=("split.a",),
    )
    blocks = {get_value_name(block): block for block in function.blocks}
    layout_blocks(function)
    assert blocks["entry"].outs[0].dest is blocks["join"]
    assert blocks["split.a"].parent is None
    assert "split.a" not in [get_value_name(block) for block in function.blocks]


def test_ring_of_empty_blocks_stays() -> None:
    function = _function({"entry": ("a",), "a": ("b",), "b": ("a",)}, empty=("a", "b"))
    assert forwarding_blocks(function) == {}
    assert set(_order(function)[1:]) == {"a", "b"}


def test_forwarding_composes_arguments_and_preserves_verified_roundtrip() -> None:
    function = parse_mir_fragment(
        StringIO("""func @forward scheduled registers_assigned {
  ^entry(%s:state, %a:x.rax, %b:x.rbx):
    x.JMP_1
    > ^first %s, %b, %a
  ^first(%s1:state, %unused:x.rbx, %value:x.rax):
    x.JMP_1
    > ^second %s1, %value
  ^second(%s2:state, %value2:x.rax):
    x.JMP_1
    > ^done %s2, %value2
  ^done(%s3:state, %result:x.rax):
    x.RET64
    > ^exit %s3, %result
  ^exit(%end:state, %returned:x.rax):
}
""")
    )[0]
    entry, first, second, done, exit_block = function.blocks
    stale_arguments = [*first.arguments, *second.arguments]
    layout_blocks(function)
    assert function.blocks == [entry, done, exit_block]
    edge = entry.outs[0]
    assert edge.dest is done
    assert [operand.value for operand in edge.operands] == entry.arguments[:2]
    assert done.ins == [edge]
    assert all(
        isinstance(argument.owner, Block)
        and not argument.uses
        and argument not in argument.owner.arguments
        for argument in stale_arguments
    )
    for block in (first, second):
        assert block.parent is None
        assert not block.ins and not block.outs and not block.operations
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors
    output = StringIO()
    print_function(print_context(output), function)
    assert "blocks_layouted" in output.getvalue()
    parsed = parse_mir_fragment(StringIO(output.getvalue()))[0]
    assert parsed.has_property(BLOCKS_LAYOUTED)
    check_function(ctx, parsed)
    assert not ctx.errors
    original = list(function.blocks)
    layout_blocks(function)
    assert function.blocks == original


def test_forwarding_keeps_arguments_used_beyond_the_outgoing_edge() -> None:
    function = parse_mir_fragment(
        StringIO("""func @live scheduled registers_assigned {
  ^entry(%s:state, %a:x.rax):
    x.JMP_1
    > ^bridge %s, %a
  ^bridge(%s1:state, %value:x.rax):
    x.JMP_1
    > ^done %s1
  ^done(%s2:state):
    x.RET64
    > ^exit %s2, %value
  ^exit(%end:state, %result:x.rax):
}
""")
    )[0]
    bridge = function.blocks[1]
    layout_blocks(function)
    assert bridge in function.blocks
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def test_one_exit_per_loop_falls_through() -> None:
    # Two exits from one loop: only one of them can come right after it.
    function = _function(
        {
            "entry": ("header",),
            "header": ("out.a", "body"),
            "body": ("out.b", "latch"),
            "latch": ("header",),
            "out.a": (),
            "out.b": (),
        }
    )
    order = _order(function)
    assert order[0] == "entry"
    loop = {"header", "body", "latch"}
    after_loop = [
        order[index + 1]
        for index, name in enumerate(order[:-1])
        if name in loop and order[index + 1] not in loop
    ]
    assert len(after_loop) == 1


@pytest.mark.parametrize("seed", range(100))
@pytest.mark.parametrize(
    "conditional_shape",
    [ControlFlowShape.CONDITIONAL, ControlFlowShape.CONDITIONAL_FIXED],
)
def test_every_block_is_placed_once(
    seed: int, conditional_shape: ControlFlowShape
) -> None:
    rng = random.Random(seed)  # noqa: S311
    count = rng.randint(1, 12)
    names = ["entry", *(f"b{index}" for index in range(1, count))]
    graph: dict[str, tuple[str, ...]] = {}
    for name in names:
        successors = rng.sample(names[1:], min(len(names) - 1, rng.choice((0, 1, 2))))
        graph[name] = tuple(successors)
    empty = tuple(
        name for name in names[1:] if len(graph[name]) == 1 and rng.random() < 0.3
    )
    function = _function(graph, empty)
    for block in function.blocks[:-1]:
        if len(block.outs) == 2:
            block.terminator().name = SHAPES[conditional_shape]
    layout_blocks(function)
    order = function.blocks[:-1]
    assert order[0] is function.entry()
    assert len(set(order)) == len(order)
    assert function.exit() not in order

    # Exactly the blocks reachable from the entry, forwarded ones aside.
    reachable = {function.entry()}
    worklist = [function.entry()]
    while worklist:
        for edge in worklist.pop().outs:
            if edge.dest not in reachable:
                reachable.add(edge.dest)
                worklist.append(edge.dest)
    reachable.discard(function.exit())
    assert set(order) == reachable
