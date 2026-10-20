from __future__ import annotations

from scripts import asm_summary, bolt_profile


def listing(*functions: tuple[str, int, int, int]) -> str:
    """BOLT's -print-cfg -print-dyno-stats-only headers."""
    text = []
    for name, address, size, simple in functions:
        text += [
            f'Binary Function "{name}" after building cfg {{',
            "  Number      : 1",
            "  State       : CFG constructed",
            f"  Address     : {address:#x}",
            f"  Size        : {size:#x}",
            "  Section     : .text",
            f"  IsSimple    : {simple}",
            "}",
            ".LBB00 (1 instructions, align : 1)",
            "    00000000: \tretq",
        ]
    return "\n".join(["BOLT-INFO: Target architecture: x86_64", *text]) + "\n"


def rows(*instructions: tuple[str, int, str]) -> list[asm_summary.Instruction]:
    return [
        asm_summary.Instruction(
            function, address, 1, *asm_summary.split_instruction(text)
        )
        for function, address, text in instructions
    ]


# f: entered twice from main and once from outside; a loop whose `jne` is
# taken 10 times and falls through on a recorded edge, and a block that `jl`
# ends together with a jump. g has an indirect jump BOLT cannot follow.
PROGRAM = rows(
    ("f", 0x10, "xorl %eax, %eax"),
    ("f", 0x12, "incl %eax"),
    ("f", 0x14, "cmpl $5, %eax"),
    ("f", 0x17, "jne 12"),
    ("f", 0x19, "jl 30"),
    ("f", 0x1B, "jmp 30"),
    ("f", 0x1D, "nop"),
    ("f", 0x1E, "nop"),
    ("f", 0x30, "retq"),
    ("main", 0x40, "callq 10"),
    ("main", 0x45, "callq 10"),
    ("main", 0x4A, "callq 60"),
    ("main", 0x4F, "retq"),
    ("g", 0x60, "jmpq *%rax"),
)
FDATA = """\
0 [unknown] 0 1 f 0 0 1
0 [unknown] 0 1 main 0 0 1
1 main 0 1 f 0 0 1
1 main 5 1 f 0 0 1
1 main a 1 g 0 0 1
1 main a 1 puts@PLT 0 0 1
1 f 7 1 f 2 0 10
1 f 7 1 f 9 0 3
1 f 9 1 f 20 0 1
1 f b 1 f 20 0 2
"""


def test_counts_from_edges_and_fallthroughs() -> None:
    profile = bolt_profile.read_profile(
        listing(("f", 0x10, 0x21, 1), ("main", 0x40, 0x10, 1), ("g", 0x60, 2, 0)),
        FDATA,
        PROGRAM,
    )
    assert profile.counts == {
        0x10: 3,
        0x12: 13,
        0x14: 13,
        0x17: 13,
        0x19: 3,
        0x1B: 2,  # The jl's fallthrough, in the same BOLT block.
        0x1D: 0,
        0x1E: 0,
        0x30: 3,
        0x40: 1,
        0x45: 1,
        0x4A: 1,
        0x4F: 1,
    }
    assert profile.branches == {0x17: (10, 3), 0x19: (1, 2)}
    assert profile.uncovered == {"g": 1}


def test_aliases_and_functions_outside_text() -> None:
    text = listing(("f/1", 0x10, 0x21, 1)).replace('"f/1"', '"f/1(*2)"')
    text += (
        'Binary Function "_init" after building cfg {\n'
        "  State       : CFG constructed\n  Address     : 0x0\n"
        "  Size        : 0x8\n  Section     : .init\n  IsSimple    : 1\n}\n"
    )
    functions = bolt_profile.read_functions(text)
    assert [(f.name, f.section, f.covered) for f in functions] == [
        ("f/1", ".text", True),
        ("_init", ".init", True),
    ]
    profile = bolt_profile.read_profile(
        text, "1 f/1 7 1 f/1 2 0 4\n", rows(("_init", 0, "retq"), ("f", 0x12, "nop"))
    )
    assert profile.counts == {0x12: 4}
