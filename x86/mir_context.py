"""Self-contained x86 MIR captures: signatures, policy, and ABI boundaries.

The optional MIR context contains typed objects, arrays and scalar values.
Source records are LLVM declarations only, never an LLVM function body. ABI
locations are explicit because legalization may already have extended call
operands. This is a testing format, not a stable cross-version interchange ABI.
"""

from __future__ import annotations

from dataclasses import fields, replace
from enum import Enum
from io import StringIO
from typing import Any

from ir.ir import Operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.abi_extensions import ABIExtension, ExtensionKind
from isel.cconv import CallingConvention
from isel.generic_ops import DEFAULT_GLOBAL_ATTRIBUTES, LLVMSource
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue, GlobalVariable
from llvm_ir.linkage import Linkage
from llvm_ir.module import Module
from llvm_ir.types import PointerType
from llvm_parse.parser import parse
from llvm_print.print import (
    print_context,
    print_function,
    print_global_variable,
    print_struct_body,
    print_struct_type_name,
)
from mir.data import DataValue, data_string
from mir.mifunction import MIFunction, get_value_name
from mir.parse import ParseError
from target.registers import Register
from x86.gen import registers
from x86.gen.features import X86Feature
from x86.isel.abi_phases import ABICallPlan, ABIPlan
from x86.policy import X86Policy, x86_policy

_REGISTERS = {
    value.name: value
    for value in vars(registers).values()
    if isinstance(value, Register)
}


def _object(value: DataValue) -> dict[str, Any]:
    if not isinstance(value, dict):
        raise ValueError("expected a context object")
    return value


def _list(data: dict[str, DataValue], key: str) -> list[str]:
    value = data.get(key, [])
    if not isinstance(value, list) or any(not isinstance(v, str) for v in value):
        raise ValueError(f"context '{key}' must be a string array")
    return [v for v in value if isinstance(v, str)]


def _signature(source: Function) -> Function:
    stub = Function(
        type=source.type,
        name=source.name,
        linkage=Linkage.EXTERNAL,
        value_type=source.value_type,
        arguments=source.arguments,
        return_attributes=source.return_attributes,
        attributes=tuple(
            a for group in source.attribute_groups for a in group.attributes
        )
        + source.attributes,
    )
    stub.calling_convention = source.calling_convention
    module = Module(
        "mir",
        data_layout=source.parent.data_layout,
        target_triple=source.parent.target_triple,
    )
    module.add_global(stub)
    return stub


def _declaration(source: Function) -> str:
    stub = _signature(source)
    out = StringIO()
    print_function(print_context(out), stub)
    return out.getvalue().strip()


def _policy_data(policy: X86Policy, source: Function) -> dict[str, Any]:
    result = {}
    baseline = x86_policy(_signature(source))
    for f in fields(policy):
        value = getattr(policy, f.name)
        if value == getattr(baseline, f.name):
            continue
        if isinstance(value, X86Feature):
            value = [feature.name for feature in X86Feature if feature in value]
        elif isinstance(value, Enum):
            value = value.name
        result[f.name] = value
    return result


def _read_policy(value: DataValue, source: Function) -> X86Policy:
    if not isinstance(value, dict):
        raise ValueError("context policy must be an object")
    data: dict[str, Any] = dict(value)
    if "features" in data:
        features = X86Feature(0)
        for name in data["features"]:
            features |= X86Feature[name]
        data["features"] = features
    baseline = x86_policy(source)
    for key in data:
        default = getattr(baseline, key)
        if key != "features" and isinstance(default, Enum):
            data[key] = type(default)[data[key]]
    return replace(baseline, **data)


def _extension_data(extension: ABIExtension | None) -> object:
    return (
        [extension.kind.value, extension.source_bits, extension.extent_bits]
        if extension is not None
        else None
    )


def _read_extension(data: Any) -> ABIExtension | None:
    return ABIExtension(ExtensionKind(data[0]), data[1], data[2]) if data else None


def _convention_data(convention: CallingConvention | None) -> object:
    if convention is None:
        return None
    return {
        "arguments": [r.name for r in convention.arguments],
        "returns": [r.name for r in convention.return_values],
        "callee_saves": [r.name for r in convention.callee_saves],
        "clobbers": convention.clobbers,
        "locations": [
            r.name if isinstance(r, Register) else r
            for r in convention.argument_locations
        ],
    }


def _read_convention(data: Any) -> CallingConvention | None:
    if data is None:
        return None
    return CallingConvention(
        [_REGISTERS[name] for name in data["arguments"]],
        [_REGISTERS[name] for name in data["returns"]],
        [_REGISTERS[name] for name in data["callee_saves"]],
        data["clobbers"],
        [
            _REGISTERS[value] if isinstance(value, str) else value
            for value in data["locations"]
        ],
    )


def _call_key(call: Operation) -> str:
    # Calls always have a state or value result; no unstable instruction indexes.
    return get_value_name(call.results[0])


def _abi_data(plan: ABIPlan) -> dict[str, Any]:
    return {
        "function": _convention_data(plan.function),
        "entry_extensions": [_extension_data(e) for e in plan.entry_extensions],
        "return_extension": _extension_data(plan.return_extension),
        "materialized": plan.materialized,
        "entry_materialized": plan.entry_materialized,
        "returns_materialized": plan.returns_materialized,
        "calls": {
            _call_key(call): {
                "convention": _convention_data(p.convention),
                "argument_extensions": [
                    _extension_data(e) for e in p.argument_extensions
                ],
                "return_extension": _extension_data(p.return_extension),
                "materialized": p.materialized,
            }
            for call, p in plan.calls.items()
        },
    }


def capture_context(
    function: MIFunction,
    source: Function,
    policy: X86Policy,
) -> None:
    """Attach a fresh context immediately before writing a captured function."""
    declarations: dict[str, str] = {}
    for block in function:
        for operation in block:
            if operation.name is ops.I_Global and operation.results:
                target = g.payload(operation.results[0])
                if isinstance(target, Function) and target.name != source.name:
                    declarations[target.name] = _declaration(target)
    metadata: dict[str, DataValue] = {
        "version": 1,
        "source": _declaration(source),
        "data_layout": source.parent.data_layout.decode(),
        "target_triple": source.parent.target_triple.decode(),
        "policy": _policy_data(policy, source),
    }
    if source.parent.struct_types:
        out = StringIO()
        context = print_context(out)
        for typ in source.parent.struct_types:
            print_struct_type_name(context, typ)
            out.write(" = type ")
            if typ.opaque:
                out.write("opaque")
            else:
                print_struct_body(context, typ)
            out.write("\n")
        metadata["types"] = out.getvalue()
    if declarations:
        metadata["declarations"] = "\n".join(declarations.values())
    reserved = source.parent.symbols.keys() - declarations.keys() - {source.name}
    if reserved:
        # Pool naming consults the module namespace, including unused globals.
        # Only their names are needed, not initializers or other function bodies.
        metadata["reserved_symbols"] = list[DataValue](sorted(reserved))
    if isinstance(function.abi_plan, ABIPlan):
        metadata["abi"] = _abi_data(function.abi_plan)
    if function.defined_values:
        metadata["defined_values"] = list[DataValue](
            sorted(get_value_name(v) for v in function.defined_values)
        )
    if function.constant_pool:
        out = StringIO()
        for constant in function.constant_pool:
            if not isinstance(constant, GlobalVariable):
                raise ValueError("cannot capture a non-LLVM constant pool entry")
            print_global_variable(print_context(out), constant)
        metadata["constant_pool"] = out.getvalue()
    function.capture_metadata = metadata


def restore_context(function: MIFunction) -> None:
    """Restore target facts after the parser has resolved SSA references."""
    metadata = function.capture_metadata
    if metadata.get("version") != 1:
        raise ParseError("unsupported MIR context version")
    if {"start_before", "start_occurrence"} & metadata.keys():
        raise ParseError("pass boundaries belong in RUN options, not MIR context")
    try:
        module = parse(
            StringIO(
                "\n".join(
                    (
                        data_string(metadata, "types"),
                        data_string(metadata, "source"),
                        data_string(metadata, "declarations"),
                        data_string(metadata, "constant_pool"),
                    )
                )
            )
        )
        if module is None:
            raise ValueError("invalid source declarations")
        module.data_layout = data_string(metadata, "data_layout").encode()
        module.target_triple = data_string(metadata, "target_triple").encode()
        source = module.functions[0]
        function.source_signature = source
        function.policy = _read_policy(metadata["policy"], source)
        function.constant_pool = [
            g for g in module.globals if isinstance(g, GlobalVariable)
        ]
        values = {
            get_value_name(v): v
            for block in function
            for v in (*block.arguments, *(v for op in block for v in op.results))
        }
        function.defined_values = {
            values[name] for name in _list(metadata, "defined_values")
        }
        for block in function:
            for operation in block:
                if operation.name is ops.I_Global and operation.results:
                    target = g.payload(operation.results[0])
                    name = getattr(target, "name", None)
                    if name in module.symbols:
                        resolved = module.symbols[name]
                        # The declaration supplies signature facts; the MIR global
                        # payload retains visibility, linkage and relocation facts.
                        for key in DEFAULT_GLOBAL_ATTRIBUTES:
                            setattr(resolved, key, getattr(target, key))
                        operation.properties = LLVMSource(resolved)
        # MIR-owned constants are not source-module symbols. Keep the same
        # namespace that pool interning saw before the capture.
        for constant in function.constant_pool:
            assert isinstance(constant, GlobalVariable)
            module.symbols.pop(constant.name, None)
        for name in _list(metadata, "reserved_symbols"):
            module.symbols.setdefault(
                name,
                GlobalValue(
                    type=PointerType(0),
                    name=name,
                    linkage=Linkage.EXTERNAL,
                ),
            )
        if "abi" not in metadata:
            return
        data = _object(metadata["abi"])
        plan = ABIPlan(
            _read_convention(data["function"]),
            source,
            tuple(_read_extension(e) for e in data["entry_extensions"]),
            _read_extension(data["return_extension"]),
            materialized=data["materialized"],
            entry_materialized=data["entry_materialized"],
            returns_materialized=data["returns_materialized"],
        )
        for name, call_data in data["calls"].items():
            call = values[name].owner
            if not isinstance(call, Operation) or call.name is not ops.I_Call:
                raise ValueError(f"ABI call '{name}' does not name a call")
            convention = _read_convention(call_data["convention"])
            if convention is None:
                raise ValueError("a call requires a convention")
            plan.calls[call] = ABICallPlan(
                convention,
                tuple(_read_extension(e) for e in call_data["argument_extensions"]),
                _read_extension(call_data["return_extension"]),
                call_data["materialized"],
            )
        function.abi_plan = plan
    except (AttributeError, KeyError, TypeError, ValueError, IndexError) as error:
        raise ParseError(f"invalid MIR context: {error}") from error
