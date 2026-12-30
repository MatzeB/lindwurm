"""Scalar address, immediate and cost boundaries used by AArch64 LSR."""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

import pytest

from aarch64.strength_reduction import AArch64StrengthReductionPolicy
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType, PointerType, Type
from llvm_transform.lsr_formula import Cost

POLICY = AArch64StrengthReductionPolicy(DataLayout())


@pytest.mark.parametrize("bits", [8, 16, 32, 64])
def test_displacement_and_index(bits: int) -> None:
    access = IntegerType(bits)
    size = bits // 8
    legal = POLICY.legal_addressing_mode
    for offset in (-256, 255, 256, 4095 * size):
        assert legal(access, None, offset, True, 0)
    for offset in (-257, 4096 * size):
        assert not legal(access, None, offset, True, 0)
    if size > 1:
        assert not legal(access, None, 257, True, 0)
    for scale in (1, size):
        assert legal(access, None, 0, True, scale)
        assert not legal(access, None, 4, True, scale)
    for scale in (-1, 3, 2 * size):
        assert not legal(access, None, 0, True, scale)


@pytest.mark.parametrize("access", [None, IntegerType(24), IntegerType(1)])
def test_unsized_offset(access: Type | None) -> None:
    legal = POLICY.legal_addressing_mode
    assert legal(access, None, -256, True, 0)
    assert legal(access, None, 0, True, 1)
    assert not legal(access, None, 256, True, 0)
    assert not legal(access, None, 0, True, 3)


def test_lone_index() -> None:
    ptr = PointerType(0)
    legal = POLICY.legal_addressing_mode
    assert not legal(ptr, None, 0, False, 0)
    assert legal(ptr, None, 256, False, 1)
    assert legal(ptr, None, 0, False, 2)
    assert not legal(ptr, None, 8, False, 2)
    assert not legal(ptr, None, 0, False, 8)
    assert legal(ptr, None, 0, True, 8)
    for scale in (0, 1, 8):
        assert POLICY.scaling_factor_cost(ptr, None, 0, True, scale) == int(scale == 8)


@pytest.mark.parametrize("sign", [-1, 1])
def test_immediates(sign: int) -> None:
    for legal in (POLICY.legal_add_immediate, POLICY.legal_icmp_immediate):
        for value in (0, 4095, 4096, 0xFFF000):
            assert legal(sign * value)
        for value in (0x1001, 0x1000000, 1 << 63):
            assert not legal(sign * value)


def test_costs() -> None:
    assert POLICY.number_of_registers() == 31
    assert not POLICY.can_macro_fuse_compare()
    assert POLICY.truncate_free(64, 32)
    assert not POLICY.truncate_free(32, 32)
    assert POLICY.immediate_setup_cost(0, 64) == 1
    assert POLICY.cost_less(Cost(insns=2), Cost(num_regs=1))
    assert POLICY.cost_less(Cost(num_base_adds=2), Cost(insns=1))
    assert POLICY.cost_less(Cost(addrec_cost=2), Cost(num_base_adds=1))


def test_recurrences_before_transfer() -> None:
    source = Path(__file__).parent / "aarch64_run/strength_reduction.ll"
    assembly = subprocess.check_output(
        [
            sys.executable,
            "cg_test.py",
            "--asm=body",
            "--verify-each",
            "--check-regalloc",
            "--reparse-after=all",
            str(source),
        ],
        text=True,
    )
    nodes, rest = assembly.split("column:\n")
    column, repeat = rest.split("repeat:\n")
    assert "\tadd\tx1, x1, #24\n\tcmp\tx1, #2408" in nodes
    assert "\tldr\tw3, [x2, x0, lsl #2]\n\tldr\tw4, [x1, x0, lsl #2]" in column
    assert "\tstr\tw1, [x2, #4]\n\tsub\tw0, w0, #1\n\tcbnz\tw0," in repeat


def test_narrow_pointer_loop_refused(tmp_path: Path) -> None:
    source = tmp_path / "narrow.ll"
    source.write_text(
        """target triple = "aarch64-unknown-linux-gnu"
define void @walk(ptr addrspace(270) %base) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %p = getelementptr i64, ptr addrspace(270) %base, i64 %i
  store i64 0, ptr addrspace(270) %p
  %next = add nuw nsw i64 %i, 1
  %end = icmp eq i64 %next, 100
  br i1 %end, label %exit, label %loop
exit:
  ret void
}
"""
    )
    result = subprocess.run(
        [sys.executable, "cg_test.py", str(source)], capture_output=True, text=True
    )
    assert result.returncode == 1
    assert "@walk: unsupported AArch64 block argument type ptr addrspace(270)" in (
        result.stderr
    )
