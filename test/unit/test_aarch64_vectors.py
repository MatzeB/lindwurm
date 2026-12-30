"""D and Q choices and the shared legalizer's actual memory accesses."""

from __future__ import annotations

from io import StringIO

import pytest

from aarch64.isel.vector_legalize import NEON
from isel import matchers as g
from isel.generic_ops import I_Load, I_Store
from isel.vector_legalize import TypeAction, legalize_vectors
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType, VectorType
from llvm_parse.parser import parse
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import transfer_to_mir


@pytest.mark.parametrize("bits", (8, 16, 32, 64))
@pytest.mark.parametrize(
    ("size", "widths", "action"),
    [
        (64, (64,), TypeAction.LEGAL),
        (128, (128,), TypeAction.LEGAL),
        (192, (128, 64), TypeAction.SPLIT),
        (256, (128, 128), TypeAction.SPLIT),
    ],
)
def test_integer_pieces(
    bits: int, size: int, widths: tuple[int, ...], action: TypeAction
) -> None:
    layout = DataLayout()
    typ = VectorType(IntegerType(bits), size // bits)
    assert NEON.type_action(typ, layout) is action
    assert tuple(t.num_elements * bits for t in NEON.pieces(typ, layout)) == widths


def test_copy_in_pieces() -> None:
    module = parse(
        StringIO("""
define void @f(ptr %d, ptr %s) {
  %v = load <6 x i32>, ptr %s, align 8
  store <6 x i32> %v, ptr %d, align 8
  ret void
}
""")
    )
    assert module is not None
    function = transfer_to_mir(module.functions[0])
    assert legalize_vectors(function, NEON)
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors
    for opcode in (I_Load, I_Store):
        values = [
            op.results[0] if opcode is I_Load else op.operands[0].value
            for block in function
            for op in block
            if op.name is opcode
        ]
        assert [g.value_type(v) for v in values] == [
            VectorType(IntegerType(32), 4),
            VectorType(IntegerType(32), 2),
        ]


def test_tail_padding() -> None:
    layout = DataLayout()
    typ = VectorType(IntegerType(8), 19)
    assert NEON.type_action(typ, layout) is TypeAction.WIDEN
    assert NEON.pieces(typ, layout) == (
        VectorType(IntegerType(8), 16),
        VectorType(IntegerType(8), 8),
    )
    assert (
        NEON.type_action(VectorType(IntegerType(1), 16), layout) is TypeAction.SCALARIZE
    )
