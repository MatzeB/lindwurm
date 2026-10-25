from __future__ import annotations

import gc
import weakref

from graph.dominance import compute_dominator_tree
from llvm_analysis.recurrence import LoopRecurrences
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.transform import erase_instruction
from llvm_ir.types import IntegerType, typ_void
from llvm_ir.values import Value
from llvm_transform.lsr_expand import Expander, MulNode, UnknownNode


class _Anchor(Instruction):
    __slots__ = ("__weakref__",)


def _no_edges(_block: BasicBlock) -> tuple[BasicBlock, ...]:
    return ()


def test_expansion_cache_retains_erased_insertion_anchors() -> None:
    block = BasicBlock()
    dominators = compute_dominator_tree(block, _no_edges, _no_edges)
    expander = Expander(LoopRecurrences([]), dominators, str)
    anchor = _Anchor(typ_void, [], None)
    block.append(anchor)
    anchor_ref = weakref.ref(anchor)
    integer = IntegerType(64)
    node = MulNode(integer, 3, UnknownNode(integer, Value(integer)))
    original = expander.expand(node, anchor)

    erase_instruction(anchor)
    del anchor
    gc.collect()
    # The cache must keep the anchor alive so its address cannot be recycled
    # for a new insertion point whose available definitions are different.
    assert anchor_ref() is not None

    replacement = _Anchor(typ_void, [], None)
    replacement._parent = block
    block.instructions.insert(0, replacement)
    expanded = expander.expand(node, replacement)
    assert isinstance(expanded, Instruction)
    assert expanded is not original
    assert block.instructions.index(expanded) < block.instructions.index(replacement)
    assert expander.expand(node, replacement) is expanded
