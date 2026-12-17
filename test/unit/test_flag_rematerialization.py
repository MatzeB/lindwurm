"""Flag repair must repeat computations without repeating their memory reads."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path
from typing import cast

import pytest

from ir.ir import INVALID_BLOCK, Block, Operation, OpOperand, Value
from llvm_ir.types import FunctionType, typ_void
from mir.arbitrary import arbitrary_state
from mir.mifunction import SCHEDULED, MIFunction
from mir.mioperation import (
    FixedRegisterResult,
    MIOperationName,
    operand_constraints,
)
from mir.mistate import type_state
from mir.symbol import SymbolName
from mir.verify import MIVerifyContext, check_function
from scheduler.block_layout import layout_blocks
from scheduler.schedule import _clone_before, schedule_function
from test.mir.fixtures import parse_mir_fragment
from x86.calling_convention import decide_calling_conv
from x86.emit import x86_emit_function
from x86.flags import recompute_flags, x86_prepare_flag_rematerialization
from x86.frame import x86_layout_frame
from x86.gen import instructions as ins
from x86.gen.registers import R_EFLAGS, R_RDI, R_RSI, R_XMM0
from x86.instruction_lists import flag_producer_kind
from x86.operands import (
    CCODE,
    AddressProperties,
    ConstantAddress,
    ImmediateSource2Properties,
    MemoryDestinationProperties,
    MemorySourceProperties,
    RelocationType,
    add_address_op,
    add_reg_op,
    add_reg_res,
    add_state_op,
    add_state_res,
)
from x86.placement import clone_properties
from x86.prologue_epilogue import x86_prologue_epilogue
from x86.regalloc import UNSPILLABLE_REGISTERS, x86_allocate_registers


def _new(block: Block, opcode: MIOperationName, **properties: object) -> Operation:
    operation = Operation(opcode, block, opcode.properties_type(**properties))
    block.operations.append(operation)
    return operation


def _base() -> tuple[MIFunction, Block, Value, Value, Value]:
    function = MIFunction(None)
    block = Block(parent=function)
    function.blocks.extend((block, Block(parent=function)))
    state = block.add_argument(type_state)
    pointer = block.add_argument(FixedRegisterResult(R_RDI))
    other = block.add_argument(FixedRegisterResult(R_RSI))
    return function, block, state, pointer, other


def _memory_compare(
    block: Block, state: Value, pointer: Value, other: Value, bits: int, form: str
) -> Operation:
    stem, kind = form.split("_")
    suffix = "32" if bits == 64 and kind == "mi" else ""
    opcode = getattr(ins, f"I_{stem}{bits}{kind}{suffix}")
    assert isinstance(opcode, MIOperationName)
    immediate = -(1 << (min(bits, 32) - 1))
    operation = _new(block, opcode, **({"src2": immediate} if kind == "mi" else {}))
    add_state_op(operation, opcode.OP_state, state)
    if kind != "mi":
        add_reg_op(operation, opcode.OP_src1 if kind == "rm" else opcode.OP_src2, other)
    add_address_op(
        operation,
        opcode.OP_src2 if kind == "rm" else opcode.OP_src1,
        ConstantAddress(13, RelocationType.ABSOLUTE),
        pointer,
        other,
        2,
    )
    add_state_res(operation, opcode.RES_state)
    add_reg_res(operation, opcode.RES_EFLAGS)
    return operation


def _cmov(block: Block, flags: Value, old: Value, new: Value) -> Value:
    move = _new(block, ins.I_CMOV64rr, cond=CCODE.EQUAL)
    add_reg_op(move, ins.I_CMOV64rr.OP_EFLAGS, flags)
    add_reg_op(move, ins.I_CMOV64rr.OP_src1, old)
    add_reg_op(move, ins.I_CMOV64rr.OP_src2, new)
    return add_reg_res(move, ins.I_CMOV64rr.RES_dst)


def _setcc(block: Block, flags: Value) -> Operation:
    operation = _new(block, ins.I_SETCCr, cond=CCODE.EQUAL)
    add_reg_op(operation, ins.I_SETCCr.OP_EFLAGS, flags)
    add_reg_res(operation, ins.I_SETCCr.RES_dst)
    return operation


@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize(
    "condition", [CCODE.EQUAL, CCODE.SIGN, CCODE.BELOW, CCODE.OVERFLOW]
)
def test_borrow_flags_come_from_the_result_or_a_setcc(
    bits: int, condition: CCODE
) -> None:
    _, block, _, word, _ = _base()
    cmp = ins.I_CMP32ri if bits == 32 else ins.I_CMP64ri32
    compare = _new(block, cmp, src2=0)
    add_reg_op(compare, cmp.OP_src1, word)
    carry = add_reg_res(compare, cmp.RES_EFLAGS)
    sbb = ins.I_SBB32ri if bits == 32 else ins.I_SBB64ri32
    subtract = _new(block, sbb, src2=0)
    add_reg_op(subtract, sbb.OP_EFLAGS, carry)
    add_reg_op(subtract, sbb.OP_src1, word)
    result = add_reg_res(subtract, sbb.RES_dst)
    flags = add_reg_res(subtract, sbb.RES_EFLAGS)
    user = _new(block, ins.I_SETCCr, cond=condition)
    add_reg_op(user, ins.I_SETCCr.OP_EFLAGS, flags)
    add_reg_res(user, ins.I_SETCCr.RES_dst)

    recovered = recompute_flags(subtract, user)
    if condition is CCODE.BELOW:
        # A byte gives CF again as it is only once zero-extended.
        assert recovered is None
    elif condition is CCODE.OVERFLOW:
        assert recovered is not None
        assert recovered.name is ins.I_CMP8ri
        assert recovered.operands[0].value is user.results[0]
    else:
        assert recovered is not None
        assert recovered.name is (ins.I_TEST32rr if bits == 32 else ins.I_TEST64rr)
        assert len(recovered.operands) == 2
        assert all(operand.value is result for operand in recovered.operands)


def _verify(function: MIFunction) -> None:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors, "\n".join(ctx.errors)
    # Also check same-block SSA ordering on branches predating that verifier.
    for block in function.blocks:
        positions = {operation: i for i, operation in enumerate(block.operations)}
        for i, operation in enumerate(block.operations):
            for operand in operation.operands:
                value = operand.value
                if isinstance(value.owner, Operation) and value.owner.block is block:
                    assert positions[value.owner] < i


def _schedule(function: MIFunction) -> None:
    schedule_function(
        function,
        UNSPILLABLE_REGISTERS,
        prepare_rematerialization=x86_prepare_flag_rematerialization,
        clone_properties=clone_properties,
    )
    _verify(function)


def test_repeated_symbol_compare_has_its_own_address() -> None:
    function, block, state, pointer, other = _base()
    symbol = ConstantAddress(8, symbol_or_stackaddress=SymbolName("handler"))
    compare = _new(block, ins.I_CMP64ri32, src2=symbol)
    add_reg_op(compare, ins.I_CMP64ri32.OP_src1, pointer)
    flags = add_reg_res(compare, ins.I_CMP64ri32.RES_EFLAGS)
    # The sum overwrites the flags between two moves that both read them.
    first = _cmov(block, flags, pointer, other)
    total = _new(block, ins.I_ADD64rr)
    add_reg_op(total, ins.I_ADD64rr.OP_src1, first)
    add_reg_op(total, ins.I_ADD64rr.OP_src2, other)
    summed = add_reg_res(total, ins.I_ADD64rr.RES_dst)
    add_reg_res(total, ins.I_ADD64rr.RES_EFLAGS)
    _cmov(block, flags, summed, other)
    trap = _new(block, ins.I_TRAP)
    add_state_op(trap, ins.I_TRAP.OP_state, state)
    add_state_res(trap, ins.I_TRAP.RES_state)

    _schedule(function)

    compares = [op for op in block.operations if op.name is ins.I_CMP64ri32]
    assert len(compares) == 2
    addresses = [
        cast(ImmediateSource2Properties, op.properties).src2 for op in compares
    ]
    assert addresses[0] == addresses[1] == symbol
    assert addresses[0] is not addresses[1]


@pytest.mark.parametrize("opcode", [ins.I_SUB64ri32, ins.I_ADD64ri32])
def test_recomputed_flags_of_a_symbol_have_their_own_address(
    opcode: MIOperationName,
) -> None:
    _, block, _, pointer, _ = _base()
    symbol = ConstantAddress(8, symbol_or_stackaddress=SymbolName("handler"))
    total = _new(block, opcode, src2=symbol)
    add_reg_op(total, opcode.OP_src1, pointer)
    result = add_reg_res(total, opcode.RES_dst)
    flags = add_reg_res(total, opcode.RES_EFLAGS)
    user = _new(block, ins.I_SETCCr, cond=CCODE.BELOW)
    add_reg_op(user, ins.I_SETCCr.OP_EFLAGS, flags)
    add_reg_res(user, ins.I_SETCCr.RES_dst)

    comparison = recompute_flags(total, user)
    assert comparison is not None
    assert comparison.name is ins.I_CMP64ri32
    # The borrow of the difference, and the carry as `sum < handler`.
    assert [operand.value for operand in comparison.operands] == [
        pointer if opcode is ins.I_SUB64ri32 else result
    ]
    address = cast(ImmediateSource2Properties, comparison.properties).src2
    assert address == symbol
    assert address is not symbol


def test_shift_by_a_symbol_promises_no_flags() -> None:
    _, block, _, _, _ = _base()
    symbol = ConstantAddress(0, symbol_or_stackaddress=SymbolName("count"))
    assert flag_producer_kind(_new(block, ins.I_SHL64ri, src2=symbol)) is None
    assert flag_producer_kind(_new(block, ins.I_SHL64ri, src2=3)) == (False, 64)


def test_copy_keeps_its_address_when_the_original_is_remapped() -> None:
    _, block, _, pointer, other = _base()
    lea = _new(block, ins.I_LEA64r)
    add_address_op(lea, ins.I_LEA64r.OP_src, ConstantAddress(13), pointer, other, 2)
    add_reg_res(lea, ins.I_LEA64r.RES_dst)
    properties = clone_properties(lea)
    assert properties is not None
    copied = _clone_before(lea, properties, lea)

    original = cast(MemorySourceProperties, lea.properties).src
    address = cast(MemorySourceProperties, copied.properties).src
    assert address == original
    original.remap_operands([1, 0])
    assert (original.base, original.index) == (1, 0)
    assert (address.base, address.index) == (0, 1)
    assert address.address is not original.address


@pytest.mark.parametrize("bits", [8, 16, 32, 64])
@pytest.mark.parametrize("form", ["CMP_mi", "CMP_mr", "CMP_rm", "TEST_mi", "TEST_mr"])
def test_unfold_preserves_width_address_operands_and_state(
    bits: int, form: str
) -> None:
    function, block, state, pointer, other = _base()
    original = _memory_compare(block, state, pointer, other, bits, form)
    use = _setcc(block, original.results[1])
    # A later load makes the old memory result observably live.
    later = _memory_compare(block, original.results[0], pointer, other, 32, "CMP_mi")
    assert x86_prepare_flag_rematerialization(original.results[0]) is None
    assert block.operations == [original, use, later]
    flags = x86_prepare_flag_rematerialization(original.results[1])
    assert flags is not None
    load, compare = block.operations[:2]
    assert original.block is INVALID_BLOCK
    assert (
        load.name.name
        == {8: "MOVZX32rm8", 16: "MOVZX32rm16", 32: "MOV32rm", 64: "MOV64rm"}[bits]
    )
    address = cast(MemorySourceProperties, load.properties).src
    assert isinstance(address, AddressProperties)
    assert address.address == ConstantAddress(13)
    assert address.scale == 2
    assert load.operands[address.base].value is pointer
    assert load.operands[address.index].value is other
    assert load.operands[0].value is state
    assert later.operands[0].value is load.results[0]
    assert use.operands[0].value is flags
    assert flags.owner is compare
    stem, kind = form.split("_")
    suffix = ("ri32" if bits == 64 else "ri") if kind == "mi" else "rr"
    assert compare.name.name == f"{stem}{bits}{suffix}"
    loaded = load.results[1]
    assert [operand.value for operand in compare.operands] == (
        [loaded]
        if kind == "mi"
        else [other, loaded]
        if kind == "rm"
        else [loaded, other]
    )
    if kind == "mi":
        assert cast(ImmediateSource2Properties, compare.properties).src2 == -(
            1 << (min(bits, 32) - 1)
        )
    assert x86_prepare_flag_rematerialization(flags) is None
    trap = _new(block, ins.I_TRAP)
    add_state_op(trap, ins.I_TRAP.OP_state, state)
    add_state_res(trap, ins.I_TRAP.RES_state)
    _verify(function)


@pytest.mark.parametrize(
    ("compare", "load"),
    [
        ("UCOMISS", "MOVSS"),
        ("UCOMISD", "MOVSD"),
        ("VUCOMISS", "VMOVSS"),
        ("VUCOMISD", "VMOVSD"),
    ],
)
def test_unfold_floating_point_comparison(compare: str, load: str) -> None:
    # miniAMR's branch on a vucomisd with a loaded operand needed its flags
    # again behind a clobber in another block.
    function, block, state, pointer, _ = _base()
    value = block.add_argument(FixedRegisterResult(R_XMM0))
    opcode = getattr(ins, f"I_{compare}rm")
    original = _new(block, opcode)
    add_state_op(original, opcode.OP_state, state)
    add_reg_op(original, opcode.OP_src1, value)
    add_address_op(
        original,
        opcode.OP_src2,
        ConstantAddress(8, RelocationType.ABSOLUTE),
        pointer,
        None,
        1,
    )
    add_state_res(original, opcode.RES_state)
    add_reg_res(original, opcode.RES_EFLAGS)
    use = _setcc(block, original.results[1])
    flags = x86_prepare_flag_rematerialization(original.results[1])
    assert flags is not None
    loaded, compared = block.operations[:2]
    assert loaded.name.name == f"{load}rm"
    assert loaded.operands[0].value is state
    assert compared.name.name == f"{compare}rr"
    assert [operand.value for operand in compared.operands] == [
        value,
        loaded.results[1],
    ]
    assert use.operands[0].value is flags
    trap = _new(block, ins.I_TRAP)
    add_state_op(trap, ins.I_TRAP.OP_state, loaded.results[0])
    add_state_res(trap, ins.I_TRAP.RES_state)
    _verify(function)


def test_unsupported_producer_is_unchanged() -> None:
    _, block, _, pointer, other = _base()
    operation = _new(block, ins.I_SUB32rr)
    add_reg_op(operation, ins.I_SUB32rr.OP_src1, pointer)
    add_reg_op(operation, ins.I_SUB32rr.OP_src2, other)
    add_reg_res(operation, ins.I_SUB32rr.RES_dst)
    flags = add_reg_res(operation, ins.I_SUB32rr.RES_EFLAGS)
    use = _setcc(block, flags)
    assert x86_prepare_flag_rematerialization(flags) is None
    assert block.operations == [operation, use]
    assert use.operands[0].value is flags


def _parse(body: str, state: str = "s", result: str = "zero") -> MIFunction:
    saves = (
        "%sp:x.rsp, %bx:x.rbx, %bp:x.rbp, %r12:x.r12, "
        "%r13:x.r13, %r14:x.r14, %r15:x.r15"
    )
    restored = (
        "%sp1:x.rsp, %bx1:x.rbx, %bp1:x.rbp, %r121:x.r12, "
        "%r131:x.r13, %r141:x.r14, %r151:x.r15"
    )
    return parse_mir_fragment(
        StringIO(
            f"""
    func @repaired {{
      ^entry(%s:state, %p:x.rdi, %q:x.rsi, {saves}):
        %zero:g = x.MOV32ri [0]
        {body}
        x.RET64
        > ^exit %{state}, %{result}, %sp, %bx, %bp, %r12, %r13, %r14, %r15
        ^exit(%end:state, %result:x.rax, {restored}):
    }}
    """.replace(":g", ":x.gr64<sub_32bit>")
        )
    )[0]


def test_nested_memory_compares_unfold_only_the_blocked_load() -> None:
    function = _parse(
        """
        %sa:state, %fa:x.eflags = x.CMP32mi [(#1), 0] %s:state, %p:x.gr64
        %sb:state, %fb:x.eflags = x.CMP32mi [(#1), 0] %sa:state, %q:x.gr64
        %one:g = x.MOV32ri [1]
        %b:g = x.CMOV32rr [$x.equal] %fb:x.eflags, %zero:g, %one:g
        %a:g = x.CMOV32rr [$x.equal] %fa:x.eflags, %zero:g, %b:g
    """,
        "sb",
        "a",
    )
    _schedule(function)
    names = [operation.name.name for operation in function.entry().operations]
    assert names.count("MOV32rm") == 1
    assert names.count("CMP32mi") == 1
    assert names.count("CMP32ri") == 1
    assert names.index("MOV32rm") < names.index("CMP32mi") < names.index("CMP32ri")


def test_copy_preserves_live_arithmetic_result_and_earlier_flag_users() -> None:
    function = _parse(
        """
        %sum:g, %flags:x.eflags = x.SUB32rr %p:g, %q:g
        %early:g = x.CMOV32rr [$x.equal] %flags:x.eflags, %sum:g, %zero:g
        %clobber:g, %unused:x.eflags = x.ADD32ri [1] %early:g
        %late:g = x.CMOV32rr [$x.equal] %flags:x.eflags, %clobber:g, %sum:g
        %last:g = x.CMOV32rr [$x.equal] %flags:x.eflags, %late:g, %sum:g
    """,
        result="last",
    )
    _schedule(function)
    copies = [op for op in function.entry().operations if op.name is ins.I_SUB32rr]
    assert len(copies) == 2
    original, clone = copies
    assert original.results[0].uses
    assert not clone.results[0].uses
    assert len(original.results[1].uses) == 1
    assert len(clone.results[1].uses) == 2
    for a, b in zip(
        operand_constraints(original), operand_constraints(clone), strict=True
    ):
        assert a == b
        assert a is not b
    for a, b in zip(original.results, clone.results, strict=True):
        assert a.type == b.type
        assert a.type is not b.type


def test_remote_memory_flags_share_a_copy_and_keep_load_in_predecessor() -> None:
    function = parse_mir_fragment(
        StringIO("""
    func @remote {
      ^entry(%s:state, %p:x.rdi):
        %sm:state, %f:x.eflags = x.CMP32mi [(#1), 0] %s:state, %p:x.gr64
        x.JMP_1
        > ^loop %sm
      ^loop(%sl:state):
        %a:x.gr64<sub_8bit> = x.SETCCr [$x.equal] %f:x.eflags
        %b:x.gr64<sub_8bit> = x.SETCCr [$x.not_equal] %f:x.eflags
        x.JCC_1 [$x.equal] %f:x.eflags
        > ^loop %sl
        > ^done %sl
      ^done(%sd:state):
        %c:x.gr64<sub_8bit> = x.SETCCr [$x.equal] %f:x.eflags
        x.RET64
        > ^exit %sd, %c
        ^exit(%se:state, %result:x.rax):
    }
    """)
    )[0]
    _schedule(function)
    assert [op.name.name for op in function.entry().operations] == ["MOV32rm", "JMP_1"]
    for block in function.blocks[1:3]:
        assert block.operations[0].name is ins.I_CMP32ri
        for op in block.operations[1:]:
            for operand in op.operands:
                if (
                    isinstance(operand.value.type, FixedRegisterResult)
                    and operand.value.type.register in UNSPILLABLE_REGISTERS
                ):
                    assert operand.value is block.operations[0].results[0]


def test_multiple_clobbers_get_distinct_flag_lifetimes() -> None:
    body = """
        %sum:g, %f:x.eflags = x.SUB32rr %p:g, %q:g
        %u0:g = x.CMOV32rr [$x.equal] %f:x.eflags, %sum:g, %zero:g
    """
    for number in range(1, 4):
        body += f"""
        %c{number}:g, %dead{number}:x.eflags = x.ADD32ri [1] %u{number - 1}:g
        %u{number}:g = x.CMOV32rr [$x.equal] %f:x.eflags, %c{number}:g, %sum:g
        """
    function = _parse(body, result="u3")
    _schedule(function)
    copies = [op for op in function.entry().operations if op.name is ins.I_SUB32rr]
    assert len(copies) == 4
    assert all(len(op.results[1].uses) == 1 for op in copies)


@pytest.mark.parametrize(
    "opcode,condition,restoration",
    [
        ("ADD32rr", "EQUAL", "TEST32rr"),
        ("ADD32rm", "EQUAL", "TEST32rr"),
        ("SUB32rr", "LESS", "CMP32rr"),
        # TEST cannot reproduce the overflow bit of ADD for signed less-than.
        ("ADD32rr", "LESS", "ADD32rr"),
    ],
)
def test_recompute_and_unfold_hooks_repair_local_arithmetic_flags(
    opcode: str, condition: str, restoration: str
) -> None:
    memory = opcode.endswith("rm")
    producer = (
        f"%sm:state, %sum:g, %f:x.eflags = x.{opcode} [(#2)] %s:state, %q:g, %p:x.gr64"
        if memory
        else f"%sum:g, %f:x.eflags = x.{opcode} %p:g, %q:g"
    )
    state = "sm" if memory else "s"
    clobbers = R_EFLAGS.register_units
    call = (
        f"%sc:state, %c:x.rax = x.CALL64pcrel32 [@other@PLT, {clobbers:#x}]"
        f" %{state}:state, %sum:x.rdi"
    )
    function = _parse(
        f"""
        {producer}
        {call}
        %r:g = x.CMOV32rr [$x.{condition.lower()}] %f:x.eflags, %sum:g, %c:g
    """,
        "sc",
        "r",
    )
    schedule_function(
        function,
        UNSPILLABLE_REGISTERS,
        recompute_flags,
        prepare_rematerialization=x86_prepare_flag_rematerialization,
    )
    _verify(function)
    operations = function.entry().operations
    call_operation = next(op for op in operations if op.name is ins.I_CALL64pcrel32)
    restored = operations[operations.index(call_operation) + 1]
    assert restored.name.name == restoration
    assert sum(op.name.name == opcode for op in operations) == (
        2 if restoration == opcode else 1
    )
    assert not any(op.name is ins.I_MOV32rm for op in operations)


def test_carry_link_keeps_its_condition_in_a_byte() -> None:
    function = _parse(
        """
        %carry:x.eflags = x.TEST32rr %p:g, %p:g
        %sum:g, %f:x.eflags = x.ADC32rr %carry:x.eflags, %p:g, %q:g
        %c:g, %dead:x.eflags = x.ADD32ri [1] %sum:g
        %r:g = x.CMOV32rr [$x.equal] %f:x.eflags, %c:g, %sum:g
    """,
        result="r",
    )
    _schedule(function)
    names = [op.name for op in function.entry().operations]
    assert names.count(ins.I_ADC32rr) == 1
    setcc = names.index(ins.I_SETCCr)
    assert names.index(ins.I_ADC32rr) < setcc < names.index(ins.I_ADD32ri)
    assert names[names.index(ins.I_CMOV32rr) - 1] is ins.I_TEST8rr


def test_unsupported_carry_rematerialization_reports_the_conflict() -> None:
    # One byte does not hold two conditions.
    function = _parse(
        """
        %carry:x.eflags = x.TEST32rr %p:g, %p:g
        %sum:g, %f:x.eflags = x.ADC32rr %carry:x.eflags, %p:g, %q:g
        %c:g, %dead:x.eflags = x.ADD32ri [1] %sum:g
        %d:g = x.CMOV32rr [$x.equal] %f:x.eflags, %c:g, %sum:g
        %r:g = x.CMOV32rr [$x.below] %f:x.eflags, %c:g, %d:g
    """,
        result="r",
    )
    with pytest.raises(Exception, match=r"ADC32rr.*CMOV32rr.*ADD32ri.*unsupported"):
        _schedule(function)
    assert not function.has_property(SCHEDULED)
    assert sum(op.name is ins.I_ADC32rr for op in function.entry().operations) == 1


def test_remote_restoration_rejects_unavailable_operands() -> None:
    function = parse_mir_fragment(
        StringIO("""
    func @invalid {
      ^entry(%s:state, %p:x.rdi):
        %test:x.eflags = x.TEST64rr %p:x.gr64, %p:x.gr64
        x.JCC_1 [$x.equal] %test:x.eflags
        > ^left %s
        > ^right %s
      ^left(%sl:state):
        %loaded:state, %value:x.gr64 = x.MOV64rm [(#1)] %sl:state, %p:x.gr64
        %f:x.eflags = x.TEST64rr %value:x.gr64, %value:x.gr64
        x.RET64
        > ^exit %loaded
      ^right(%sr:state):
        %use:x.gr64<sub_8bit> = x.SETCCr [$x.equal] %f:x.eflags
        x.RET64
        > ^exit %sr
        ^exit(%se:state):
    }
    """)
    )[0]
    with pytest.raises(Exception, match="operands do not dominate"):
        _schedule(function)
    assert not function.has_property(SCHEDULED)


@pytest.mark.parametrize("form", ["CMPmi", "CMPmr", "CMPrm", "TESTmi", "TESTmr"])
def test_call_repair_executes_with_original_memory_value(
    tmp_path: Path, form: str
) -> None:
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64")
    cc = shutil.which("cc")
    if cc is None:
        pytest.skip("requires a C compiler")
    # Include an actual call-clobber mask and a pointer argument to let the
    # callee change the memory whose old contents the comparison must use.

    clobbers = decide_calling_conv(
        FunctionType(typ_void, (), False), for_call=True
    ).clobbers
    instruction = {
        "CMPmi": "x.CMP32mi [(#1), 0] %s:state, %p:x.gr64",
        "CMPmr": "x.CMP32mr [(#2)] %s:state, %q:g, %p:x.gr64",
        "CMPrm": "x.CMP32rm [(#2)] %s:state, %q:g, %p:x.gr64",
        "TESTmi": "x.TEST32mi [(#1), 1] %s:state, %p:x.gr64",
        "TESTmr": "x.TEST32mr [(#2)] %s:state, %q:g, %p:x.gr64",
    }[form]
    condition = "LESS" if form.startswith("CMP") else "EQUAL"
    call = (
        f"%sc:state, %c:x.rax = x.CALL64pcrel32 [@change@PLT, {clobbers:#x}] "
        "%sm:state, %p:x.rdi"
    )
    function = _parse(
        f"""
        %sm:state, %f:x.eflags = {instruction}
        {call}
        %r:g = x.CMOV32rr [$x.{condition.lower()}] %f:x.eflags, %zero:g, %c:g
    """,
        "sc",
        "r",
    )
    # Exercise an UNSCHEDULED definition that nothing reads.
    arbitrary_state(function)
    _schedule(function)
    operations = function.entry().operations
    load = next(op for op in operations if op.name is ins.I_MOV32rm)
    call = next(op for op in operations if op.name is ins.I_CALL64pcrel32)
    compare = next(
        op
        for op in operations
        if op.name in (ins.I_CMP32ri, ins.I_CMP32rr, ins.I_TEST32ri, ins.I_TEST32rr)
    )
    assert operations.index(load) < operations.index(call) < operations.index(compare)
    x86_allocate_registers(function)
    _verify(function)
    x86_layout_frame(function)
    x86_prologue_epilogue(function)
    _verify(function)
    out = StringIO()
    layout_blocks(function)
    x86_emit_function(out, "repaired", function)
    assembly = tmp_path / "repair.s"
    assembly.write_text(out.getvalue(), encoding="utf-8")
    helper = tmp_path / "change.c"
    helper.write_text("int change(int *p) { *p = !*p; return 17; }\n", encoding="utf-8")
    library = tmp_path / "repair.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), str(helper), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    lib = ctypes.CDLL(str(library))
    lib.repaired.argtypes = [ctypes.POINTER(ctypes.c_int), ctypes.c_int]
    lib.repaired.restype = ctypes.c_int
    for initial in (0, 1, -1, 123):
        value = ctypes.c_int(initial)
        expected = {
            "CMPmi": initial < 0,
            "CMPmr": initial < 1,
            "CMPrm": initial > 1,
            "TESTmi": initial & 1 == 0,
            "TESTmr": initial & 1 == 0,
        }[form]
        assert lib.repaired(ctypes.byref(value), 1) == (17 if expected else 0)
        assert value.value == (1 if initial == 0 else 0)


@pytest.mark.parametrize("bits", [8, 16])
@pytest.mark.parametrize("stem", ["ADD", "SUB", "AND", "OR", "XOR"])
@pytest.mark.parametrize("kind", ["mi", "mr"])
def test_narrow_rmw_unfold_preserves_width_state_and_address(
    bits: int, stem: str, kind: str
) -> None:
    function, block, state, pointer, other = _base()
    original = _memory_compare(block, state, pointer, other, bits, f"{stem}_{kind}")
    # The unsigned spelling of -1 is what selection puts in narrow immediates.
    if kind == "mi":
        cast(ImmediateSource2Properties, original.properties).src2 = (1 << bits) - 1
    use = _setcc(block, original.results[1])
    later = _memory_compare(block, original.results[0], pointer, other, 32, "CMP_mi")
    flags = x86_prepare_flag_rematerialization(original.results[1])
    assert flags is not None
    load, compute, store = block.operations[:3]
    assert load.name.name == f"MOVZX32rm{bits}"
    assert compute.name.name == f"{stem}{bits}{'ri' if kind == 'mi' else 'rr'}"
    assert store.name.name == f"MOV{bits}mr"
    assert compute.operands[0].value is load.results[1]
    if kind == "mi":
        assert (
            cast(ImmediateSource2Properties, compute.properties).src2 == (1 << bits) - 1
        )
    else:
        assert compute.operands[1].value is other
    assert store.operands[0].value is load.results[0]
    assert store.operands[1].value is compute.results[0]
    assert later.operands[0].value is store.results[0]
    assert use.operands[0].value is flags
    for op, address in (
        (load, cast(MemorySourceProperties, load.properties).src),
        (store, cast(MemoryDestinationProperties, store.properties).dst),
    ):
        assert address.address == ConstantAddress(13)
        assert address.scale == 2
        assert op.operands[address.base].value is pointer
        assert op.operands[address.index].value is other
    trap = _new(block, ins.I_TRAP)
    add_state_op(trap, ins.I_TRAP.OP_state, state)
    add_state_res(trap, ins.I_TRAP.RES_state)
    _verify(function)


@pytest.mark.parametrize("bits", [8, 16])
@pytest.mark.parametrize("stem", ["ADD", "SUB", "AND", "OR", "XOR"])
def test_remote_narrow_memory_update_keeps_effects_in_predecessor(
    bits: int, stem: str
) -> None:
    function = parse_mir_fragment(
        StringIO(f"""
    func @remote {{
      ^entry(%s:state, %p:x.rdi):
        %sm:state, %f:x.eflags = x.{stem}{bits}mi [(#1), 255] %s:state, %p:x.gr64
        x.JMP_1
        > ^next %sm
      ^next(%sn:state):
        %a:x.gr64<sub_8bit> = x.SETCCr [$x.equal] %f:x.eflags
        x.RET64
        > ^exit %sn, %a
        ^exit(%se:state, %result:x.rax):
    }}
    """)
    )[0]
    _schedule(function)
    names = [op.name.name for op in function.entry().operations]
    assert names == [f"MOVZX32rm{bits}", f"{stem}{bits}ri", f"MOV{bits}mr", "JMP_1"]
    assert function.blocks[1].operations[0].name.name == f"{stem}{bits}ri"
    assert (
        function.blocks[1].operations[1].operands[0].value
        is function.blocks[1].operations[0].results[1]
    )


def test_locked_flags_are_kept_in_a_byte() -> None:
    # Folly's SharedMutex: a branch on the flags of a LOCK DEC after a call
    # raised "cannot restore LOCK_DEC32m". A locked instruction cannot be
    # repeated; a SETcc right after it keeps its condition pair in a byte.
    function = _parse(
        """
        %sa:state, %f:x.eflags = x.LOCK_SUB32mr [(#2)] %s:state, %q:g, %p:x.gr64
        %early:g = x.CMOV32rr [$x.less] %f:x.eflags, %zero:g, %q:g
        %clobber:g, %unused:x.eflags = x.ADD32ri [1] %early:g
        %late:g = x.CMOV32rr [$x.greater_equal] %f:x.eflags, %clobber:g, %q:g
    """,
        "sa",
        "late",
    )
    _schedule(function)
    operations = function.entry().operations
    names = [operation.name.name for operation in operations]
    assert names.count("LOCK_SUB32mr") == 1
    lock = names.index("LOCK_SUB32mr")
    assert names[lock + 1] == "SETCCr"
    setcc = operations[lock + 1]
    assert setcc.props(ins.SETCCrProperties).cond is CCODE.GREATER_EQUAL
    restores = [op for op in operations if op.name is ins.I_CMP8ri]
    assert [op.operands[0].value for op in restores] == [setcc.results[0]] * 2
    # The first comparison serves the early reader, the copy the late one.
    early, late = (
        [
            use.owner.name
            for use in restore.results[0].uses
            if isinstance(use, OpOperand)
        ]
        for restore in restores
    )
    assert early == late == [ins.I_CMOV32rr]
    assert names.index("ADD32ri") < operations.index(restores[1])
