"""Cutting a vector graph where operations need different pieces."""

from __future__ import annotations

from io import StringIO

from ir.ir import Operation, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.vector_cuts import GraphCuts, cut_graph
from isel.vector_legalize import vector_components
from llvm_ir.function import Function
from llvm_ir.types import Type, VectorType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import transfer_to_mir
from x86.isel.vector_legalize import legalize_x86_vectors
from x86.policy import x86_policy


def _parse(source: str) -> Function:
    module = parse(StringIO(source))
    assert module is not None
    return next(f for f in module.functions if f.basic_blocks)


def _transfer(source: str) -> MIFunction:
    return transfer_to_mir(_parse(source))


def _pieces(bits: int, typ: VectorType) -> tuple[Type, ...]:
    """`typ` of dwords in pieces of `bits`, or whole where it is no wider."""
    lanes = bits // 32
    if typ.num_elements <= lanes:
        return (typ,)
    assert typ.num_elements % lanes == 0
    return (VectorType(typ.element_type, lanes),) * (typ.num_elements // lanes)


def _wide(typ: VectorType) -> tuple[Type, ...]:
    return _pieces(512, typ)


def _narrow(typ: VectorType) -> tuple[Type, ...]:
    return _pieces(256, typ)


def _cut(function: MIFunction, names: tuple[MIOperationName, ...]) -> GraphCuts:
    cuts = GraphCuts()
    group = [op for block in function for op in block if op.name in names]
    cut_graph(group, _wide, _narrow, cuts)
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors
    return cuts


def _graph_of(
    function: MIFunction, cuts: GraphCuts, name: MIOperationName
) -> list[Operation]:
    """The only graph with an operation `name`."""
    (graph,) = (
        component
        for component, _arguments in vector_components(function, cuts.bridges)
        if any(op.name is name for op in component)
    )
    return graph


def test_values_cross_in_vectors_of_both_sides() -> None:
    function = _transfer("""
        define void @f(ptr %p, ptr %q) {
          %a = load <16 x i32>, ptr %p
          %b = shl <16 x i32> %a, %a
          %c = mul <16 x i32> %b, %b
          store <16 x i32> %c, ptr %q
          ret void
        }
    """)
    assert len(vector_components(function)) == 1
    cuts = _cut(function, (ops.I_Shl,))
    shift, product = (
        _graph_of(function, cuts, name) for name in (ops.I_Shl, ops.I_Mul)
    )
    assert not set(shift) & set(product)
    assert any(op.name is ops.I_Store for op in product)
    # Two halves out of the loaded value, read once, and one join back.
    assert len(cuts.bridges) == 3
    assert sorted(_lane_count(op.results[0]) for op in cuts.bridges) == [8, 8, 16]


def test_equal_pieces_still_separate_the_graphs() -> None:
    function = _transfer("""
        define void @f(ptr %p, ptr %q) {
          %a = load <8 x i32>, ptr %p
          %b = shl <8 x i32> %a, %a
          store <8 x i32> %b, ptr %q
          ret void
        }
    """)
    cuts = _cut(function, (ops.I_Shl,))
    assert len(cuts.bridges) == 2
    shift = _graph_of(function, cuts, ops.I_Shl)
    assert not any(op.name in (ops.I_Load, ops.I_Store) for op in shift)


def test_block_arguments_take_the_joined_value() -> None:
    function = _transfer("""
        define void @f(ptr %p, ptr %q, i1 %c) {
        entry:
          %a = load <16 x i32>, ptr %p
          br label %loop
        loop:
          %v = phi <16 x i32> [ %a, %entry ], [ %s, %loop ]
          %s = shl <16 x i32> %v, %v
          br i1 %c, label %loop, label %done
        done:
          store <16 x i32> %s, ptr %q
          ret void
        }
    """)
    cuts = _cut(function, (ops.I_Shl,))
    graph = _graph_of(function, cuts, ops.I_Shl)
    (shift,) = (op for op in graph if op.name is ops.I_Shl)
    loop = shift.block
    (passed,) = (
        edge.operands[argument.number].value
        for argument in loop.arguments
        if isinstance(argument.type, type(shift.results[0].type))
        for edge in loop.ins
        if edge.source is loop
    )
    assert passed.owner in cuts.bridges


def test_no_call_of_a_target_intrinsic_is_split() -> None:
    """A byte shift has no 512-bit form and VPERMB no narrower one for 64
    lanes: the call stays whole and the shift works on halves."""
    source = _parse("""
        declare <64 x i8> @llvm.x86.avx512.permvar.qi.512(<64 x i8>, <64 x i8>)
        define void @f(ptr %p, ptr %q) "target-features"="+avx512vbmi,+avx512vl" {
          %a = load <64 x i8>, ptr %p
          %n = and <64 x i8> %a, splat (i8 7)
          %s = shl <64 x i8> %a, %n
          %r = call <64 x i8> @llvm.x86.avx512.permvar.qi.512(
              <64 x i8> %s, <64 x i8> %a)
          store <64 x i8> %r, ptr %q
          ret void
        }
    """)
    function = transfer_to_mir(source)
    legalize_x86_vectors(function, x86_policy(source), parallel_loads=True)
    (call,) = (op for block in function for op in block if op.name is ops.I_BuiltinCall)
    assert _lane_count(call.results[0]) == 64


def _lane_count(value: Value) -> int:
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    return typ.num_elements
