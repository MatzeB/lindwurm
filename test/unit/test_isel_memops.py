from __future__ import annotations

import ctypes
import itertools
import platform
import shutil
import subprocess
from dataclasses import replace
from io import StringIO

import pytest

from ir.ir import Operation, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build_iconst, function_of
from isel.generic_ext_ops import I_PtrAdd
from isel.lower_memops import (
    SCALAR_ACCESSES,
    MemOpAccess,
    MemoryLoweringPolicy,
    lower_memory_intrinsics,
    plan_memory_accesses,
    split_at_stores,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.metadata import MDTuple
from llvm_ir.metadata_kinds import MD_DBG, MD_TBAA_STRUCT
from llvm_ir.module import Module
from llvm_ir.types import IntegerType, VectorType
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module
from mir.mifunction import MIFunction
from mir.mistate import STATE_JOIN, type_state
from mir.verify import MIVerifyContext, check_function
from passes.driver import cg_function
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86.driver import context as x86_context
from x86.gen.features import X86Feature
from x86.gen.instructions import I_TAILJMPd64
from x86.isel.lowering import lower_to_x86
from x86.isel.memops import memory_lowering_policy
from x86.policy import UnsupportedAttributeError, x86_policy
from x86.target_info import resolve_module_target


def _module(source: str) -> Module:
    module = parse(StringIO(source))
    assert module is not None
    return module


def _source(kind: str, length: str, *, bits: int = 64, fill: str = "%byte") -> str:
    suffix = "p0" if kind == "memset" else "p0.p0"
    source_type = "i8" if kind == "memset" else "ptr"
    source = fill if kind == "memset" else "%source"
    return f"""
        declare void @llvm.{kind}.{suffix}.i{bits}(ptr, {source_type}, i{bits}, i1)
        define void @test(ptr %dest, ptr %source, i8 %byte, i{bits} %n) {{
            call void @llvm.{kind}.{suffix}.i{bits}(
                ptr align 16 %dest, {source_type} {source}, i{bits} {length}, i1 false)
            ret void
        }}
    """


def _function(module: Module) -> Function:
    return next(function for function in module.functions if function.basic_blocks)


def _print(module: Module) -> str:
    output = StringIO()
    print_module(print_context(output, module), module)
    return output.getvalue()


def _check_uses(function: MIFunction) -> None:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def _state(operation: Operation) -> Value:
    states = [o.value for o in operation.operands if o.value.type is type_state]
    assert len(states) == 1
    return states[0]


def _join_inputs(value: Value) -> list[Value]:
    operation = g.defining_op(value)
    if operation is not None and operation.name is STATE_JOIN:
        return [operand.value for operand in operation.operands]
    return [value]


@pytest.mark.parametrize("kind", ["memcpy", "memmove", "memset"])
@pytest.mark.parametrize("size", [0, 1, 2, 3, 4, 7, 8, 9, 15, 16, 17, 31, 32, 63, 64])
@pytest.mark.parametrize("parallel", [False, True])
def test_exact_chunks_alignment_and_state(kind: str, size: int, parallel: bool) -> None:
    module = _module(_source(kind, str(size)))
    before = _print(module)
    function = llvm2mir(_function(module), parallel_loads=parallel)
    block = function.entry()
    call = next(op for op in block if op.name is ops.I_BuiltinCall)
    incoming = _state(call)
    destination = g.call_arguments(call)[0]
    assert lower_memory_intrinsics(
        function, MemoryLoweringPolicy(max_copy_stores=16), parallel_loads=parallel
    )
    assert call not in block.operations and not call.operands
    loads = [op for op in block if op.name is ops.I_Load]
    stores = [op for op in block if op.name is ops.I_Store]
    assert not any(op.name is ops.I_BuiltinCall for op in block)
    assert len(loads) == (0 if kind == "memset" else len(stores))
    offset = 0
    for index, store in enumerate(stores):
        value, pointer = g.data_inputs(store)
        typ = g.value_type(value)
        assert isinstance(typ, IntegerType)
        width = typ.bits // 8
        assert width in (1, 2, 4, 8)
        assert store.props(ops.MemoryAccessProperties).align == (
            16 if offset == 0 else min(16, offset & -offset)
        )
        if offset:
            pointer_op = g.defining_op(pointer)
            assert pointer_op is not None and pointer_op.name is I_PtrAdd
            assert g.int_constant(pointer_op.operands[1].value) == offset
        else:
            assert pointer is destination
        if loads:
            assert value is loads[index].results[0]
            assert loads[index].props(ops.MemoryAccessProperties).align == 1
        offset += width
    assert offset == size
    if kind == "memmove" and stores:
        # Every read must finish before the first write, including overlapping tails.
        if parallel:
            assert all(_state(load) is incoming for load in loads)
            assert _join_inputs(_state(stores[0])) == [
                load.results[-1] for load in loads
            ]
        else:
            previous = incoming
            for load in loads:
                assert _state(load) is previous
                previous = load.results[-1]
            assert _state(stores[0]) is previous
        for previous_store, store in itertools.pairwise(stores):
            assert _state(store) is previous_store.results[0]
        outgoing = stores[-1].results[0]
    else:
        previous = incoming
        for index, store in enumerate(stores):
            start = incoming if parallel else previous
            if kind == "memcpy":
                assert _state(loads[index]) is start
                assert _state(store) is loads[index].results[-1]
            else:
                assert _state(store) is start
            previous = store.results[0]
        outgoing = block.outs[0].operands[0].value
        if parallel and stores:
            assert _join_inputs(outgoing) == [store.results[0] for store in stores]
        else:
            assert outgoing is previous
    assert block.outs[0].operands[0].value is outgoing
    _check_uses(function)
    assert not lower_memory_intrinsics(function, MemoryLoweringPolicy())
    assert _print(module) == before


@pytest.mark.parametrize("kind", ["memcpy", "memmove", "memset"])
@pytest.mark.parametrize(
    "length,limit", [("65", 64), ("-1", 64), ("%n", 64), ("7", 0), ("0", 0), ("8", 7)]
)
def test_fallback_and_disabled_policy(kind: str, length: str, limit: int) -> None:
    module = _module(_source(kind, length))
    function = _function(module)
    resolve_module_target(module)
    before = _print(module)
    selected = lower_to_x86(
        function, replace(x86_policy(function), memory_inline_max_bytes=limit)
    )
    check_function(MIVerifyContext(), selected)
    assert _print(module) == before
    assert any(op.name is I_TAILJMPd64 for block in selected for op in block)


@pytest.mark.parametrize("bits", [8, 32, 64])
@pytest.mark.parametrize("fill", [0, 127, 128, 255])
def test_constant_fill_and_unsigned_length(bits: int, fill: int) -> None:
    module = _module(_source("memset", "15", bits=bits, fill=str(fill)))
    function = llvm2mir(_function(module))
    assert lower_memory_intrinsics(function, MemoryLoweringPolicy())
    for block in function:
        for instruction in block:
            if instruction.name is ops.I_Store:
                value = instruction.operands[0].value
                typ = g.value_type(value)
                constant = g.int_constant(value)
                assert isinstance(typ, IntegerType) and constant is not None
                actual = constant & ((1 << typ.bits) - 1)
                assert actual.to_bytes(typ.bits // 8, "little") == bytes([fill]) * (
                    typ.bits // 8
                )


@pytest.mark.parametrize(
    "variant",
    [
        "volatile",
        "atomic",
        "wide",
        "bundle",
        "cc",
        "musttail",
        "address_space",
    ],
)
def test_unsupported_forms_stay_unchanged(variant: str) -> None:
    source = _source("memcpy", "0")
    if variant == "volatile":
        source = source.replace("i1 false", "i1 true")
    elif variant == "atomic":
        source = (
            source.replace("memcpy.p0", "memcpy.element.unordered.atomic.p0")
            .replace("i64, i1)", "i64, i32)")
            .replace("i1 false", "i32 1")
        )
    elif variant == "wide":
        source = source.replace("i64", "i128")
    elif variant == "bundle":
        source = source.replace("i1 false)", 'i1 false) [ "deopt"(i8 %byte) ]')
    elif variant == "cc":
        source = source.replace("call void", "call fastcc void")
    elif variant == "musttail":
        source = source.replace("call void", "musttail call void")
    else:
        source = source.replace("p0.p0", "p1.p1").replace("ptr", "ptr addrspace(1)")
    module = _module(source)
    before = _print(module)
    function = llvm2mir(_function(module))
    operations = tuple(function.entry().operations)
    assert not lower_memory_intrinsics(function, MemoryLoweringPolicy())
    assert tuple(function.entry().operations) == operations
    assert _print(module) == before
    _check_uses(function)


def test_policy_access_width_and_non_integral_pointers() -> None:
    for kind in ("memcpy", "memmove", "memset"):
        module = _module(_source(kind, "7"))
        assert lower_memory_intrinsics(
            llvm2mir(_function(module), layout=DataLayout("ni:1")),
            MemoryLoweringPolicy(),
        ) == (kind == "memset")
    module = _module(_source("memmove", "7"))
    function = llvm2mir(_function(module), layout=DataLayout("p:64:64:64:32"))
    assert lower_memory_intrinsics(
        function, MemoryLoweringPolicy(accesses=SCALAR_ACCESSES[-2:])
    )
    loads = [i for block in function for i in block if i.name is ops.I_Load]
    assert [g.value_type(i.results[0]) for i in loads] == [IntegerType(16)] * 3 + [
        IntegerType(8)
    ]
    assert all(
        g.value_type(i.operands[1].value) == IntegerType(32)
        for block in function
        for i in block
        if i.name is I_PtrAdd
    )
    for policy in (
        lambda: MemoryLoweringPolicy(max_bytes=-1),
        lambda: MemoryLoweringPolicy(max_copy_stores=-1),
        lambda: MemoryLoweringPolicy(accesses=()),
        lambda: MemoryLoweringPolicy(accesses=SCALAR_ACCESSES[:-1]),
        lambda: MemoryLoweringPolicy(accesses=SCALAR_ACCESSES[::-1]),
    ):
        with pytest.raises(ValueError, match="Invalid memory lowering policy"):
            policy()


def test_metadata_alignment_and_name_collisions() -> None:
    source = _source("memcpy", "15").replace("%source", "%mem.prep.0")
    source = source.replace(
        "ptr %mem.prep.0, i64 15", "ptr align 4 %mem.prep.0, i64 15"
    )
    module = _module(source)
    call = _function(module).basic_blocks[0].instructions[0]
    debug, alias = MDTuple(), MDTuple()
    call.metadata = [(MD_DBG, debug), (MD_TBAA_STRUCT, alias)]
    function = llvm2mir(_function(module))
    assert lower_memory_intrinsics(function, MemoryLoweringPolicy())
    instructions = [
        op for op in function.entry() if op.name in (ops.I_Load, ops.I_Store, I_PtrAdd)
    ]
    # Metadata stays behind in LLVM: MIR keeps what passes interpret.
    assert not any(hasattr(i.properties, "metadata") for i in instructions)
    assert [
        i.props(ops.MemoryAccessProperties).align
        for i in instructions
        if i.name is ops.I_Load
    ] == [
        4,
        4,
        4,
        2,
    ]
    _check_uses(function)


def test_zero_budget_disables_mir_expansion() -> None:
    module = _module(_source("memcpy", "16"))
    function = llvm2mir(_function(module))
    before = _print(module)
    assert not lower_memory_intrinsics(function, MemoryLoweringPolicy(max_bytes=0))
    assert _print(module) == before
    assert lower_memory_intrinsics(function, MemoryLoweringPolicy())
    assert not any(i.name is ops.I_BuiltinCall for block in function for i in block)


def test_expansion_uses_current_mir_operands() -> None:
    module = _module(_source("memmove", "64"))
    before = _print(module)
    function = llvm2mir(_function(module))
    call = next(op for op in function.entry() if op.name is ops.I_BuiltinCall)
    destination, source, length, _volatile = g.call_arguments(call)
    replacement = build_iconst(function_of(call), IntegerType(64), 3)
    for operand in call.operands:
        if operand.value is length:
            operand.set(replacement)
        elif operand.value is destination:
            operand.set(source)
        elif operand.value is source:
            operand.set(destination)
    assert lower_memory_intrinsics(function, MemoryLoweringPolicy())
    loads = [op for op in function.entry() if op.name is ops.I_Load]
    stores = [op for op in function.entry() if op.name is ops.I_Store]
    assert [g.value_type(load.results[0]) for load in loads] == [
        IntegerType(16),
        IntegerType(8),
    ]
    assert loads[0].operands[0].value is destination
    assert stores[0].operands[1].value is source
    _check_uses(function)
    assert _print(module) == before


def test_indirect_call_with_intrinsic_operand_name_is_not_an_intrinsic() -> None:
    module = _module("""
        define void @test(ptr %llvm.memcpy.p0.p0.i64, ptr %p, ptr %q) {
            call void %llvm.memcpy.p0.p0.i64(ptr %p, ptr %q, i64 8, i1 false)
            ret void
        }
    """)
    before = _print(module)
    assert not lower_memory_intrinsics(
        llvm2mir(_function(module)), MemoryLoweringPolicy()
    )
    assert _print(module) == before


@pytest.mark.parametrize("vector_bytes", [16, 32, 64])
@pytest.mark.parametrize("kind", ["memcpy", "memmove", "memset"])
def test_policy_provides_wide_types(vector_bytes: int, kind: str) -> None:
    module = _module(_source(kind, str(vector_bytes * 2 + 1)))
    function = llvm2mir(_function(module))
    vector = VectorType(IntegerType(32), vector_bytes // 4)
    policy = MemoryLoweringPolicy(
        max_bytes=256,
        accesses=(MemOpAccess(vector), *SCALAR_ACCESSES),
    )
    assert lower_memory_intrinsics(function, policy)
    stores = [i for block in function for i in block if i.name is ops.I_Store]
    assert [g.value_type(i.operands[0].value) for i in stores] == [
        vector,
        vector,
        IntegerType(8),
    ]
    assert (
        stores[0].operands[0].value is stores[1].operands[0].value
        if kind == "memset"
        else True
    )
    _check_uses(function)
    _module(_print(module))


@pytest.mark.parametrize("kind", ["memcpy", "memmove", "memset"])
@pytest.mark.parametrize(
    "size,expected",
    [
        (3, [(0, 2), (2, 1)]),
        (7, [(0, 4), (3, 4)]),
        (15, [(0, 8), (7, 8)]),
        (16, [(0, 16)]),
        (23, [(0, 16), (15, 8)]),
        (24, [(0, 16), (16, 8)]),
        (31, [(0, 16), (15, 16)]),
        (32, [(0, 16), (16, 16)]),
        (63, [(0, 16), (16, 16), (32, 16), (47, 16)]),
    ],
)
def test_x86_tail_chunks(kind: str, size: int, expected: list[tuple[int, int]]) -> None:
    module = _module(_source(kind, str(size)))
    function = llvm2mir(_function(module))
    assert lower_memory_intrinsics(
        function, memory_lowering_policy(x86_policy(_function(module)))
    )
    actual = []
    for block in function:
        for store in block:
            if store.name is not ops.I_Store:
                continue
            value, pointer = g.data_inputs(store)
            typ = g.value_type(value)
            assert isinstance(typ, (IntegerType, VectorType))
            offset = 0
            pointer_op = g.defining_op(pointer)
            if pointer_op is not None and pointer_op.name is I_PtrAdd:
                delta = g.int_constant(pointer_op.operands[1].value)
                assert delta is not None
                offset = delta
            width = MemOpAccess(typ).size
            assert 0 <= offset <= size - width
            actual.append((offset, width))
    assert actual == expected


@pytest.mark.parametrize(
    "source_alignment,destination_alignment,vector_count",
    [(1, 16, 0), (16, 1, 0), (16, 16, 1)],
)
def test_slow_unaligned_vectors_and_tail_alignment(
    source_alignment: int, destination_alignment: int, vector_count: int
) -> None:
    source = (
        _source("memmove", "31")
        .replace("ptr align 16 %dest", f"ptr align {destination_alignment} %dest")
        .replace("ptr %source, i64 31", f"ptr align {source_alignment} %source, i64 31")
    )
    function = _function(_module(source))
    target = x86_policy(function)
    target = replace(target, features=target.features | X86Feature.TuningSlowUAMem16)
    function = llvm2mir(function)
    assert lower_memory_intrinsics(function, memory_lowering_policy(target))
    loads = [i for block in function for i in block if i.name is ops.I_Load]
    vectors = [i for i in loads if isinstance(g.value_type(i.results[0]), VectorType)]
    assert len(vectors) == vector_count
    assert all(i.props(ops.MemoryAccessProperties).align >= 16 for i in vectors)


def test_disabled_sse2_uses_scalar_accesses() -> None:
    function = _function(_module(_source("memcpy", "64")))
    target = x86_policy(function)
    selected = lower_to_x86(
        function, replace(target, features=target.features & ~X86Feature.FeatureSSE2)
    )
    check_function(MIVerifyContext(), selected)
    loads = [op for block in selected for op in block if op.name.name == "MOV64rm"]
    assert len(loads) == 8


@pytest.mark.parametrize(
    "features,source_alignment,destination_alignment,widths",
    [
        ("+avx2", 4, 8, [32]),
        ("+avx,-avx2", 8, 8, [32]),
        ("+avx2,+prefer-128-bit,-allow-light-256-bit", 8, 8, [16, 16]),
        ("+avx2,+prefer-128-bit,+allow-light-256-bit", 8, 8, [32]),
        ("+avx2,+prefer-256-bit,-prefer-128-bit", 8, 8, [32]),
        ("+sse2,-avx,-avx2", 8, 8, [16, 16]),
        ("-sse,-sse2,-avx,-avx2", 8, 8, [8, 8, 8, 8]),
        ("+avx2,+slow-unaligned-mem-32", 8, 16, [16, 16]),
        ("+avx2,+slow-unaligned-mem-32", 32, 32, [32]),
        ("+avx2,+slow-unaligned-mem-16", 4, 16, [8, 8, 8, 8]),
        ("+avx2,+slow-unaligned-mem-16", 16, 16, [32]),
        ("+avx2,+slow-unaligned-mem-16,+slow-unaligned-mem-32", 16, 16, [16, 16]),
    ],
)
def test_shared_copy_widths_respect_features_and_each_unaligned_tuning(
    features: str, source_alignment: int, destination_alignment: int, widths: list[int]
) -> None:
    function = _function(
        _module(
            f'define void @f() "target-features"="{features}" '
            '"min-legal-vector-width"="0" { ret void }'
        )
    )
    policy = memory_lowering_policy(x86_policy(function))
    chunks = plan_memory_accesses(
        32, source_alignment, destination_alignment, policy, policy.max_copy_stores
    )
    assert chunks is not None
    assert [access.size for _, access in chunks] == widths


def test_unimplemented_copy_attribute_contract_is_rejected() -> None:
    function = _function(_module("define void @f() noimplicitfloat { ret void }"))
    with pytest.raises(UnsupportedAttributeError, match="noimplicitfloat"):
        x86_policy(function)


@pytest.mark.parametrize(("preference", "widths"), ((128, [16, 16]), (256, [32])))
def test_preferred_vector_width_on_copies(preference: int, widths: list[int]) -> None:
    function = _function(
        _module(
            'define void @f() "target-features"="+avx2" '
            f'"prefer-vector-width"="{preference}" {{ ret void }}'
        )
    )
    policy = memory_lowering_policy(x86_policy(function))
    chunks = plan_memory_accesses(32, 16, 16, policy, policy.max_copy_stores)
    assert chunks is not None
    assert [access.size for _, access in chunks] == widths


@pytest.mark.parametrize("kind,limit", [("memcpy", 8), ("memmove", 8), ("memset", 16)])
def test_store_budget_is_checked_before_mutation(kind: str, limit: int) -> None:
    module = _module(_source(kind, str((limit + 1) * 16)))
    function = llvm2mir(_function(module))
    target = replace(x86_policy(_function(module)), memory_inline_max_bytes=1024)
    before = _print(module)
    assert not lower_memory_intrinsics(function, memory_lowering_policy(target))
    assert _print(module) == before
    _check_uses(function)


@pytest.mark.parametrize(
    "attribute,copy_stores,set_stores",
    [("", 8, 16), ("optsize", 4, 8), ("minsize", 4, 8)],
)
def test_size_attributes_reduce_store_budgets(
    attribute: str, copy_stores: int, set_stores: int
) -> None:
    function = _function(_module(f"define void @f() {attribute} {{ ret void }}"))
    policy = memory_lowering_policy(x86_policy(function))
    assert (policy.max_copy_stores, policy.max_set_stores) == (copy_stores, set_stores)


_SIZES = (0, 1, 3, 7, 8, 9, 15, 16, 17, 23, 24, 31, 32, 63, 64)

_ORDERED_MOVE = """
    declare void @llvm.memmove.p0.p0.i64(ptr, ptr, i64, i1)
    define i8 @ordered(ptr %p) {
        store i8 85, ptr %p
        %q = getelementptr i8, ptr %p, i64 1
        call void @llvm.memmove.p0.p0.i64(ptr %q, ptr %p, i64 15, i1 false)
        %r = load i8, ptr %q
        store i8 17, ptr %q
        ret i8 %r
    }
"""


@pytest.fixture(
    scope="module",
    params=list(itertools.product((False, True), ("current", "pressure"))),
)
def inline_library(
    request: pytest.FixtureRequest, tmp_path_factory: pytest.TempPathFactory
) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    parallel, scheduler = request.param
    output = StringIO()
    number = 0
    for kind in ("memcpy", "memmove", "memset"):
        for size in _SIZES:
            # The runtime tests deliberately use unaligned pointers.
            source = (
                _source(kind, str(size))
                .replace("ptr align 16", "ptr")
                .replace("@test(", f"@{kind}{size}(")
            )
            function = _function(_module(source))
            cg_function(
                x86_context(
                    output,
                    {},
                    parallel_loads=parallel,
                    scheduler=scheduler,
                ),
                function,
                number,
            )
            number += 1
    cg_function(
        x86_context(output, {}, parallel_loads=parallel, scheduler=scheduler),
        _function(_module(_ORDERED_MOVE)),
        number,
    )
    for byte in (0, 255):
        number += 1
        source = (
            _source("memset", "31", fill=str(byte))
            .replace("ptr align 16", "ptr")
            .replace("@test(", f"@constant{byte}(")
        )
        cg_function(
            x86_context(
                output,
                {},
                parallel_loads=parallel,
                scheduler=scheduler,
            ),
            _function(_module(source)),
            number,
        )
    assert "\tcall" not in output.getvalue()
    directory = tmp_path_factory.mktemp("inline-memory")
    assembly, library = directory / "memory.s", directory / "memory.so"
    assembly.write_text(output.getvalue())
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(library))


@pytest.mark.parametrize("size", _SIZES)
def test_native_copy_move_and_fill(inline_library: ctypes.CDLL, size: int) -> None:
    original = bytes((i * 37 + 13) % 256 for i in range(200))
    for kind in ("memcpy", "memmove", "memset"):
        run = getattr(inline_library, f"{kind}{size}")
        run.argtypes = [
            ctypes.c_void_p,
            ctypes.c_void_p,
            ctypes.c_uint8,
            ctypes.c_uint64,
        ]
        run.restype = None
        if size == 0:
            run(None, None, 255, 0)
        shifts = (-size, -7, -1, 0, 1, 7, size) if kind == "memmove" else (70,)
        for shift in shifts:
            for fill in (0, 128, 255):
                source, destination = 65, 65 + shift
                buffer = (ctypes.c_ubyte * len(original)).from_buffer_copy(original)
                expected = bytearray(original)
                expected[destination : destination + size] = (
                    bytes([fill]) * size
                    if kind == "memset"
                    else original[source : source + size]
                )
                run(
                    ctypes.byref(buffer, destination),
                    ctypes.byref(buffer, source),
                    fill,
                    0,
                )
                assert bytes(buffer) == expected, (kind, size, shift, fill)


def test_native_order_around_move(inline_library: ctypes.CDLL) -> None:
    run = inline_library.ordered
    run.argtypes = [ctypes.c_void_p]
    run.restype = ctypes.c_uint8
    buffer = (ctypes.c_ubyte * 20)(*range(20))
    assert run(buffer) == 85
    assert list(buffer) == [85, 17, *range(1, 15), *range(16, 20)]


def test_native_constant_vector_fill(inline_library: ctypes.CDLL) -> None:
    for byte in (0, 255):
        run = getattr(inline_library, f"constant{byte}")
        run.argtypes = [
            ctypes.c_void_p,
            ctypes.c_void_p,
            ctypes.c_uint8,
            ctypes.c_uint64,
        ]
        run.restype = None
        buffer = (ctypes.c_ubyte * 40)(*range(40))
        run(ctypes.byref(buffer, 1), None, 0, 0)
        assert bytes(buffer) == bytes([0, *([byte] * 31), *range(32, 40)])


def _constant_copy(global_text: str, kind: str, size: int, offset: int = 0) -> str:
    return f"""
        {global_text}
        declare void @llvm.{kind}.p0.p0.i64(ptr, ptr, i64, i1)
        define void @test(ptr %dest) {{
            call void @llvm.{kind}.p0.p0.i64(
                ptr %dest, ptr getelementptr (i8, ptr @g, i64 {offset}),
                i64 {size}, i1 false)
            ret void
        }}
    """


def _stored_bytes(function: MIFunction) -> tuple[bytes, int]:
    """Bytes of the constant stores in program order, and the remaining loads."""
    data = b""
    loads = 0
    for block in function:
        for instruction in block:
            if instruction.name is ops.I_Load:
                loads += 1
            if instruction.name is ops.I_Store:
                value = instruction.operands[0].value
                typ = g.value_type(value)
                constant = g.int_constant(value)
                assert isinstance(typ, IntegerType)
                if constant is None:
                    continue
                data += (constant & ((1 << typ.bits) - 1)).to_bytes(
                    typ.bits // 8, "little"
                )
    return data, loads


@pytest.mark.parametrize("kind", ["memcpy", "memmove"])
@pytest.mark.parametrize(
    ("global_text", "offset", "expected"),
    [
        ('@g = private constant [8 x i8] c"hello\\0A\\00\\00"', 0, b"hello\n\0"),
        ('@g = private constant [8 x i8] c"hello\\0A\\00\\00"', 1, b"ello\n\0\0"),
        (
            "@g = internal constant { i8, i32, i16 } { i8 -1, i32 305419896, i16 -2 }",
            0,
            b"\xff\0\0\0\x78\x56\x34",
        ),
        ("@g = constant [2 x double] [double 1.0, double 0.0]", 0, b"\0" * 6 + b"\xf0"),
        ("@g = linkonce_odr constant [8 x i8] zeroinitializer", 1, b"\0" * 7),
    ],
)
def test_copy_from_constant_global_stores_immediates(
    kind: str, global_text: str, offset: int, expected: bytes
) -> None:
    module = _module(_constant_copy(global_text, kind, len(expected), offset))
    function = llvm2mir(_function(module))
    assert lower_memory_intrinsics(function, MemoryLoweringPolicy())
    _check_uses(function)
    assert _stored_bytes(function) == (expected, 0)


@pytest.mark.parametrize(
    "global_text",
    [
        '@g = global [8 x i8] c"hello\\0A\\00\\00"',
        '@g = weak constant [8 x i8] c"hello\\0A\\00\\00"',
        '@g = private externally_initialized constant [8 x i8] c"hello\\0A\\00\\00"',
        "@g = private constant [1 x ptr] [ptr @g]",
    ],
)
def test_copy_from_variable_global_keeps_loads(global_text: str) -> None:
    module = _module(_constant_copy(global_text, "memcpy", 8))
    function = llvm2mir(_function(module))
    assert lower_memory_intrinsics(function, MemoryLoweringPolicy())
    assert _stored_bytes(function)[1] == 1


_VECTOR_POLICY = MemoryLoweringPolicy(
    accesses=(MemOpAccess(VectorType(IntegerType(8), 16)), *SCALAR_ACCESSES),
    allow_overlap=True,
)


@pytest.mark.parametrize(
    "size,stored,expected",
    [
        # Two words stored, one 16-byte read: a read per word.
        (16, [(0, 8), (8, 16)], [(0, 8), (8, 8)]),
        # One word: the read ends at its edge; the rest stays one read.
        (16, [(0, 8)], [(0, 8), (8, 8)]),
        # One store covers the read: unchanged.
        (16, [(0, 16)], [(0, 16)]),
        # The second word of a vector read, then a word that no store wrote.
        (24, [(8, 16)], [(0, 8), (8, 8), (16, 8)]),
        # A dword inside the first of two vectors.
        (32, [(4, 8)], [(0, 4), (4, 4), (8, 8), (16, 16)]),
        # Nothing stored.
        (32, [], [(0, 16), (16, 16)]),
    ],
)
def test_split_at_stores_ends_reads_at_store_edges(
    size: int, stored: list[tuple[int, int]], expected: list[tuple[int, int]]
) -> None:
    chunks = plan_memory_accesses(size, 8, 8, _VECTOR_POLICY, size)
    assert chunks is not None
    split = split_at_stores(chunks, stored, 8, 8, _VECTOR_POLICY)
    assert [(offset, access.size) for offset, access in split] == expected
    covered = sorted(
        byte for offset, access in split for byte in range(offset, offset + access.size)
    )
    assert covered == list(range(size))
