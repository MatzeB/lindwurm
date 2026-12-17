from __future__ import annotations

import ctypes
import math
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path
from typing import cast

import pytest

from asm2mir import parse_assembly
from asm2mir.generate import att_template
from asm2mir.matcher import match_instruction
from asm2mir.operands import CONDITIONS, AssemblyError, address
from ir.ir import Operand, Value, value_block
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterResult,
    RegisterClassOperand,
    RegisterClassResult,
    operand_constraints,
)
from mir.mistate import type_state
from mir.registers import Register
from mir_print.print import print_function
from scheduler.block_layout import layout_blocks
from test.mir.fixtures import parse_mir_fragment
from x86.emit import x86_emit_function
from x86.gen.instructions import (
    I_JCC_1,
    I_RET64,
    I_MOV32rr,
    JCC_1Properties,
    MOV32rmProperties,
)
from x86.gen.registers import R_RAX, R_RDI, R_RDX, R_RSI, X86SubReg
from x86.operands import (
    CCODE,
    ConditionProperties,
    ConstantAddress,
    ImmediateSource2Properties,
    ImmediateSourceProperties,
    RelocationType,
)
from x86.print import print_context

TEST_DIR = Path(__file__).parent


def _parse(body: str, *, void: bool = False) -> MIFunction:
    return parse_assembly(
        StringIO("example:\n" + body), return_registers=() if void else (R_RAX,)
    )[0]


def _result_register(value: Value) -> Register:
    assert isinstance(value.type, (FixedRegisterResult, RegisterClassResult))
    return value.type.register


@pytest.mark.parametrize(
    ("text", "opcode"),
    [
        ("movl %edi, %eax", "MOV32rr"),
        ("movl $0xffffffff, %eax", "MOV32ri"),
        ("movq $-2147483648, %rax", "MOV64ri32"),
        ("movabsq $0x100000000, %rax", "MOV64ri"),
        ("addl $3, %eax", "ADD32ri"),
        ("subl %edi, %eax", "SUB32rr"),
        ("cltd", "CDQ"),
        ("idivl %esi", "IDIV32r"),
        ("leaq -8(%rdi, %rsi, 4), %rax", "LEA64r"),
        ("leal 42(%rdi), %eax", "LEA64_32r"),
        ("cmovsl %edi, %eax", "CMOV32rr"),
        ("cmovneq (%rdi), %rax", "CMOV64rm"),
        ("movl 4(%rdi), %eax", "MOV32rm"),
        ("movl %eax, 4(%rdi)", "MOV32mr"),
        ("jmp .Lloop", "JMP_1"),
        ("ret", "RET64"),
    ],
)
def test_instruction_matching(text: str, opcode: str) -> None:
    assert match_instruction(text).opcode.name == opcode


@pytest.mark.parametrize(
    ("text", "opcode"),
    [
        ("addb $tiny, %al", "ADD8ri"),
        ("addw $small, %ax", "ADD16ri"),
        ("addl $object, %eax", "ADD32ri"),
        ("addq $object+8, %rax", "ADD64ri32"),
        ("imulq $object, %rdi, %rax", "IMUL64rri32"),
        ("shll $tiny, %eax", "SHL32ri"),
        ("shufps $tiny, %xmm1, %xmm0", "SHUFPSrri"),
        ("cmpb $tiny, 4(%rdi)", "CMP8mi"),
        ("movw $small, (%rdi)", "MOV16mi"),
    ],
)
def test_symbol_as_immediate_of_any_size(text: str, opcode: str) -> None:
    instruction = match_instruction(text)
    assert instruction.opcode.name == opcode
    assert any(
        isinstance(value, ConstantAddress) and value.symbol_or_stackaddress
        for value in instruction.bindings.values()
    )


def test_octal_immediate() -> None:
    assert match_instruction("movl $010, %eax").bindings["src"] == 8
    with pytest.raises(AssemblyError, match="expected integer"):
        match_instruction("movl $08, %eax")


def test_asm_dialects_and_conditions() -> None:
    assert att_template("j${cond}\t$dst") == "j${cond}\t$dst"
    assert att_template("mov{l}\t{$src, $dst|$dst, $src}") == "movl\t$src, $dst"
    for mnemonic in ("je", "jz"):
        instruction = match_instruction(mnemonic + " .Lexit")
        assert instruction.opcode is I_JCC_1
        assert instruction.bindings["cond"] is CCODE.EQUAL


@pytest.mark.parametrize("suffix", CONDITIONS)
def test_condition_emission(suffix: str) -> None:
    # Two different targets: a branch whose edges meet at once is a jump.
    function = _parse(
        f"testl %edi, %edi\nj{suffix} .Lexit\nmovl $1, %eax\n.Lexit:\nretq"
    )
    out = StringIO()
    layout_blocks(function)
    x86_emit_function(out, function.name, function)
    reparsed = parse_assembly(StringIO(out.getvalue()))[0]
    assert (
        reparsed.entry().terminator().props(JCC_1Properties).cond is CONDITIONS[suffix]
    )


def test_euclid_phi_and_implicit_operands() -> None:
    with (TEST_DIR / "asm2mir.euclid.s").open(encoding="utf-8") as stream:
        function = parse_assembly(stream)[0]
    entry, loop, returning, exit_block = function.blocks
    assert entry.operations[0].name is I_MOV32rr
    assert [_result_register(arg) for arg in loop.arguments[1:]] == [R_RAX, R_RSI]
    cdq, division = loop.operations[:2]
    assert division.operands[1].value is cdq.results[0]
    assert division.operands[2].value is cdq.results[1]
    assert division.operands[3].value is loop.arguments[2]
    assert _result_register(division.results[2]) is R_RDX
    backedge = loop.outs[0]
    assert backedge.dest is loop
    assert backedge.operands[1].value is loop.operations[2].results[0]
    assert backedge.operands[2].value is loop.operations[3].results[0]
    assert returning.terminator().name is I_RET64
    assert returning.outs[0].dest is exit_block
    assert not exit_block.operations
    assert _result_register(exit_block.arguments[1]) is R_RAX


def test_two_address_and_register_aliases() -> None:
    function = _parse("movl %edi, %eax\naddl $3, %eax\nmovq %rax, %rdx\nretq")
    move, add, wide, _ = function.entry().operations
    assert add.operands[0].value is move.results[0]
    assert wide.operands[0].value is add.results[0]
    constraint = operand_constraints(add)[0]
    assert isinstance(constraint, RegisterClassOperand)
    assert constraint.subregister_index is X86SubReg.sub_32bit
    assert _result_register(wide.results[0]) is R_RDX


def test_cross_block_read_precedes_local_overwrite() -> None:
    function = parse_assembly(
        StringIO(
            "example:\nmovl $7, %eax\njmp .Lnext\n"
            ".Lnext:\nmovl %eax, %edx\nmovl $9, %eax\nretq"
        ),
        return_registers=(R_RDX, R_RAX, R_RDX),
    )[0]
    entry, following, exit_block = function.blocks
    read, overwrite, _ = following.operations
    assert read.operands[0].value is entry.operations[0].results[0]
    assert len(following.arguments) == 1  # Only the explicit state boundary.
    # ABI outputs remain arguments even with a single predecessor. Duplicate
    # requested outputs are normalized, preserving the requested order.
    assert [_result_register(arg) for arg in exit_block.arguments[1:3]] == [
        R_RDX,
        R_RAX,
    ]
    edge = following.outs[0]
    assert edge.operands[1].value is read.results[0]
    assert edge.operands[2].value is overwrite.results[0]


def test_parallel_edges_preserve_state_and_simplify_register_arguments() -> None:
    function = _parse("testl %edi, %edi\nje .Ljoin\n.Ljoin:\nmovl %esi, %eax\nretq")
    entry, join, exit_block = function.blocks
    assert len(entry.outs) == 2
    assert all(edge.dest is join for edge in entry.outs)
    assert len(join.arguments) == 1
    for block in function.blocks:
        assert block.arguments[0].type is type_state
    for edge in entry.outs:
        assert len(edge.operands) == 1
        assert edge.operands[0].value is entry.arguments[0]
    incoming = next(
        arg for arg in entry.arguments[1:] if _result_register(arg) is R_RSI
    )
    assert join.operations[0].operands[0].value is incoming
    assert join.outs[0].operands[0].value is join.arguments[0]
    assert _result_register(exit_block.arguments[1]) is R_RAX


def test_backedge_to_function_label_keeps_loop_carried_register() -> None:
    function = _parse("subl $1, %edi\njne example\nmovl %edi, %eax\nretq")
    entry, loop, returning, _ = function.blocks
    assert len(entry.operations) == 1  # Synthetic ABI entry with a jump.
    incoming = next(
        arg for arg in entry.arguments[1:] if _result_register(arg) is R_RDI
    )
    carried = next(arg for arg in loop.arguments[1:] if _result_register(arg) is R_RDI)
    update = loop.operations[0]
    assert update.operands[0].value is carried
    assert entry.outs[0].operands[carried.number].value is incoming
    backedge = next(edge for edge in loop.outs if edge.dest is loop)
    assert backedge.operands[carried.number].value is update.results[0]
    assert returning.operations[0].operands[0].value is update.results[0]


@pytest.mark.parametrize("source", ["%edi", "(%rdi)"])
def test_conditional_move_dependencies(source: str) -> None:
    function = _parse(f"movl $42, %eax\ntestl %esi, %esi\ncmovsl {source}, %eax\nretq")
    move, test, cmov, _ = function.entry().operations
    assert cast(ConditionProperties, cmov.properties).cond is CCODE.SIGN
    assert any(operand.value is test.results[0] for operand in cmov.operands)
    result = cmov.results[-1]
    assert isinstance(result.type, RegisterClassResult)
    tied_to = result.type.tied_to
    assert tied_to is not None
    assert cmov.operands[tied_to].value is move.results[0]
    if source.startswith("("):
        assert cmov.operands[0].value is function.entry().arguments[0]


def _immediate(function: MIFunction) -> int | ConstantAddress:
    """The immediate of the first operation of `function`."""
    properties = function.entry().operations[0].properties
    if hasattr(properties, "src2"):
        return cast(ImmediateSource2Properties, properties).src2
    return cast(ImmediateSourceProperties, properties).src


@pytest.mark.parametrize(
    "instruction",
    [
        "movl $object+8, %eax",
        "movq $object-8, %rax",
        "movabsq $object+16, %rax",
        "addl $object, %eax",
        "addq $object+4, %rax",
        "imull $object, %edi, %eax",
        "andl $object-1, %eax",
        "shll $object, %eax",
    ],
)
def test_symbolic_immediate_roundtrip(instruction: str) -> None:
    function = _parse(instruction + "\nretq")
    value = _immediate(function)
    assert isinstance(value, ConstantAddress)
    assert value.symbol_or_stackaddress == "object"
    out = StringIO()
    print_function(print_context(out), function)
    reparsed = parse_mir_fragment(StringIO(out.getvalue()))[0]
    assembly = StringIO()
    layout_blocks(reparsed)
    x86_emit_function(
        assembly, function.name, reparsed, symbol_names={"object": "renamed"}
    )
    assert "$renamed" in assembly.getvalue()
    imported = parse_assembly(StringIO(assembly.getvalue()))[0]
    immediate = _immediate(imported)
    assert isinstance(immediate, ConstantAddress)
    assert immediate.symbol_or_stackaddress == "renamed"
    assert immediate.offset == value.offset


def test_data_sections_do_not_create_functions() -> None:
    functions = parse_assembly(
        StringIO("""
        .data
    untyped_data:
        .long 42
        .text
        .type typed_data,@object
    typed_data:
        .long 43
        .section .text.first,"ax",@progbits
        .type first,@function
    first:
        movl $typed_data, %eax
        retq
        .size first, .-first
        .section .rodata,"a",@progbits
    message:
        .asciz "hello"
        .section custom_code,"ax",@progbits
        .type second,@function
    second:
        movl $untyped_data, %eax
        retq
    """)
    )
    assert [function.name for function in functions] == ["first", "second"]


def test_memory_state_and_address_operands() -> None:
    function = _parse(
        "movl 4(%rdi,%rsi,4), %eax\naddl $1, %eax\nmovl %eax, 8(%rdi)\nretq"
    )
    load, add, store, returning = function.entry().operations
    assert load.operands[0].value is function.entry().arguments[0]
    assert store.operands[0].value is load.results[0]
    assert store.operands[1].value is add.results[0]
    assert returning.block.outs[0].operands[0].value is store.results[0]
    memory = load.props(MOV32rmProperties).src
    assert memory.scale == 2
    assert memory.base == 1
    assert memory.index == 2
    assert memory.address is not None and memory.address.offset == 4
    symbolic = address("object@GOTPCREL+8(%rip)")
    assert symbolic.constant.relocation is RelocationType.GOTPCREL
    assert symbolic.constant.symbol_or_stackaddress == "object"
    assert symbolic.constant.offset == 8
    assert symbolic.base is None


@pytest.mark.parametrize(
    "body",
    [
        "movl %edi, %eax\njmp .Lnext\n.Lnext:\nretq",
        "movl %edi, %eax\n.Lalias:\n.Lnext:\naddl $1, %eax\nretq",
        "testl %edi, %edi\nje .Lzero\nmovl $1, %eax\nretq\n"
        ".Lzero:\nmovl $0, %eax\nretq",
        "subl $1, %edi\njne example\nmovl %edi, %eax\nretq",
        "testl %edi, %edi\nje .Ljoin\njmp .Ljoin\n.Ljoin:\nmovl %edi, %eax\nretq",
        "pushq %rbx\nmovl %edi, %ebx\nmovl %ebx, %eax\npopq %rbx\nretq",
    ],
)
def test_cfg_and_mir_roundtrip(body: str) -> None:
    function = _parse(body)
    out = StringIO()
    print_function(print_context(out), function)
    parsed = parse_mir_fragment(StringIO(out.getvalue()))
    again = StringIO()
    print_function(print_context(again), parsed[0])
    assert again.getvalue() == out.getvalue()
    # Every cross-block use must be dominated by its definition, including the
    # edge operands introduced and rewritten during trivial-phi elimination.
    blocks = function.blocks
    dominators = {block: set(blocks) for block in blocks}
    dominators[function.entry()] = {function.entry()}
    changed = True
    while changed:
        changed = False
        for block in blocks[1:]:
            predecessors = [edge.source for edge in block.ins]
            new = {block} | set.intersection(*(dominators[p] for p in predecessors))
            if new != dominators[block]:
                dominators[block] = new
                changed = True
    for block in blocks:
        operands: list[Operand] = [
            operand for operation in block for operand in operation.operands
        ]
        operands.extend(operand for edge in block.outs for operand in edge.operands)
        for operand in operands:
            value = operand.value
            assert isinstance(value, Value)
            defining_block = value_block(value)
            assert defining_block in dominators[block]


def test_void_and_multiple_functions() -> None:
    functions = parse_assembly(
        StringIO("first:\nretq\n.size first, .-first\nsecond:\nretq"),
        return_registers=(),
    )
    assert [function.name for function in functions] == ["first", "second"]
    for function in functions:
        assert all(
            not isinstance(argument.type, FixedRegisterResult)
            or argument.type.register is not R_RAX
            for argument in function.entry().arguments
        )


@pytest.mark.parametrize(
    ("body", "error"),
    [
        ("movl %rax, %eax\nretq", "no supported instruction"),
        ("movq $2147483648, %rax\nretq", "immediate does not fit"),
        ("movb $1, %al\nretq", "partial register write"),
        ("movl (%rdi,%rsi,3), %eax\nretq", "address scale"),
        ("movl (%rdi,%rsp), %eax\nretq", "invalid address index"),
        ("movl object(%rip,%rsi), %eax\nretq", "cannot have an index"),
        ("movl 8(%rip), %eax\nretq", "requires a symbol"),
        ("leal (%edi), %eax\nretq", "64-bit GPR"),
        ("movl $object@PLT, %eax\nretq", "unsupported symbolic immediate"),
        ("movl $object-other, %eax\nretq", "unsupported symbolic immediate"),
        ("movl $object(%rip), %eax\nretq", "unsupported symbolic immediate"),
        ("movl $1, %eax\n.data\n.long 0", "unsupported directive"),
        ("jmp missing", "unknown branch target"),
        (".Lsame:\n.Lsame:\nretq", "duplicate label"),
        ("movl %edi, %eax", "falls through"),
        (".byte 0xc3", "unsupported directive"),
        (".intel_syntax noprefix\nret", "unsupported directive"),
        ("retq\nmovl %edi, %eax\nretq", "unreachable instructions"),
        ("jmp *%rax", "no supported instruction"),
    ],
)
def test_reject_unsupported(body: str, error: str) -> None:
    with pytest.raises(AssemblyError, match=error):
        _parse(body)


def test_llc_euclid_executes_after_mir_import(tmp_path: Path) -> None:
    llc = shutil.which("llc")
    cc = shutil.which("cc")
    if llc is None or cc is None or platform.machine() != "x86_64":
        pytest.skip("requires llc, cc, and an x86-64 host")
    assembly = subprocess.run(
        [llc, "-o", "-", str(TEST_DIR.parent / "inputs/euclid.ll")],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    function = parse_assembly(StringIO(assembly))[0]
    output = tmp_path / "gcd.s"
    with output.open("w", encoding="utf-8") as stream:
        layout_blocks(function)
        x86_emit_function(stream, function.name, function)
        stream.write('.section .note.GNU-stack,"",@progbits\n')
    library = tmp_path / "gcd.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(output), "-o", str(library)], check=True
    )
    gcd = ctypes.CDLL(str(library)).gcd
    gcd.argtypes = [ctypes.c_int32, ctypes.c_int32]
    gcd.restype = ctypes.c_int32
    for a in (0, 1, 6, 48, 1071, 2147483647):
        for b in (0, 1, 9, 18, 462, 100000):
            assert gcd(a, b) == math.gcd(a, b)
