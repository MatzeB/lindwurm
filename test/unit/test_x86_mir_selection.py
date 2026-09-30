"""The selector observes generic MIR rewrites, independent of LLVM SSA."""

from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import Operation, OpOperand, OpResult, Value
from isel import generic_ops as ops
from isel.generic_rewrite import rewrite_generic_mir
from isel.isel import Forward
from isel.legalize import legalize_integer_operations, legalize_integer_types
from isel.llvm2mir import LLVMSource, llvm2mir
from llvm_ir.constants import ConstantInt
from llvm_ir.function import Function
from llvm_ir.transform import set_operand
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mioperation import is_mi_operation
from mir.mistate import ANY_STATE_OP, type_state
from mir.verify import MIVerifyContext, check_function
from x86.abi_phases import materialize_x86_abi, plan_x86_abi
from x86.gen.instructions import I_MOV32mi, I_MOV32rm, I_XOR32ri
from x86.isel import VALUE_RULES, x86_select_instructions
from x86.isel_context import X86ISel
from x86.legalize import X86_INTEGER_LEGALIZATION
from x86.policy import x86_policy


def _prepare(text: str, *, parallel_loads: bool = True) -> tuple[Function, MIFunction]:
    module = parse(StringIO(text))
    assert module is not None
    source = next(function for function in module.functions if function.basic_blocks)
    function = llvm2mir(source, parallel_loads=parallel_loads)
    rewrite_generic_mir(function, module.get_data_layout())
    plan_x86_abi(function, source)
    legalize_integer_types(function, X86_INTEGER_LEGALIZATION)
    materialize_x86_abi(function)
    legalize_integer_operations(function, X86_INTEGER_LEGALIZATION)
    return source, function


def _select(source: Function, function: MIFunction) -> MIFunction:
    result = x86_select_instructions(function, x86_policy(source))
    context = MIVerifyContext()
    check_function(context, result)
    assert not context.errors
    assert all(
        is_mi_operation(operation) or operation.name is ANY_STATE_OP
        for block in result
        for operation in block
    )
    return result


def _operations(function: MIFunction, name: object) -> list[Operation]:
    return [op for block in function for op in block if op.name is name]


def test_selection_uses_current_opcode_and_operands() -> None:
    source, function = _prepare("""
        define i32 @f(i32 %x) {
          %sum = add i32 %x, 7
          ret i32 %sum
        }
    """)
    (add,) = _operations(function, ops.I_Add)
    add.name = ops.I_Xor
    constant = add.operands[1].value
    assert isinstance(constant, OpResult)
    constant.owner.properties = LLVMSource(ConstantInt(IntegerType(32), 99))
    # The source's SSA can differ after transfer. It is only provenance now.
    set_operand(
        source.basic_blocks[0].instructions[0], 1, ConstantInt(IntegerType(32), 123)
    )
    selected = _select(source, function)
    (xor,) = _operations(selected, I_XOR32ri)
    assert xor.properties.src2 == 99


def test_selection_preserves_rewired_state() -> None:
    source, function = _prepare("""
        define void @f(ptr %p, ptr %q) {
          store i32 1, ptr %p
          store i32 2, ptr %q
          ret void
        }
    """)
    first, second = _operations(function, ops.I_Store)
    entry_state = function.entry().arguments[0]
    assert first.operands[-1].value is entry_state
    first.operands[-1].set(second.results[-1])
    second.operands[-1].set(entry_state)
    function.exit().ins[0].operands[0].set(first.results[-1])
    selected = _select(source, function)
    stores = {op.properties.src: op for op in _operations(selected, I_MOV32mi)}
    assert stores[2].operands[0].value is selected.entry().arguments[0]
    assert stores[1].operands[0].value is stores[2].results[0]
    assert selected.exit().ins[0].operands[0].value is stores[1].results[0]


def test_selection_uses_current_edge_arguments() -> None:
    source, function = _prepare("""
        define i32 @f(i32 %a, i32 %b, i1 %condition) {
          br i1 %condition, label %yes, label %no
        yes:
          br label %join
        no:
          br label %join
        join:
          %result = phi i32 [%a, %yes], [%b, %no]
          ret i32 %result
        }
    """)
    join = next(block for block in function if block.name == "join")
    first, second = join.ins
    first.operands[1].set(second.operands[1].value)
    selected = _select(source, function)
    result_join = next(block for block in selected if block.name == "join")
    assert result_join.ins[0].operands[1].value is result_join.ins[1].operands[1].value
    assert result_join.arguments[0].type is type_state


def test_unsupported_operation_has_an_opcode_diagnostic() -> None:
    source, function = _prepare("""
        define double @f(double %a, double %b) {
          %r = frem double %a, %b
          ret double %r
        }
    """)
    with pytest.raises(NotImplementedError, match="I_FRem"):
        x86_select_instructions(function, x86_policy(source))


def test_load_fold_checks_unscheduled_dependencies() -> None:
    source, function = _prepare("""
        declare i32 @side()
        define i32 @f(ptr %p) {
          %loaded = load i32, ptr %p
          %called = call i32 @side()
          %sum = add i32 %called, %loaded
          ret i32 %sum
        }
    """)
    (load,) = _operations(function, ops.I_Load)
    (add,) = _operations(function, ops.I_Add)
    block = load.block
    block.operations.remove(add)
    block.operations.insert(block.operations.index(load) + 1, add)
    selected = _select(source, function)
    # The call consumes the load's state and defines the other ADD input.
    # Folding the load into ADD would create a cycle despite list adjacency.
    assert len(_operations(selected, I_MOV32rm)) == 1


def test_rules_receive_original_mir_operations(monkeypatch: pytest.MonkeyPatch) -> None:
    source, function = _prepare(
        "define i32 @f(i32 %x) { %sum = add i32 %x, 7 ret i32 %sum }"
    )
    (add,) = _operations(function, ops.I_Add)
    original = VALUE_RULES[ops.I_Add]
    seen: list[Operation] = []

    def select(ctx: X86ISel, operation: Operation) -> Value | Forward | None:
        assert operation is add
        assert operation.operands is add.operands
        assert operation.results[0].uses is add.results[0].uses
        seen.append(operation)
        return original(ctx, operation)

    monkeypatch.setitem(VALUE_RULES, ops.I_Add, select)
    _select(source, function)
    assert seen == [add]


@pytest.mark.parametrize(
    "text",
    [
        """
    define void @f(ptr %a, ptr %b, ptr %out) {
      %x = load <4 x i32>, ptr %a, align 16
      %y = load <4 x i32>, ptr %b, align 16
      %z = add <4 x i32> %x, %y
      store <4 x i32> %z, ptr %out, align 16
      ret void
    }
    """,
        """
    define double @f(double %a, double %b) {
      %x = fmul double %a, %b
      ret double %x
    }
    """,
        """
    define i32 @f(i32 %x) {
      switch i32 %x, label %default [i32 0, label %zero i32 1, label %one]
    zero:
      ret i32 10
    one:
      ret i32 20
    default:
      ret i32 30
    }
    """,
        """
    declare i32 @llvm.smin.i32(i32, i32)
    define i32 @f(i32 %a, i32 %b) {
      %x = call i32 @llvm.smin.i32(i32 %a, i32 %b)
      ret i32 %x
    }
    """,
    ],
)
def test_native_mir_rule_families(text: str) -> None:
    source, function = _prepare(text)
    _select(source, function)
    # Expansions may not leave uses in detached scratch blocks.
    for block in function:
        for operation in block:
            for result in operation.results:
                for use in result.uses:
                    if isinstance(use, OpOperand):
                        assert use.owner.block in function.blocks
