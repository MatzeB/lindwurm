"""`blockaddress` in MIR: the labels that indirect branches land on.

LLVM's `blockaddress(@function, %label)` is the address of a block, which
only an `indirectbr` of that function may jump to. MIR labels it by the
block's position in the LLVM function (`block_address_labels()`), never by
a name: names are a help for reading and must not change the output
(doc/x86_isel.md):

- The block an `indirectbr` edge enters carries it as
  `MIBlockProperties.block_address`. Splitting that edge moves it to the
  new block, so that whatever the edge has to transfer happens there.
  Before allocation, at most one indirect source may enter each label.
  Allocated dispatch-tail copies can share it: they retain the landing's
  physical register homes and need no further edge-move insertion.
- `MIFunction.block_addresses` lists every label of the function that a
  `blockaddress` anywhere in the module names; the emitter defines those
  no block carries any more at the end of the function, as llc does.
- Code refers to the address through the symbol `block_address_symbol()`
  makes, data through its `BlockAddress` constant; the emitter spells both
  as the same private label.
"""

from __future__ import annotations

import re

from ir.ir import Block, Trait
from ir.print import format_name
from llvm_ir.basic_block import BasicBlock
from llvm_ir.constants import BlockAddress, BlockLabel
from llvm_ir.function import Function
from llvm_ir.transform import BlockLabelCache

from .jump_table import block_jump_table
from .mifunction import block_address, set_block_address
from .mioperation import ControlFlowShape, MIOperationName
from .symbol import SymbolName

_SYMBOL = re.compile(r'blockaddress\(@("[^"]*"|[^,]*), %(.*)\)')


def block_address_symbol(function: str, label: str) -> SymbolName:
    """The symbol of `blockaddress(@function, %label)`, in LLVM's spelling."""
    return SymbolName(f"blockaddress(@{format_name(function)}, %{label})")


def constant_block_address_symbol(
    constant: BlockAddress, cache: BlockLabelCache | None = None
) -> SymbolName:
    """The symbol of a `blockaddress` constant, labelled by the block's
    position (`block_address_labels()`); a caller that asks for many passes
    a `cache` of the numberings."""
    function, basic_block = constant.operands
    assert isinstance(function, Function)
    if isinstance(basic_block, BlockLabel):
        label = basic_block.label
    else:
        assert isinstance(basic_block, BasicBlock)
        label = (cache or BlockLabelCache()).address_label(function, basic_block)
    return block_address_symbol(function.name, label)


def split_block_address_symbol(symbol: str) -> tuple[str, str] | None:
    """The function, as `format_name()` writes it, and the label of a symbol
    from `block_address_symbol()`; None for any other symbol."""
    match = _SYMBOL.fullmatch(symbol)
    if match is None:
        return None
    return match[1], match[2]


# A generic terminator that jumps to a `blockaddress`.
BLOCK_ADDRESS_BRANCH = Trait("block_address_branch")


def is_block_address_branch(block: Block) -> bool:
    """Whether the block ends in a jump to a `blockaddress`: a generic one,
    or an indirect jump that no jump table dispatches."""
    if not block.operations:
        return False
    name = block.terminator().name
    if name.has_trait(BLOCK_ADDRESS_BRANCH):
        return True
    return (
        isinstance(name, MIOperationName)
        and name.control_flow is ControlFlowShape.INDIRECT
        and block_jump_table(block) is None
    )


def move_block_address(source: Block, target: Block, new_block: Block) -> None:
    """Where `new_block` has been put on the edge from `source` to `target`
    and `source` jumps to a `blockaddress` of `target`, the label goes
    along: the branch lands in `new_block` now."""
    label = block_address(target)
    if label is not None and is_block_address_branch(source):
        set_block_address(target, None)
        set_block_address(new_block, label)
