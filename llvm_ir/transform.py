from __future__ import annotations

from .basic_block import Instruction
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
