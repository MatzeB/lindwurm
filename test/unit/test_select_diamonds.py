"""Select lowering keeps MIR SSA, poison and conditional execution intact."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from dataclasses import replace
from io import StringIO
from pathlib import Path

import pytest

from ir.ir import Operation
from isel import generic_ops as ops
from isel.llvm2mir import llvm2mir
from isel.lower_selects import SelectLoweringPolicy, lower_selects
from llvm_ir.module import Module
from llvm_parse.parser import parse
from mir.mifunction import (
    MIFunction,
    get_value_name,
    has_no_edge_hoist,
    successor_probabilities,
)
from mir.verify import MIVerifyContext, check_function
from mir_print.print import print_function
from passes.driver import cg_function
from passes.run import PassRunContext
from test.mir.fixtures import parse_mir_fragment
from x86.driver import context as x86_context
from x86.driver import options_of
from x86.isel.lower_selects import lower_x86_selects
from x86.policy import X86Policy, x86_policy
from x86.print import print_context as mir_print_context

RECURRENCE = """
define float @update(ptr %p, i64 %n, float %initial, float %step) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %sum = phi float [%initial, %entry], [%result, %loop]
  %ptr = getelementptr i32, ptr %p, i64 %i
  %flag = load i32, ptr %ptr
  %cond = icmp eq i32 %flag, 1
  %add = fadd float %sum, %step
  %result = select i1 %cond, float %add, float %sum
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret float %result
}
"""


def _module(source: str) -> Module:
    module = parse(StringIO(source))
    assert module is not None
    return module


def _function(source: str) -> MIFunction:
    module = _module(source)
    return llvm2mir(
        next(function for function in module.functions if function.basic_blocks)
    )


def _print(function: MIFunction) -> str:
    output = StringIO()
    print_function(mir_print_context(output), function)
    return output.getvalue()


def _yes(
    _select: Operation, _true: tuple[Operation, ...], _false: tuple[Operation, ...]
) -> bool:
    return True


ALWAYS = SelectLoweringPolicy(_yes)


def _lower(function: MIFunction, policy: SelectLoweringPolicy = ALWAYS) -> bool:
    changed = lower_selects(function, policy)
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors, context.errors
    return changed


def _ops(function: MIFunction, name: object) -> list[Operation]:
    return [
        operation for block in function for operation in block if operation.name is name
    ]


def _compile(source: str, *, enabled: bool = True, scheduler: str = "current") -> str:
    module = _module(source)
    output = StringIO()
    ctx = x86_context(output, {}, select_diamonds=enabled)
    assert scheduler in ("current", "pressure")
    options_of(ctx).scheduler = scheduler
    for number, function in enumerate(module.functions):
        if function.basic_blocks:
            cg_function(ctx, function, number)
    return output.getvalue()


def test_loop_repair_freeze_and_roundtrip() -> None:
    function = _function(RECURRENCE)
    assert lower_x86_selects(function, X86Policy())
    loop = function.blocks[1]
    arm, merge = function.blocks[2:4]
    condition = loop.terminator().operands[0].value
    assert (
        isinstance(condition.owner, Operation) and condition.owner.name is ops.I_Freeze
    )
    assert [edge.dest for edge in loop.outs] == [arm, merge]
    assert any(operation.name is ops.I_FAdd for operation in arm)
    assert all(
        edge.source is merge for edge in loop.ins if edge.source is not function.entry()
    )
    assert has_no_edge_hoist(arm)
    text = _print(function)
    assert not _lower(function)
    reparsed = parse_mir_fragment(StringIO(text))[0]
    assert not _lower(reparsed)
    assert _print(reparsed) == text


def test_both_arms_shared_dependencies_memory_calls_and_multiple_selects() -> None:
    function = _function("""
declare void @effect()
define float @test(i1 %c, ptr %p, float %b) {
entry:
  %load = load volatile float, ptr %p
  %shared = fadd float %load, %b
  %a = fmul float %shared, %b
  call void @effect()
  %b1 = fsub float %shared, %load
  %r = select i1 %c, float %a, float %b1
  store float %r, ptr %p
  %d = fdiv float %r, %b
  %s = select i1 %c, float %d, float %r
  ret float %s
}
""")
    load, call = _ops(function, ops.I_Load)[0], _ops(function, ops.I_Call)[0]
    shared = _ops(function, ops.I_FAdd)[0]
    assert _lower(function)
    assert load.block is call.block is shared.block is function.entry()
    assert call.operands[-1].value is load.results[-1]
    assert not _ops(function, ops.I_Select)
    assert not _lower(function)


def test_unobserved_poison_is_frozen_before_branching() -> None:
    function = _function("""
define float @test(i32 %x, float %a, float %b) {
  %poisonable = add nsw i32 %x, 1
  %c = icmp sgt i32 %poisonable, 0
  %d = fdiv float %a, %b
  %s = select i1 %c, float %d, float %a
  %r = select i1 false, float %s, float %a
  ret float %r
}
""")
    compare = _ops(function, ops.I_ICmp)[0]
    assert _lower(function)
    branch = function.entry().terminator()
    assert branch.name is ops.I_Br
    condition = branch.operands[0].value
    assert (
        isinstance(condition.owner, Operation) and condition.owner.name is ops.I_Freeze
    )
    assert condition.owner.operands[0].value is compare.results[0]


def test_existing_shared_freeze_retains_one_value() -> None:
    source = """
define float @test(i32 %x, ptr %p, float %a, float %b) {
  %c = icmp eq i32 %x, 1
  %f = freeze i1 %c
  store i1 %f, ptr %p
  %d = fdiv float %a, %b
  %s = select i1 %f, float %d, float %a
  ret float %s
}
"""
    function = _function(source)
    assert _lower(function)
    freezes = _ops(function, ops.I_Freeze)
    assert len(freezes) == 1 and len(freezes[0].results[0].uses) == 2
    assert "sete" in _compile(source)


def test_profile_weights_follow_the_condition_and_larger_arm_is_profitable() -> None:
    function = _function("""
define float @test(i1 %c, float %a, float %b) {
  %x = fadd float %a, %b
  %y = fmul float %x, %x
  %z = fsub float %y, %b
  %r = select i1 %c, float %a, float %z, !prof !0
  ret float %r
}
!0 = !{!"branch_weights", i32 1000, i32 1}
""")
    assert lower_x86_selects(function, X86Policy())
    entry, arm, merge = function.blocks[:-1]
    assert [edge.dest for edge in entry.outs] == [merge, arm]
    assert [operation.name for operation in arm.operations[:-1]] == [
        ops.I_FAdd,
        ops.I_FMul,
        ops.I_FSub,
    ]
    # The weights of `!prof`, true edge first.
    probabilities = successor_probabilities(entry)
    assert probabilities is not None and probabilities[0] > probabilities[1] * 100


@pytest.mark.parametrize(
    "change", ["cheap", "fcmp", "shared", "unpredictable", "optsize", "minsize"]
)
def test_x86_policy_keeps_unsuitable_selects(change: str) -> None:
    source = """
define float @test(i1 %c, float %a, float %b, ptr %p) {
  %d = fdiv float %a, %b
  %s = select i1 %c, float %d, float %a
  ret float %s
}
"""
    if change == "cheap":
        source = source.replace("fdiv", "fadd")
    elif change == "fcmp":
        source = source.replace("i1 %c, float %a", "float %a", 1).replace(
            "  %d =", "  %c = fcmp olt float %a, %b\n  %d ="
        )
    elif change == "shared":
        source = source.replace("  %s =", "  store float %d, ptr %p\n  %s =")
    elif change == "unpredictable":
        source = (
            source.replace(
                "float %d, float %a", "float %d, float %a, !unpredictable !0"
            )
            + "\n!0 = !{}\n"
        )
    else:
        source = source.replace(") {", f") {change} {{")
    module = _module(source)
    assert not lower_x86_selects(
        llvm2mir(module.functions[0]), x86_policy(module.functions[0])
    )


def test_budgets_and_unique_names() -> None:
    source = """
define float @test(i1 %c, float %select.cond, float %b) {
select.true:
  %a = fadd float %select.cond, %b
  %d = fdiv float %a, %b
  %s = select i1 %c, float %d, float %select.cond
  %d2 = fdiv float %s, %b
  %s2 = select i1 %c, float %d2, float %s
  ret float %s2
}
"""
    assert not _lower(_function(source), replace(ALWAYS, max_diamonds=0))
    assert not _lower(_function(source), replace(ALWAYS, max_slice_size=0))
    function = _function(source)
    policy = replace(ALWAYS, max_diamonds=1, max_slice_size=1)
    assert _lower(function, policy)
    assert any(operation.name is ops.I_FAdd for operation in function.entry())
    assert any(operation.name is ops.I_FDiv for operation in function.blocks[1])
    assert len(_ops(function, ops.I_Select)) == 1
    names = [get_value_name(block) for block in function]
    assert len(names) == len(set(names))
    assert not _lower(function, policy)


@pytest.mark.parametrize("scheduler", ["current", "pressure"])
def test_pipeline_keeps_update_conditional_and_mir_marker_roundtrips(
    scheduler: str,
) -> None:
    module = _module(RECURRENCE)
    output = StringIO()
    ctx = x86_context(output, {})
    assert scheduler in ("current", "pressure")
    options_of(ctx).scheduler = scheduler
    checked = False

    def check(_ctx: PassRunContext, name: str, value: object) -> None:
        nonlocal checked
        if name != "scheduler.edge_moves.hoist_edge_moves":
            return
        assert isinstance(value, MIFunction)
        protected = [b for b in value.blocks if has_no_edge_hoist(b)]
        assert len(protected) == 1
        assert any("ADDSS" in op.name.name for op in protected[0].operations)
        text = StringIO()
        print_function(mir_print_context(text), value)
        reparsed = parse_mir_fragment(StringIO(text.getvalue()))[0]
        assert sum(has_no_edge_hoist(b) for b in reparsed.blocks) == 1
        checked = True

    ctx.pass_context.hooks_after.append(check)
    cg_function(ctx, module.functions[0], 0)
    assert checked
    assembly = output.getvalue()
    assert "cmov" not in assembly and "sete" not in assembly
    assert "cmov" in _compile(RECURRENCE, enabled=False, scheduler=scheduler)


@pytest.mark.skipif(
    platform.machine() != "x86_64" or shutil.which("cc") is None,
    reason="native x86 compiler required",
)
@pytest.mark.parametrize("width", [32, 64])
@pytest.mark.parametrize("update_true", [True, False])
def test_runtime_both_arms_and_exact_unchanged_bits(
    tmp_path: Path,
    width: int,
    update_true: bool,
) -> None:
    # Compare actual generated code with and without preparation, including
    # both zero signs, infinities, quiet/signaling NaNs and ordinary values.
    typ = "float" if width == 32 else "double"
    source = RECURRENCE.replace("float", typ)
    if not update_true:
        source = source.replace(f"{typ} %add, {typ} %sum", f"{typ} %sum, {typ} %add")
    source = source.replace(f"{typ} %initial", f"i{width} %initial_bits", 1)
    source = source.replace(f"define {typ}", f"define i{width}", 1).replace(
        "entry:\n", f"entry:\n  %initial = bitcast i{width} %initial_bits to {typ}\n", 1
    )
    source = source.replace(
        f"ret {typ} %result",
        f"%bits = bitcast {typ} %result to i{width}\n  ret i{width} %bits",
    )
    # Function-local assembler labels use the number supplied by cg_function.
    # Compile the second function with a separate object to avoid collisions.
    paths: list[Path] = []
    for name, enabled in (("branch", True), ("select", False)):
        path = tmp_path / f"{name}.s"
        path.write_text(
            _compile(source.replace("@update", f"@{name}"), enabled=enabled)
        )
        paths.append(path)
    library = tmp_path / "test.so"
    cc = shutil.which("cc")
    assert cc is not None
    subprocess.run(
        [cc, "-shared", "-fPIC", *(str(p) for p in paths), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    loaded = ctypes.CDLL(str(library))
    branch, select = loaded.branch, loaded.select
    for function in (branch, select):
        function.argtypes = [
            ctypes.POINTER(ctypes.c_int32),
            ctypes.c_int64,
            ctypes.c_uint32 if width == 32 else ctypes.c_uint64,
            ctypes.c_float if width == 32 else ctypes.c_double,
        ]
        function.restype = ctypes.c_uint32 if width == 32 else ctypes.c_uint64
    inputs = (
        (
            0,
            0x80000000,
            0x3F800000,
            0xBF800000,
            0x7F800000,
            0xFF800000,
            0x7FC12345,
            0x7F812345,
        )
        if width == 32
        else (
            0,
            0x8000000000000000,
            0x3FF0000000000000,
            0xBFF0000000000000,
            0x7FF0000000000000,
            0xFFF0000000000000,
            0x7FF8123456789ABC,
            0x7FF0123456789ABC,
        )
    )
    for bits in inputs:
        for flags in ((0, 0, 0, 0), (1, 1, 1, 1), (0, 1, 0, 1)):
            values = (ctypes.c_int32 * len(flags))(*flags)
            actual = branch(values, len(flags), bits, 0.5)
            assert actual == select(values, len(flags), bits, 0.5)
            if all((flag == 1) != update_true for flag in flags):
                assert actual == bits
