"""Spill stores into a slot that holds the value already go, others stay."""

from __future__ import annotations

from io import StringIO

import pytest

from mir.mifunction import MIFunction
from mir.mistack import StackObject
from regalloc.check import SlotConstant, SlotLoad, SlotStore
from regalloc.filled_stores import remove_filled_stores
from test.mir.fixtures import parse_mir_fragment
from x86.mutate import classify_transfer

_FRAME = """\
  ^exit(%90:state, %91:x.rax):
  frame {
    stack: size=8, align=8, does_not_escape=true, model=direct
    stack.0: size=4, align=4, does_not_escape=true, model=direct
  }
}
"""


def _function(body: str) -> MIFunction:
    (function,) = parse_mir_fragment(
        StringIO("func @f scheduled registers_assigned {\n" + body + _FRAME)
    )
    return function


def _stores(function: MIFunction) -> list[str]:
    """The names of the values the spill stores of `function` write, in
    order."""
    names = []
    for block in function.blocks:
        for operation in block.operations:
            transfer = classify_transfer(operation)
            if isinstance(transfer, SlotStore):
                value = operation.operands[transfer.operand].value
                names.append(function.value_names.get(value, str(value.number)))
    return names


def _slots(function: MIFunction) -> set[StackObject]:
    slots: set[StackObject] = set()
    for block in function.blocks:
        for operation in block.operations:
            transfer = classify_transfer(operation)
            if isinstance(transfer, (SlotStore, SlotConstant, SlotLoad)):
                assert isinstance(transfer.slot, StackObject)
                slots.add(transfer.slot)
    return slots


def _removed(body: str) -> tuple[int, list[str]]:
    function = _function(body)
    count = remove_filled_stores(function, _slots(function), classify_transfer)
    return count, _stores(function)


_ENTRY = """\
  ^entry(%0:state, %x:x.rdi, %y:x.rsi):
    %3:state = g.frame_setup %0:state
"""


def test_a_restored_value_stored_back_in_a_loop_goes() -> None:
    count, stores = _removed(
        _ENTRY
        + """\
    %4:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    x.JMP_1
    > ^loop %0
  ^loop(%5:state):
    %6:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    %8:state = x.MOV64mr [stack] %3:state, %r:x.gr64
    %9:x.eflags = x.TEST64rr %r:x.gr64, %r:x.gr64
    x.JCC_1 [$x.not_equal] %9:x.eflags
    > ^loop %5
    > ^done %5
  ^done(%10:state):
    x.RET64 %10:state
    > ^exit %10, %r
"""
    )
    assert count == 1
    assert stores == ["x"]


def test_a_slot_no_path_filled_before_the_loop_keeps_its_store() -> None:
    # The first round reads what the store of that round wrote.
    count, stores = _removed(
        _ENTRY
        + """\
    x.JMP_1
    > ^loop %0
  ^loop(%5:state):
    %8:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    %6:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    %7:state = x.MOV64mr [stack] %3:state, %y:x.gr64
    %9:x.eflags = x.TEST64rr %r:x.gr64, %r:x.gr64
    x.JCC_1 [$x.not_equal] %9:x.eflags
    > ^loop %5
    > ^done %5
  ^done(%10:state):
    x.RET64 %10:state
    > ^exit %10, %r
"""
    )
    assert count == 0
    assert stores == ["x", "y"]


_DIAMOND = """\
    %4:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    %5:x.eflags = x.TEST64rr %y:x.gr64, %y:x.gr64
    x.JCC_1 [$x.not_equal] %5:x.eflags
    > ^left %0
    > ^right %0
  ^left(%6:state):
    x.JMP_1
    > ^join %6
  ^right(%7:state):
{right}
    x.JMP_1
    > ^join %7
  ^join(%8:state):
    %9:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    %10:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    x.RET64 %8:state
    > ^exit %8, %r
"""


def test_a_store_goes_when_every_path_stored_the_same() -> None:
    right = """\
    %c:x.gr64[x.rcx] = x.MOV64rr %x:x.gr64
    %11:state = x.MOV64mr [stack] %3:state, %c:x.gr64"""
    count, stores = _removed(_ENTRY + _DIAMOND.format(right=right))
    # The copy's store repeats the entry's, and the join's both.
    assert count == 2
    assert stores == ["x"]


def test_a_store_stays_when_one_path_stored_another_value() -> None:
    right = "    %11:state = x.MOV64mr [stack] %3:state, %y:x.gr64"
    count, stores = _removed(_ENTRY + _DIAMOND.format(right=right))
    assert count == 0
    assert stores == ["x", "y", "x"]


def test_a_dominating_store_resumes_beyond_one_subtree() -> None:
    count, stores = _removed(
        _ENTRY
        + """\
    %4:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    %5:x.eflags = x.TEST64rr %y:x.gr64, %y:x.gr64
    x.JCC_1 [$x.not_equal] %5:x.eflags
    > ^left %0
    > ^right %0
  ^left(%6:state):
    %7:state = x.MOV64mr [stack] %3:state, %y:x.gr64
    x.RET64 %6:state
    > ^exit %6, %x
  ^right(%8:state):
    x.JMP_1
    > ^done %8
  ^done(%9:state):
    %10:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    %11:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    x.RET64 %9:state
    > ^exit %9, %r
"""
    )
    assert count == 1
    assert stores == ["x", "y"]


def test_a_slot_holds_a_loop_argument_its_edges_all_stored() -> None:
    # The header's argument %a takes %x on entry and %b on the back edge;
    # the slot is filled with %x on entry, and with the new value where one
    # arm computes it. So it holds %b at the latch, whichever arm ran.
    count, stores = _removed(
        _ENTRY
        + """\
    %4:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    x.JMP_1
    > ^head %0, %x
  ^head(%5:state, %a:x.gr64[x.rdi]):
    %6:x.eflags = x.TEST64rr %y:x.gr64, %y:x.gr64
    x.JCC_1 [$x.not_equal] %6:x.eflags
    > ^same %5
    > ^new %5
  ^same(%7:state):
    x.JMP_1
    > ^latch %7, %a
  ^new(%8:state):
    %n:x.gr64[x.rdi] = x.LEA64r [1(#0)] %a:x.gr64
    %9:state = x.MOV64mr [stack] %3:state, %n:x.gr64
    x.JMP_1
    > ^latch %8, %n
  ^latch(%10:state, %b:x.gr64[x.rdi]):
    %11:state = x.MOV64mr [stack] %3:state, %b:x.gr64
    %12:x.eflags = x.TEST64rr %b:x.gr64, %b:x.gr64
    x.JCC_1 [$x.not_equal] %12:x.eflags
    > ^head.back %10
    > ^done %10
  ^head.back(%13:state):
    x.JMP_1
    > ^head %13, %b
  ^done(%14:state):
    %15:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    x.RET64 %14:state
    > ^exit %14, %r
"""
    )
    assert count == 1
    assert stores == ["x", "n"]


@pytest.mark.parametrize(
    ("back_a", "back_b", "update", "expected"),
    [
        ("b", "a", "b", (1, ["x", "saved"])),
        ("b", "a", "a", (1, ["x", "a"])),
        ("b", "c", "b", (1, ["x", "saved"])),
        ("b", "c", "a", (1, ["x", "a"])),
    ],
)
def test_a_slot_at_a_rotated_header(
    back_a: str, back_b: str, update: str, expected: tuple[int, list[str]]
) -> None:
    # The latch either writes the next iteration's %a, or leaves the slot
    # one iteration behind. On entry both paths hold %a.
    assert (
        _removed(
            _ENTRY
            + f"""\
    %4:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    x.JMP_1
    > ^head %0, %x, %y, %x
  ^head(%5:state, %a:x.gr64[x.rdi], %b:x.gr64[x.rsi], %c:x.gr64[x.rdx]):
    %6:state = x.MOV64mr [stack] %3:state, %a:x.gr64
    %7:x.eflags = x.TEST64rr %y:x.gr64, %y:x.gr64
    x.JCC_1 [$x.not_equal] %7:x.eflags
    > ^latch %5
    > ^done %5
  ^latch(%8:state):
    %saved:x.gr64[x.rcx] = x.MOV64rr %{update}:x.gr64
    %9:state = x.MOV64mr [stack] %3:state, %saved:x.gr64
    x.JMP_1
    > ^head %8, %{back_a}, %{back_b}, %a
  ^done(%10:state):
    %11:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    x.RET64 %10:state
    > ^exit %10, %r
"""
        )
        == expected
    )


@pytest.mark.parametrize(
    ("initial_b", "removes_header_store"), [("x", True), ("y", False)]
)
def test_a_register_join_without_a_slot_join(
    initial_b: str, removes_header_store: bool
) -> None:
    # %q has a register join but the store of %a dominates both arrivals.
    # For the store of %a to be redundant on the back edge, %b has to
    # agree with %a as well. They take different arguments around the loop.
    count, stores = _removed(
        _ENTRY
        + f"""\
    %4:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    x.JMP_1
    > ^head %0, %x, %{initial_b}
  ^head(%5:state, %a:x.gr64[x.rdi], %b:x.gr64[x.rsi]):
    %6:state = x.MOV64mr [stack] %3:state, %a:x.gr64
    %7:x.eflags = x.TEST64rr %a:x.gr64, %a:x.gr64
    x.JCC_1 [$x.not_equal] %7:x.eflags
    > ^left %5
    > ^right %5
  ^left(%8:state):
    x.JMP_1
    > ^late %8, %a
  ^right(%9:state):
    x.JMP_1
    > ^late %9, %b
  ^late(%10:state, %q:x.gr64[x.rsi]):
    %11:x.eflags = x.TEST64rr %q:x.gr64, %q:x.gr64
    x.JCC_1 [$x.not_equal] %11:x.eflags
    > ^back %10
    > ^reset %10
  ^back(%12:state):
    x.JMP_1
    > ^head %12, %q, %a
  ^reset(%13:state):
    %14:state = x.MOV64mr [stack] %3:state, %y:x.gr64
    %15:x.eflags = x.TEST64rr %b:x.gr64, %b:x.gr64
    x.JCC_1 [$x.not_equal] %15:x.eflags
    > ^head %13, %y, %y
    > ^done %13
  ^done(%16:state):
    %17:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    x.RET64 %16:state
    > ^exit %16, %r
"""
    )
    assert count == int(removes_header_store)
    assert stores == (["x", "y"] if removes_header_store else ["x", "a", "y"])


def test_a_narrow_copy_is_not_the_whole_value() -> None:
    # The 32-bit copy holds zeros where %x has its upper half, and the
    # 8-byte store writes them.
    count, stores = _removed(
        _ENTRY
        + """\
    %4:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    %c:x.gr64<sub_32bit>[x.rcx] = x.MOV32rr %x:x.gr64<sub_32bit>
    %5:state = x.MOV64mr [stack] %3:state, %c:x.gr64
    %6:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    x.RET64 %0:state
    > ^exit %0, %r
"""
    )
    assert count == 0
    assert stores == ["x", "c"]


def test_a_narrow_copy_of_a_narrow_argument_is_not_the_argument() -> None:
    # %x arrives with anything in its upper half; its 32-bit copy has
    # zeros there, and the 8-byte reload reads them: both stores stay.
    count, stores = _removed(
        """\
  ^entry(%0:state, %x:x.rdi<sub_32bit>):
    %3:state = g.frame_setup %0:state
    %4:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    %c:x.gr64[x.rcx] = x.MOV32rr %x:x.gr64<sub_32bit>
    %5:state = x.MOV64mr [stack] %3:state, %c:x.gr64
    %6:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    x.RET64 %0:state
    > ^exit %0, %r
"""
    )
    assert count == 0
    assert stores == ["x", "c"]


def test_a_narrow_slot_holds_the_low_half_of_what_was_stored() -> None:
    # A 4-byte slot: the restored half and a 32-bit copy of the value both
    # hold what the slot holds.
    count, stores = _removed(
        _ENTRY
        + """\
    %4:state = x.MOV32mr [stack.0] %3:state, %x:x.gr64<sub_32bit>
    %5:state, %r:x.gr64<sub_32bit>[x.rax] = x.MOV32rm [stack.0] %3:state
    %6:state = x.MOV32mr [stack.0] %3:state, %r:x.gr64<sub_32bit>
    %c:x.gr64<sub_32bit>[x.rcx] = x.MOV32rr %x:x.gr64<sub_32bit>
    %7:state = x.MOV32mr [stack.0] %3:state, %c:x.gr64<sub_32bit>
    x.RET64 %0:state
    > ^exit %0, %r
"""
    )
    assert count == 2
    assert stores == ["x"]


def test_a_loop_argument_fed_its_own_truncation_is_numbered() -> None:
    # Every edge passes %a 32 bits: the entry and one arm a truncation of
    # another value, the other arm a truncation of %a itself, which is %a
    # once %a is known to hold no more. The numbering has to settle on that
    # rather than take %a for narrow and for whole in turns.
    count, stores = _removed(
        _ENTRY
        + """\
    %4:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    %p:x.gr64<sub_32bit>[x.rdi] = x.MOV32rr %x:x.gr64<sub_32bit>
    x.JMP_1
    > ^head %0, %p
  ^head(%5:state, %a:x.gr64[x.rdi]):
    %6:x.eflags = x.TEST64rr %y:x.gr64, %y:x.gr64
    x.JCC_1 [$x.not_equal] %6:x.eflags
    > ^same %5
    > ^new %5
  ^same(%7:state):
    %8:state = x.MOV32mr [stack.0] %3:state, %a:x.gr64<sub_32bit>
    %c:x.gr64<sub_32bit>[x.rdi] = x.MOV32rr %a:x.gr64<sub_32bit>
    %9:state = x.MOV32mr [stack.0] %3:state, %c:x.gr64<sub_32bit>
    x.JMP_1
    > ^head %7, %c
  ^new(%10:state):
    %n:x.gr64[x.rcx] = x.LEA64r [1(#0)] %a:x.gr64
    %m:x.gr64<sub_32bit>[x.rdi] = x.MOV32rr %n:x.gr64<sub_32bit>
    %11:x.eflags = x.TEST64rr %n:x.gr64, %n:x.gr64
    x.JCC_1 [$x.not_equal] %11:x.eflags
    > ^new.back %10
    > ^done %10
  ^new.back(%12:state):
    x.JMP_1
    > ^head %12, %m
  ^done(%13:state):
    %14:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    x.RET64 %13:state
    > ^exit %13, %r
"""
    )
    assert count == 1
    assert stores == ["x", "a"]


def test_only_the_named_slots_lose_stores() -> None:
    function = _function(
        _ENTRY
        + """\
    %4:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    %5:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    %6:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    x.RET64 %0:state
    > ^exit %0, %r
"""
    )
    assert remove_filled_stores(function, set(), classify_transfer) == 0
    assert remove_filled_stores(function, _slots(function), classify_transfer) == 1


def test_a_constant_goes_when_every_path_stored_the_same_number() -> None:
    stored = "x.MOV64mi32 [stack, 7] %3:state"
    diamond = _DIAMOND.replace("x.MOV64mr [stack] %3:state, %x:x.gr64", stored)
    for right, removed in ((7, 1), (8, 0)):
        body = _ENTRY + diamond.format(
            right=f"    %11:state = x.MOV64mi32 [stack, {right}] %3:state"
        )
        # The stores of the same number that go: the join's, and the one in
        # the block on the right.
        assert _removed(body)[0] == 2 * removed
