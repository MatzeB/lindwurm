"""The selector observes generic MIR rewrites, independent of LLVM SSA."""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import replace
from io import StringIO
from typing import cast

import pytest

from ir.ir import Operation, OperationName, OpOperand, Value
from isel import generic_ops as ops
from isel.generic_ops import LegalizedScalarType, LLVMSourceProperties
from isel.generic_rewrite import rewrite_generic_mir
from isel.isel import Forward
from isel.legalize import legalize_scalar_operations, legalize_scalar_types
from llvm_ir.constants import ConstantInt, PtrAddConstantExpr
from llvm_ir.function import Function
from llvm_ir.transform import set_operand
from llvm_ir.types import IntegerType, PointerType
from llvm_parse.parser import parse
from mir.arbitrary import ARBITRARY, is_arbitrary
from mir.mifunction import MIFunction, get_value_name
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterValueType,
    is_mi_operation,
    operand_constraints,
)
from mir.mistate import STATE_JOIN, type_state
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86.gen.instructions import (
    I_CALL64pcrel32,
    I_LEA64r,
    I_MOV32mi,
    I_MOV32rm,
    I_XOR32ri,
    I_XOR32rm,
    LEA64rProperties,
    MOV32miProperties,
)
from x86.gen.registers import R_RAX, R_RCX, R_RDI, R_RDX, R_RSI
from x86.isel import VALUE_RULES, x86_select_instructions
from x86.isel._isel_address import match_address
from x86.isel.abi_phases import materialize_x86_abi, plan_x86_abi
from x86.isel.isel_context import X86ISel
from x86.isel.legalize import X86_SCALAR_LEGALIZATION
from x86.isel.lower_generic import lower_x86_mir
from x86.isel.lower_switch import lower_x86_switches
from x86.isel.vector_legalize import legalize_x86_vectors
from x86.operands import ImmediateSource2Properties
from x86.policy import x86_policy


def _prepare(text: str, *, parallel_loads: bool = True) -> tuple[Function, MIFunction]:
    module = parse(StringIO(text))
    assert module is not None
    source = next(function for function in module.functions if function.basic_blocks)
    function = llvm2mir(source, parallel_loads=parallel_loads)
    legalize_x86_vectors(function, x86_policy(source), parallel_loads=parallel_loads)
    lower_x86_switches(function, x86_policy(source))
    lower_x86_mir(function, x86_policy(source))
    rewrite_generic_mir(function)
    plan_x86_abi(function)
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    materialize_x86_abi(function)
    legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    return source, function


def _select(source: Function, function: MIFunction) -> MIFunction:
    result = x86_select_instructions(function, x86_policy(source))
    context = MIVerifyContext()
    check_function(context, result)
    assert not context.errors
    assert all(is_mi_operation(operation) for block in result for operation in block)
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
    assert isinstance(constant.owner, Operation)
    constant.owner.properties = ops.IConstProperties(99)
    # The source's SSA can differ after transfer. It is only provenance now.
    set_operand(
        source.basic_blocks[0].instructions[0], 1, ConstantInt(IntegerType(32), 123)
    )
    selected = _select(source, function)
    (xor,) = _operations(selected, I_XOR32ri)
    assert cast(ImmediateSource2Properties, xor.properties).src2 == 99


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
    stores = {
        op.props(MOV32miProperties).src: op for op in _operations(selected, I_MOV32mi)
    }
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
    join = next(block for block in function if get_value_name(block) == "join")
    first, second = join.ins
    first.operands[1].set(second.operands[1].value)
    selected = _select(source, function)
    result_join = next(block for block in selected if get_value_name(block) == "join")
    assert result_join.ins[0].operands[1].value is result_join.ins[1].operands[1].value
    assert result_join.arguments[0].type is type_state


def test_unsupported_operation_has_an_opcode_diagnostic() -> None:
    source, function = _prepare("""
        define i32 @f(i32 %a, i32 %b) {
          %sum = add i32 %a, %b
          ret i32 %sum
        }
    """)
    # Use a genuinely unknown generic opcode: fp80 frem is now supported.
    (operation,) = _operations(function, ops.I_Add)
    operation.name = OperationName(
        "I_Unsupported", namespace="generic", text_name="unsupported"
    )
    with pytest.raises(NotImplementedError, match=r"g.unsupported"):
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


@pytest.mark.parametrize("parallel_loads", [False, True])
def test_load_fold_across_sibling_reads(parallel_loads: bool) -> None:
    source, function = _prepare(
        """
        define i32 @f(ptr %p, ptr %q, ptr %r, i32 %seed) {
          %a = load i32, ptr %p
          %b = load i32, ptr %q
          %c = load i32, ptr %r
          %x = xor i32 %seed, %a
          %y = xor i32 %x, %b
          %z = xor i32 %y, %c
          ret i32 %z
        }
        """,
        parallel_loads=parallel_loads,
    )
    selected = _select(source, function)
    folded = _operations(selected, I_XOR32rm)
    assert len(folded) == 3
    assert not _operations(selected, I_MOV32rm)
    state = selected.entry().arguments[0]
    if parallel_loads:
        assert all(op.operands[0].value is state for op in folded)
        (join,) = _operations(selected, STATE_JOIN)
        assert {operand.value for operand in join.operands} == {
            op.results[0] for op in folded
        }
    else:
        # Serial reads fold as well, each where its load stood in the chain.
        read = {op.operands[0].value for op in folded}
        assert len(read) == 3
        assert read < {state, *(op.results[0] for op in folded)}


@pytest.mark.parametrize(
    "barrier",
    [
        "store i32 42, ptr %p",
        "call void @effect()",
        "%v = load volatile i32, ptr %q",
        "%v = load atomic i32, ptr %q monotonic, align 4",
    ],
)
def test_load_fold_reads_in_front_of_effects(barrier: str) -> None:
    source, function = _prepare(f"""
        declare void @effect()
        define i32 @f(ptr %p, ptr %q, i32 %seed) {{
          %a = load i32, ptr %p
          {barrier}
          %b = load i32, ptr %q
          %x = xor i32 %seed, %a
          %y = xor i32 %x, %b
          ret i32 %y
        }}
    """)
    selected = _select(source, function)
    folded = _operations(selected, I_XOR32rm)
    assert len(folded) == 2
    # The first read remains before the barrier, including an aliasing
    # store: the xor that takes it reads the state its load read.
    state = selected.entry().arguments[0]
    assert sum(op.operands[0].value is state for op in folded) == 1


UNORDERED = """
    declare i32 @side(i32)
    declare void @effect(ptr)
    define i32 @f(ptr %p, ptr %q, i32 %seed) {
    entry:
      %a = load i32, ptr %p
      %b = load i32, ptr %q
      %x = xor i32 %seed, %a
      store i32 %x, ptr %q
      %u = add i32 %b, 1
      store i32 %u, ptr %p
      %c = load i32, ptr %p
      %t = icmp eq i32 %c, 0
      br i1 %t, label %tail, label %other
    tail:
      call void @effect(ptr %q)
      %l = load i32, ptr %q
      %r = tail call i32 @side(i32 %l)
      ret i32 %r
    other:
      %m = load i32, ptr %p
      %n = add i32 %m, %seed
      call void @effect(ptr %p)
      ret i32 %n
    }
"""


def _selected_names(function: MIFunction) -> list[str]:
    return sorted(op.name.name for block in function.blocks for op in block.operations)


def _backwards(body: list[Operation]) -> list[Operation]:
    return body[::-1]


def _rotated(body: list[Operation]) -> list[Operation]:
    middle = len(body) // 2
    return body[middle:] + body[:middle]


def _every_other_first(body: list[Operation]) -> list[Operation]:
    return body[1::2] + body[::2]


@pytest.mark.parametrize("reorder", [_backwards, _rotated, _every_other_first])
def test_selection_does_not_read_the_operation_lists(
    reorder: Callable[[list[Operation]], list[Operation]],
) -> None:
    source, function = _prepare(UNORDERED)
    expected = _selected_names(_select(source, function))
    assert "TAILJMPd64" in expected and "XOR32rm" in expected
    source, function = _prepare(UNORDERED)
    for block in function.blocks:
        block.operations[:-1] = reorder(block.operations[:-1])
    assert _selected_names(_select(source, function)) == expected


def test_sibling_load_fold_checks_unscheduled_dependencies() -> None:
    source, function = _prepare("""
        declare i32 @side()
        define i32 @f(ptr %p, ptr %q) {
          %a = load i32, ptr %p
          %b = load i32, ptr %q
          %called = call i32 @side()
          %x = xor i32 %called, %a
          %y = xor i32 %x, %b
          ret i32 %y
        }
    """)
    a, b = _operations(function, ops.I_Load)
    x, y = _operations(function, ops.I_Xor)
    block = a.block
    # Both consumers appear before the call in the unscheduled operation list,
    # but depend on it. The call consumes both loads' output states.
    block.operations.remove(x)
    block.operations.remove(y)
    index = block.operations.index(b) + 1
    block.operations[index:index] = [x, y]
    selected = _select(source, function)
    assert not _operations(selected, I_XOR32rm)
    assert len(_operations(selected, I_MOV32rm)) == 2


@pytest.mark.parametrize(
    "text",
    [
        "define i32 @f(i32 %x) { %sum = add i32 %x, 7 ret i32 %sum }",
        """
    define void @f(ptr %p) {
      %x = load <4 x i32>, ptr %p
      %sum = add <4 x i32> %x, %x
      store <4 x i32> %sum, ptr %p
      ret void
    }
    """,
    ],
)
def test_rules_receive_original_mir_operations(
    monkeypatch: pytest.MonkeyPatch, text: str
) -> None:
    source, function = _prepare(text)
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


def test_address_terms_are_native_values() -> None:
    source, function = _prepare("""
        define i64 @f(i64 %x, i64 %y) {
          %scaled = shl i64 %y, 2
          %sum = add i64 %x, %scaled
          %result = add i64 %sum, 24
          ret i64 %result
        }
    """)
    first, result = _operations(function, ops.I_Add)
    (shift,) = _operations(function, ops.I_Shl)
    address = match_address(
        result.results[0], source.parent.data_layout, fold_root=True
    )
    assert address.base is first.operands[0].value
    assert address.index is shift.operands[0].value
    assert address.scale == 2
    assert address.address is not None and address.address.offset == 24
    _select(source, function)


@pytest.mark.parametrize(
    "arithmetic,offset",
    [("add i64 %x, 3", 3), ("add i64 3, %x", 3), ("sub i64 %x, 3", -3)],
)
@pytest.mark.parametrize("element,scale", [("i8", 0), ("i64", 3)])
def test_shared_index_constant_folds_into_memory_address(
    arithmetic: str, offset: int, element: str, scale: int
) -> None:
    opcode, operands = arithmetic.split(" ", 1)
    # Rewrite after preparation, whose GEP lowering can distribute an LLVM
    # add before the address matcher gets to see the shared MIR expression.
    source, function = _prepare(f"""
        define i64 @f(ptr %p, i64 %x, ptr %out) {{
          %index = xor {operands}
          store i64 %index, ptr %out
          %address = getelementptr {element}, ptr %p, i64 %index
          %loaded = load i64, ptr %address
          ret i64 %loaded
        }}
    """)
    index_op = _operations(function, ops.I_Xor)[0]
    index_op.name = ops.I_Add if opcode == "add" else ops.I_Sub
    load = _operations(function, ops.I_Load)[0]
    address = match_address(load.operands[0].value, source.parent.data_layout)
    assert address.address is not None and address.address.offset == offset << scale
    assert address.scale == scale
    assert address.index is not None
    # The integer sum still has a non-address consumer. Matching bypasses
    # it locally; it must not rewrite the store or erase the definition.
    store = _operations(function, ops.I_Store)[0]
    assert store.operands[0].value is not address.index
    _select(source, function)


@pytest.mark.parametrize("bits,constant", [(32, 1), (64, 2147483648)])
def test_shared_index_keeps_wrap_and_displacement_limits(
    bits: int, constant: int
) -> None:
    source, function = _prepare(f"""
        define i64 @f(ptr %p, i{bits} %x, ptr %out) {{
          %index = add i{bits} %x, {constant}
          store i{bits} %index, ptr %out
          %address = getelementptr i8, ptr %p, i{bits} %index
          %loaded = load i64, ptr %address
          ret i64 %loaded
        }}
    """)
    load = _operations(function, ops.I_Load)[0]
    address = match_address(load.operands[0].value, source.parent.data_layout)
    assert address.address is None
    _select(source, function)


def test_shared_index_does_not_extend_input_lifetime_into_successor() -> None:
    source, function = _prepare("""
        define i64 @f(ptr %p, i64 %x, ptr %out, i1 %go) {
        entry:
          %index = xor i64 %x, 3
          store i64 %index, ptr %out
          br i1 %go, label %next, label %done
        next:
          %address = getelementptr i8, ptr %p, i64 %index
          %loaded = load i64, ptr %address
          ret i64 %loaded
        done:
          ret i64 0
        }
    """)
    _operations(function, ops.I_Xor)[0].name = ops.I_Add
    load = _operations(function, ops.I_Load)[0]
    address = match_address(load.operands[0].value, source.parent.data_layout)
    assert address.address is None
    store = _operations(function, ops.I_Store)[0]
    index = store.operands[0].value
    assert index is address.base or index is address.index
    _select(source, function)


def test_constant_pointer_expression_expands_to_native_address_terms() -> None:
    source, function = _prepare(
        "@g = internal global i64 0\ndefine ptr @f() { ret ptr @g }"
    )
    (reference,) = _operations(function, ops.I_Global)
    assert isinstance(reference.properties, LLVMSourceProperties)
    constant = PtrAddConstantExpr(
        reference.properties.value, ConstantInt(IntegerType(64), 24)
    )
    reference.name = ops.I_Constant
    reference.properties = LLVMSourceProperties(constant)
    assert lower_x86_mir(function, x86_policy(source))
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    selected = _select(source, function)
    (lea,) = _operations(selected, I_LEA64r)
    address = lea.props(LEA64rProperties).src.address
    assert address is not None
    assert address.symbol_or_stackaddress == "g" and address.offset == 24


@pytest.mark.parametrize(
    "typ, literal, name",
    [
        ("i32", "undef", ARBITRARY),
        ("i32", "poison", ARBITRARY),
        ("double", "undef", ops.I_UndefValue),
        ("double", "poison", ops.I_PoisonValue),
        ("<4 x i32>", "undef", ops.I_UndefValue),
        ("<4 x i32>", "poison", ops.I_PoisonValue),
        ("x86_fp80", "undef", ops.I_UndefValue),
        ("x86_fp80", "poison", ops.I_PoisonValue),
        ("i5", "-3", ops.I_IConst),
        ("i32", "42", ops.I_IConst),
        ("double", "0.0", ops.I_FConst),
        ("double", "1.5", ops.I_Load),
        ("ptr", "null", ops.I_IConst),
        ("ptr", "undef", ARBITRARY),
        ("ptr", "poison", ARBITRARY),
        ("ptr", "@global", ops.I_Global),
        ("i64", "ptrtoint (ptr null to i64)", ops.I_IConst),
        ("i64", "ptrtoint (ptr @global to i64)", ops.I_PtrToInt),
        ("<2 x ptr>", "<ptr @global, ptr null>", ops.I_InsertElement),
        ("<4 x i32>", "<i32 1, i32 undef, i32 poison, i32 4>", ops.I_Constant),
    ],
)
def test_constant_rules_receive_native_operations(
    monkeypatch: pytest.MonkeyPatch, typ: str, literal: str, name: OperationName
) -> None:
    if typ.startswith("<"):
        body = (
            f"define void @f(ptr %out) {{ store {typ} {literal}, ptr %out ret void }}"
        )
    elif typ == "x86_fp80":
        body = (
            f"define double @f() {{ %x = fptrunc x86_fp80 {literal} to double "
            "ret double %x }"
        )
    else:
        body = f"define {typ} @f() {{ ret {typ} {literal} }}"
    source, function = _prepare(f"@global = global i32 0\n{body}")
    if literal == "ptrtoint (ptr null to i64)":
        constant = function.exit().ins[0].operands[1].value.owner
        assert isinstance(constant, Operation) and constant.name is name
        assert constant.props(ops.IConstProperties).value == 0
    else:
        constant = _operations(function, name)[-1]
    original = VALUE_RULES[name]
    seen: list[Operation] = []

    def select(ctx: X86ISel, operation: Operation) -> Value | Forward | None:
        seen.append(operation)
        return original(ctx, operation)

    monkeypatch.setitem(VALUE_RULES, name, select)
    _select(source, function)
    assert constant in seen


@pytest.mark.parametrize(
    "text",
    [
        "@a = external global i8 define void @f(ptr %out) { "
        "store <2 x ptr> <ptr @a, ptr null>, ptr %out ret void }",
        "define {ptr, i32} @f() { ret {ptr, i32} zeroinitializer }",
    ],
)
def test_expanded_null_constants_enter_integer_dispatch(
    monkeypatch: pytest.MonkeyPatch, text: str
) -> None:
    source, function = _prepare(text)
    original = VALUE_RULES[ops.I_IConst]
    seen: list[int] = []

    def select(ctx: X86ISel, operation: Operation) -> Value | Forward | None:
        typ = operation.results[0].type
        if isinstance(typ, LegalizedScalarType) and isinstance(
            typ.source_type, PointerType
        ):
            assert operation.properties == ops.IConstProperties(0)
            seen.append(typ.carrier_bits)
        return original(ctx, operation)

    monkeypatch.setitem(VALUE_RULES, ops.I_IConst, select)
    _select(source, function)
    assert seen and all(bits == 64 for bits in seen)


def test_pointer_load_store_and_phi_use_legalized_values() -> None:
    source, function = _prepare("""
        define ptr @f(ptr %address, ptr %fallback, i1 %condition) {
          %loaded = load ptr, ptr %address
          store ptr null, ptr %address
          br i1 %condition, label %yes, label %no
        yes:
          br label %join
        no:
          br label %join
        join:
          %value = phi ptr [%loaded, %yes], [%fallback, %no]
          ret ptr %value
        }
    """)
    _select(source, function)


@pytest.mark.parametrize("literal", ["undef", "poison"])
def test_freeze_undefined_scalar_read_once_is_an_instance(literal: str) -> None:
    """One read of a freeze of undef in its block is an uncommitted ARBITRARY
    instance there (doc/arbitrary_and_undef.md), not a zero."""
    source, function = _prepare(
        f"define i32 @f() {{ %x = freeze i32 {literal} ret i32 %x }}"
    )
    selected = _select(source, function)
    returned = selected.exit().ins[0].operands[1].value
    assert isinstance(returned.owner, Operation)
    assert returned.owner.name is ARBITRARY
    assert is_arbitrary(returned)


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


@pytest.mark.parametrize("opcode", ["add", "sub", "and", "or", "xor", "mul"])
def test_arithmetic_keeps_narrow_constant_load_width(opcode: str) -> None:
    source, function = _prepare(f"""
        @byte = internal constant i8 7
        define i8 @f(i8 %x) {{
            %y = load i8, ptr @byte
            %r = {opcode} i8 %x, %y
            ret i8 %r
        }}
    """)
    selected = _select(source, function)
    names = [op.name.name for block in selected for op in block]
    if opcode == "mul":
        assert "MOVZX32rm8" in names
        assert "IMUL32rm" not in names
    else:
        assert f"{opcode.upper()}8rm" in names
        assert f"{opcode.upper()}32rm" not in names
        assert "MOVZX32rm8" not in names


def test_selection_copies_materialized_abi_constraints() -> None:
    source, function = _prepare("""
        declare i32 @g(i32)
        define i32 @f(i32 %x) {
          %result = call i32 @g(i32 %x)
          %sum = add i32 %result, 1
          ret i32 %sum
        }
    """)
    (call,) = _operations(function, ops.I_Call)
    # Exercise the MIR boundary contract independently of the original signature.
    entry_type = function.entry().arguments[1].type
    result_type = call.results[0].type
    exit_type = function.exit().arguments[1].type
    assert isinstance(entry_type, RegisterValueType)
    assert isinstance(result_type, RegisterValueType)
    assert isinstance(exit_type, RegisterValueType)
    function.entry().arguments[1].type = replace(
        entry_type, register_constraint=FixedRegisterResult(R_RSI)
    )
    call.results[0].type = replace(
        result_type, register_constraint=FixedRegisterResult(R_RDX)
    )
    function.exit().arguments[1].type = replace(
        exit_type, register_constraint=FixedRegisterResult(R_RCX)
    )
    constraints = operand_constraints(call)
    argument_constraint = FixedRegisterOperand(R_RDI)
    constraints[1] = argument_constraint
    selected = _select(source, function)
    selected_entry_type = selected.entry().arguments[1].type
    selected_exit_type = selected.exit().arguments[1].type
    assert isinstance(selected_entry_type, FixedRegisterResult)
    assert selected_entry_type.register is R_RSI
    assert isinstance(selected_exit_type, FixedRegisterResult)
    assert selected_exit_type.register is R_RCX
    (selected_call,) = _operations(selected, I_CALL64pcrel32)
    assert any(
        isinstance(result.type, FixedRegisterResult) and result.type.register is R_RDX
        for result in selected_call.results
    )
    fixed_operands = [
        constraint
        for constraint in operand_constraints(selected_call)
        if isinstance(constraint, FixedRegisterOperand)
    ]
    assert len(fixed_operands) == 1
    assert fixed_operands[0].expected_register is R_RDI
    assert fixed_operands[0] is not argument_constraint
    argument_constraint.expected_register = R_RAX
    assert fixed_operands[0].expected_register is R_RDI


def test_tail_call_requires_matching_result_and_exit_constraints() -> None:
    source, function = _prepare("""
        declare i32 @g(i32)
        define i32 @f(i32 %x) {
          %result = call i32 @g(i32 %x)
          ret i32 %result
        }
    """)
    typ = function.exit().arguments[1].type
    assert isinstance(typ, RegisterValueType)
    function.exit().arguments[1].type = replace(
        typ, register_constraint=FixedRegisterResult(R_RCX)
    )
    selected = _select(source, function)
    assert len(_operations(selected, I_CALL64pcrel32)) == 1


def test_trap_uses_state_dependency_in_unscheduled_mir() -> None:
    source, function = _prepare("""
        declare void @llvm.trap()
        define void @f() nounwind {
          call void @llvm.trap()
          unreachable
        }
    """)
    (call,) = _operations(function, ops.I_BuiltinCall)
    # Pure operations may intervene in storage order.
    constant = Operation(ops.I_IConst, function.entry(), ops.IConstProperties(1))
    constant.add_result(LegalizedScalarType(IntegerType(32), 32))
    function.entry().operations.insert(
        function.entry().operations.index(call) + 1, constant
    )
    selected = _select(source, function)
    assert (
        len([op for block in selected for op in block if op.name.name == "TRAP"]) == 1
    )
    assert not selected.entry().outs
    assert (
        selected.entry().terminator().operands[0].value is selected.entry().arguments[0]
    )


def test_trap_requires_direct_state_dependency() -> None:
    source, function = _prepare("""
        declare void @llvm.trap()
        define void @f(ptr %out) {
          call void @llvm.trap()
          store i32 1, ptr %out
          unreachable
        }
    """)
    with pytest.raises(ValueError, match="unreachable consuming its state"):
        _select(source, function)
