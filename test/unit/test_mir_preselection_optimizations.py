"""Preselection rewrites preserve observable memory and SSA dependencies."""

from __future__ import annotations

from io import StringIO

import pytest

from isel import generic_ops as ops
from isel import matchers as g
from isel.fma_negation import push_fma_negations
from isel.generic_rewrite import rewrite_generic_mir
from isel.store_merging import merge_constant_stores
from llvm_ir.data_layout import DataLayout
from llvm_parse.parser import parse
from mir.dead_arguments import remove_unused_block_arguments
from mir.mifunction import MIFunction
from mir.mistate import input_state, join_states
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import transfer_to_mir as llvm2mir


def _function(source: str, *, layout: DataLayout | None = None) -> MIFunction:
    module = parse(StringIO(source))
    assert module is not None
    function = llvm2mir(module.functions[-1], layout=layout)
    rewrite_generic_mir(function)
    return function


def _check(function: MIFunction) -> None:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


@pytest.mark.parametrize("reverse", [False, True])
def test_merge_store_state_order_independent_of_operation_order(reverse: bool) -> None:
    function = _function("""
        define void @f(ptr %p) {
          %b = getelementptr i8, ptr %p, i64 1
          store i8 -1, ptr %p, align 8
          store i8 -2, ptr %b, align 1
          ret void
        }
    """)
    block = function.entry()
    stores = [op for op in block if op.name is ops.I_Store]
    original_state = input_state(stores[0])
    if reverse:
        a, b = (block.operations.index(op) for op in stores)
        block.operations[a], block.operations[b] = (
            block.operations[b],
            block.operations[a],
        )
    assert merge_constant_stores(function, 8)
    stores = [op for op in block if op.name is ops.I_Store]
    assert len(stores) == 1
    store = stores[0]
    assert g.int_constant(store.operands[0].value) == -257
    assert store.props(ops.MemoryAccessProperties).align == 8
    assert input_state(store) is original_state
    assert block.outs[0].operands[0].value is store.results[0]
    assert not merge_constant_stores(function, 8)
    _check(function)


@pytest.mark.parametrize(
    "barrier",
    [
        "%v = load i32, ptr %p\nstore i32 %v, ptr %out",
        "call void @observe(ptr %p)",
        "%q = sdiv i32 1, %divisor",
    ],
)
def test_store_merging_keeps_memory_and_trap_barriers(barrier: str) -> None:
    function = _function(f"""
        declare void @observe(ptr)
        define void @f(ptr %p, ptr %out, i32 %divisor) {{
          %b = getelementptr i8, ptr %p, i64 4
          store i32 7, ptr %p
          {barrier}
          store i32 8, ptr %b
          ret void
        }}
    """)
    assert not merge_constant_stores(function, 8)
    _check(function)


@pytest.mark.parametrize("modifier", ["volatile", "atomic"])
@pytest.mark.parametrize("first", [False, True])
def test_store_merging_keeps_atomic_and_volatile_stores(
    modifier: str, first: bool
) -> None:
    suffix = " monotonic, align 4" if modifier == "atomic" else ""
    a = f"store {modifier} i32 1, ptr %p{suffix}" if first else "store i32 1, ptr %p"
    b = "store i32 2, ptr %b" if first else f"store {modifier} i32 2, ptr %b{suffix}"
    function = _function(f"""
        define void @f(ptr %p) {{
          %b = getelementptr i8, ptr %p, i64 4
          {a}
          {b}
          ret void
        }}
    """)
    assert not merge_constant_stores(function, 8)
    _check(function)


def test_store_merging_keeps_parallel_observer() -> None:
    # A partial read remains observable: forwarding does not reinterpret bytes.
    function = _function("""
        define i16 @f(ptr %p) {
          %b = getelementptr i8, ptr %p, i64 4
          store i32 7, ptr %p
          %v = load i16, ptr %p
          store i32 8, ptr %b
          ret i16 %v
        }
    """)
    block = function.entry()
    stores = [op for op in block if op.name is ops.I_Store]
    load = next(op for op in block if op.name is ops.I_Load)
    # The load and second store both depend on the first store; the outgoing
    # join waits for both. Contracting the first store would lose the observer.
    stores[1].operands[-1].set(stores[0].results[0])
    joined = join_states(block, [load.results[-1], stores[1].results[0]])
    block.outs[0].operands[0].set(joined)
    assert not merge_constant_stores(function, 8)
    _check(function)


@pytest.mark.parametrize("layout,max_bytes", [("E", 8), ("e", 1), ("e", 0)])
def test_store_merging_respects_policy(layout: str, max_bytes: int) -> None:
    function = _function(
        """
        define void @f(ptr %p) {
          %b = getelementptr i8, ptr %p, i64 1
          store i8 1, ptr %p
          store i8 2, ptr %b
          ret void
        }
    """,
        layout=DataLayout(layout),
    )
    assert not merge_constant_stores(function, max_bytes)


def test_negation_keeps_unrelated_uses_and_multiply_flags() -> None:
    function = _function("""
        declare double @llvm.fmuladd.f64(double, double, double)
        define double @f(double %x, double %y, ptr %out) {
          %n = fneg nnan ninf double %x
          store double %n, ptr %out
          %p = fmul contract double %n, %y
          %r = call double @llvm.fmuladd.f64(double %p, double %y, double %x)
          ret double %r
        }
    """)
    block = function.entry()
    product = next(op for op in block if op.name is ops.I_FMul)
    flags = product.props(ops.BinOpProperties).flags
    assert flags
    call = next(op for op in block if op.name is ops.I_BuiltinCall)
    push_fma_negations(g.call_arguments(call))
    assert product.props(ops.BinOpProperties).flags == flags
    assert product.operands[0].value is block.arguments[1]
    store = next(op for op in block if op.name is ops.I_Store)
    assert g.matches(store.operands[0].value, ops.I_FNeg)
    factor = call.operands[0].value
    assert g.matches(factor, ops.I_FNeg)
    assert g.input_value(factor, 0) is product.results[0]
    assert g.operation(factor).props(ops.FNegProperties).flags == 0
    push_fma_negations(g.call_arguments(call))
    assert call.operands[0].value is factor
    _check(function)


def test_negation_stays_when_product_also_escapes() -> None:
    function = _function("""
        declare double @llvm.fmuladd.f64(double, double, double)
        define double @f(double %x, double %y, ptr %out) {
          %n = fneg double %x
          %p = fmul double %n, %y
          store double %p, ptr %out
          %r = call double @llvm.fmuladd.f64(double %p, double %y, double %x)
          ret double %r
        }
    """)
    block = function.entry()
    call = next(op for op in block if op.name is ops.I_BuiltinCall)
    product = next(op for op in block if op.name is ops.I_FMul)
    negated = product.operands[0].value
    push_fma_negations(g.call_arguments(call))
    assert product.operands[0].value is negated
    _check(function)


def test_unused_block_arguments_removed_transitively() -> None:
    function = _function("""
        define i32 @f(i32 %unused, i32 %used) {
          br label %a
        a:
          %x = phi i32 [%unused, %0]
          br label %b
        b:
          %y = phi i32 [%x, %a]
          ret i32 %used
        }
    """)
    entry_args = tuple(function.entry().arguments)
    exit_args = tuple(function.exit().arguments)
    assert remove_unused_block_arguments(function)
    assert tuple(function.entry().arguments) == entry_args
    assert tuple(function.exit().arguments) == exit_args
    assert all(len(block.arguments) == 1 for block in function.blocks[1:-1])
    assert not remove_unused_block_arguments(function)
    _check(function)
