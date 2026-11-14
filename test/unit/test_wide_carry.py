"""Carry chains of wide integer arithmetic: g.add_carry and g.sub_borrow,
which lower_wide_integers emits where the target policy allows."""

from __future__ import annotations

from io import StringIO
from itertools import pairwise

from ir.ir import Operation, OperationName
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ext_ops import I_AddCarry, I_SubBorrow
from isel.generic_simplify import simplify_context, simplify_generic_mir
from isel.wide_integers import WideIntegerPolicy, lower_wide_integers
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.verify import MIVerifyContext, check_function
from mir_print.print import print_function
from test.mir.fixtures import parse_mir_fragment
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86.print import print_context

LAYOUT = DataLayout(b"e-m:e-p:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128")
CARRIES = WideIntegerPolicy(carry_operations=True)


def _lowered(body: str, policy: WideIntegerPolicy, bits: int = 256) -> MIFunction:
    module = parse(
        StringIO(f"""
        define i{bits} @f(i{bits} %x, i{bits} %y) {{
          {body}
          ret i{bits} %z
        }}
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0], layout=LAYOUT)
    lower_wide_integers(function, policy)
    return function


def _ops(function: MIFunction, name: OperationName) -> list[Operation]:
    return [op for block in function for op in block if op.name is name]


def _text(function: MIFunction) -> str:
    output = StringIO()
    print_function(print_context(output), function)
    return output.getvalue()


def test_default_policy_compares() -> None:
    """Without the policy, carries come from unsigned comparisons."""
    for opcode in ("add", "sub"):
        function = _lowered(f"%z = {opcode} i256 %x, %y", WideIntegerPolicy())
        assert not _ops(function, I_AddCarry)
        assert not _ops(function, I_SubBorrow)
        assert _ops(function, ops.I_ICmp)


def test_chain_of_links() -> None:
    """Each link takes the carry out of the one before; the first one a
    constant false."""
    for opcode, name in (("add", I_AddCarry), ("sub", I_SubBorrow)):
        function = _lowered(f"%z = {opcode} i256 %x, %y", CARRIES)
        links = _ops(function, name)
        assert len(links) == 4
        assert not _ops(function, ops.I_ICmp)
        first = links[0].operands[2].value
        assert first.owner.name is ops.I_IConst
        assert g.value_type(first) == IntegerType(1)
        assert g.int_constant(first) == 0
        for before, link in pairwise(links):
            assert link.operands[2].value is before.results[1]
            assert len(before.results[1].uses) == 1
        assert g.value_type(links[-1].results[1]) == IntegerType(1)
        assert not links[-1].results[1].uses


def test_chain_stops_at_the_top_limb() -> None:
    """An i129 takes four limbs; the chain ends with the third, which holds
    the top bit."""
    function = _lowered("%z = add i129 %x, %y", CARRIES, bits=129)
    assert len(_ops(function, I_AddCarry)) == 3


def test_zero_limbs_before_any_carry() -> None:
    """While no carry can come in, a zero limb adds nothing: adding 2^64
    leaves the low limb alone and starts the chain at the next one."""
    function = _lowered("%z = add i256 %x, 18446744073709551616", CARRIES)
    links = _ops(function, I_AddCarry)
    assert len(links) == 3
    assert g.int_constant(links[0].operands[1].value) == 1
    assert g.int_constant(links[0].operands[2].value) == 0


def test_text_roundtrip_and_verify() -> None:
    for opcode in ("add", "sub"):
        function = _lowered(f"%z = {opcode} i192 %x, %y", CARRIES, bits=192)
        text = _text(function)
        assert ("g.add_carry" if opcode == "add" else "g.sub_borrow") in text
        (parsed,) = parse_mir_fragment(StringIO(text))
        assert _text(parsed) == text
        ctx = MIVerifyContext()
        check_function(ctx, parsed)
        assert not ctx.errors


def test_simplify_leaves_links() -> None:
    """Instruction simplification replaces operations of one data result;
    a link has two and stays as it is."""
    function = _lowered("%z = add i256 %x, %y", CARRIES)
    before = _text(function)
    simplify_generic_mir(function, simplify_context(function))
    assert len(_ops(function, I_AddCarry)) == 4
    assert _text(function) == before
