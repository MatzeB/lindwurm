"""The first legalization and ABI phases preserve generic MIR invariants."""

from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import Operation, Value
from ir.mutate import remove_operands
from isel import generic_ops as ops
from isel import matchers as g
from isel.extensions import ExtensionKind
from isel.generic_ops import (
    LegalizedScalarType,
    LLVMSourceProperties,
    LLVMValueType,
)
from isel.generic_print import print_context, print_type
from isel.legalize import (
    ScalarLegalizationContext,
    known_extended,
    legalize_scalar_operations,
    legalize_scalar_types,
)
from isel.phases import GenericPhase
from isel.rewrite import RewriteRule
from llvm_ir.constants import Constant, ConstantFP, ConstantInt, UndefValue
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType, PointerType, typ_double
from llvm_parse.parser import parse
from mir.arbitrary import ARBITRARY, ArbitraryProperties
from mir.mifunction import MIFunction
from mir.mioperation import FixedRegisterOperand, RegisterValueType, operand_constraints
from mir.mistate import StateType
from mir.registers import Register
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86.dialect import X86_DIALECT
from x86.gen.registers import R_RAX, R_RDI, R_RSI
from x86.isel.abi_phases import ABIPlan, materialize_x86_abi, plan_x86_abi
from x86.isel.legalize import (
    X86_SCALAR_LEGALIZATION,
    X86_SCALAR_RULES,
    X86ScalarLegalization,
)
from x86.passes import PHASE_STAGES


def _check(function: MIFunction) -> None:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def _check_skipped_wide_lowering(function: MIFunction, opcode: str) -> None:
    """The same standalone input is invalid if resumed after wide lowering."""
    assert function.generic_phase is None
    function.generic_phase = GenericPhase.SCALAR_CARRIERS
    function.phase_stages = PHASE_STAGES
    ctx = MIVerifyContext(scalar_policy=X86_SCALAR_LEGALIZATION)
    check_function(ctx, function)
    assert any(
        f"g.{opcode} in phase SCALAR_CARRIERS" in error
        and "lower_wide_integers" in error
        for error in ctx.errors
    ), ctx.errors


def _owner(value: Value) -> Operation:
    assert isinstance(value.owner, Operation)
    return value.owner


def _register(value: Value) -> Register | None:
    typ = value.type
    assert isinstance(typ, RegisterValueType)
    return (
        typ.register_constraint.register
        if typ.register_constraint is not None
        else None
    )


def _call_register(call: Operation, index: int) -> Register:
    constraint = operand_constraints(call)[index + 1]
    assert isinstance(constraint, FixedRegisterOperand)
    return constraint.expected_register


def _keep_add(_ctx: ScalarLegalizationContext, _operation: Operation) -> bool:
    """Handle an add by leaving it, ahead of the generic binary rule."""
    return True


class _LayoutPointerPolicy(X86ScalarLegalization):
    def pointer_carrier_bits(
        self, source_type: PointerType, layout: DataLayout
    ) -> int | None:
        return layout.pointer_size_bits(source_type.address_space_id)


def test_pointer_carriers_preserve_logical_types_and_edge_values() -> None:
    module = parse(
        StringIO("""
        define ptr @f(ptr %p, i1 %condition) {
          br i1 %condition, label %yes, label %no
        yes:
          %bits = ptrtoint ptr %p to i64
          %roundtrip = inttoptr i64 %bits to ptr
          br label %join
        no:
          %loaded = load ptr, ptr %p
          br label %join
        join:
          %value = phi ptr [%roundtrip, %yes], [%loaded, %no]
          %isnull = icmp eq ptr %value, null
          ret ptr %value
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    pointers = [
        value
        for block in function
        for value in [
            *block.arguments,
            *(result for op in block for result in op.results),
        ]
        if isinstance(value.type, LLVMValueType)
        and isinstance(value.type.llvm_type, PointerType)
    ]
    assert pointers
    assert legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    for value in pointers:
        assert value.type == LegalizedScalarType(PointerType(0), 64)
        assert g.value_type(value) == PointerType(0)
        assert g.pointer_address_space(value) == 0
        assert not known_extended(value, ExtensionKind.ZERO, 64)
    legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    compare = next(op for block in function for op in block if op.name is ops.I_ICmp)
    assert compare.props(ops.CompareProperties).operation_bits is None
    for block in function:
        for edge in block.outs:
            for argument, operand in zip(
                edge.dest.arguments, edge.operands, strict=True
            ):
                assert argument.type == operand.value.type
    assert not legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    printed = StringIO()
    print_type(print_context(printed), pointers[0].type)
    assert printed.getvalue() == ":i64<ptr>"
    _check(function)


@pytest.mark.parametrize(
    "address_space, pointer_bits, index_bits",
    [(0, 64, 32), (3, 32, 16)],
)
def test_pointer_policy_uses_pointer_width_and_preserves_address_space(
    address_space: int, pointer_bits: int, index_bits: int
) -> None:
    source_type = PointerType(address_space)
    typ = "ptr" if address_space == 0 else f"ptr addrspace({address_space})"
    module = parse(StringIO(f"define {typ} @f({typ} %p) {{ ret {typ} %p }}"))
    assert module is not None
    layout = DataLayout(
        f"e-p{address_space}:{pointer_bits}:{pointer_bits}:{pointer_bits}:{index_bits}".encode()
    )
    function = llvm2mir(module.functions[0], layout=layout)
    policy = _LayoutPointerPolicy()
    assert legalize_scalar_types(function, policy)
    argument = function.entry().arguments[1]
    assert argument.type == LegalizedScalarType(source_type, pointer_bits)
    assert g.pointer_address_space(argument) == address_space
    assert layout.index_size_bits(address_space) == index_bits
    printed = StringIO()
    print_type(print_context(printed), argument.type)
    assert printed.getvalue() == f":i{pointer_bits}<{typ}>"
    _check(function)


@pytest.mark.parametrize("address_space, pointer_bits", [(0, 32), (3, 64)])
def test_x86_leaves_unsupported_pointer_representations_generic(
    address_space: int, pointer_bits: int
) -> None:
    typ = "ptr" if address_space == 0 else f"ptr addrspace({address_space})"
    module = parse(StringIO(f"define {typ} @f({typ} %p) {{ ret {typ} %p }}"))
    assert module is not None
    layout = DataLayout(f"e-p{address_space}:{pointer_bits}:{pointer_bits}".encode())
    function = llvm2mir(module.functions[0], layout=layout)
    assert not legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    argument = function.entry().arguments[1]
    assert isinstance(argument.type, LLVMValueType)
    assert argument.type.llvm_type == PointerType(address_space)


def test_i5_add_and_register_return() -> None:
    module = parse(StringIO("define i5 @f(i5 %x) { %y = add i5 %x, 7 ret i5 %y }"))
    assert module is not None
    source = module.functions[0]
    function = llvm2mir(source)
    plan_x86_abi(function)
    assert isinstance(function.abi_plan, ABIPlan)
    assert legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    assert legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    materialize_x86_abi(function)
    entry = function.entry()
    assert _register(entry.arguments[1]) is R_RDI
    assert len([op for op in entry if op.name is ops.I_Add]) == 1
    assert not any(op.name is ops.I_And for op in entry)
    result = next(op for op in entry if op.name is ops.I_Add).results[0]
    assert result.type == LegalizedScalarType(IntegerType(5), 32)
    assert entry.outs[0].operands[1].value is result
    assert _register(function.exit().arguments[1]) is R_RAX
    assert entry.arguments[1].type == LegalizedScalarType(IntegerType(5), 32)
    _check(function)
    assert not legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)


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
    plan_x86_abi(function)
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    materialize_x86_abi(function)
    entry = function.entry()
    call = next(op for op in entry if op.name is ops.I_Call)
    assert _register(entry.arguments[1]) is R_RDI
    assert call.operands[1].value is entry.arguments[1]
    assert _call_register(call, 0) is R_RDI
    assert _register(call.results[0]) is R_RAX
    assert call.results[0].type == LegalizedScalarType(IntegerType(32), 32)
    assert entry.outs[0].operands[1].value is call.results[0]
    assert _register(function.exit().arguments[1]) is R_RAX
    assert isinstance(call.operands[-1].value.type, StateType)
    assert isinstance(call.results[-1].type, StateType)
    assert [op.name for op in entry] == [ops.I_Global, ops.I_Call, ops.I_Return]
    _check(function)
    before = len(entry.operations)
    materialize_x86_abi(function)
    assert len(entry.operations) == before


@pytest.mark.parametrize("types_first", [False, True])
def test_abi_constraints_preserve_types_extension_facts_and_ssa(
    types_first: bool,
) -> None:
    module = parse(
        StringIO("""
        target triple = "x86_64-apple-macosx"
        declare signext i8 @g(i8 signext, i8 signext)
        define signext i8 @f(i8 signext %x) {
          %result = call i8 @g(i8 %x, i8 %x)
          ret i8 %result
        }
    """)
    )
    assert module is not None
    source = module.functions[-1]
    function = llvm2mir(source)
    entry = function.entry()
    original_operations = set(entry.operations)
    call = next(op for op in entry if op.name is ops.I_Call)
    argument = entry.arguments[1]
    result = call.results[0]
    plan_x86_abi(function)
    if types_first:
        legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    materialize_x86_abi(function)
    _check(function)
    if not types_first:
        legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    assert set(entry.operations) == original_operations
    assert call.operands[1].value is argument
    assert call.operands[2].value is argument
    assert _register(argument) is R_RDI
    assert _call_register(call, 0) is R_RDI
    assert _call_register(call, 1) is R_RSI
    assert entry.outs[0].operands[1].value is result
    assert _register(result) is R_RAX
    for value in (argument, result):
        assert value.type == LegalizedScalarType(IntegerType(8), 32)
        assert known_extended(value, ExtensionKind.SIGN, 32)
        assert not known_extended(value, ExtensionKind.ZERO, 32)
    printed = StringIO()
    print_type(print_context(printed, X86_DIALECT), argument.type)
    assert printed.getvalue() == ":i32<i8>[x.rdi,signext=32]"
    _check(function)


def test_generic_call_constraints_are_verified() -> None:
    module = parse(
        StringIO("""
        declare void @g(i32)
        define void @f(i32 %x) { call void @g(i32 %x) ret void }
    """)
    )
    assert module is not None
    source = module.functions[-1]
    function = llvm2mir(source)
    plan_x86_abi(function)
    materialize_x86_abi(function)
    call = next(op for op in function.entry() if op.name is ops.I_Call)
    constraints = operand_constraints(call)
    constraints.pop()
    context = MIVerifyContext()
    check_function(context, function)
    assert any("Number of constraints" in error for error in context.errors)
    constraints.append(None)
    call.operands[1].set(function.entry().arguments[0])
    context = MIVerifyContext()
    check_function(context, function)
    assert any("value is not a register value" in error for error in context.errors)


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
    plan_x86_abi(function)
    plan = function.abi_plan
    assert isinstance(plan, ABIPlan)
    assert not plan.calls
    materialize_x86_abi(function)
    call = next(op for op in function.entry() if op.name is ops.I_BuiltinCall)
    assert not operand_constraints(call)
    assert call.operands[0].value is function.entry().arguments[1]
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
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    block = function.entry()
    load = next(op for op in block if op.name is ops.I_Load)
    store = next(op for op in block if op.name is ops.I_Store)
    compare = next(op for op in block if op.name is ops.I_ICmp)
    assert load.props(ops.MemoryAccessProperties).memory_bits == 8
    assert store.props(ops.MemoryAccessProperties).memory_bits == 8
    assert _owner(store.operands[0].value).name is ops.I_And
    assert compare.props(ops.CompareProperties).operation_bits == 32
    assert _owner(compare.operands[0].value).name is ops.I_SExt
    assert _owner(compare.operands[1].value).name is ops.I_IConst
    _check(function)


@pytest.mark.parametrize(
    "bits, literal, expected, zero_extended, sign_extended",
    [
        (1, 1, 1, True, False),
        (5, 31, -1, False, True),
        (5, 7, 7, True, True),
        (8, 255, -1, False, True),
        (16, 65535, -1, False, True),
        # A legal type has nothing above its bits in its 32-bit register.
        (32, 4294967295, -1, True, True),
    ],
)
def test_integer_constants_have_no_llvm_payload(
    bits: int,
    literal: int,
    expected: int,
    zero_extended: bool,
    sign_extended: bool,
) -> None:
    module = parse(StringIO(f"define i{bits} @f() {{ ret i{bits} {literal} }}"))
    assert module is not None
    function = llvm2mir(module.functions[0])
    constant = next(op for op in function.entry() if op.name is ops.I_IConst)
    assert constant.properties == ops.IConstProperties(expected)
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    # The carrier is the result's type; the definition stays as it is.
    assert not legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    assert constant.name is ops.I_IConst
    assert constant.properties == ops.IConstProperties(expected)
    value = constant.results[0]
    # What the 32-bit carrier holds above the source bits.
    assert known_extended(value, ExtensionKind.ZERO, 32) is zero_extended
    assert known_extended(value, ExtensionKind.SIGN, 32) is sign_extended
    assert not legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    _check(function)


@pytest.mark.parametrize("literal", ["undef", "poison", "null"])
@pytest.mark.parametrize("address_space", [0, 3])
def test_pointer_constants_follow_target_type_legalization(
    literal: str, address_space: int
) -> None:
    typ = "ptr" if address_space == 0 else f"ptr addrspace({address_space})"
    module = parse(StringIO(f"define {typ} @f() {{ ret {typ} {literal} }}"))
    assert module is not None
    function = llvm2mir(module.functions[0])
    constant = next(
        op
        for op in function.entry()
        if op.name in (ops.I_Constant, ops.I_UndefValue, ops.I_PoisonValue)
    )
    original_name = constant.name
    value = constant.results[0]
    assert legalize_scalar_types(function, X86_SCALAR_LEGALIZATION) is (
        address_space == 0
    )
    assert legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION) is (
        address_space == 0
    )
    if address_space == 0:
        assert value.type == LegalizedScalarType(PointerType(0), 64)
        if literal == "null":
            assert constant.name is ops.I_IConst
            assert constant.properties == ops.IConstProperties(0)
            assert g.int_constant(value) == 0
        else:
            assert constant.name is ARBITRARY
            assert isinstance(constant.properties, ArbitraryProperties)
            assert constant.properties.register_class is None
            assert g.is_undef_or_poison(value)
    else:
        assert constant.name is original_name
        assert isinstance(value.type, LLVMValueType)
    assert g.pointer_address_space(value) == address_space
    assert not legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    _check(function)


@pytest.mark.parametrize("literal", ["undef", "poison"])
@pytest.mark.parametrize("bits", [1, 5, 32, 64, 128])
def test_undefined_integer_legalization(literal: str, bits: int) -> None:
    module = parse(StringIO(f"define i{bits} @f() {{ ret i{bits} {literal} }}"))
    assert module is not None
    function = llvm2mir(module.functions[0])
    constant = next(
        op
        for op in function.entry()
        if op.name in (ops.I_UndefValue, ops.I_PoisonValue)
    )
    original_name = constant.name
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    assert legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION) is (bits <= 64)
    if bits <= 64:
        assert constant.name is ARBITRARY
        assert constant.results[0].type == LegalizedScalarType(
            IntegerType(bits), 32 if bits <= 32 else 64
        )
        assert isinstance(constant.properties, ArbitraryProperties)
        assert constant.properties.register_class is None
    else:
        assert constant.name is original_name
    assert not legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    _check(function)
    if bits == 128:
        _check_skipped_wide_lowering(function, literal)


def test_native_i8_comparison_uses_byte_width_without_extension() -> None:
    module = parse(
        StringIO("define i1 @f(i8 %x, i8 %y) { %c = icmp ult i8 %x, %y ret i1 %c }")
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    compare = next(op for op in function.entry() if op.name is ops.I_ICmp)
    assert compare.props(ops.CompareProperties).operation_bits == 8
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
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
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
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    policy = X86ScalarLegalization(
        (RewriteRule(_keep_add, operations=(ops.I_Add,)), *X86_SCALAR_RULES)
    )
    legalize_scalar_operations(function, policy)
    add = next(op for op in function.entry() if op.name is ops.I_Add)
    compare = next(op for op in function.entry() if op.name is ops.I_ICmp)
    assert add.props(ops.BinOpProperties).operation_bits is None
    assert compare.props(ops.CompareProperties).operation_bits is not None
    _check(function)


def test_binary_handler_asserts_operand_shape() -> None:
    module = parse(StringIO("define i5 @f(i5 %x) { %y = add i5 %x, 1 ret i5 %y }"))
    assert module is not None
    function = llvm2mir(module.functions[0])
    add = next(op for op in function.entry() if op.name is ops.I_Add)
    remove_operands(add, 1, 1)
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    with pytest.raises(AssertionError):
        legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)


@pytest.mark.parametrize("bits", [24, 128])
def test_unsupported_memory_access_stays_generic(bits: int) -> None:
    module = parse(
        StringIO(
            f"define i{bits} @f(ptr %p) {{ %v = load i{bits}, ptr %p ret i{bits} %v }}"
        )
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    assert not legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    load = next(op for op in function.entry() if op.name is ops.I_Load)
    assert load.props(ops.MemoryAccessProperties).memory_bits is None
    _check(function)
    if bits == 128:
        _check_skipped_wide_lowering(function, "load")


def test_abi_extensions_are_planned_and_materialized() -> None:
    module = parse(
        StringIO("""
        target triple = "x86_64-apple-macosx"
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
    plan_x86_abi(function)
    plan = function.abi_plan
    assert isinstance(plan, ABIPlan)
    assert plan.entry_extensions[0] is not None
    assert plan.entry_extensions[0].kind is ExtensionKind.SIGN
    assert plan.return_extension is not None
    assert plan.return_extension.kind is ExtensionKind.SIGN
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    materialize_x86_abi(function)
    entry = function.entry()
    call = next(op for op in entry if op.name is ops.I_Call)
    # The unannotated %y needs an extension for the call's zeroext argument.
    assert _owner(call.operands[1].value).name is ops.I_ZExt
    assert _call_register(call, 0) is R_RDI
    # The incoming %x already has the required sign extension for the return.
    assert entry.outs[0].operands[1].value is entry.arguments[1]
    assert _register(function.exit().arguments[1]) is R_RAX
    _check(function)


def test_return_signext_is_inserted_when_input_has_no_guarantee() -> None:
    module = parse(
        StringIO("""
        target triple = "x86_64-apple-macosx"
        define signext i8 @f(i8 %x) { ret i8 %x }
    """)
    )
    assert module is not None
    source = module.functions[0]
    function = llvm2mir(source)
    plan_x86_abi(function)
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    materialize_x86_abi(function)
    legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    extension = _owner(function.entry().outs[0].operands[1].value)
    assert extension.name is ops.I_SExt
    _check(function)


def test_signed_comparison_uses_matching_entry_guarantee() -> None:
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
    plan_x86_abi(function)
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    materialize_x86_abi(function)
    legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    compare = next(op for op in function.entry() if op.name is ops.I_ICmp)
    assert compare.operands[0].value is function.entry().arguments[1]
    assert not any(op.name is ops.I_SExt for op in function.entry())
    _check(function)


@pytest.mark.parametrize("attribute", ["byval(i64)", "sret(i64)", "nest", "swifterror"])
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
    plan_x86_abi(function)
    plan = function.abi_plan
    assert isinstance(plan, ABIPlan)
    assert plan.function is None
    assert not plan.calls  # Declaration attributes also apply to direct calls.
    materialize_x86_abi(function)
    assert not plan.entry_materialized and not plan.returns_materialized
    assert _register(function.entry().arguments[1]) is None
    assert all(not operand_constraints(op) for op in function.entry())
    _check(function)


def test_variadic_calls_stay_generic_in_a_fastcc_definition() -> None:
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
    plan_x86_abi(function)
    plan = function.abi_plan
    assert isinstance(plan, ABIPlan)
    # fastcc boundaries are C ones on x86-64; the variadic call is not planned.
    assert plan.function is not None and not plan.calls
    materialize_x86_abi(function)
    _check(function)


def test_direct_call_inherits_declaration_extensions() -> None:
    module = parse(
        StringIO("""
        target triple = "x86_64-apple-macosx"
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
    plan_x86_abi(function)
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    materialize_x86_abi(function)
    plan = function.abi_plan
    assert isinstance(plan, ABIPlan)
    call = next(op for op in function.entry() if op.name is ops.I_Call)
    assert plan.calls[call].materialized
    assert plan.entry_materialized and plan.returns_materialized
    assert _owner(call.operands[1].value).name is ops.I_ZExt
    typ = call.results[0].type
    assert isinstance(typ, LegalizedScalarType)
    assert typ.extension is not None
    assert typ.extension.kind is ExtensionKind.SIGN
    assert function.entry().outs[0].operands[1].value is call.results[0]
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
    plan_x86_abi(function)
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
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    assert legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    for operation in function.entry():
        if operation.name in (ops.I_Add, ops.I_Xor):
            assert operation.props(ops.BinOpProperties).operation_bits == (
                32 if bits <= 32 else 64
            )
            assert operation.props(ops.BinOpProperties).flags == 0
    assert not any(op.name is ops.I_And for op in function.entry())
    assert not legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    _check(function)


@pytest.mark.parametrize(
    ("triple", "typ", "callee_bits", "caller_bits"),
    [
        ("x86_64-unknown-linux-gnu", "i8", None, None),
        ("x86_64-unknown-linux-gnu", "i16", None, None),
        ("x86_64-unknown-linux-gnu", "i1", 8, 8),
        ("x86_64-apple-macosx", "i8", 32, 32),
        ("x86_64-apple-macosx", "i1", 8, 8),
    ],
)
def test_return_extensions_follow_llvm_outside_darwin(
    triple: str, typ: str, callee_bits: int | None, caller_bits: int | None
) -> None:
    # LLVM's x86 getTypeForExtReturn: only Darwin extends i8/i16 results, and
    # an i1 result is extended to 8 bits, by the function as by its callers.
    module = parse(
        StringIO(f"""
        target triple = "{triple}"
        declare signext {typ} @g()
        define signext {typ} @f() {{
          %r = call signext {typ} @g()
          ret {typ} %r
        }}
    """)
    )
    assert module is not None
    source = module.functions[-1]
    function = llvm2mir(source)
    plan_x86_abi(function)
    plan = function.abi_plan
    assert isinstance(plan, ABIPlan)
    returned = plan.return_extension
    assert (returned.extent_bits if returned else None) == callee_bits
    (call,) = plan.calls
    received = plan.result_extensions.get(call)
    assert (received.extent_bits if received else None) == caller_bits


@pytest.mark.parametrize(
    "constant",
    [
        ConstantInt(type=IntegerType(32), value=7),
        ConstantFP(type=typ_double, bits=0x3FF8000000000000),
        UndefValue(type=IntegerType(32)),
    ],
)
def test_verifier_rejects_scalar_constant_payloads(constant: Constant) -> None:
    module = parse(StringIO("define i32 @f() { ret i32 7 }"))
    assert module is not None
    function = llvm2mir(module.functions[0])
    definition = next(op for op in function.entry() if op.name is ops.I_IConst)
    definition.name = ops.I_Constant
    definition.properties = LLVMSourceProperties(constant)
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert any("have their own opcodes" in error for error in ctx.errors)
