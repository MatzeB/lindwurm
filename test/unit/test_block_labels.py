"""Block labels as `blockaddress` names them: numbered once per function."""

from __future__ import annotations

from io import StringIO

from llvm_ir.constants import BlockAddress, ConstantArray
from llvm_ir.transform import BlockLabelCache, block_labels
from llvm_parse.parser import parse
from llvm_print.print import block_address_label, block_name_in

SOURCE = """
@table = constant [3 x ptr] [
  ptr blockaddress(@f, %named),
  ptr blockaddress(@f, %3),
  ptr blockaddress(@g, %1)
]

define i32 @f(ptr %p, i32) {
  indirectbr ptr %p, [label %named, label %3]
named:
  %2 = add i32 %0, 1
  ret i32 %2
3:
  ret i32 0
}

define void @g(ptr %p) {
  indirectbr ptr %p, [label %1]
1:
  ret void
}
"""


def test_cache_agrees_with_numbering_each_function() -> None:
    module = parse(StringIO(SOURCE))
    assert module is not None
    table = module.globals[0].operands[0]
    assert isinstance(table, ConstantArray)
    cache = BlockLabelCache()
    labels = []
    for constant in table.operands:
        assert isinstance(constant, BlockAddress)
        labels.append(block_address_label(constant, cache))
        assert block_address_label(constant) == labels[-1]
    assert labels == ["named", "3", "1"]


def test_cache_has_no_label_for_another_functions_block() -> None:
    module = parse(StringIO(SOURCE))
    assert module is not None
    f, g = module.functions
    cache = BlockLabelCache()
    g_entry, g_block = g.basic_blocks
    assert cache.label(f, g_block) is None
    assert block_name_in(f, g_block, cache) == "<unnamed>"
    assert block_labels(g) == {g_entry: "0", g_block: "1"}
