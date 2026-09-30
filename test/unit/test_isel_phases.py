"""The first legalization and ABI phases preserve generic MIR invariants."""

from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import Operation, OpResult, Value
from ir.mutate import remove_operands
from isel import generic_ops as ops
from isel.abi_extensions import ExtensionKind
from isel.legalize import (
    IntegerLegalizationPolicy,
    legalize_integer_operations,
    legalize_integer_types,
)
from isel.llvm2mir import GeneratedSource, LegalizedIntegerType, LLVMSource, llvm2mir
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mioperation import FixedRegisterResult
from mir.mistate import StateType
from mir.verify import MIVerifyContext, check_function
from x86.abi_phases import ABIPlan, materialize_x86_abi, plan_x86_abi
from x86.gen.registers import R_RAX, R_RDI
from x86.legalize import X86_INTEGER_LEGALIZATION, X86IntegerLegalization


def _check(function: MIFunction) -> None:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def _owner(value: Value) -> Operation:
    assert isinstance(value, OpResult)
    return value.owner


def _skip_add(
    _function: MIFunction, _operation: Operation, _policy: IntegerLegalizationPolicy
) -> bool:
    return False


def test_i5_add_and_register_return() -> None:
    module = parse(StringIO("define i5 @f(i5 %x) { %y = add i5 %x, 7 ret i5 %y }"))
    assert module is not None
    source = module.functions[0]
    function = llvm2mir(source)
    plan_x86_abi(function, source)
    assert isinstance(function.abi_plan, ABIPlan)
    assert legalize_integer_types(function, X86_INTEGER_LEGALIZATION)
    assert legalize_integer_operations(function, X86_INTEGER_LEGALIZATION)
    materialize_x86_abi(function)
    entry = function.entry()
    assert isinstance(entry.arguments[1].type, FixedRegisterResult)
    assert entry.arguments[1].type.register is R_RDI
    assert len([op for op in entry if op.name is ops.I_Add]) == 1
    assert not any(op.name is ops.I_And for op in entry)
    result = next(op for op in entry if op.name is ops.I_Add).results[0]
    assert result.type == LegalizedIntegerType(5, 32)
    exported = _owner(entry.outs[0].operands[1].value)
    assert exported.properties.register is R_RAX
    assert not isinstance(exported.results[0].type, FixedRegisterResult)
    assert any(op.name is ops.I_ABIExport for op in entry)
    _check(function)
    assert not legalize_integer_operations(function, X86_INTEGER_LEGALIZATION)


def test_scalar_call_register_transfers_preserve_state() -> None:
    module = parse(
        StringIO("""
        declare i32 @g(i32)
        define i32 @f(i32 %x) {
          %y = call i32 @g(i32 %x)
          ret i32 %y
        }
    """)
    )
    assert module is not None
    source = module.functions[-1]
    function = llvm2mir(source)
    plan_x86_abi(function, source)
    legalize_integer_types(function, X86_INTEGER_LEGALIZATION)
    legalize_integer_operations(function, X86_INTEGER_LEGALIZATION)
    materialize_x86_abi(function)
    entry = function.entry()
    call = next(op for op in entry if op.name is ops.I_Call)
    assert isinstance(entry.arguments[1].type, FixedRegisterResult)
    assert entry.arguments[1].type.register is R_RDI
    argument_type = call.operands[1].value.type
    assert not isinstance(argument_type, FixedRegisterResult)
    assert _owner(call.operands[1].value).properties.register is R_RDI
    assert isinstance(call.results[0].type, FixedRegisterResult)
    assert call.results[0].type.register is R_RAX
    assert isinstance(call.operands[-1].value.type, StateType)
    assert isinstance(call.results[-1].type, StateType)
    assert len([op for op in entry if op.name is ops.I_ABIImport]) == 2
    assert len([op for op in entry if op.name is ops.I_ABIExport]) == 2
    _check(function)
    before = len(entry.operations)
    materialize_x86_abi(function)
    assert len(entry.operations) == before


def test_unsupported_builtin_call_stays_generic() -> None:
    module = parse(
        StringIO("""
        declare void @llvm.assume(i1)
        define void @f(i1 %condition) {
          call void @llvm.assume(i1 %condition)
          ret void
        }
    """)
    )
    assert module is not None
    source = module.functions[-1]
    function = llvm2mir(source)
    plan_x86_abi(function, source)
    plan = function.abi_plan
    assert isinstance(plan, ABIPlan)
    assert not plan.calls
    materialize_x86_abi(function)
    call = next(op for op in function.entry() if op.name is ops.I_Call)
    assert not isinstance(call.operands[1].value.type, FixedRegisterResult)
    assert not any(op.name is ops.I_ABIExport for op in function.entry())
    _check(function)


def test_i5_memory_accesses_use_bytes_and_normalize_store() -> None:
    module = parse(
        StringIO("""
        define i1 @f(ptr %src, ptr %dst) {
          %value = load i5, ptr %src
          store i5 %value, ptr %dst
          %negative = icmp slt i5 %value, 0
          ret i1 %negative
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    legalize_integer_types(function, X86_INTEGER_LEGALIZATION)
    legalize_integer_operations(function, X86_INTEGER_LEGALIZATION)
    block = function.entry()
    load = next(op for op in block if op.name is ops.I_Load)
    store = next(op for op in block if op.name is ops.I_Store)
    compare = next(op for op in block if op.name is ops.I_ICmp)
    assert isinstance(load.properties, GeneratedSource)
    assert load.properties.memory_bits == 8
    assert isinstance(store.properties, GeneratedSource)
    assert store.properties.memory_bits == 8
    assert _owner(store.operands[0].value).name is ops.I_And
    assert isinstance(compare.properties, GeneratedSource)
    assert compare.properties.operation_bits == 32
    assert _owner(compare.operands[0].value).name is ops.I_SExt
    assert _owner(compare.operands[1].value).name is ops.I_Constant
    _check(function)


def test_native_i8_comparison_uses_byte_width_without_extension() -> None:
    module = parse(
        StringIO("define i1 @f(i8 %x, i8 %y) { %c = icmp ult i8 %x, %y ret i1 %c }")
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    legalize_integer_types(function, X86_INTEGER_LEGALIZATION)
    legalize_integer_operations(function, X86_INTEGER_LEGALIZATION)
    compare = next(op for op in function.entry() if op.name is ops.I_ICmp)
    assert isinstance(compare.properties, GeneratedSource)
    assert compare.properties.operation_bits == 8
    assert not any(op.name is ops.I_ZExt for op in function.entry())
    _check(function)


def test_unsigned_comparison_extends_at_consumer() -> None:
    module = parse(
        StringIO("""
        define i1 @f(i5 %x) {
          %sum = add i5 %x, 1
          %small = icmp ult i5 %sum, 7
          ret i1 %small
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    legalize_integer_types(function, X86_INTEGER_LEGALIZATION)
    legalize_integer_operations(function, X86_INTEGER_LEGALIZATION)
    compare = next(op for op in function.entry() if op.name is ops.I_ICmp)
    assert _owner(compare.operands[0].value).name is ops.I_ZExt
    assert not any(op.name is ops.I_And for op in function.entry())
    _check(function)


def test_target_can_override_one_legalizer() -> None:
    module = parse(
        StringIO("""
        define i1 @f(i5 %x) {
          %sum = add i5 %x, 1
          %small = icmp ult i5 %sum, 7
          ret i1 %small
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    legalize_integer_types(function, X86_INTEGER_LEGALIZATION)
    policy = X86IntegerLegalization()
    policy.set_legalizer(ops.I_Add, _skip_add)
    legalize_integer_operations(function, policy)
    add = next(op for op in function.entry() if op.name is ops.I_Add)
    compare = next(op for op in function.entry() if op.name is ops.I_ICmp)
    assert isinstance(add.properties, LLVMSource)
    assert isinstance(compare.properties, GeneratedSource)
    _check(function)


def test_binary_handler_asserts_operand_shape() -> None:
    module = parse(StringIO("define i5 @f(i5 %x) { %y = add i5 %x, 1 ret i5 %y }"))
    assert module is not None
    function = llvm2mir(module.functions[0])
    add = next(op for op in function.entry() if op.name is ops.I_Add)
    remove_operands(add, 1, 1)
    legalize_integer_types(function, X86_INTEGER_LEGALIZATION)
    with pytest.raises(AssertionError):
        legalize_integer_operations(function, X86_INTEGER_LEGALIZATION)


@pytest.mark.parametrize("bits", [24, 128])
def test_unsupported_memory_access_stays_generic(bits: int) -> None:
    module = parse(
        StringIO(
            f"define i{bits} @f(ptr %p) {{ %v = load i{bits}, ptr %p ret i{bits} %v }}"
        )
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    legalize_integer_types(function, X86_INTEGER_LEGALIZATION)
    assert not legalize_integer_operations(function, X86_INTEGER_LEGALIZATION)
    load = next(op for op in function.entry() if op.name is ops.I_Load)
    assert isinstance(load.properties, LLVMSource)
    _check(function)


def test_abi_extensions_are_planned_and_materialized() -> None:
    module = parse(
        StringIO("""
        declare zeroext i8 @g(i8 zeroext)
        define signext i8 @f(i8 signext %x, i8 %y) {
          %r = call zeroext i8 @g(i8 zeroext %y)
          ret i8 %x
        }
    """)
    )
    assert module is not None
    source = module.functions[-1]
    function = llvm2mir(source)
    plan_x86_abi(function, source)
    plan = function.abi_plan
    assert isinstance(plan, ABIPlan)
    assert plan.entry_extensions[0] is not None
    assert plan.entry_extensions[0].kind is ExtensionKind.SIGN
    assert plan.return_extension is not None
    assert plan.return_extension.kind is ExtensionKind.SIGN
    legalize_integer_types(function, X86_INTEGER_LEGALIZATION)
    legalize_integer_operations(function, X86_INTEGER_LEGALIZATION)
    materialize_x86_abi(function)
    entry = function.entry()
    call = next(op for op in entry if op.name is ops.I_Call)
    # The unannotated %y needs an extension for the call's zeroext argument.
    call_export = _owner(call.operands[1].value)
    assert call_export.name is ops.I_ABIExport
    assert _owner(call_export.operands[0].value).name is ops.I_ZExt
    # The incoming %x already has the required sign extension for the return.
    ret_export = _owner(entry.outs[0].operands[1].value)
    assert ret_export.name is ops.I_ABIExport
    assert _owner(ret_export.operands[0].value).name is ops.I_ABIImport
    _check(function)


def test_return_signext_is_inserted_when_input_has_no_guarantee() -> None:
    module = parse(StringIO("define signext i8 @f(i8 %x) { ret i8 %x }"))
    assert module is not None
    source = module.functions[0]
    function = llvm2mir(source)
    plan_x86_abi(function, source)
    legalize_integer_types(function, X86_INTEGER_LEGALIZATION)
    materialize_x86_abi(function)
    legalize_integer_operations(function, X86_INTEGER_LEGALIZATION)
    exported = _owner(function.entry().outs[0].operands[1].value)
    assert exported.name is ops.I_ABIExport
    assert _owner(exported.operands[0].value).name is ops.I_SExt
    _check(function)


def test_signed_comparison_uses_matching_abi_import_guarantee() -> None:
    module = parse(
        StringIO("""
        define i1 @f(i5 signext %x) {
          %negative = icmp slt i5 %x, 0
          ret i1 %negative
        }
    """)
    )
    assert module is not None
    source = module.functions[0]
    function = llvm2mir(source)
    plan_x86_abi(function, source)
    legalize_integer_types(function, X86_INTEGER_LEGALIZATION)
    materialize_x86_abi(function)
    legalize_integer_operations(function, X86_INTEGER_LEGALIZATION)
    compare = next(op for op in function.entry() if op.name is ops.I_ICmp)
    assert _owner(compare.operands[0].value).name is ops.I_ABIImport
    assert not any(op.name is ops.I_SExt for op in function.entry())
    _check(function)


@pytest.mark.parametrize(
    "attribute", ["byval(i64)", "sret(i64)", "inreg", "nest", "swifterror"]
)
def test_abi_changing_parameter_attributes_stay_generic(attribute: str) -> None:
    module = parse(
        StringIO(f"""
        declare void @g(ptr {attribute})
        define void @f(ptr {attribute} %p) {{
          call void @g(ptr %p)
          ret void
        }}
    """)
    )
    assert module is not None
    source = module.functions[-1]
    function = llvm2mir(source)
    plan_x86_abi(function, source)
    plan = function.abi_plan
    assert isinstance(plan, ABIPlan)
    assert plan.function is None
    assert not plan.calls  # Declaration attributes also apply to direct calls.
    materialize_x86_abi(function)
    assert not plan.entry_materialized and not plan.returns_materialized
    assert not any(
        op.name in (ops.I_ABIImport, ops.I_ABIExport) for op in function.entry()
    )
    _check(function)


def test_variadic_calls_and_fastcc_definition_stay_generic() -> None:
    module = parse(
        StringIO("""
        declare i32 @printf(ptr, ...)
        define fastcc i32 @f(ptr %format) {
          %r = call i32 (ptr, ...) @printf(ptr %format, double 1.0)
          ret i32 %r
        }
    """)
    )
    assert module is not None
    source = module.functions[-1]
    function = llvm2mir(source)
    plan_x86_abi(function, source)
    plan = function.abi_plan
    assert isinstance(plan, ABIPlan)
    assert plan.function is None and not plan.calls
    materialize_x86_abi(function)
    assert not any(op.name is ops.I_ABIExport for op in function.entry())
    _check(function)


def test_direct_call_inherits_declaration_extensions() -> None:
    module = parse(
        StringIO("""
        declare signext i8 @g(i8 zeroext)
        define signext i8 @f(i8 %x) {
          %r = call i8 @g(i8 %x)
          ret i8 %r
        }
    """)
    )
    assert module is not None
    source = module.functions[-1]
    function = llvm2mir(source)
    plan_x86_abi(function, source)
    legalize_integer_types(function, X86_INTEGER_LEGALIZATION)
    materialize_x86_abi(function)
    plan = function.abi_plan
    assert isinstance(plan, ABIPlan)
    call = next(op for op in function.entry() if op.name is ops.I_Call)
    assert plan.calls[call].materialized
    assert plan.entry_materialized and plan.returns_materialized
    exported = _owner(call.operands[1].value)
    assert _owner(exported.operands[0].value).name is ops.I_ZExt
    imports = [op for op in function.entry() if op.name is ops.I_ABIImport]
    assert imports[-1].properties.extension.kind is ExtensionKind.SIGN
    # The declared return guarantee satisfies our outgoing signext contract.
    assert not any(op.name is ops.I_SExt for op in function.entry())
    assert not function.entry().terminator().operands
    _check(function)


def test_partial_materialization_records_each_boundary() -> None:
    module = parse(
        StringIO("""
        declare void @g(i64, i64, i64, i64, i64, i64, i64)
        define i64 @f(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g) {
          call void @g(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g)
          ret i64 %a
        }
    """)
    )
    assert module is not None
    source = module.functions[-1]
    function = llvm2mir(source)
    plan_x86_abi(function, source)
    materialize_x86_abi(function)
    plan = function.abi_plan
    assert isinstance(plan, ABIPlan)
    assert plan.materialized and not plan.entry_materialized
    assert plan.returns_materialized
    assert all(not call.materialized for call in plan.calls.values())
    _check(function)


@pytest.mark.parametrize("bits", [1, 5, 8, 16, 32, 64])
def test_binary_legalization_records_width_and_drops_poison_flags(bits: int) -> None:
    module = parse(
        StringIO(f"""
        define i{bits} @f(i{bits} %a, i{bits} %b) {{
          %sum = add nsw nuw i{bits} %a, %b
          %result = xor i{bits} %sum, %b
          ret i{bits} %result
        }}
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    legalize_integer_types(function, X86_INTEGER_LEGALIZATION)
    assert legalize_integer_operations(function, X86_INTEGER_LEGALIZATION)
    for operation in function.entry():
        if operation.name in (ops.I_Add, ops.I_Xor):
            assert isinstance(operation.properties, GeneratedSource)
            assert operation.properties.operation_bits == (32 if bits <= 32 else 64)
            assert operation.properties.flags == 0
    assert not any(op.name is ops.I_And for op in function.entry())
    assert not legalize_integer_operations(function, X86_INTEGER_LEGALIZATION)
    _check(function)
