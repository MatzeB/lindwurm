from __future__ import annotations

from io import StringIO
from typing import cast

import pytest

from asm2mir import parse_assembly
from asm2mir.matcher import match_instruction
from asm2mir.operands import AssemblyError
from ir.ir import OpOperand
from mir.mioperation import ClobberProperties, FixedRegisterResult
from mir.verify import MIVerifyContext, check_function
from mir.verify_registers import assigned_register
from mir_print.print import print_function
from scheduler.block_layout import layout_blocks
from test.mir.fixtures import parse_mir_fragment
from x86.calling_convention import GR_CALLEE_SAVED, GR_PARAMETER_REGS
from x86.cost import X86CostModel
from x86.emit import x86_emit_function
from x86.gen.instructions import I_JMP_1, I_CALL64pcrel32, I_TAILJMPd64
from x86.gen.registers import R_EFLAGS, R_RAX, R_RBX, R_RSP
from x86.operands import ConstantAddress, RelocationType
from x86.print import print_context


@pytest.mark.parametrize("mnemonic", ["call", "callq"])
@pytest.mark.parametrize("suffix", ["", "@PLT"])
def test_direct_call_target(mnemonic: str, suffix: str) -> None:
    instruction = match_instruction(f"{mnemonic} callee{suffix}")
    assert instruction.opcode is I_CALL64pcrel32
    target = instruction.bindings["dst"]
    assert isinstance(target, ConstantAddress)
    assert target.symbol_or_stackaddress == "callee"
    assert target.relocation is (
        RelocationType.PLT if suffix else RelocationType.RIPREL
    )


def test_calls_define_clobbered_registers_and_thread_memory() -> None:
    function = parse_assembly(
        StringIO(
            "example:\nmovl $7, %edi\ncall callee\ncall callee@PLT\n"
            "movq %rdi, %rax\nretq\n"
        )
    )[0]
    move, first, second, use, _ = function.entry().operations
    outputs = {
        result.type.register: result
        for result in first.results
        if isinstance(result.type, FixedRegisterResult)
    }
    assert R_EFLAGS in outputs
    assert R_RBX not in outputs
    assert R_RSP not in outputs
    assert all(
        cast(ClobberProperties, first.properties).clobbers & reg.register_units
        for reg in outputs
    )
    assert first.operands[0].value is function.entry().arguments[0]
    assert second.operands[0].value is first.results[0]
    inputs = {
        assigned_register(op.value): op.value
        for op in second.operands
        if isinstance(op, OpOperand)
    }
    for register in (*GR_PARAMETER_REGS, R_RAX):
        assert inputs[register] is outputs[register]
    assert any(use.operands[0].value is result for result in second.results)
    assert X86CostModel()(first) == 3

    # A stale pre-call argument must be rejected by the ordinary MIR verifier.
    operand = use.operands[0]
    assert isinstance(operand, OpOperand)
    operand.set(move.results[0])
    context = MIVerifyContext()
    check_function(context, function)
    assert context.errors


@pytest.mark.parametrize("target", ["callee@PLT", "callee"])
def test_tail_call_roundtrip(target: str) -> None:
    functions = parse_assembly(
        StringIO(f"example:\njmp {target}\n.type callee,@function\ncallee:\nretq\n")
    )
    function = functions[0]
    tail = function.entry().terminator()
    assert tail.name is I_TAILJMPd64
    assert function.entry().outs[0].dest is function.exit()
    inputs = {
        assigned_register(op.value) for op in tail.operands if isinstance(op, OpOperand)
    }
    assert {*GR_PARAMETER_REGS, R_RAX} <= inputs
    outputs = {assigned_register(op.value) for op in function.entry().outs[0].operands}
    assert {*GR_CALLEE_SAVED, R_RAX} <= outputs
    assert X86CostModel()(tail) == 1
    dump = StringIO()
    print_function(print_context(dump), function)
    parsed = parse_mir_fragment(StringIO(dump.getvalue()))[0]
    again = StringIO()
    print_function(print_context(again), parsed)
    assert again.getvalue() == dump.getvalue()
    assembly = StringIO()
    layout_blocks(parsed)
    x86_emit_function(assembly, parsed.name, parsed)
    assert f"jmp\t{target}" in assembly.getvalue()


def test_jump_to_function_entry_stays_a_cfg_edge() -> None:
    function = parse_assembly(StringIO("example:\njmp example\n"))[0]
    loop = function.blocks[1]
    assert loop.terminator().name is I_JMP_1
    assert loop.outs[0].dest is loop


def test_indirect_call_is_rejected() -> None:
    with pytest.raises(AssemblyError):
        parse_assembly(StringIO("example:\ncallq *%rax\nretq\n"))
