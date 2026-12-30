"""Exercise branch layout with small signed instruction displacements."""

from __future__ import annotations

from unittest.mock import patch

import pytest

from aarch64.branches import plan_branches
from aarch64.gen import instructions as i
from aarch64.stack import SAVE_VARARG_Q
from ir.ir import Block
from mir.mifunction import MIFunction
from mir.mioperation import new_mi_operation
from passes.refusal import RefusedInputError


def _blocks(*sizes: int) -> MIFunction:
    """Only real instruction counts and the outgoing branches affect layout."""
    function = MIFunction(container=None)
    for size in (*sizes, 0):
        block = Block(parent=function)
        function.blocks.append(block)
        for _ in range(size):
            new_mi_operation(i.I_MOVZWi, block, i.MOVZWiProperties(0, 0))
    return function


def _branch(block: Block, target: Block, other: Block) -> None:
    new_mi_operation(i.I_Bcc, block, i.BccProperties(0))
    block.add_successor(target)
    block.add_successor(other)


@pytest.mark.parametrize(("padding", "expand"), [(2, False), (3, True)])
def test_forward(padding: int, expand: bool) -> None:
    f = _blocks(0, padding, 0)
    first, middle, last, _ = f.blocks
    _branch(first, middle, last)
    new_mi_operation(i.I_B, middle)
    middle.add_successor(last)
    new_mi_operation(i.I_RET, last)
    (jump,) = plan_branches(f, conditional_bits=3)[first]
    assert jump.cond == 1 and jump.target is last
    assert jump.expanded is expand


def test_vector_argument_saves() -> None:
    # The back edge is five instructions away: four STPs and one MOV.
    f = _blocks(1, 0, 0)
    first, middle, last, _ = f.blocks
    new_mi_operation(SAVE_VARARG_Q, first)
    new_mi_operation(i.I_B, first)
    first.add_successor(middle)
    _branch(middle, first, last)
    new_mi_operation(i.I_RET, last)
    assert plan_branches(f, conditional_bits=3)[middle][0].expanded


@pytest.mark.parametrize(("padding", "expand"), [(4, False), (5, True)])
def test_backward(padding: int, expand: bool) -> None:
    f = _blocks(padding, 0, 0)
    first, middle, last, _ = f.blocks
    new_mi_operation(i.I_B, first)
    first.add_successor(middle)
    _branch(middle, first, last)
    new_mi_operation(i.I_RET, last)
    assert plan_branches(f, conditional_bits=3)[middle][0].expanded is expand


def test_growth_requires_second_pass() -> None:
    f = _blocks(0, 0, 1, 2, 0)
    first, second, third, fourth, last, _ = f.blocks
    # The first Bcc starts at +3. The second is +4, so its expansion
    # pushes the first over the limit too.
    _branch(first, fourth, second)
    _branch(second, last, third)
    for block, dest in ((third, fourth), (fourth, last)):
        new_mi_operation(i.I_B, block)
        block.add_successor(dest)
    new_mi_operation(i.I_RET, last)
    plan = plan_branches(f, conditional_bits=3)
    assert plan[first][0].expanded and plan[second][0].expanded
    with pytest.raises(RefusedInputError, match="B target out of range"):
        plan_branches(f, conditional_bits=3, jump_bits=3)


@pytest.mark.parametrize("bits", [14, 19])
@pytest.mark.parametrize("backward", [False, True])
@pytest.mark.parametrize("overflow", [False, True])
def test_register_branch_limit(bits: int, backward: bool, overflow: bool) -> None:
    f = _blocks(0, 0, 0)
    first, middle, last, _ = f.blocks
    test, jump = (middle, first) if backward else (first, middle)
    if bits == 14:
        new_mi_operation(i.I_TBNZX, test, i.TBNZXProperties(63))
    else:
        new_mi_operation(i.I_CBNZW, test)
    test.add_successor(first if backward else middle)
    test.add_successor(last)
    new_mi_operation(i.I_B, jump)
    jump.add_successor(middle if backward else last)
    new_mi_operation(i.I_RET, last)
    # The branch itself counts in the forward displacement only.
    limit = 1 << (bits - 1)
    pad = limit + overflow if backward else limit - 2 + overflow
    with patch(
        "aarch64.branches._body_size",
        side_effect=[pad, 0, 1] if backward else [0, pad, 1],
    ):
        (branch,) = plan_branches(f)[test]
    assert branch.expanded is overflow
    assert branch.cond == int(backward)
