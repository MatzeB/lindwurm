from __future__ import annotations

from collections.abc import Callable

from llvm_ir.identity import identity_key
from llvm_ir.names import Namer, format_name

from .basic_block import BasicBlock, Instruction
from .constants import BlockAddress, BlockLabel
from .function import Function
from .instructions import Br, Call, CallBase, DbgRecord, MetadataAsValue, Phi
from .metadata_kinds import MD_DBG
from .module import Module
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


def block_address_labels(function: Function) -> dict[BasicBlock, str]:
    """The label of each block in the symbol of its `blockaddress`: its
    position in the function's block order. Names, of the block or of any
    other value, are a help for reading and never enter the output."""
    return {basic_block: str(index) for index, basic_block in enumerate(function)}


class BlockLabelCache:
    """`block_labels()` of each function asked about, computed once: for one
    printing or emission, during which no function changes."""

    __slots__ = ("_address_labels", "_labels")

    def __init__(self) -> None:
        self._labels: dict[object, dict[BasicBlock, str]] = {}
        self._address_labels: dict[object, dict[BasicBlock, str]] = {}

    def address_label(self, function: Function, basic_block: BasicBlock) -> str:
        """The block's `block_address_labels()` entry."""
        key = identity_key(function)
        labels = self._address_labels.get(key)
        if labels is None:
            labels = block_address_labels(function)
            self._address_labels[key] = labels
        return labels[basic_block]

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
            labels = block_address_labels(function)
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
    function.definition_stripped = True
    function.metadata.clear()
    function._personality_index = None
    function._prefix_index = None
    function._prologue_index = None


def strip_debug_info(module: Module) -> None:
    """Remove the module's debug information: debug records, `llvm.dbg.*`
    calls, `!dbg` attachments and `!llvm.dbg.cu`. Code generated for the
    module must not change (doc/debug_info.md, "Debug info must not change
    code"); the other metadata stays."""
    module.named_metadata[:] = [
        named for named in module.named_metadata if named.name != "llvm.dbg.cu"
    ]
    for global_value in module.globals:
        metadata = getattr(global_value, "metadata", None)
        if metadata:
            metadata[:] = [(kind, node) for kind, node in metadata if kind != MD_DBG]
        if not isinstance(global_value, Function):
            continue
        drop_debug_instructions(global_value)
        for basic_block in global_value:
            for instruction in basic_block:
                if instruction.metadata:
                    instruction.metadata = [
                        (kind, node)
                        for kind, node in instruction.metadata
                        if kind != MD_DBG
                    ]


def is_debug_instruction(instruction: Instruction) -> bool:
    """A debug record or an `llvm.dbg.*` call: information about the code
    that must not change it."""
    if isinstance(instruction, DbgRecord):
        return True
    if not isinstance(instruction, Call) or instruction.uses:
        return False
    target = instruction.operands[CallBase.OP_target]
    return isinstance(target, Function) and target.name.startswith("llvm.dbg.")


def drop_debug_instructions(function: Function) -> None:
    """Erase the debug records and `llvm.dbg.*` calls of `function`, whose
    value arguments count as uses (doc/debug_info.md)."""
    erase_instructions(function, is_debug_instruction)


def erase_instructions(
    function: Function, erased: Callable[[Instruction], bool]
) -> None:
    """Erase the `erased` instructions of `function`, whose results nothing
    uses, with their uses."""
    removed: set[Instruction] = set()
    operands: set[Value] = set()
    for basic_block in function:
        kept = []
        for instruction in basic_block:
            if not erased(instruction):
                kept.append(instruction)
                continue
            assert not instruction.uses
            removed.add(instruction)
            operands.update(instruction.operands)
            instruction.operands.clear()
            instruction._parent = None
        if len(kept) != len(basic_block.instructions):
            basic_block.instructions[:] = kept
    # Remove each affected use list's debug entries in one pass, retaining
    # the position of every surviving use.
    for operand in operands:
        operand.uses[:] = [use for use in operand.uses if use.user not in removed]
    # A value a record describes, `metadata i32 %x`, is the operand of the
    # record's wrapper: once nothing reads the wrapper, its use goes as well,
    # or passes that count uses would see the record still (`_only_counts()`
    # of strength reduction kept a counter alive with `-g`).
    described: dict[Value, None] = {}
    wrappers: set[User] = set()
    for operand in operands:
        if isinstance(operand, MetadataAsValue) and not operand.uses:
            wrappers.add(operand)
            for value in operand.operands:
                described[value] = None
            operand.operands.clear()
    for value in described:
        value.uses[:] = [use for use in value.uses if use.user not in wrappers]


def split_after(
    function: Function, call: CallBase, namer: Namer, suffix: str
) -> BasicBlock:
    """Move what follows `call` in its block into a new block behind it, and
    end the call's block with a branch there; the new block."""
    block = call.parent
    rest = BasicBlock()
    rest.name = namer(f"{block.name or 'bb'}.{suffix}")
    rest._parent = function
    function.basic_blocks.insert(function.basic_blocks.index(block) + 1, rest)
    index = block.instructions.index(call) + 1
    moved = block.instructions[index:]
    del block.instructions[index:]
    for instruction in moved:
        instruction._parent = rest
        rest.instructions.append(instruction)
    # The successors' phis now come from `rest`.
    for successor in dict.fromkeys(_successors(rest)):
        for phi in successor.instructions:
            if not isinstance(phi, Phi):
                break
            for operand_index in range(1, len(phi.operands), 2):
                if phi.operands[operand_index] is block:
                    set_operand(phi, operand_index, rest)
    branch = Br(None, (rest,))
    branch._parent = block
    block.instructions.append(branch)
    return rest


def _successors(block: BasicBlock) -> list[BasicBlock]:
    if not block.instructions:
        return []
    terminator = block.instructions[-1]
    return [
        operand for operand in terminator.operands if isinstance(operand, BasicBlock)
    ]
