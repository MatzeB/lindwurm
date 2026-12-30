"""Registers that the features of a function do not give it: the MIR
verifier refuses values in them, and inline assembly operands named after
them, while a clobber list may name any register."""

from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import Block, Operation
from llvm_ir.function import Function
from llvm_parse.parser import parse
from mir.mifunction import REGISTERS_ASSIGNED, MIFunction, set_value_name
from mir.mioperation import (
    TERMINATOR,
    ControlFlowShape,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationProperties,
    ReadRegister,
    RegisterClassResult,
    WriteRegister,
    add_mi_operand,
    mioperation_name,
)
from mir.registers import Register, RegisterClass
from mir.verify import MIVerifyContext, check_function
from passes.driver import cg_function, check_mir
from x86.available_registers import missing_register_units
from x86.driver import X86_DRIVER
from x86.driver import context as x86_context
from x86.gen import registers
from x86.gen.features import X86Feature
from x86.gen.registers import (
    CLS_GR64,
    CLS_TILE,
    CLS_VK64,
    CLS_VR128X,
    CLS_VR256X,
    CLS_VR512,
)
from x86.inline_asm import InlineAsmError
from x86.policy import x86_policy

NONE = X86Feature(0)
AVX = X86Feature.FeatureAVX
AVX512 = AVX | X86Feature.FeatureAVX512
EGPR = X86Feature.FeatureEGPR
AMX = X86Feature.FeatureAMXTILE

# A register, its class, features without it and features with it.
CASES = [
    ("R16", CLS_GR64, AVX512, EGPR),
    ("R31", CLS_GR64, AVX512, EGPR),
    ("YMM0", CLS_VR256X, NONE, AVX),
    ("XMM16", CLS_VR128X, AVX, AVX512),
    ("XMM31", CLS_VR128X, EGPR, AVX512),
    ("YMM16", CLS_VR256X, AVX, AVX512),
    ("ZMM0", CLS_VR512, AVX, AVX512),
    ("ZMM31", CLS_VR512, AVX, AVX512),
    ("K0", CLS_VK64, AVX, AVX512),
    ("K7", CLS_VK64, EGPR, AVX512),
    ("TMM0", CLS_TILE, AVX512, AMX),
]


def _register(name: str) -> Register:
    register = getattr(registers, f"R_{name}")
    assert isinstance(register, Register)
    return register


def _function(
    register: Register, register_class: RegisterClass, place: str
) -> MIFunction:
    """A function that has a value in `register`: in a result of a class or
    a fixed one, or in an argument of its second block."""
    function = MIFunction(container=None)
    function.add_property(REGISTERS_ASSIGNED)
    for name in ("entry", "next", "exit"):
        block = Block(parent=function)
        set_value_name(block, name)
        function.blocks.append(block)
    entry, following, exit_block = function.blocks
    in_class = RegisterClassResult(register_class)
    in_class._register = register
    result = in_class if place == "class" else FixedRegisterResult(register)
    define = mioperation_name(
        "define",
        "",
        MIOperationProperties,
        (),
        RES_value=WriteRegister(None, 0, register_class),
    )
    use = mioperation_name(
        "use",
        "",
        MIOperationProperties,
        (),
        OP_value=ReadRegister(None, 0, register_class),
    )
    operation = Operation(define, entry, MIOperationProperties())
    entry.operations.append(operation)
    value = operation.add_result(result)
    passed = ()
    if place == "argument":
        passed = (value,)
        value = following.add_argument(FixedRegisterResult(register))
    operation = Operation(use, following, MIOperationProperties())
    following.operations.append(operation)
    add_mi_operand(operation, FixedRegisterOperand(register), value)
    for block, successor, values, shape in (
        (entry, following, passed, ControlFlowShape.JUMP),
        (following, exit_block, (), ControlFlowShape.EXIT),
    ):
        jump = mioperation_name(
            "jump", "", MIOperationProperties, (TERMINATOR,), control_flow=shape
        )
        block.operations.append(Operation(jump, block, MIOperationProperties()))
        block.add_successor(successor, values)
    return function


def _errors(function: MIFunction, features: X86Feature) -> list[str]:
    context = MIVerifyContext(unavailable=missing_register_units(features))
    check_function(context, function)
    return context.errors


@pytest.mark.parametrize("place", ["class", "fixed", "argument"])
@pytest.mark.parametrize(("name", "register_class", "without", "enough"), CASES)
def test_value_in_a_register_the_target_lacks(
    name: str,
    register_class: RegisterClass,
    without: X86Feature,
    enough: X86Feature,
    place: str,
) -> None:
    function = _function(_register(name), register_class, place)
    message = f"The target does not have register {name}"
    errors = _errors(function, without)
    assert errors and all(error.endswith(message) for error in errors)
    assert any("Operation define: Result 0" in error for error in errors)
    assert any("Operation use: OpOperand 0" in error for error in errors)
    assert (f"Block ^next: {message}" in errors) == (place == "argument")
    assert not _errors(function, enough)


def test_registers_every_target_has() -> None:
    missing = missing_register_units(NONE)
    for name in ("RAX", "R15", "R15D", "XMM0", "XMM15", "EFLAGS", "FP0", "ST0", "RIP"):
        assert not _register(name).register_units & missing, name


@pytest.mark.parametrize(
    ("name", "register_class", "features"),
    [
        ("R16", CLS_GR64, "+avx512f"),
        ("XMM16", CLS_VR128X, "+avx2"),
        ("YMM16", CLS_VR256X, "+avx2"),
        ("K1", CLS_VK64, "+avx2"),
    ],
)
def test_driver_passes_the_features_of_the_function(
    name: str,
    register_class: RegisterClass,
    features: str,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    function = _function(_register(name), register_class, "class")
    function.policy = x86_policy(_declaration("ret void", features))
    printed = StringIO()
    monkeypatch.setattr("ir.verify.stderr", printed)
    with pytest.raises(SystemExit):
        check_mir(X86_DRIVER, function, "here")
    assert f"The target does not have register {name}" in printed.getvalue()


def _declaration(body: str, features: str) -> Function:
    module = parse(
        StringIO(f"""target triple = "x86_64-unknown-linux-gnu"
            define void @f(ptr %p) "target-features"="{features}" {{
              {body}
            }}""")
    )
    assert module is not None
    [function] = [function for function in module.functions if function.basic_blocks]
    return function


def _compile(call: str, features: str) -> None:
    function = _declaration(f"{call}\n ret void", features)
    cg_function(x86_context(StringIO(), {}), function, 0)


NAMED = [
    ("r16", "i64", "+avx512f"),
    ("r31d", "i32", "+avx512f"),
    ("xmm16", "<4 x float>", "+avx2"),
    ("ymm16", "<8 x float>", "+avx2"),
    ("k1", "i16", "+avx2"),
]


@pytest.mark.parametrize(("name", "typ", "features"), NAMED)
@pytest.mark.parametrize("output", [False, True], ids=["input", "output"])
def test_inline_asm_operand_in_a_register_the_target_lacks(
    name: str, typ: str, features: str, output: bool
) -> None:
    call = (
        f'%r = call {typ} asm "nop", "={{{name}}}"()\n store {typ} %r, ptr %p'
        if output
        else f"%v = load {typ}, ptr %p\n"
        f'call void asm sideeffect "nop", "{{{name}}}"({typ} %v)'
    )
    with pytest.raises(InlineAsmError, match=f"{name}, which the target does not"):
        _compile(call, features)


@pytest.mark.parametrize("name", [name for name, _, _ in NAMED])
def test_inline_asm_may_clobber_any_register(name: str) -> None:
    _compile(f'call void asm sideeffect "nop", "~{{{name}}}"()', "+sse2")
