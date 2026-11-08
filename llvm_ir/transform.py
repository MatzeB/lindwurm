from __future__ import annotations

from llvm_ir.identity import identity_key
from llvm_ir.names import format_name

from .basic_block import BasicBlock, Instruction
from .constants import BlockAddress, BlockLabel
from .function import Function
from .types import typ_label, typ_void
from .values import Use, User, Value


def set_operand(user: User, index: int, value: Value) -> None:
    old = user.operands[index]
    if old is value:
        return
    old.uses[:] = [u for u in old.uses if not (u.user is user and u.index == index)]
    user.operands[index] = value
    value.uses.append(Use(user, index))


def insert_before(anchor: Instruction, instruction: Instruction) -> None:
    block = anchor.parent
    assert instruction not in block.instructions
    assert instruction._parent is None or instruction._parent is block
    instruction._parent = block
    block.instructions.insert(block.instructions.index(anchor), instruction)


def erase_instruction(instruction: Instruction) -> None:
    assert not instruction.uses
    instruction.parent.instructions.remove(instruction)
    clear_operands(instruction)
    instruction._parent = None


def clear_operands(user: User) -> None:
    """Drop input references, including when disconnecting a cyclic SSA graph."""
    for index, operand in enumerate(user.operands):
        operand.uses[:] = [
            use for use in operand.uses if not (use.user is user and use.index == index)
        ]
    user.operands.clear()


def replace_all_uses_with(value: Value, replacement: Value) -> None:
    if value is replacement:
        return

    for use in value.uses:
        user = use.user
        user.operands[use.index] = replacement
        replacement.uses.append(use)
    value.uses.clear()


def block_labels(function: Function) -> dict[BasicBlock, str]:
    """The name of each block as written behind `%`: its own, or its number
    among the unnamed values of the function, as the printer numbers them."""
    labels: dict[BasicBlock, str] = {}
    number = sum(1 for argument in function.arguments if argument.name is None)
    for basic_block in function:
        if basic_block.name is not None:
            labels[basic_block] = format_name(basic_block.name)
        else:
            labels[basic_block] = str(number)
            number += 1
        for instruction in basic_block:
            if instruction.name is None and instruction.type is not typ_void:
                number += 1
    return labels


class BlockLabelCache:
    """`block_labels()` of each function asked about, computed once: for one
    printing or emission, during which no function changes."""

    __slots__ = ("_labels",)

    def __init__(self) -> None:
        self._labels: dict[object, dict[BasicBlock, str]] = {}

    def label(self, function: Function, basic_block: BasicBlock) -> str | None:
        """The block's label, None for a block not in `function`."""
        key = identity_key(function)
        labels = self._labels.get(key)
        if labels is None:
            labels = block_labels(function)
            self._labels[key] = labels
        return labels.get(basic_block)


def strip_definition(function: Function) -> None:
    """Make a defined function its declaration: drop the body, the metadata
    attachments, the personality and the prefix and prologue data, along
    with the uses they made of other values. The attributes stay, as a
    declaration has them for its callers; a `blockaddress` of one of its
    blocks names a `BlockLabel` from then on."""
    labels: dict[BasicBlock, str] | None = None
    for basic_block in function:
        uses = [use for use in basic_block.uses if isinstance(use.user, BlockAddress)]
        if not uses:
            continue
        if labels is None:
            labels = block_labels(function)
        label = BlockLabel(typ_label, labels[basic_block])
        for use in uses:
            use.user.operands[use.index] = label
            label.uses.append(use)
        basic_block.uses[:] = [use for use in basic_block.uses if use not in uses]
    dead: set[object] = {identity_key(function)}
    used: dict[object, Value] = {}
    for user in (function, *(i for block in function for i in block)):
        dead.add(identity_key(user))
        for operand in user.operands:
            used.setdefault(identity_key(operand), operand)
        user.operands.clear()
    for value in used.values():
        value.uses[:] = [
            use for use in value.uses if identity_key(use.user) not in dead
        ]
    function.basic_blocks.clear()
    function.metadata.clear()
    function._personality_index = None
    function._prefix_index = None
    function._prologue_index = None
