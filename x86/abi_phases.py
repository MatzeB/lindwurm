"""Plan x86 ABI locations from LLVM types and expose simple register boundaries.

This is the first slice of ABI conversion. Register-only scalar functions,
ordinary calls, and returns gain explicit fixed-register values. Calls still
carry their original state operand/result. Stack arguments, aggregates,
variadics, invokes, and special calling conventions remain generic.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import Block, Operation, Value
from isel import generic_ops as ops
from isel.abi_extensions import ABIExtension, ExtensionKind
from isel.cconv import CallingConvention
from isel.legalize import extend_before
from isel.llvm2mir import LLVMSource
from llvm_ir.attributes import Attribute
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import Call, TailCallKind
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    typ_double,
    typ_float,
    typ_void,
)
from llvm_ir.types import Type as LLVMType
from llvm_ir.values import Value as LLVMValue
from mir.mifunction import MIFunction
from mir.mioperation import FixedRegisterResult
from target.registers import Register

from .cconv import decide_calling_conv
from .legalize import X86_INTEGER_LEGALIZATION


@dataclass(slots=True)
class ABIPlan:
    function: CallingConvention | None
    source: Function = field(repr=False)
    entry_extensions: tuple[ABIExtension | None, ...] = ()
    return_extension: ABIExtension | None = None
    calls: dict[Operation, ABICallPlan] = field(default_factory=dict)
    materialized: bool = False


@dataclass(slots=True)
class ABICallPlan:
    convention: CallingConvention
    argument_extensions: tuple[ABIExtension | None, ...]
    return_extension: ABIExtension | None


@dataclass(slots=True, frozen=True)
class ABITransfer:
    register: Register
    extension: ABIExtension | None = None


def _scalar_type(typ: LLVMType) -> bool:
    return (
        (isinstance(typ, IntegerType) and typ.bits <= 64)
        or isinstance(typ, PointerType)
        or typ in (typ_float, typ_double, typ_void)
    )


def _extension(typ: LLVMType, attributes: tuple[Attribute, ...]) -> ABIExtension | None:
    if not isinstance(typ, IntegerType):
        return None
    kinds = {attribute.name for attribute in attributes if not attribute.is_string}
    if "signext" in kinds and "zeroext" in kinds:
        raise ValueError("ABI value cannot be both signext and zeroext")
    kind = (
        ExtensionKind.SIGN
        if "signext" in kinds
        else ExtensionKind.ZERO
        if "zeroext" in kinds
        else None
    )
    extent = X86_INTEGER_LEGALIZATION.abi_extension_bits(typ.bits)
    if kind is None or extent is None:
        return None
    return ABIExtension(kind, typ.bits, extent)


def plan_x86_abi(function: MIFunction, source: Function) -> None:
    """Classify boundaries before value types lose their source ABI identity."""
    function_type = source.value_type
    assert isinstance(function_type, FunctionType)
    convention = None
    if (
        not function_type.variable_arguments
        and all(_scalar_type(typ) for typ in function_type.parameter_types)
        and _scalar_type(function_type.return_type)
    ):
        convention = decide_calling_conv(function_type, for_call=False)
    plan = ABIPlan(
        convention,
        source,
        tuple(_extension(arg.type, arg.attributes) for arg in source.arguments),
        _extension(function_type.return_type, source.return_attributes),
    )
    for block in function:
        for operation in block:
            if operation.name is not ops.I_Call:
                continue
            origin = operation.properties
            if not isinstance(origin, LLVMSource) or not isinstance(origin.value, Call):
                continue
            call = origin.value
            target = call.operands[Call.OP_target]
            if (
                call.bundles
                or call.forwards_variadic_arguments
                or call.tail_kind is not TailCallKind.NONE
                or call.calling_convention != 0
                or not _scalar_type(call.type)
                or not all(_scalar_type(arg.type) for arg in call.arguments)
                or (isinstance(target, GlobalValue) and target.name.startswith("llvm."))
            ):
                continue
            plan.calls[operation] = ABICallPlan(
                decide_calling_conv(
                    call.function_type,
                    for_call=True,
                    argument_types=[arg.type for arg in call.arguments],
                ),
                tuple(
                    _extension(
                        arg.type,
                        call.argument_attributes[index]
                        if index < len(call.argument_attributes)
                        else (),
                    )
                    for index, arg in enumerate(call.arguments)
                ),
                _extension(call.type, call.return_attributes),
            )
    function.abi_plan = plan


def _import_after(
    block: Block,
    anchor: Operation,
    source: Value,
    register: Register,
    extension: ABIExtension | None,
) -> Value:
    previous_uses = tuple(source.uses)
    original_type = source.type
    source.type = FixedRegisterResult(register)
    operation = Operation(ops.I_ABIImport, block, ABITransfer(register, extension))
    operation.add_operand(source)
    result = operation.add_result(original_type)
    block.operations.insert(block.operations.index(anchor) + 1, operation)
    for use in previous_uses:
        use.set(result)
    return result


def _export_before(
    block: Block,
    anchor: Operation,
    source: Value,
    register: Register,
    extension: ABIExtension | None,
    origin: LLVMValue,
) -> Value:
    if extension is not None:
        source = extend_before(
            anchor, source, extension.kind, extension.extent_bits, origin
        )
    operation = Operation(ops.I_ABIExport, block, ABITransfer(register, extension))
    operation.add_operand(source)
    result = operation.add_result(FixedRegisterResult(register))
    block.operations.insert(block.operations.index(anchor), operation)
    return result


def _entry_registers(function: MIFunction, plan: ABIPlan) -> None:
    convention = plan.function
    assert convention is not None
    entry = function.entry()
    if len(convention.argument_locations) != len(entry.arguments) - 1 or any(
        isinstance(location, int) for location in convention.argument_locations
    ):
        return
    for argument, location, extension in zip(
        entry.arguments[1:],
        convention.argument_locations,
        plan.entry_extensions,
        strict=True,
    ):
        assert isinstance(location, Register)
        previous_uses = tuple(argument.uses)
        original_type = argument.type
        argument.type = FixedRegisterResult(location)
        operation = Operation(ops.I_ABIImport, entry, ABITransfer(location, extension))
        operation.add_operand(argument)
        result = operation.add_result(original_type)
        entry.operations.insert(0, operation)
        for use in previous_uses:
            use.set(result)


def _returns(function: MIFunction, plan: ABIPlan) -> None:
    convention = plan.function
    assert convention is not None
    if len(convention.return_values) != 1:
        return
    exit_block = function.exit()
    if len(exit_block.arguments) != 2:
        return
    register = convention.return_values[0]
    for edge in exit_block.ins:
        if len(edge.operands) != 2 or edge.source.terminator().name is not ops.I_Return:
            return
    for edge in exit_block.ins:
        terminator = edge.source.terminator()
        value = edge.operands[1].value
        source = terminator.properties
        assert isinstance(source, LLVMSource)
        exported = _export_before(
            edge.source,
            terminator,
            value,
            register,
            plan.return_extension,
            source.value,
        )
        edge.operands[1].set(exported)
    exit_block.arguments[1].type = FixedRegisterResult(register)


def _calls(plan: ABIPlan) -> None:
    for call, call_plan in plan.calls.items():
        convention = call_plan.convention
        source = call.properties
        assert isinstance(source, LLVMSource) and isinstance(source.value, Call)
        llvm_call = source.value
        if (
            len(convention.return_values) > 1
            or any(isinstance(loc, int) for loc in convention.argument_locations)
            or len(call.operands) < 1 + len(llvm_call.arguments)
        ):
            continue
        for index, (register, extension) in enumerate(
            zip(
                convention.argument_locations,
                call_plan.argument_extensions,
                strict=True,
            ),
            start=1,
        ):
            assert isinstance(register, Register)
            value = call.operands[index].value
            exported = _export_before(
                call.block,
                call,
                value,
                register,
                extension,
                llvm_call.arguments[index - 1],
            )
            call.operands[index].set(exported)
        if convention.return_values and call.results:
            _import_after(
                call.block,
                call,
                call.results[0],
                convention.return_values[0],
                call_plan.return_extension,
            )


def materialize_x86_abi(function: MIFunction) -> None:
    """Insert explicit fixed-register transfers for the supported ABI subset."""
    plan = function.abi_plan
    if not isinstance(plan, ABIPlan):
        raise ValueError("ABI locations must be planned before materialization")
    if plan.materialized:
        return
    if plan.function is not None:
        _entry_registers(function, plan)
        _returns(function, plan)
    _calls(plan)
    plan.materialized = True
