"""Select preparation keeps SSA, poison and conditional execution intact."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from dataclasses import replace
from io import StringIO
from pathlib import Path

import pytest

from cg_test import CGContext, cg_function
from isel.selects import SelectLoweringPolicy, lower_selects
from llvm_ir.basic_block import Instruction
from llvm_ir.instructions import Br, FAdd, FDiv, Freeze, Load, Phi, Select
from llvm_ir.metadata import MDTuple, ValueAsMetadata
from llvm_ir.module import Module
from llvm_ir.values import User, Value
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module
from mir.mifunction import MIFunction, has_no_edge_hoist
from mir.print import print_function
from passes.run import PassRunContext
from x86.parse import parse_mir
from x86.policy import X86Policy, x86_policy
from x86.print import print_context as mir_print_context
from x86.selects import select_lowering_policy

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


def _print(module: Module) -> str:
    output = StringIO()
    print_module(print_context(output, module), module)
    return output.getvalue()


def _check_uses(module: Module) -> None:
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

    for function in module.functions:
        for block in function:
            assert block.parent is function
            assert block.terminator().is_terminator
            for instruction in block:
                assert instruction.parent is block
                visit(instruction)
                if isinstance(instruction, Phi):
                    assert sorted(map(id, instruction.operands[1::2])) == sorted(
                        map(id, block.predecessors())
                    )


def _yes(
    _select: Select, _true: tuple[Instruction, ...], _false: tuple[Instruction, ...]
) -> bool:
    return True


ALWAYS = SelectLoweringPolicy(_yes)


def _lower(module: Module, policy: SelectLoweringPolicy = ALWAYS) -> bool:
    result = lower_selects(next(f for f in module.functions if f), policy)
    _check_uses(module)
    return result


def _compile(source: str, *, enabled: bool = True, scheduler: str = "current") -> str:
    module = _module(source)
    output = StringIO()
    ctx = CGContext(output, {}, select_diamonds=enabled)
    assert scheduler in ("current", "pressure")
    ctx.scheduler = scheduler
    for number, function in enumerate(module.functions):
        if function:
            cg_function(ctx, function, number)
    return output.getvalue()


def test_loop_phi_repair_freeze_and_roundtrip() -> None:
    module = _module(RECURRENCE)
    policy = select_lowering_policy(X86Policy())
    assert policy is not None and _lower(module, policy)
    function = module.functions[0]
    loop = function.basic_blocks[1]
    arm, merge = function.basic_blocks[2:4]
    assert isinstance(loop.instructions[-2], Freeze)
    assert loop.terminator().operands[1:] == [arm, merge]
    assert isinstance(arm.instructions[0], FAdd)
    assert all(merge is phi.operands[-1] for phi in loop.instructions[:2])
    assert isinstance(merge.instructions[0], Phi)
    text = _print(module)
    assert not _lower(module, policy)
    reparsed = _module(text)
    _check_uses(reparsed)
    assert not _lower(reparsed, policy)
    assert _print(reparsed) == text
    # Full codegen after explicit preparation must still honor arm markers.
    assert "cmov" not in _compile(text)


def test_both_arms_shared_dependencies_memory_and_multiple_selects() -> None:
    module = _module("""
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
    assert _lower(module)
    entry = next(f for f in module.functions if f).basic_blocks[0]
    assert isinstance(entry.instructions[0], Load)
    assert entry.instructions[1].name == "shared"
    assert entry.instructions[2].__class__.__name__ == "Call"
    assert all(
        not isinstance(i, Select) for f in module.functions for b in f for i in b
    )
    assert not _lower(module)
    _compile(_print(module))


def test_parallel_successor_edges_and_metadata_uses() -> None:
    module = _module("""
define float @test(i1 %c, i32 %key, float %a, float %b) {
entry:
  %sum = fadd float %a, %b
  %div = fdiv float %sum, %b
  %s = select i1 %c, float %div, float %a
  switch i32 %key, label %exit [i32 0, label %exit]
exit:
  %r = phi float [%s, %entry], [%s, %entry]
  ret float %r
}
""")
    entry = module.functions[0].basic_blocks[0]
    sum_ref = ValueAsMetadata(entry.instructions[0])
    select_ref = ValueAsMetadata(entry.instructions[2])
    entry.terminator().metadata.append(
        ("custom", MDTuple(operands=[sum_ref, select_ref]))
    )
    assert _lower(module)
    assert entry.instructions[0] is sum_ref.value  # metadata prevents sinking
    assert isinstance(select_ref.value, Phi)
    assert select_ref.value.name == "s"


@pytest.mark.parametrize("condition", ["undef", "poison"])
def test_constant_indeterminate_condition_stays_a_select(condition: str) -> None:
    module = _module(f"""
define float @test(float %a, float %b) {{
  %d = fdiv float %a, %b
  %s = select i1 {condition}, float %d, float %a
  ret float %s
}}
""")
    assert not _lower(module)


def test_unobserved_poison_is_frozen_before_branching() -> None:
    module = _module("""
define float @test(i32 %x, float %a, float %b) {
  %poisonable = add nsw i32 %x, 1
  %c = icmp sgt i32 %poisonable, 0
  %d = fdiv float %a, %b
  %s = select i1 %c, float %d, float %a
  %r = select i1 false, float %s, float %a
  ret float %r
}
""")
    assert _lower(module)
    branch = module.functions[0].basic_blocks[0].terminator()
    assert isinstance(branch, Br)
    assert isinstance(branch.operands[0], Freeze)
    assert branch.operands[0].operands[0].name == "c"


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
    module = _module(source)
    assert _lower(module)
    freezes = [i for b in module.functions[0] for i in b if isinstance(i, Freeze)]
    assert len(freezes) == 1 and len(freezes[0].uses) == 2
    assert "sete" in _compile(source)


def test_profile_weights_follow_the_condition_and_larger_arm_is_profitable() -> None:
    module = _module("""
define float @test(i1 %c, float %a, float %b) {
  %x = fadd float %a, %b
  %y = fmul float %x, %x
  %z = fsub float %y, %b
  %r = select i1 %c, float %a, float %z, !prof !0
  ret float %r
}
!0 = !{!"branch_weights", i32 1000, i32 1}
""")
    policy = select_lowering_policy(X86Policy())
    assert policy is not None and _lower(module, policy)
    entry, arm, merge = module.functions[0].basic_blocks
    assert entry.terminator().operands[1:] == [merge, arm]
    assert [i.name for i in arm.instructions[:-1]] == ["x", "y", "z"]
    assert entry.terminator().metadata[0][0] == "prof"
    assert not merge.instructions[0].metadata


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
    policy = select_lowering_policy(x86_policy(module.functions[0]))
    assert policy is None or not _lower(module, policy)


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
    assert not _lower(_module(source), replace(ALWAYS, max_diamonds=0))
    assert not _lower(_module(source), replace(ALWAYS, max_slice_size=0))
    module = _module(source)
    assert _lower(module, replace(ALWAYS, max_diamonds=1, max_slice_size=1))
    function = module.functions[0]
    assert isinstance(function.basic_blocks[0].instructions[0], FAdd)
    assert isinstance(function.basic_blocks[1].instructions[0], FDiv)
    assert sum(isinstance(i, Select) for b in function for i in b) == 1
    values = [
        *function.arguments,
        *function.basic_blocks,
        *(i for b in function for i in b),
    ]
    names = [v.name for v in values if v.name is not None]
    assert len(names) == len(set(names))
    assert not _lower(module, replace(ALWAYS, max_diamonds=1, max_slice_size=1))


@pytest.mark.parametrize("scheduler", ["current", "pressure"])
def test_pipeline_keeps_update_conditional_and_mir_marker_roundtrips(
    scheduler: str,
) -> None:
    module = _module(RECURRENCE)
    output = StringIO()
    ctx = CGContext(output, {})
    assert scheduler in ("current", "pressure")
    ctx.scheduler = scheduler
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
        reparsed = parse_mir(StringIO(text.getvalue()))[0]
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
