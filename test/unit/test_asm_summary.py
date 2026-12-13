from __future__ import annotations

from dataclasses import replace

import pytest

from scripts import asm_summary as summary


def instruction(text: str, count: int = 1) -> summary.Instruction:
    return summary.Instruction("f", 0, count, *summary.split_instruction(text))


@pytest.mark.parametrize(
    ("text", "category"),
    [
        ("movq 8(%rsp), %rax", "rsp_load"),
        ("movq %rax, 8(%rsp)", "rsp_store"),
        ("movl $0, (%rbp)", "rbp_store"),
        ("movq -8(%rbp,%rcx,8), %rax", "rbp_load"),
        ("movq (,%rbp,8), %rax", "other_load"),
        ("movq %fs:40, %rax", "other_load"),
        ("movaps %xmm0, (%rsp)", "rsp_store"),
        ("vmovdqu (%rbp), %ymm0", "rbp_load"),
        ("vpmaskmovd %ymm6, %ymm5, (%r11)", "other_store"),
        ("vpmaskmovd (%r11), %ymm5, %ymm6", "other_load"),
        ("vmaskmovps %ymm0, %ymm1, (%rsp)", "rsp_store"),
        ("addq (%rsp), %rax", "rsp_load"),
        ("addq %rax, (%rsp)", "rsp_rmw"),
        ("lock adcq $1, (%rsp)", "rsp_rmw"),
        ("shldq $2, %rax, (%rbp)", "rbp_rmw"),
        ("xchgq (%rsp), %rax", "rsp_rmw"),
        ("xchgq %rax, (%rsp)", "rsp_rmw"),
        ("lock cmpxchgq %rax, (%rbp)", "rbp_rmw"),
        ("cmpxchg16b (%rsp)", "rsp_rmw"),
        ("xaddl %eax, (%rax)", "other_rmw"),
        ("cmpq $1, (%rsp)", "rsp_load"),
        ("testb $3, 4(%rbp)", "rbp_load"),
        ("btq %rcx, (%rsp)", "rsp_load"),
        ("btsq %rcx, (%rsp)", "rsp_rmw"),
        ("btrq $1, (%rsp)", "rsp_rmw"),
        ("btcq $1, (%rsp)", "rsp_rmw"),
        ("ucomisd (%rsp), %xmm0", "rsp_load"),
        ("vcomiss (%rbp), %xmm0", "rbp_load"),
        ("ptest (%rsp), %xmm0", "rsp_load"),
        ("vptest (%rsp), %ymm0", "rsp_load"),
        ("vcmpeqps (%rsp), %ymm0, %ymm1", "rsp_load"),
        ("vpcmpd $4, (%rbp), %zmm0, %k0", "rbp_load"),
        ("imulq (%rsp)", "rsp_load"),
        ("sete (%rsp)", "rsp_store"),
        ("cmovneq (%rsp), %rax", "rsp_load"),
        ("mystery (%rsp)", "rsp_unknown"),
        ("movabsq %rax, %rbx", "moves"),
        ("movsd %xmm0, %xmm1", "moves"),
        ("movss %xmm0, %xmm1", "moves"),
        ("vmovdqa64 %zmm0, %zmm1", "moves"),
        ("movd %eax, %xmm0", "moves"),
        ("movq %xmm0, %rax", "moves"),
        ("movslq %eax, %rax", "extensions"),
        ("movzbl %al, %eax", "extensions"),
        ("movswq %ax, %rax", "extensions"),
        ("xchgq %rax, %rbx", "xchg"),
        ("xorq %rax, %rax", "zeroing"),
        ("vpxor %xmm1, %xmm1, %xmm0", "zeroing"),
        ("cmovleq %rax, %rbx", "cmov"),
        ("setne %al", "setcc"),
        ("pushq %rbp", "push"),
        ("popq %rbp", "pop"),
        ("jmp .L0", "jumps_direct"),
        ("notrack jmp *%rax", "jumps_indirect"),
        ("jmp *(%rsp)", "rsp_load"),
        ("jne .L0", "conditional"),
        ("jrcxz .L0", "conditional"),
        ("callq f", "calls_direct"),
        ("callq *%rax", "calls_indirect"),
        ("retq", "returns"),
        ("leaq 8(%rsp), %rax", "lea"),
        ("vzeroupper", "vector"),
    ],
)
def test_instruction_classes(text: str, category: str) -> None:
    counts = summary.classify(instruction(text, 7))
    assert counts[category] == 7
    assert counts["instructions"] == 7
    memory = [key for key in counts if key.startswith(("rsp_", "rbp_", "other_"))]
    if category.startswith(("rsp_", "rbp_", "other_")):
        assert memory == [category]
    else:
        assert memory == []


@pytest.mark.parametrize(
    "mnemonic",
    [
        "sub",
        "and",
        "or",
        "xor",
        "inc",
        "dec",
        "neg",
        "not",
        "sbb",
        "shl",
        "shr",
        "sar",
        "rol",
    ],
)
def test_memory_alu_destinations(mnemonic: str) -> None:
    assert summary.classify(instruction(f"{mnemonic}q (%rsp)"))["rsp_rmw"] == 1


@pytest.mark.parametrize(
    "text",
    [
        "lea (%rsp), %rax",
        "nopw (%rbp)",
        "prefetcht0 (%rsp)",
        "xor %eax, %ebx",
        "mov $0, %eax",
        "vpxord %zmm0, %zmm0, %zmm1{%k1}",
    ],
)
def test_not_memory_or_zeroing(text: str) -> None:
    counts = summary.classify(instruction(text))
    assert not any(counts[key] for key in counts if key.startswith(("rsp_", "rbp_")))
    assert counts["zeroing"] == 0


def test_string_instructions_and_implicit_stack() -> None:
    assert summary.classify(instruction("rep movsb"))["other_load"] == 1
    assert summary.classify(instruction("rep movsb"))["other_store"] == 1
    assert summary.classify(instruction("rep movsb %ds:(%rsi),%es:(%rdi)")) == (
        summary.classify(instruction("rep movsb"))
    )
    assert summary.classify(instruction("pushq (%rbp)"))["rbp_load"] == 1
    assert summary.classify(instruction("popq (%rbp)"))["rbp_store"] == 1


def test_static_equals_unit_weight_dynamic_and_frame_heuristic() -> None:
    text = """.type f,@function
f: # @f
    pushq %rbp
    movq %rsp, %rbp
    cmpq $0, 8(%rsp)
    jne .L0
.L0:
    movq -8(%rbp), %rax
    retq
.size f, .-f
"""
    static = summary.assembly_rows(text)
    dump = "00001000 <f>:\n" + "\n".join(
        f"{4096 + i:x}:\t{row.mnemonic} {row.operands}" for i, row in enumerate(static)
    )
    dynamic = summary.objdump_rows(dump)
    assert summary.summary_rows(summary.summarize(static)) == (
        summary.summary_rows(summary.summarize(dynamic))
    )
    assert summary.summarize(static)["f"].fp_function


def test_frame_pointer_requires_stack_pointer_setup() -> None:
    for text in ("movq %rsp, %rbp", "mov %esp,%ebp", "leaq 0x20(%rsp), %rbp"):
        assert summary.summarize([instruction(text, count=0)])["f"].fp_function
    for text in (
        "movq (%rbp), %rax",
        "movzbl (%rbp,%rdi), %eax",
        "lea (%rbp), %rax",
        "movq (%rsp), %rax",
        "movq 8(%rsp), %rbp",
        "lea (%rsp,%rdi), %rbp",
        "movq %rbp, %rsp",
    ):
        assert not summary.summarize([instruction(text)])["f"].fp_function


def test_branch_coverage_and_json_totals() -> None:
    row = replace(instruction("jne .L0", 10), taken=7, fallthrough=3)
    counts = summary.classify(row)
    assert (
        counts["conditional_taken"],
        counts["conditional_fallthrough"],
        counts["conditional_unrecorded"],
    ) == (7, 3, 0)
    old = summary.classify(instruction("jne .L0", 10))
    assert old["conditional_unrecorded"] == 10
    functions = summary.summarize([row, instruction("movq (%rsp), %rax", 10)])
    rows = summary.summary_rows(functions)
    assert rows[0]["instructions"] == 20
    assert rows[1]["rsp_load"] == 10
    assert len(summary.table(functions, 0)) == 2


def test_llvm_semicolon_repeat_prefix() -> None:
    assert summary.classify(instruction("rep;movsq (%rsi), %es:(%rdi)")) == (
        summary.classify(instruction("rep movsq"))
    )


@pytest.mark.parametrize(
    ("value", "signed", "exact", "expected"),
    [
        (80_744_928_305, False, True, "80,744,928,305"),
        (-2_587_512_030, True, True, "-2,587,512,030"),
        (191_500_000, True, True, "+191,500,000"),
        (191_500_000, True, False, "+191.5M"),
        (0, True, True, "+0"),
    ],
)
def test_count_format(value: int, signed: bool, exact: bool, expected: str) -> None:
    assert summary.format_count(value, signed=signed, exact=exact) == expected


@pytest.mark.parametrize(
    ("delta", "baseline", "small", "expected"),
    [
        (44, 1000, False, "+4.4%"),
        (-34, 1000, False, "-3.4%"),
        (0, 1000, True, "+0.0%"),
        (999, 1_000_000, True, "+<0.1%"),
        (-999, 1_000_000, True, "-<0.1%"),
        (1000, 1_000_000, True, "+0.1%"),
        (1, 0, False, "n/a"),
        (0, 0, False, "n/a"),
    ],
)
def test_percentage_format(
    delta: int, baseline: int, small: bool, expected: str
) -> None:
    assert summary.percentage(delta, baseline, small=small) == expected


def test_wide_table_exact_mode_preserves_numeric_rows() -> None:
    functions = summary.summarize([instruction("movq (%rsp), %rax", 80_744_928_305)])
    before = summary.summary_rows(functions)
    assert "80.7G" in "\n".join(summary.table(functions))
    assert "80,744,928,305" in "\n".join(summary.table(functions, exact=True))
    assert summary.summary_rows(functions) == before
    assert before[0]["instructions"] == 80_744_928_305


# objdump --insn-width=15 of bench_code_bytes.ll's @spin, padding included,
# and of the start of the function after it.
SPIN = """
Disassembly of section .text:

0000000000000000 <spin>:
   0:\t89 f9                                        \tmov    %edi,%ecx
   2:\t31 c0                                        \txor    %eax,%eax
   4:\t66 2e 0f 1f 84 00 00 00 00 00                \tcs nopw 0x0(%rax,%rax,1)
   e:\t66 90                                        \txchg   %ax,%ax
  10:\t01 c8                                        \tadd    %ecx,%eax
  12:\tff c9                                        \tdec    %ecx
  14:\t75 fa                                        \tjne    10 <spin+0x10>
  16:\tc3                                           \tret
  17:\t66 0f 1f 84 00 00 00 00 00                   \tnopw   0x0(%rax,%rax,1)

0000000000000020 <main>:
  20:\t50                                           \tpush   %rax
"""


def test_objdump_sizes_and_padding() -> None:
    rows = summary.objdump_rows(SPIN)
    assert [(row.mnemonic, row.size) for row in rows] == [
        ("mov", 2),
        ("xor", 2),
        ("nopw", 10),
        ("xchg", 2),
        ("add", 2),
        ("dec", 2),
        ("jne", 2),
        ("ret", 1),
        ("nopw", 9),
        ("push", 1),
    ]
    assert rows[2].prefixes == "cs" and rows[6].operands == "10 <spin+0x10>"
    assert [summary.is_padding(row) for row in rows] == [
        *[False] * 2,
        True,
        True,
        *[False] * 4,
        True,
        False,
    ]
    assert not summary.is_padding(instruction("xchgw %ax, %bx"))
    # Without raw bytes there is no size.
    assert summary.objdump_rows("0 <f>:\n   0:\tret\n")[0].size == 0


def test_code_sizes_without_padding() -> None:
    rows = summary.objdump_rows(SPIN)
    sizes = summary.code_sizes(rows)
    assert sizes == {
        "spin": summary.CodeSize(6, 11),
        "main": summary.CodeSize(1, 1),
    }
    # @spin(4): the entry and the padding once, the loop four times; and a
    # function of the executable that is not the program's own.
    counts = [1, 1, 1, 1, 4, 4, 4, 1, 0, 1]
    executed = [
        replace(row, count=count) for row, count in zip(rows, counts, strict=True)
    ]
    executed.append(summary.Instruction("_start", 64, 1, "", "ret", "", size=1))
    summary.count_executed(sizes, executed)
    assert sizes["spin"] == summary.CodeSize(6, 11, 15, 29)
    assert sizes["main"] == summary.CodeSize(1, 1, 1, 1)
    total = summary.CodeSize()
    for size in sizes.values():
        total.add(size)
    assert total == summary.CodeSize(7, 12, 16, 30)
    stats = summary.summarize(executed)["spin"]
    assert stats.counts["padding"] == 2
    assert stats.counts["bytes"] == 29
    assert stats.counts["xchg"] == 0
    assert stats.insts == 17
    assert stats.counts["padding_bytes"] == 12


def test_code_sizes_with_padding() -> None:
    rows = summary.objdump_rows(SPIN)
    sizes = summary.code_sizes(rows, padding=True)
    # The padding in front of the loop and that after the return.
    assert sizes["spin"] == summary.CodeSize(9, 32)
    counts = [1, 1, 1, 1, 4, 4, 4, 1, 0, 1]
    executed = [
        replace(row, count=count) for row, count in zip(rows, counts, strict=True)
    ]
    summary.count_executed(sizes, executed, padding=True)
    assert sizes["spin"] == summary.CodeSize(9, 32, 17, 41)
