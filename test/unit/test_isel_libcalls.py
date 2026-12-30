from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO

import pytest

from isel import generic_ops as ops
from isel import matchers as g
from llvm_ir.module import Module
from llvm_ir.types import IntegerType, PointerType
from llvm_ir.values import Value as LLVMValue
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module
from mir.verify import MIVerifyContext, check_function
from passes.driver import cg_function
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86.driver import context as x86_context
from x86.isel.abi_phases import ABIPlan, plan_x86_abi
from x86.isel.lower_generic import lower_x86_mir
from x86.isel.lowering import lower_to_x86
from x86.policy import x86_policy


def _source(kind: str, bits: int) -> str:
    suffix = "p0" if kind == "memset" else "p0.p0"
    ty = "i8" if kind == "memset" else "ptr"
    argument = "i64 %byte" if kind == "memset" else "ptr %source"
    cast = "%source = trunc i64 %byte to i8" if kind == "memset" else ""
    length = "%length = trunc i64 %n to i32" if bits == 32 else ""
    n = "%length" if bits == 32 else "%n"
    return f"""
        declare void @llvm.{kind}.{suffix}.i{bits}(ptr, {ty}, i{bits}, i1)
        define i32 @{kind}{bits}(ptr %dest, {argument}, i64 %n) {{
            {cast}
            {length}
            store i8 85, ptr %dest
            call void @llvm.{kind}.{suffix}.i{bits}(ptr %dest, {ty} %source,
                                                   i{bits} {n}, i1 false)
            %first = load i8, ptr %dest
            store i8 17, ptr %dest
            %r = zext i8 %first to i32
            ret i32 %r
        }}
    """


def _parse(source: str) -> Module:
    module = parse(StringIO(source))
    assert module is not None
    return module


def _print(module: Module) -> str:
    stream = StringIO()
    print_module(print_context(stream, module), module)
    return stream.getvalue()


@pytest.fixture(scope="module")
def memory_library(tmp_path_factory: pytest.TempPathFactory) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    source = "".join(
        _source(kind, bits)
        for kind in ("memcpy", "memmove", "memset")
        for bits in (32, 64)
    )
    module = _parse(source)
    output = StringIO()
    for number, function in enumerate(module.functions):
        if function.basic_blocks:
            cg_function(x86_context(output, {}), function, number)
    directory = tmp_path_factory.mktemp("memory-libcalls")
    assembly, library = directory / "memory.s", directory / "memory.so"
    assembly.write_text(output.getvalue())
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(library))


@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize("kind", ["memcpy", "memmove", "memset"])
def test_memory_calls_and_state_order(
    memory_library: ctypes.CDLL, kind: str, bits: int
) -> None:
    run = getattr(memory_library, f"{kind}{bits}")
    run.argtypes = [
        ctypes.c_void_p,
        ctypes.c_uint64 if kind == "memset" else ctypes.c_void_p,
        ctypes.c_uint64,
    ]
    run.restype = ctypes.c_uint32
    # i32 lengths and the i8 memset value must discard the high garbage bits.
    length = 6 | ((0xAAAAAAAA << 32) if bits == 32 else 0)
    buffer = (ctypes.c_ubyte * 8)(*range(8))
    source = (ctypes.c_ubyte * 8)(*range(8, 16))
    if kind == "memset":
        assert run(buffer, 0xABCDEF23, length) == 0x23
        assert list(buffer) == [17, *([0x23] * 5), 6, 7]
    elif kind == "memcpy":
        assert run(buffer, source, length) == 8
        assert list(buffer) == [17, 9, 10, 11, 12, 13, 6, 7]
    else:
        # Overlap, including a byte changed by the preceding store.
        assert run(ctypes.byref(buffer, 1), buffer, length) == 0
        assert list(buffer) == [0, 17, 85, 2, 3, 4, 5, 7]


def test_replacement_call_is_planned_in_generic_mir() -> None:
    module = _parse(_source("memset", 32))
    function = module.functions[-1]
    before = _print(module)
    values: set[LLVMValue] = set(function.arguments)
    for block in function:
        for instruction in block:
            values.add(instruction)
            values.update(instruction.operands)
    uses = {value: list(value.uses) for value in values}
    mir = llvm2mir(function)
    assert lower_x86_mir(mir, x86_policy(function))
    call = next(op for block in mir for op in block if op.name is ops.I_Call)
    assert (
        g.operation(call.operands[0].value).props(ops.LLVMSourceProperties).value.name
        == "memset"
    )
    assert call.props(ops.CallProperties).function_type.return_type == PointerType(0)
    assert [g.value_type(v) for v in g.call_arguments(call)] == [
        PointerType(0),
        IntegerType(32),
        IntegerType(64),
    ]
    ctx = MIVerifyContext()
    check_function(ctx, mir)
    assert not ctx.errors
    plan_x86_abi(mir)
    assert isinstance(mir.abi_plan, ABIPlan) and call in mir.abi_plan.calls
    assert not lower_x86_mir(mir, x86_policy(function))
    assert _print(module) == before
    assert all(value.uses == uses[value] for value in values)


@pytest.mark.parametrize(
    "name,arguments,types",
    [
        (
            "memcpy.inline.p0.p0.i64",
            "ptr null, ptr null, i64 %n, i1 false",
            "ptr, ptr, i64, i1",
        ),
        (
            "memmove.p0.p0.i64",
            "ptr null, ptr null, i64 0, i1 true",
            "ptr, ptr, i64, i1",
        ),
        (
            "memset.p1.i64",
            "ptr addrspace(1) null, i8 0, i64 0, i1 false",
            "ptr addrspace(1), i8, i64, i1",
        ),
        (
            "memmove.p0.p0.i128",
            "ptr null, ptr null, i128 0, i1 false",
            "ptr, ptr, i128, i1",
        ),
        (
            "memcpy.element.unordered.atomic.p0.p0.i64",
            "ptr null, ptr null, i64 0, i32 1",
            "ptr, ptr, i64, i32",
        ),
    ],
)
def test_ineligible_intrinsics_are_rejected(
    name: str, arguments: str, types: str
) -> None:
    module = _parse(f"""
        declare void @llvm.{name}({types})
        define void @test(i64 %n) {{
            call void @llvm.{name}({arguments})
            ret void
        }}
    """)
    with pytest.raises(ValueError, match="Unsupported memory intrinsic"):
        llvm_function = module.functions[-1]
        lower_to_x86(llvm_function, x86_policy(llvm_function))
