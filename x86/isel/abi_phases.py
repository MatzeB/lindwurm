"""Plan x86 ABI locations from LLVM types and expose simple register boundaries.

This is the first slice of ABI conversion. Register-only scalar functions,
ordinary calls, and returns receive register constraints directly on their
arguments, operands and results. Semantic types and incoming extension facts
remain attached to values; only required extensions introduce operations. Calls
keep their original state operand/result. Stack arguments, aggregates, variadics,
invokes, `musttail` calls and the calling conventions `supported_convention()`
does not know remain generic.

The extensions that `signext` and `zeroext` ask of an argument or a result do
not depend on that: they are planned and inserted for every call, invoke and
return, whatever its locations, since LLVM compiles the other side to rely on
them. An `i16 signext` -5 arrives as the 32 bits 0xfffffffb in a register and
in a stack slot alike.
"""

from __future__ import annotations

from dataclasses import dataclass, field, replace

from ir.ir import INVALID_BLOCK, Operation, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.calling_convention import CallingConvention
from isel.extensions import Extension, ExtensionKind
from isel.generic_ops import CallProperties, LegalizedScalarType, LLVMValueType
from isel.legalize import extend_before
from isel.wide_integers import check_wide_integers_lowered
from llvm_ir.attributes import Attribute
from llvm_ir.function import Function
from llvm_ir.instructions import TailCallKind
from llvm_ir.target import is_darwin
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    typ_double,
    typ_float,
    typ_void,
)
from llvm_ir.types import Type as LLVMType
from mir.mifunction import MIFunction
from mir.mioperation import FixedRegisterOperand, FixedRegisterResult
from mir.registers import Register

from ..calling_convention import decide_calling_conv, supported_convention
from ..gen.registers import R_RAX
from .legalize import X86_SCALAR_LEGALIZATION


@dataclass(slots=True)
class ABIPlan:
    function: CallingConvention | None
    entry_extensions: tuple[Extension | None, ...] = ()
    return_extension: Extension | None = None
    calls: dict[Operation, ABICallPlan] = field(default_factory=dict)
    # What every call and invoke with such an argument has to extend, by
    # argument; `calls` has only those whose registers are planned here.
    argument_extensions: dict[Operation, tuple[Extension | None, ...]] = field(
        default_factory=dict
    )
    # What the result of a call or invoke promises.
    result_extensions: dict[Operation, Extension] = field(default_factory=dict)
    # Whether materialization ran; individual boundaries may remain generic.
    materialized: bool = False
    entry_materialized: bool = False
    returns_materialized: bool = False


@dataclass(slots=True)
class ABICallPlan:
    convention: CallingConvention
    materialized: bool = False


def _scalar_type(typ: LLVMType) -> bool:
    return (
        (isinstance(typ, IntegerType) and typ.bits <= 64)
        or isinstance(typ, PointerType)
        or typ in (typ_float, typ_double, typ_void)
    )


# These boundaries use the full ABI classifier, even with scalar LLVM types.
# nest uses that path to add the fixed R10 argument alongside ordinary arguments.
_UNSUPPORTED_ATTRIBUTES = frozenset(
    {
        "byval",
        "byref",
        "sret",
        "nest",
        "swifterror",
        "swiftself",
        "swiftasync",
        "inalloca",
        "preallocated",
        "returned",
    }
)


def _supported_attributes(attributes: tuple[Attribute, ...]) -> bool:
    return not any(
        not attr.is_string and attr.name in _UNSUPPORTED_ATTRIBUTES
        for attr in attributes
    )


def call_argument_types(call: Operation) -> list[LLVMType]:
    """The types a call passes its arguments as. An operand has its type but
    for an extended narrow integer, which is 32 bits wide by then: that one
    has its parameter's type, as preserve_none chooses registers by width."""
    types = [g.value_type(argument) for argument in g.call_arguments(call)]
    parameters = g.call_properties(call).function_type.parameter_types
    # A variadic call has more arguments than parameters.
    for index, parameter in enumerate(parameters):
        if (
            isinstance(parameter, IntegerType)
            and parameter.bits < 32
            and isinstance(types[index], IntegerType)
        ):
            types[index] = parameter
    return types


def call_argument_attributes(call: Operation, index: int) -> tuple[Attribute, ...]:
    all_attributes = g.call_properties(call).argument_attributes
    attributes = all_attributes[index] if index < len(all_attributes) else ()
    target = g.payload(call.operands[0].value)
    if isinstance(target, Function) and index < len(target.arguments):
        attributes += target.arguments[index].attributes
    return attributes


def _call_return_attributes(call: Operation) -> tuple[Attribute, ...]:
    target = g.payload(call.operands[0].value)
    return g.call_properties(call).return_attributes + (
        target.return_attributes if isinstance(target, Function) else ()
    )


def _extension(typ: LLVMType, attributes: tuple[Attribute, ...]) -> Extension | None:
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
    extent = X86_SCALAR_LEGALIZATION.abi_extension_bits(typ.bits)
    if kind is None or extent is None:
        return None
    return Extension(kind, typ.bits, extent)


def _return_extension(
    typ: LLVMType,
    attributes: tuple[Attribute, ...],
    *,
    darwin: bool,
) -> Extension | None:
    """What a `signext`/`zeroext` result promises, after LLVM's x86
    getTypeForExtReturn: outside Darwin, the ABI does not extend `i8` and
    `i16` results at all, and an `i1` only to 8 bits; Darwin extends `i8` and
    `i16` to 32 bits for code relying on clang's old behaviour. A function
    extends its `i1` result to 8 bits as llc does, which a `setcc` gives
    alone (`_returned_condition_byte()`); a caller relies on as much."""
    extension = _extension(typ, attributes)
    if extension is None:
        return None
    if extension.source_bits == 1:
        return Extension(extension.kind, 1, 8)
    if extension.source_bits in (8, 16) and not darwin:
        return None
    return extension


def plan_x86_abi(function: MIFunction) -> None:
    """Classify boundaries before value types lose their source ABI identity,
    from the signature of the function's declaration. Wide integers have to
    be lowered by then: a boundary of a type the plan does not know is
    silently left unplanned (doc/passes.md, "Order before selection")."""
    check_wide_integers_lowered(function, "plan_x86_abi")
    source = g.function_declaration(function)
    function_type = source.value_type
    assert isinstance(function_type, FunctionType)
    target = function.target
    darwin = is_darwin(
        target.triple.encode()
        if target is not None
        else source.parent.target_triple
        if source.parent
        else b""
    )
    convention = None
    if (
        supported_convention(source.calling_convention, for_call=False)
        and not function_type.variable_arguments
        and all(_supported_attributes(arg.attributes) for arg in source.arguments)
        and _supported_attributes(source.return_attributes)
        and all(_scalar_type(typ) for typ in function_type.parameter_types)
        and _scalar_type(function_type.return_type)
    ):
        convention = decide_calling_conv(
            function_type, for_call=False, convention=source.calling_convention
        )
    plan = ABIPlan(
        convention,
        tuple(_extension(arg.type, arg.attributes) for arg in source.arguments),
        _return_extension(
            function_type.return_type,
            source.return_attributes,
            darwin=darwin,
        ),
    )
    for block in function:
        for operation in block:
            if operation.name not in (ops.I_Call, ops.I_Invoke):
                continue
            call = operation
            extensions = tuple(
                _extension(g.value_type(arg), call_argument_attributes(call, index))
                for index, arg in enumerate(g.call_arguments(call))
            )
            if any(extension is not None for extension in extensions):
                plan.argument_extensions[call] = extensions
            result_extension = _return_extension(
                g.call_properties(call).function_type.return_type,
                _call_return_attributes(call),
                darwin=darwin,
            )
            if result_extension is not None:
                plan.result_extensions[call] = result_extension
            if (
                operation.name is not ops.I_Call
                or g.call_properties(call).bundles
                or g.call_properties(call).forwards_variadic_arguments
                or g.call_properties(call).function_type.variable_arguments
                or not _supported_attributes(_call_return_attributes(call))
                or any(
                    not _supported_attributes(call_argument_attributes(call, index))
                    for index in range(len(g.call_arguments(call)))
                )
                # `tail` and `notail` are hints; a musttail call needs its
                # own lowering.
                or g.call_properties(call).tail_kind is TailCallKind.MUSTTAIL
                or not supported_convention(
                    g.call_properties(call).calling_convention, for_call=True
                )
                or not _scalar_type(g.call_properties(call).function_type.return_type)
                or not all(
                    _scalar_type(g.value_type(arg)) for arg in g.call_arguments(call)
                )
            ):
                continue
            plan.calls[operation] = ABICallPlan(
                decide_calling_conv(
                    g.call_properties(call).function_type,
                    for_call=True,
                    argument_types=[
                        g.value_type(arg) for arg in g.call_arguments(call)
                    ],
                    convention=g.call_properties(call).calling_convention,
                ),
            )
    function.abi_plan = plan


def _constrain_result(
    value: Value,
    register: Register,
    extension: Extension | None = None,
) -> None:
    typ = value.type
    assert isinstance(typ, (LLVMValueType, LegalizedScalarType))
    value.type = replace(
        typ, register_constraint=FixedRegisterResult(register), extension=extension
    )


def _entry_registers(function: MIFunction, plan: ABIPlan) -> bool:
    convention = plan.function
    assert convention is not None
    entry = function.entry()
    if len(convention.argument_locations) != len(entry.arguments) - 1 or any(
        not isinstance(location, Register) for location in convention.argument_locations
    ):
        return False
    for argument, location, extension in zip(
        entry.arguments[1:],
        convention.argument_locations,
        plan.entry_extensions,
        strict=True,
    ):
        assert isinstance(location, Register)
        _constrain_result(argument, location, extension)
    return True


def _returns(function: MIFunction, plan: ABIPlan) -> bool:
    convention = plan.function
    assert convention is not None
    if not convention.return_values:
        return True
    if len(convention.return_values) != 1:
        return False
    exit_block = function.exit()
    if len(exit_block.arguments) != 2:
        return False
    register = convention.return_values[0]
    for edge in exit_block.ins:
        if len(edge.operands) != 2 or edge.source.terminator().name is not ops.I_Return:
            return False
    _constrain_result(exit_block.arguments[1], register)
    return True


def _extend_arguments(plan: ABIPlan) -> None:
    """Extend what calls and invokes send, as their attributes ask."""
    for call, extensions in plan.argument_extensions.items():
        assert call.block is not INVALID_BLOCK, "ABI call plan is stale"
        for index, extension in enumerate(extensions, start=1):
            if extension is None:
                continue
            operand = call.operands[index]
            operand.set(
                extend_before(
                    call.block, operand.value, extension.kind, extension.extent_bits
                )
            )


def _declare_results(plan: ABIPlan) -> None:
    """Give the results of calls and invokes the extension they arrive with."""
    for call, extension in plan.result_extensions.items():
        typ = call.results[0].type
        assert isinstance(typ, (LLVMValueType, LegalizedScalarType))
        call.results[0].type = replace(typ, extension=extension)


def _extend_result(function: MIFunction, plan: ABIPlan) -> None:
    """Extend what the function returns, as its attributes ask. Nothing may
    come between a `musttail` call and its return; the callee has the same
    contract."""
    extension = plan.return_extension
    if extension is None:
        return
    exit_block = function.exit()
    if len(exit_block.arguments) == 2:
        # A narrow integer comes back in RAX whatever the arguments are. The
        # register marks the boundary, which takes the extended carrier.
        _constrain_result(exit_block.arguments[1], R_RAX)
    for edge in exit_block.ins:
        if edge.source.terminator().name is not ops.I_Return:
            continue
        _, operand = edge.operands
        owner = operand.value.owner
        if (
            isinstance(owner, Operation)
            and owner.name is ops.I_Call
            and g.call_properties(owner).tail_kind is TailCallKind.MUSTTAIL
        ):
            continue
        operand.set(
            extend_before(
                edge.source, operand.value, extension.kind, extension.extent_bits
            )
        )


def _calls(plan: ABIPlan) -> None:
    for call, call_plan in plan.calls.items():
        if call_plan.materialized:
            continue
        assert call.block is not INVALID_BLOCK, "ABI call plan is stale"
        convention = call_plan.convention
        if (
            len(convention.return_values) > 1
            or any(
                not isinstance(loc, Register) for loc in convention.argument_locations
            )
            or len(call.operands) < 1 + len(g.call_arguments(call))
        ):
            continue
        properties = call.props(CallProperties)
        constraints = properties.operand_constraints
        # Parsed generic MIR has explicit unconstrained operand entries.
        assert all(constraint is None for constraint in constraints)
        if not constraints:
            constraints.extend([None] * len(call.operands))
        for index, register in enumerate(convention.argument_locations, start=1):
            assert isinstance(register, Register)
            constraints[index] = FixedRegisterOperand(register)
        if convention.return_values:
            assert call.results
            _constrain_result(
                call.results[0],
                convention.return_values[0],
                plan.result_extensions.get(call),
            )
        call_plan.materialized = True


def materialize_x86_abi(function: MIFunction) -> None:
    """Assign register constraints and insert required outgoing extensions."""
    plan = function.abi_plan
    if not isinstance(plan, ABIPlan):
        raise ValueError("ABI locations must be planned before materialization")
    if plan.materialized:
        return
    if plan.function is not None:
        plan.entry_materialized = _entry_registers(function, plan)
    _extend_arguments(plan)
    _declare_results(plan)
    _extend_result(function, plan)
    _calls(plan)
    if plan.function is not None:
        plan.returns_materialized = _returns(function, plan)
    plan.materialized = True
