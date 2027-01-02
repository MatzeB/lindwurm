"""MIR vector legalization preserves SSA, state dependencies and byte ranges."""

from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import Operation, OperationName, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.contraction import R_FORM_FMA
from isel.generic_ext_ops import I_FMA, FMAProperties, I_PtrAdd
from isel.generic_rewrite import GenericRewriteContext
from isel.legalize import legalize_scalar_operations, legalize_scalar_types
from isel.rewrite import apply_rewrites, rewrites_of
from llvm_ir.function import Function
from llvm_ir.types import IntegerType, VectorType, typ_double
from llvm_parse.parser import parse
from mir.definition_order import sort_into_definition_order
from mir.mifunction import MIFunction, get_value_name
from mir.mistate import STATE_JOIN, type_state
from mir.verify import MIVerifyContext, check_function
from passes.refusal import RefusedInputError
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86.isel.legalize import X86_SCALAR_LEGALIZATION
from x86.isel.vector_legalize import legalize_x86_vectors
from x86.policy import x86_policy


def _transfer(source: str) -> tuple[Function, MIFunction]:
    module = parse(StringIO(source))
    assert module is not None
    function = next(f for f in module.functions if f.basic_blocks)
    return function, llvm2mir(function)


def _ops(function: MIFunction, name: OperationName) -> list[Operation]:
    return [op for block in function for op in block if op.name is name]


def _state(operation: Operation) -> Value:
    return next(v.value for v in operation.operands if v.value.type is type_state)


def _legalize(source: Function, function: MIFunction, *, parallel: bool = True) -> bool:
    changed = legalize_x86_vectors(
        function, x86_policy(source), parallel_loads=parallel
    )
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors
    # Where legalization left an operation in its list says nothing.
    sort_into_definition_order(function.blocks)
    return changed


@pytest.mark.parametrize("parallel", [False, True])
def test_wide_memory_state_and_exact_tail(parallel: bool) -> None:
    source, function = _transfer("""
        define void @f(ptr %p, ptr %q) {
            %v = load <3 x double>, ptr %p, align 32
            store <3 x double> %v, ptr %q, align 32
            store i8 7, ptr %p
            ret void
        }
    """)
    original = tuple((op, tuple(op.operands)) for block in source for op in block)
    assert _legalize(source, function, parallel=parallel)
    loads = _ops(function, ops.I_Load)
    stores = _ops(function, ops.I_Store)
    assert [g.value_type(op.results[0]) for op in loads] == [
        VectorType(typ_double, 2),
        VectorType(typ_double, 1),
    ]
    assert [op.props(ops.MemoryAccessProperties).align for op in loads] == [32, 16]
    assert [op.props(ops.MemoryAccessProperties).align for op in stores[:2]] == [32, 16]
    assert _state(loads[0]) is function.entry().arguments[0]
    assert _state(loads[1]) is (_state(loads[0]) if parallel else loads[0].results[-1])
    if parallel:
        (join,) = _ops(function, STATE_JOIN)
        assert {v.value for v in join.operands} == {op.results[-1] for op in loads}
        assert _state(stores[0]) is join.results[0]
    else:
        assert not _ops(function, STATE_JOIN)
        assert _state(stores[0]) is loads[-1].results[-1]
    assert _state(stores[1]) is stores[0].results[0]
    assert _state(stores[2]) is stores[1].results[0]
    assert original == tuple(
        (op, tuple(op.operands)) for block in source for op in block
    )
    assert not _legalize(source, function, parallel=parallel)


def test_only_extracted_wide_load_reads_its_lanes() -> None:
    # Lanes of a split load that are only extracted load one by one.
    source, function = _transfer("""
        define double @f(ptr %p) {
            %v = load <14 x double>, ptr %p, align 8
            %r = extractelement <14 x double> %v, i32 13
            ret double %r
        }
    """)
    assert _legalize(source, function)
    (load,) = _ops(function, ops.I_Load)
    assert g.value_type(load.results[0]) == typ_double
    (address,) = _ops(function, I_PtrAdd)
    assert g.int_constant(address.operands[1].value) == 104
    assert not _ops(function, ops.I_ExtractElement)


def test_only_demanded_wide_load_piece_is_read() -> None:
    source, function = _transfer("""
        define void @f(ptr %p, ptr %q) {
            %v = load <14 x double>, ptr %p, align 8
            %s = shufflevector <14 x double> %v, <14 x double> poison,
                               <2 x i32> <i32 12, i32 13>
            store <2 x double> %s, ptr %q, align 8
            ret void
        }
    """)
    assert _legalize(source, function)
    (load,) = _ops(function, ops.I_Load)
    assert g.value_type(load.results[0]) == VectorType(typ_double, 2)
    (address,) = _ops(function, I_PtrAdd)
    assert g.int_constant(address.operands[1].value) == 96


def test_supported_packed_graph_is_untouched() -> None:
    source, function = _transfer("""
        define void @f(ptr %p) {
            %v = load <4 x i32>, ptr %p
            %r = add <4 x i32> %v, %v
            store <4 x i32> %r, ptr %p
            ret void
        }
    """)
    original = tuple(op for block in function for op in block)
    assert not _legalize(source, function)
    assert tuple(op for block in function for op in block) == original


def test_loop_arguments_and_current_mir_opcode() -> None:
    source, function = _transfer("""
        declare i7 @llvm.vector.reduce.add.v2i7(<2 x i7>)
        define i7 @f(i1 %again) {
        entry: br label %loop
        loop:
            %a = phi <2 x i7> [zeroinitializer, %entry], [%next, %loop]
            %b = phi <2 x i7> [<i7 1, i7 2>, %entry], [%a, %loop]
            %next = add <2 x i7> %a, %b
            br i1 %again, label %loop, label %end
        end:
            %r = call i7 @llvm.vector.reduce.add.v2i7(<2 x i7> %next)
            ret i7 %r
        }
    """)
    (add,) = _ops(function, ops.I_Add)
    add.name = ops.I_Sub
    assert _legalize(source, function)
    loop = next(block for block in function if get_value_name(block) == "loop")
    assert len(loop.arguments) == 5  # state, two lanes each for a and b
    assert all(len(edge.operands) == 5 for edge in loop.ins)
    assert len(_ops(function, ops.I_Sub)) == 2
    assert not any(
        isinstance(g.value_type(r), VectorType)
        for block in function
        for op in block
        for r in op.results
        if r.type is not type_state
    )
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    assert all(
        op.props(ops.BinOpProperties).operation_bits == 32
        for op in _ops(function, ops.I_Sub)
    )


def test_widened_memory_touches_only_the_vectors_bytes() -> None:
    source, function = _transfer("""
        define void @f(ptr %p, ptr %q) {
            %v = load <3 x i16>, ptr %p, align 8
            %r = add <3 x i16> %v, %v
            store <3 x i16> %r, ptr %q, align 8
            ret void
        }
    """)
    assert _legalize(source, function)
    # <3 x i16> widens to <4 x i16>; its six bytes are a <2 x i16> and an i16.
    for name, value in ((ops.I_Load, 0), (ops.I_Store, 1)):
        operations = _ops(function, name)
        assert [op.props(ops.MemoryAccessProperties).align for op in operations] == [
            8,
            4,
        ]
        assert [
            g.value_type(op.results[0] if value == 0 else g.data_inputs(op)[0])
            for op in operations
        ] == [VectorType(IntegerType(16), 2), IntegerType(16)]
    (add,) = _ops(function, ops.I_Add)
    assert g.value_type(add.results[0]) == VectorType(IntegerType(16), 4)


def test_division_lanes_remain_in_the_state_chain() -> None:
    source, function = _transfer("""
        define void @f(ptr %p, ptr %q) {
            %v = load <2 x i32>, ptr %p
            %r = sdiv <2 x i32> <i32 42, i32 77>, %v
            store <2 x i32> %r, ptr %q
            ret void
        }
    """)
    assert _legalize(source, function)
    first, second = _ops(function, ops.I_SDiv)
    assert g.value_type(first.results[0]) == IntegerType(32)
    assert _state(second) is first.results[-1]
    assert _state(_ops(function, ops.I_Store)[0]) is second.results[-1]


@pytest.mark.parametrize(
    "body,match",
    [
        ("%v = load <vscale x 4 x i32>, ptr %p\n ret void", "scalable"),
    ],
)
def test_rejected_memory_forms(body: str, match: str) -> None:
    source, function = _transfer(f"define void @f(ptr %p) {{ {body} }}")
    with pytest.raises(RefusedInputError, match=match):
        _legalize(source, function)


def test_volatile_pieces_stay_volatile_and_in_order() -> None:
    """A volatile vector splits as llc's: each piece volatile, the pieces of
    the load in one chain of state even where loads may share theirs."""
    source, function = _transfer("""
        define void @f(ptr %p, ptr %q) {
            %v = load volatile <4 x double>, ptr %p
            store volatile <4 x double> %v, ptr %q
            ret void
        }
    """)
    assert _legalize(source, function)
    first, second = _ops(function, ops.I_Load)
    stores = _ops(function, ops.I_Store)
    assert len(stores) == 2
    for op in (first, second, *stores):
        assert op.props(ops.MemoryAccessProperties).volatile
    assert _state(second) is first.results[-1] or _state(first) is second.results[-1]


def test_packed_lanes_are_accessed_as_an_integer() -> None:
    """Five-bit lanes are packed into 15 bits: one load of i15 and one
    store, the lanes taken apart and put together around them."""
    source, function = _transfer("""
        define void @f(ptr %p, ptr %q) {
            %v = load volatile <3 x i5>, ptr %p
            %r = add <3 x i5> %v, <i5 1, i5 2, i5 3>
            store <3 x i5> %r, ptr %q
            ret void
        }
    """)
    assert _legalize(source, function)
    (load,) = _ops(function, ops.I_Load)
    (store,) = _ops(function, ops.I_Store)
    assert g.value_type(load.results[0]) == IntegerType(15)
    assert load.props(ops.MemoryAccessProperties).volatile
    assert g.value_type(store.operands[0].value) == IntegerType(15)
    assert len(_ops(function, ops.I_Add)) == 3


def test_target_intrinsic_on_an_illegal_type() -> None:
    source, function = _transfer("""
        declare i32 @llvm.x86.avx2.pmovmskb(<32 x i8>)
        define i32 @f(ptr %p) {
            %x = load <32 x i8>, ptr %p
            %m = call i32 @llvm.x86.avx2.pmovmskb(<32 x i8> %x)
            ret i32 %m
        }
    """)
    with pytest.raises(
        RefusedInputError, match="pmovmskb takes illegal type <32 x i8>"
    ):
        _legalize(source, function)


_AVX512 = "+avx512f,+avx512bw,+avx512dq,+avx512vl"


@pytest.mark.parametrize(
    ("typ", "name", "features", "attributes", "message"),
    [
        (
            "<8 x i32>",
            "v8i32",
            "+avx512f,+avx512bw",
            "",
            "compress.v8i32 needs the avx512dq, avx512vl target features",
        ),
        (
            "<32 x i8>",
            "v32i8",
            _AVX512,
            "",
            "compress.v32i8 needs the avx512vbmi2 target features",
        ),
        (
            "<8 x double>",
            "v8f64",
            _AVX512,
            '"min-legal-vector-width"="256" "prefer-vector-width"="256"',
            "compress.v8f64 needs ZMM registers",
        ),
        (
            "<3 x i32>",
            "v3i32",
            _AVX512,
            "",
            "X86 has no instruction for llvm.x86.avx512.mask.compress.v3i32",
        ),
    ],
)
def test_compress_without_an_instruction(
    typ: str, name: str, features: str, attributes: str, message: str
) -> None:
    lanes = typ[1:].split()[0]
    source, function = _transfer(f"""
        declare {typ} @llvm.x86.avx512.mask.compress.{name}(
            {typ}, {typ}, <{lanes} x i1>)
        define void @f(ptr %p, <{lanes} x i1> %m)
            "target-cpu"="haswell" "target-features"="{features}" {attributes} {{
            %v = load {typ}, ptr %p
            %r = call {typ} @llvm.x86.avx512.mask.compress.{name}(
                {typ} %v, {typ} zeroinitializer, <{lanes} x i1> %m)
            store {typ} %r, ptr %p
            ret void
        }}
    """)
    with pytest.raises(ValueError, match=message):
        _legalize(source, function)


def test_scalar_fallback_does_not_hide_missing_features() -> None:
    source, function = _transfer("""
        define i16 @f(ptr %p) "target-features"="-sse2" {
            %v = load <2 x i8>, ptr %p
            %r = bitcast <2 x i8> %v to i16
            ret i16 %r
        }
    """)
    with pytest.raises(ValueError, match="requires SSE2"):
        _legalize(source, function)


def test_split_fused_operation() -> None:
    source, function = _transfer("""
        declare <4 x double> @llvm.fma.v4f64(<4 x double>, <4 x double>, <4 x double>)
        define void @f(ptr %p, ptr %q, ptr %r) {
            %x = load <4 x double>, ptr %p
            %y = load <4 x double>, ptr %q
            %z = load <4 x double>, ptr %r
            %v = call contract <4 x double> @llvm.fma.v4f64(
                <4 x double> %x, <4 x double> %y, <4 x double> %z)
            store <4 x double> %v, ptr %r
            ret void
        }
    """)
    # Model a target that contracts before splitting.
    apply_rewrites(
        rewrites_of(R_FORM_FMA), GenericRewriteContext(function, function.data_layout)
    )
    (original,) = _ops(function, I_FMA)
    props = original.props(FMAProperties)
    assert props.flags
    assert _legalize(source, function)
    pieces = _ops(function, I_FMA)
    assert len(pieces) == 2
    for piece in pieces:
        assert piece.props(FMAProperties) == props
        assert len(piece.operands) == 3
        assert all(
            g.value_type(operand.value) == VectorType(typ_double, 2)
            for operand in piece.operands
        )
