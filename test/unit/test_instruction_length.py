from __future__ import annotations

import pytest

from x86.instruction_length import estimated_length, instruction_length

# Lengths from GNU as listings.
ENCODED = [
    ("movq\t0x18(%rcx,%rsi,8), %r8", 5),
    ("movl\t(%r8), %r9d", 3),
    ("testl\t%r9d, %r9d", 3),
    ("orq\t$1, %r8", 4),
    ("movq\t%r8, (%rdi)", 3),
    ("decq\t%rsi", 3),
    ("addq\t$8, %rdi", 4),
    ("movl\t$55, %edi", 5),
    ("cmpl\t$4294967295, %eax", 3),
    ("callq\t*%rax", 2),
    ("callq\t*320(%rbx)", 6),
    ("movq\t%fs:x@TPOFF, %rax", 9),
    ("movq\tx(%rip), %rax", 7),
    ("movzbl\t(%rsp), %eax", 4),
    ("imull\t$16777619, %ecx, %ecx", 6),
    ("shrxq\t%rax, %rbx, %rcx", 5),
    ("pushq\t%r15", 2),
    ("popq\t%rbx", 1),
    ("retq", 1),
    ("movabsq\t$81985529216486895, %rax", 10),
    ("leaq\t(%rbp), %rax", 4),
    ("lock\tcmpxchgq\t%rcx, (%rdi)", 5),
]


@pytest.mark.parametrize(("line", "length"), ENCODED)
def test_lengths_match_the_assembler(line: str, length: int) -> None:
    assert instruction_length(line, set()) == length


def test_vex_is_estimated_with_three_bytes() -> None:
    # The two-byte form needs the 0F map and no extension bits, which the
    # text does not tell: one byte too many, which costs at most a pad.
    assert instruction_length("vaddsd\t%xmm1, %xmm2, %xmm3", set()) == 5


def test_branches_within_the_text_are_short() -> None:
    text = ".LBB0_1:\n\tdecq\t%rsi\n\tjne\t.LBB0_1\n\tjmp\t.LBB0_9\n"
    assert estimated_length(text) == 3 + 2 + 5
    assert estimated_length("1:\n\tjp\t1f\n\tjne\t1b\n") == 4


def test_alignment_inside_is_unknown() -> None:
    assert estimated_length("\tnop\n\t.p2align\t4\n\tnop\n") is None
