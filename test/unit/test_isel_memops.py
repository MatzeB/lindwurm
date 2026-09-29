from __future__ import annotations

import ctypes
import itertools
import platform
import shutil
import subprocess
from dataclasses import replace
from io import StringIO

import pytest

from cg_test import CGContext, cg_function
from isel.memops import (
    SCALAR_ACCESSES,
    MemOpAccess,
    MemoryLoweringPolicy,
    lower_memory_intrinsics,
)
from isel.preparation import isel_preparation
from isel.state import StateJoinRef, compute_state_plan
from llvm_ir.constants import ConstantInt
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.instructions import Call, Load, PtrAdd, Store
from llvm_ir.metadata import MDTuple
from llvm_ir.module import Module
from llvm_ir.types import IntegerType, VectorType
from llvm_ir.values import User, Value
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module
from mir.verify import MIVerifyContext, check_function
from x86.gen.features import X86Feature
from x86.isel import x86_select_instructions
from x86.memops import memory_lowering_policy
from x86.policy import x86_policy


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
    return next(function for function in module.functions if function)


def _print(module: Module) -> str:
    output = StringIO()
    print_module(print_context(output, module), module)
    return output.getvalue()


def _check_uses(function: Function) -> None:
    visited: set[Value] = set()

    def visit(value: Value) -> None:
        if value in visited:
            return
        visited.add(value)
        for use in value.uses:
            assert use.user.operands[use.index] is value
        if isinstance(value, User):
            for index, operand in enumerate(value.operands):
                assert (
                    sum(u.user is value and u.index == index for u in operand.uses) == 1
                )
                visit(operand)

    for block in function:
        for instruction in block:
            assert instruction.parent is block
            visit(instruction)


@pytest.mark.parametrize("kind", ["memcpy", "memmove", "memset"])
@pytest.mark.parametrize("size", [0, 1, 2, 3, 4, 7, 8, 9, 15, 16, 17, 31, 32, 63, 64])
def test_exact_chunks_alignment_and_state(kind: str, size: int) -> None:
    module = _module(_source(kind, str(size)))
    function = _function(module)
    block = function.basic_blocks[0]
    call = block.instructions[0]
    assert lower_memory_intrinsics(
        function, DataLayout(), MemoryLoweringPolicy(max_copy_stores=16)
    )
    assert call._parent is None and not call.operands
    loads = [i for i in block if isinstance(i, Load)]
    stores = [i for i in block if isinstance(i, Store)]
    assert not any(isinstance(i, Call) for i in block)
    assert len(loads) == (0 if kind == "memset" else len(stores))
    offset = 0
    for index, store in enumerate(stores):
        value, pointer = store.operands
        assert isinstance(value.type, IntegerType)
        width = value.type.bits // 8
        assert width in (1, 2, 4, 8)
        assert store.align == (16 if offset == 0 else min(16, offset & -offset))
        if offset:
            assert isinstance(pointer, PtrAdd)
            delta = pointer.operands[1]
            assert isinstance(delta, ConstantInt) and delta.value == offset
        else:
            assert pointer is function.arguments[0]
        if loads:
            assert value is loads[index]
            assert loads[index].align == 1
            assert block.instructions.index(loads[-1]) < block.instructions.index(store)
        offset += width
    assert offset == size
    if len(loads) > 1:
        plan = compute_state_plan(function)
        assert all(plan.inputs[load] is block for load in loads)
        join = plan.inputs[stores[0]]
        assert isinstance(join, StateJoinRef) and join.inputs == tuple(loads)
    _check_uses(function)
    before = _print(module)
    assert not lower_memory_intrinsics(function, DataLayout(), MemoryLoweringPolicy())
    assert _print(module) == before
    reparsed = _module(before)
    isel_preparation(_function(reparsed), DataLayout(), memory=MemoryLoweringPolicy())
    _check_uses(_function(reparsed))


@pytest.mark.parametrize("kind", ["memcpy", "memmove", "memset"])
@pytest.mark.parametrize(
    "length,limit", [("65", 64), ("-1", 64), ("%n", 64), ("7", 0), ("0", 0), ("8", 7)]
)
def test_fallback_and_disabled_policy(kind: str, length: str, limit: int) -> None:
    module = _module(_source(kind, length))
    function = _function(module)
    before = _print(module)
    selected = x86_select_instructions(
        function, replace(x86_policy(function), memory_inline_max_bytes=limit)
    )
    check_function(MIVerifyContext(), selected)
    assert _print(module) == before
    assert any(
        "CALL" in op.name.name for block in selected.blocks for op in block.operations
    )


@pytest.mark.parametrize("bits", [8, 32, 64])
@pytest.mark.parametrize("fill", [0, 127, 128, 255])
def test_constant_fill_and_unsigned_length(bits: int, fill: int) -> None:
    module = _module(_source("memset", "15", bits=bits, fill=str(fill)))
    function = _function(module)
    assert lower_memory_intrinsics(function, DataLayout(), MemoryLoweringPolicy())
    for block in function:
        for instruction in block:
            if isinstance(instruction, Store):
                value = instruction.operands[0]
                assert isinstance(value, ConstantInt) and isinstance(
                    value.type, IntegerType
                )
                actual = value.value & ((1 << value.type.bits) - 1)
                assert actual.to_bytes(value.type.bits // 8, "little") == bytes(
                    [fill]
                ) * (value.type.bits // 8)


@pytest.mark.parametrize(
    "variant",
    [
        "volatile",
        "inline",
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
    elif variant == "inline":
        source = source.replace("memcpy.p0", "memcpy.inline.p0")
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
    assert not lower_memory_intrinsics(
        _function(module), DataLayout(), MemoryLoweringPolicy()
    )
    assert _print(module) == before
    _check_uses(_function(module))


def test_policy_access_width_and_non_integral_pointers() -> None:
    for kind in ("memcpy", "memmove", "memset"):
        module = _module(_source(kind, "7"))
        assert lower_memory_intrinsics(
            _function(module), DataLayout("ni:1"), MemoryLoweringPolicy()
        ) == (kind == "memset")
    module = _module(_source("memmove", "7"))
    function = _function(module)
    assert lower_memory_intrinsics(
        function,
        DataLayout("p:64:64:64:32"),
        MemoryLoweringPolicy(accesses=SCALAR_ACCESSES[-2:]),
    )
    loads = [i for block in function for i in block if isinstance(i, Load)]
    assert [i.type for i in loads] == [IntegerType(16)] * 3 + [IntegerType(8)]
    assert all(
        i.operands[1].type == IntegerType(32)
        for block in function
        for i in block
        if isinstance(i, PtrAdd)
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
    function = _function(module)
    call = function.basic_blocks[0].instructions[0]
    debug, alias = MDTuple(), MDTuple()
    call.metadata = [("dbg", debug), ("tbaa.struct", alias)]
    assert lower_memory_intrinsics(function, DataLayout(), MemoryLoweringPolicy())
    instructions = function.basic_blocks[0].instructions[:-1]
    assert all(i.metadata == [("dbg", debug)] for i in instructions)
    assert [i.align for i in instructions if isinstance(i, Load)] == [4, 4, 4, 2]
    named = [i.name for i in instructions if i.name is not None]
    assert len(named) == len(set(named)) and "mem.prep.0" not in named
    _check_uses(function)


def test_generic_preparation_is_opt_in() -> None:
    module = _module(_source("memcpy", "16"))
    function = _function(module)
    before = _print(module)
    assert not isel_preparation(function, DataLayout())
    assert _print(module) == before
    assert isel_preparation(function, DataLayout(), memory=MemoryLoweringPolicy())
    assert not any(isinstance(i, Call) for block in function for i in block)


def test_indirect_call_with_intrinsic_operand_name_is_not_an_intrinsic() -> None:
    module = _module("""
        define void @test(ptr %llvm.memcpy.p0.p0.i64, ptr %p, ptr %q) {
            call void %llvm.memcpy.p0.p0.i64(ptr %p, ptr %q, i64 8, i1 false)
            ret void
        }
    """)
    before = _print(module)
    assert not lower_memory_intrinsics(
        _function(module), DataLayout(), MemoryLoweringPolicy()
    )
    assert _print(module) == before


@pytest.mark.parametrize("vector_bytes", [16, 32, 64])
@pytest.mark.parametrize("kind", ["memcpy", "memmove", "memset"])
def test_policy_provides_wide_types(vector_bytes: int, kind: str) -> None:
    module = _module(_source(kind, str(vector_bytes * 2 + 1)))
    function = _function(module)
    vector = VectorType(IntegerType(32), vector_bytes // 4)
    policy = MemoryLoweringPolicy(
        max_bytes=256,
        accesses=(MemOpAccess(vector), *SCALAR_ACCESSES),
    )
    assert lower_memory_intrinsics(function, DataLayout(), policy)
    stores = [i for block in function for i in block if isinstance(i, Store)]
    assert [i.operands[0].type for i in stores] == [vector, vector, IntegerType(8)]
    assert stores[0].operands[0] is stores[1].operands[0] if kind == "memset" else True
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
    function = _function(module)
    assert lower_memory_intrinsics(
        function, DataLayout(), memory_lowering_policy(x86_policy(function))
    )
    actual = []
    for block in function:
        for store in block:
            if not isinstance(store, Store):
                continue
            value, pointer = store.operands
            assert isinstance(value.type, (IntegerType, VectorType))
            offset = 0
            if isinstance(pointer, PtrAdd):
                delta = pointer.operands[1]
                assert isinstance(delta, ConstantInt)
                offset = delta.value
            width = MemOpAccess(value.type).size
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
    assert lower_memory_intrinsics(
        function, DataLayout(), memory_lowering_policy(target)
    )
    loads = [i for block in function for i in block if isinstance(i, Load)]
    vectors = [i for i in loads if isinstance(i.type, VectorType)]
    assert len(vectors) == vector_count
    assert all(i.align >= 16 for i in vectors)


def test_disabled_sse2_uses_scalar_accesses() -> None:
    function = _function(_module(_source("memcpy", "64")))
    target = x86_policy(function)
    selected = x86_select_instructions(
        function, replace(target, features=target.features & ~X86Feature.FeatureSSE2)
    )
    check_function(MIVerifyContext(), selected)
    loads = [i for block in function for i in block if isinstance(i, Load)]
    assert len(loads) == 8 and all(i.type == IntegerType(64) for i in loads)


@pytest.mark.parametrize("kind,limit", [("memcpy", 8), ("memmove", 8), ("memset", 16)])
def test_store_budget_is_checked_before_mutation(kind: str, limit: int) -> None:
    module = _module(_source(kind, str((limit + 1) * 16)))
    function = _function(module)
    target = replace(x86_policy(function), memory_inline_max_bytes=1024)
    before = _print(module)
    assert not lower_memory_intrinsics(
        function, DataLayout(), memory_lowering_policy(target)
    )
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
    params=list(
        itertools.product(
            (False, True), ("current", "pressure"), ("current", "two-phase")
        )
    ),
)
def inline_library(
    request: pytest.FixtureRequest, tmp_path_factory: pytest.TempPathFactory
) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    parallel, scheduler, allocator = request.param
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
                CGContext(
                    output,
                    {},
                    parallel_loads=parallel,
                    scheduler=scheduler,
                    regalloc=allocator,
                ),
                function,
                number,
            )
            number += 1
    cg_function(
        CGContext(
            output, {}, parallel_loads=parallel, scheduler=scheduler, regalloc=allocator
        ),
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
            CGContext(
                output,
                {},
                parallel_loads=parallel,
                scheduler=scheduler,
                regalloc=allocator,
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
