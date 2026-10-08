"""Edge restores must be represented by final SSA links, including after parsing."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path
from typing import Literal

import pytest

from cg_test import CGContext, cg_function
from graph.loops import compute_loopinfo
from ir.ir import (
    Block,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    predecessor_blocks,
    successor_blocks,
)
from ir_opt.placement import place_operations
from llvm_parse.parser import parse
from mir.critical_edges import split_critical_edges
from mir.mifunction import MIFunction, get_value_name
from mir.mioperation import MIOperationName
from mir.mistack import ReferencesFrame
from mir.print import print_function
from mir.verify import MIVerifyContext, check_function
from mir.verify_registers import assigned_register
from scheduler.schedule import schedule_function
from x86.combine import x86_combine
from x86.cse import X86CSE
from x86.gen.instructions import I_MOV32ri, I_MOV64rm, I_MOVUPSrm
from x86.gen.registers import R_XMM0
from x86.isel.lowering import lower_to_x86
from x86.mutate import make_jump
from x86.parse import parse_mir
from x86.policy import x86_policy
from x86.print import print_context
from x86.regalloc import UNSPILLABLE_REGISTERS, x86_allocate_registers


def _allocated_diamond() -> MIFunction:
    return _allocate("""
        declare void @callee()
        define double @restore(double %a, i32 %condition) {
        entry:
          %cond = icmp eq i32 %condition, 0
          br i1 %cond, label %skip, label %call
        skip:
          br label %join
        call:
          call void @callee()
          br label %join
        join:
          %result = fadd double %a, 1.0
          ret double %result
        }
    """)


def _allocate(source: str) -> MIFunction:
    module = parse(StringIO(source))
    assert module is not None
    llvm_function = next(f for f in module.functions if f)
    function = lower_to_x86(llvm_function, x86_policy(llvm_function))
    x86_combine(function)
    place_operations(function, UNSPILLABLE_REGISTERS, X86CSE())
    schedule_function(function, UNSPILLABLE_REGISTERS)
    for block in split_critical_edges(function):
        make_jump(block)
    x86_allocate_registers(function)
    return function


def _errors(function: MIFunction) -> str:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    return "\n".join(ctx.errors)


def test_edge_reload_and_original_value_merge_through_a_block_argument() -> None:
    function = _allocated_diamond()
    assert not _errors(function)
    join = next(block for block in function.blocks if get_value_name(block) == "join")
    preserved = next(arg for arg in join.arguments if assigned_register(arg) is R_XMM0)
    sources = [edge.operands[preserved.number].value for edge in join.ins]
    assert any(isinstance(value.owner, Block) for value in sources)
    assert any(
        isinstance(value.owner, Operation) and value.owner.name is I_MOVUPSrm
        for value in sources
    )
    assert any(
        isinstance(use, OpOperand) and use.owner.block is join for use in preserved.uses
    )

    # Serializing and parsing discards every allocator object. The resulting
    # function must still carry everything needed to verify its allocation.
    out = StringIO()
    print_function(print_context(out), function)
    parsed = list(parse_mir(StringIO(out.getvalue())))
    assert len(parsed) == 1
    assert not _errors(parsed[0])


def test_old_unrewritten_use_is_rejected_even_with_the_correct_register() -> None:
    function = _allocated_diamond()
    original = next(
        arg for arg in function.entry().arguments if assigned_register(arg) is R_XMM0
    )
    join = next(block for block in function.blocks if get_value_name(block) == "join")
    preserved = next(arg for arg in join.arguments if assigned_register(arg) is R_XMM0)
    operand = next(
        use
        for use in preserved.uses
        if isinstance(use, OpOperand) and use.owner.block is join
    )
    operand.set(original)
    assert "Clobber overwrites live value" in _errors(function)


_LOOP_RESTORE = """
declare void @clobber()
define void @restore_loop(double %x, ptr %p, i64 %n) {
entry:
  call void @clobber()
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %address = getelementptr double, ptr %p, i64 %i
  store double %x, ptr %address
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
"""


def test_loop_preserves_gpr_and_restores_xmm_with_serializable_ssa() -> None:
    function = _allocate(_LOOP_RESTORE)
    assert not _errors(function)
    restores = [
        operation
        for block in function.blocks
        for operation in block.operations
        if operation.name in (I_MOV64rm, I_MOVUPSrm)
    ]
    assert len(restores) == 3
    vector_restores = [op for op in restores if op.name is I_MOVUPSrm]
    assert len(vector_restores) == 1
    assert vector_restores[0].block is function.entry()
    # GPR inputs now survive the call in borrowed callee-saved registers.
    # Their incoming values reload only for the ABI return; frame lowering
    # later replaces those restores with pops. No GPR reload feeds loop work.
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    assert all(
        (isinstance(use, OpOperand) and loops.node2loop[use.owner.block].depth == 0)
        or (
            isinstance(use, BlockEdgeOperand)
            and loops.node2loop[use.owner.source].depth == 0
            and loops.node2loop[use.owner.dest].depth == 0
        )
        for op in restores
        if op.name is I_MOV64rm
        for result in op.results
        if assigned_register(result) is not None
        for use in result.uses
    )
    out = StringIO()
    print_function(print_context(out), function)
    parsed = list(parse_mir(StringIO(out.getvalue())))
    assert not _errors(parsed[0])


@pytest.mark.parametrize("allocator", ["current", "two-phase"])
def test_loop_restores_execute_after_a_call_clobbers_the_original_registers(
    tmp_path: Path,
    allocator: Literal["current", "two-phase"],
) -> None:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    module = parse(StringIO(_LOOP_RESTORE))
    assert module is not None
    out = StringIO()
    function = next(f for f in module.functions if f)
    cg_function(CGContext(out, {}, regalloc=allocator), function, 0)
    # The caller must really lose all three incoming values.
    out.write(
        "\n.text\n.globl clobber\nclobber:\n"
        "pxor %xmm0, %xmm0\nxor %edi, %edi\nxor %esi, %esi\nret\n"
    )
    assembly, library = tmp_path / "restore.s", tmp_path / "restore.so"
    assembly.write_text(out.getvalue())
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    compiled = ctypes.CDLL(str(library)).restore_loop
    compiled.argtypes = [
        ctypes.c_double,
        ctypes.POINTER(ctypes.c_double),
        ctypes.c_uint64,
    ]
    compiled.restype = None
    for size in (1, 2, 37):
        array = (ctypes.c_double * size)()
        compiled(3.25, array, size)
        assert list(array) == [3.25] * size


def test_call_loop_keeps_constants_and_restores_saved_registers_only_outside() -> None:
    source = (Path(__file__).parents[1] / "regalloc_loop_constants.ll").read_text()
    function = _allocate(source)
    assert not _errors(function)
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    repeated = [block for block in function.blocks if loops.node2loop[block].depth]
    assert repeated
    for block in repeated:
        for operation in block.operations:
            if operation.name is I_MOV32ri:
                # Only a constant feeding a phi, which needs a move anyway, is
                # rebuilt in the loop; the masks stay in saved registers.
                assert all(
                    isinstance(use, BlockEdgeOperand)
                    for result in operation.results
                    for use in result.uses
                )
                continue
            assert isinstance(operation.name, MIOperationName)
            for spec in operation.name.operands_results:
                if spec.name is None:
                    continue
                prop = getattr(operation.properties, spec.name, None)
                if isinstance(prop, ReferencesFrame):
                    assert not tuple(prop.frame_objects())

    out = StringIO()
    print_function(print_context(out), function)
    parsed = list(parse_mir(StringIO(out.getvalue())))
    assert not _errors(parsed[0])


def test_reloaded_and_original_values_join_independently_of_original_phi(
    tmp_path: Path,
) -> None:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    source = (Path(__file__).parents[1] / "regalloc_boundary_values.ll").read_text()
    allocated = _allocate(source)
    assert not _errors(allocated)
    text = StringIO()
    print_function(print_context(text), allocated)
    assert not _errors(next(iter(parse_mir(StringIO(text.getvalue())))))
    module = parse(StringIO(source))
    assert module is not None
    out = StringIO()
    for number, function in enumerate(module.functions):
        if function:
            cg_function(CGContext(out, {}), function, number)
    out.write(
        "\n.text\n.globl boundary_clobber\nboundary_clobber:\n"
        "pxor %xmm0, %xmm0\npxor %xmm1, %xmm1\n"
        "xor %edi, %edi\nxor %esi, %esi\nxor %edx, %edx\nret\n"
        ".globl take_left\ntake_left:\nleaq 1(%rdi), %rax\nret\n"
        ".globl take_right\ntake_right:\nleaq -1(%rdi), %rax\nret\n"
        ".comm observed,8,8\n"
    )
    assembly, library = tmp_path / "boundary.s", tmp_path / "boundary.so"
    assembly.write_text(out.getvalue())
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    loaded = ctypes.CDLL(str(library))
    compiled = loaded.boundary_join
    compiled.argtypes = [ctypes.c_double, ctypes.c_bool]
    compiled.restype = ctypes.c_double
    for value in (-11.25, 0.0, 3.5):
        assert compiled(value, False) == value + 2.0
        assert compiled(value, True) == value + 5.0
    sibling = loaded.sibling_restores
    sibling.argtypes = [ctypes.c_int64, ctypes.c_uint32, ctypes.c_bool]
    sibling.restype = ctypes.c_int64
    for value in (-19, 0, 123):
        for rounds in (0, 1, 4, 9):
            assert sibling(value, rounds, True) == value + 1
            assert sibling(value, rounds, False) == value - 1
