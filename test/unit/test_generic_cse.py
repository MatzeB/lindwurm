"""Early constant CSE preserves representations, dominance and side effects."""

from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import INVALID_BLOCK, Block, Operation, OperationName, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.cse import ConstantCSE, cse_constants
from isel.generic_build import build_constant, build_fconst, build_iconst, function_of
from isel.generic_ops import LegalizedScalarType, LLVMValueType
from isel.llvm2mir import llvm2mir
from isel.rewrite_utils import append_operation
from llvm_ir.constants import ConstantFP, ConstantInt, ConstantPointerNull
from llvm_ir.types import IntegerType, PointerType, typ_double
from llvm_parse.parser import parse
from mir.mifunction import MIFunction, get_value_name
from mir.verify import MIVerifyContext, check_function


def _function(source: str) -> MIFunction:
    module = parse(StringIO(source))
    assert module is not None
    return llvm2mir(
        next(function for function in module.functions if function.basic_blocks)
    )


def _verify(function: MIFunction) -> None:
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors, context.errors


def test_constant_and_symbol_uses_share_definitions() -> None:
    function = _function("""
        @a = external global i32
        @b = external global i32
        declare void @use(ptr, i32, double)
        define void @test() {
          call void @use(ptr @a, i32 17, double -0.0)
          call void @use(ptr @a, i32 17, double -0.0)
          call void @use(ptr @b, i32 18, double 0.0)
          ret void
        }
    """)
    calls = [op for block in function for op in block if op.name is ops.I_Call]
    # Rewriters can create separate MIR definitions even though parsing
    # already shares the underlying LLVM literals.
    calls[1].operands[2].set(build_iconst(function, IntegerType(32), 17))
    calls[1].operands[3].set(build_fconst(function, typ_double, 1 << 63))
    before = len(function.entry().operations)
    cse_constants(function)
    _verify(function)
    assert len(function.entry().operations) < before
    assert all(call.block is not INVALID_BLOCK for call in calls)
    for index in range(4):  # Callee, symbol, integer, exact FP representation.
        assert calls[0].operands[index].value is calls[1].operands[index].value
    for index in range(1, 4):
        assert calls[0].operands[index].value is not calls[2].operands[index].value
    count = len(function.entry().operations)
    cse_constants(function)
    assert len(function.entry().operations) == count


def _constant_in(block: Block, constant: ConstantInt) -> Value:
    """`constant` defined in `block`, where the builders would put it into
    the entry block."""
    operation = Operation(ops.I_IConst, block, ops.IConstProperties(constant.value))
    result = operation.add_result(LLVMValueType(constant.type))
    append_operation(block, operation)
    return result


@pytest.mark.parametrize("dominating", [False, True])
def test_constant_cse_obeys_dominance(dominating: bool) -> None:
    function = _function("""
        define i32 @test(i1 %c) {
        entry: br i1 %c, label %left, label %right
        left: ret i32 1
        right: ret i32 2
        }
    """)
    blocks = {get_value_name(block): block for block in function}
    first = _constant_in(
        blocks["entry" if dominating else "left"], ConstantInt(IntegerType(32), 42)
    )
    second = _constant_in(blocks["right"], ConstantInt(IntegerType(32), 42))
    # Rewire the outgoing return edge, exercising SSA edge uses too.
    edge = blocks["right"].outs[0]
    edge.operands[1].set(second)
    cse_constants(function)
    _verify(function)
    assert (edge.operands[1].value is first) is dominating


def test_exact_scalar_types_and_encodings() -> None:
    function = _function("define void @test() { ret void }")
    block = function.entry()
    constants = [
        ConstantInt(IntegerType(8), -1),
        ConstantInt(IntegerType(16), -1),
        ConstantPointerNull(PointerType(0)),
        ConstantPointerNull(PointerType(1)),
        ConstantFP(typ_double, 0x7FF8000000000001),
        ConstantFP(typ_double, 0x7FF8000000000002),
    ]
    values = [build_constant(function_of(block), constant) for constant in constants]
    policy = ConstantCSE()
    keys = []
    for value in values:
        operation = g.defining_op(value)
        assert operation is not None
        keys.append(policy.key(operation))
    assert len(set(keys)) == len(values)
    duplicate = build_constant(
        function_of(block), ConstantFP(typ_double, 0x7FF8000000000001)
    )
    operation = g.defining_op(duplicate)
    assert operation is not None
    assert policy.key(operation) == keys[-2]


def test_native_integer_carrier_bits_are_not_discarded() -> None:
    operations = [
        Operation(ops.I_IConst, INVALID_BLOCK, ops.IConstProperties(n))
        for n in (-1, 255)
    ]
    for operation in operations:
        operation.add_result(LegalizedScalarType(IntegerType(8), 32))
    policy = ConstantCSE()
    assert policy.key(operations[0]) != policy.key(operations[1])


@pytest.mark.parametrize(
    "name", [ops.I_UndefValue, ops.I_PoisonValue, ops.I_Load, ops.I_Call]
)
def test_nonconstant_operations_are_excluded(name: OperationName) -> None:
    operation = Operation(name, INVALID_BLOCK)
    operation.add_result(LLVMValueType(IntegerType(32)))
    assert ConstantCSE().key(operation) is None
