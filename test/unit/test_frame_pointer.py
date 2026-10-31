"""Frame-pointer policy, physical register lifetimes and the native frame chain."""

from __future__ import annotations

import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from cg_test import CGContext, cg_function
from ir.ir import Operation
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mioperation import FixedRegisterResult
from mir.mistack import StackObject
from mir.print import print_function
from mir.verify import MIVerifyContext, check_function
from mir.verify_registers import assigned_register
from test.mir.fixtures import parse_mir_fragment
from x86.frame import stack_addresses, x86_layout_frame
from x86.gen.instructions import (
    I_LEA64r,
    I_MOV64mr,
    I_MOV64rm,
    LEA64rProperties,
    MOV64mrProperties,
    MOV64rmProperties,
)
from x86.gen.registers import R_RBP, R_RSP
from x86.isel.lowering import lower_to_x86
from x86.passes import x86_place_operations, x86_schedule, x86_split_critical_edges
from x86.policy import (
    FramePointerKind,
    UnsupportedAttributeError,
    X86Policy,
    function_policy,
    x86_policy,
)
from x86.print import print_context
from x86.prologue_epilogue import x86_prologue_epilogue
from x86.regalloc import x86_allocate_registers


def _verify(function: MIFunction) -> None:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors, "\n".join(ctx.errors)


def _prepare(source: str) -> tuple[MIFunction, X86Policy]:
    module = parse(StringIO(source))
    assert module is not None
    llvm_function = next(f for f in module.functions if f)
    function = lower_to_x86(llvm_function, x86_policy(llvm_function))
    policy = function_policy(function)
    for prepare in (x86_place_operations, x86_schedule, x86_split_critical_edges):
        prepare(function)
        _verify(function)
    x86_allocate_registers(function, policy)
    _verify(function)
    x86_layout_frame(function, policy)
    _verify(function)
    return function, policy


@pytest.mark.parametrize(
    "kind",
    [kind for kind in FramePointerKind if kind is not FramePointerKind.UNDECIDED],
)
@pytest.mark.parametrize(
    "body,nonleaf",
    [
        ("ret i64 1", False),
        ("%v = tail call i64 @g() ret i64 %v", False),
        ("%v = call i64 @g() %r = add i64 %v, 1 ret i64 %r", True),
    ],
)
def test_policy_and_frame_record(
    kind: FramePointerKind, body: str, nonleaf: bool
) -> None:
    function, policy = _prepare(f'''declare i64 @g()
        define i64 @f() #0 {{ {body} }}
        attributes #0 = {{ "frame-pointer"="{kind.value}" }}''')
    assert policy.frame_pointer_attribute is kind
    framed = kind is FramePointerKind.ALL or (
        kind in (FramePointerKind.NON_LEAF, FramePointerKind.NON_LEAF_NO_RESERVE)
        and nonleaf
    )
    assert policy.has_frame_pointer is framed
    # Explicit policy survives a MIR round trip in the caller, not in MIFunction.
    out = StringIO()
    print_function(print_context(out), function)
    (function,) = parse_mir_fragment(StringIO(out.getvalue()))
    x86_prologue_epilogue(function, policy)
    _verify(function)
    rbp_defs = [
        op
        for block in function.blocks
        for op in block.operations
        if any(assigned_register(r) is R_RBP for r in op.results)
    ]
    assert [op.name for op in rbp_defs] == ([I_LEA64r, I_MOV64rm] if framed else [])
    if framed:
        setup, restore = rbp_defs
        save = next(op for op in function.entry().operations if op.name is I_MOV64mr)
        saved = save.props(MOV64mrProperties).dst.address
        setup_address = setup.props(LEA64rProperties).src.address
        restored = restore.props(MOV64rmProperties).src
        assert saved is not None and saved.offset == function.frame_size - 8
        assert setup_address is not None
        assert setup_address.offset == function.frame_size - 8
        assert assigned_register(save.operands[1].value) is R_RBP
        assert restored.address is not None and restored.address.offset == 0
        assert assigned_register(restore.operands[restored.base].value) is R_RBP
    out = StringIO()
    print_function(print_context(out), function)
    (roundtrip,) = parse_mir_fragment(StringIO(out.getvalue()))
    _verify(roundtrip)


def _pressured_leaf(kind: FramePointerKind) -> MIFunction:
    loads = "\n".join(
        f"%p{i} = getelementptr i64, ptr %p, i64 {i}\n"
        f"%v{i} = load volatile i64, ptr %p{i}"
        for i in range(20)
    )
    sums = "%s0 = add i64 %v19, %v0\n" + "\n".join(
        f"%s{i} = add i64 %s{i - 1}, %v{i}" for i in range(1, 19)
    )
    function, policy = _prepare(f'''define i64 @f(ptr %p)
        "frame-pointer"="{kind.value}" {{ {loads} {sums} ret i64 %s18 }}''')
    assert not policy.has_frame_pointer
    assert function.frame_size > 0  # Spills do not by themselves require RBP.
    x86_prologue_epilogue(function, policy)
    _verify(function)
    return function


def _uses_rbp(function: MIFunction) -> bool:
    return any(
        assigned_register(result) is R_RBP
        for block in function.blocks
        for operation in block.operations
        for result in operation.results
    )


@pytest.mark.parametrize("kind", [FramePointerKind.RESERVED, FramePointerKind.NON_LEAF])
def test_leaf_reserves_rbp_under_pressure(kind: FramePointerKind) -> None:
    assert not _uses_rbp(_pressured_leaf(kind))


@pytest.mark.parametrize(
    "kind", [FramePointerKind.NONE, FramePointerKind.NON_LEAF_NO_RESERVE]
)
def test_leaf_allocates_rbp_under_pressure(kind: FramePointerKind) -> None:
    # Without calls, non-leaf-no-reserve leaves RBP to the allocator, as none
    # does (TargetOptions::FramePointerIsReserved()).
    assert _uses_rbp(_pressured_leaf(kind))


def test_unknown_frame_pointer_kind_is_refused() -> None:
    module = parse(
        StringIO('define void @f() "frame-pointer"="sometimes" {\n  ret void\n}\n')
    )
    assert module is not None
    with pytest.raises(UnsupportedAttributeError, match="frame-pointer"):
        x86_policy(next(f for f in module.functions if f))


def test_frame_addresses_and_reserved_register() -> None:
    function, policy = _prepare("""
        declare i64 @g(i64, i64, i64, i64, i64, i64, i64, ptr)
        define i64 @f(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g)
                "frame-pointer"="all" {
            %local = alloca i64, align 16
            store i64 %g, ptr %local
            %v = call i64 @g(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f,
                             i64 %g, ptr %local)
            %r = add i64 %v, %g
            ret i64 %r
        }""")
    # RBP may only pass through as a fixed ABI argument before frame lowering.
    assert all(
        assigned_register(r) is not R_RBP
        for block in function.blocks
        for op in block.operations
        for r in op.results
    )
    references = []
    for operation, name, props in stack_addresses(function):
        assert props.address is not None
        slot = props.address.symbol_or_stackaddress
        assert isinstance(slot, StackObject)
        assert slot.offset is not None
        references.append((operation, name, slot, props.address.offset))
        if slot.incoming_offset is None:
            assert slot.offset + slot.size_bytes <= function.frame_size - 8
    assert any(slot.incoming_offset is not None for _, _, slot, _ in references)
    assert any(slot.outgoing_offset is not None for _, _, slot, _ in references)
    x86_prologue_epilogue(function, policy)
    _verify(function)
    for operation, name, slot, offset in references:
        assert slot.offset is not None
        props = getattr(operation.properties, name)
        outgoing = slot.outgoing_offset is not None
        assert assigned_register(operation.operands[props.base].value) is (
            R_RSP if outgoing else R_RBP
        )
        assert props.address.offset == offset + slot.offset - (
            0 if outgoing else function.frame_size - 8
        )


def test_frame_pointer_with_multiple_exits() -> None:
    function, policy = _prepare("""declare i64 @g()
        define i64 @f(i64 %a) "frame-pointer"="all" {
            %c = icmp eq i64 %a, 0
            br i1 %c, label %yes, label %no
        yes: ret i64 42
        no: %v = tail call i64 @g()
            ret i64 %v
        }""")
    x86_prologue_epilogue(function, policy)
    _verify(function)
    assert len(function.exit().ins) == 2
    rbp_arg = next(
        a
        for a in function.exit().arguments
        if isinstance(a.type, FixedRegisterResult) and a.type.register is R_RBP
    )
    for edge in function.exit().ins:
        value = edge.operands[rbp_arg.number].value
        assert isinstance(value.owner, Operation) and value.owner.name is I_MOV64rm


def test_native_frame_chain_and_stack_arguments(tmp_path: Path) -> None:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    source = """
        declare i64 @tail_target()
        define i64 @tail_wrapper() "frame-pointer"="all" {
            %v = tail call i64 @tail_target()
            ret i64 %v
        }
        declare i64 @inspect(i64, i64, i64, i64, i64, i64, i64, ptr)
        define i64 @f(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g)
                "frame-pointer"="all" {
            %local = alloca i64, align 16
            store i64 %g, ptr %local
            %v = call i64 @inspect(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f,
                                   i64 %g, ptr %local)
            %r = add i64 %v, %g
            ret i64 %r
        }"""
    module = parse(StringIO(source))
    assert module is not None
    out = StringIO()
    ctx = CGContext(out, {})
    for index, function in enumerate(f for f in module.functions if f):
        cg_function(ctx, function, index)
    assembly, harness, executable = tmp_path / "f.s", tmp_path / "h.c", tmp_path / "run"
    assembly.write_text(out.getvalue(), encoding="utf-8")
    harness.write_text(
        """
        #include <stdint.h>
        #include <stdlib.h>
        extern long f(long, long, long, long, long, long, long);
        extern long tail_wrapper(void);
        static void *caller_frame;
        __attribute__((noinline)) long tail_target(void) {
            return __builtin_frame_address(1) == caller_frame;
        }
        __attribute__((noinline))
        long inspect(long a, long b, long c, long d, long e, long f, long g, long *p) {
            void **frame = __builtin_frame_address(1);
            if (!frame || frame[0] != caller_frame || !frame[1]) abort();
            if ((uintptr_t)p % 16 || *p != g) abort();
            return a + b + c + d + e + f + g;
        }
        int main(void) {
            caller_frame = __builtin_frame_address(0);
            if (f(1, 2, 3, 4, 5, 6, 7) != 35) abort();
            if (!tail_wrapper()) abort();
            if (__builtin_frame_address(0) != caller_frame) abort();
            return 0;
        }
    """,
        encoding="utf-8",
    )
    subprocess.run(
        [
            cc,
            "-O0",
            "-fno-omit-frame-pointer",
            str(assembly),
            str(harness),
            "-o",
            str(executable),
        ],
        check=True,
        capture_output=True,
    )
    subprocess.run([str(executable)], check=True, capture_output=True)
