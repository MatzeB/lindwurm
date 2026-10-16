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

from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import (
    DEFAULT_GLOBAL_ATTRIBUTES,
    LegalizedScalarType,
    LLVMSource,
    LLVMValueType,
)
from llvm_ir.attributes import Attribute
from llvm_ir.function import Argument, Function
from llvm_ir.globals import GlobalValue, GlobalVariable
from llvm_ir.linkage import Linkage
from llvm_ir.module import Module
from llvm_ir.types import FunctionType, PointerType, Type, typ_void
from llvm_parse.parser import parse
from llvm_print.print import (
    print_context,
    print_function,
    print_global_variable,
    print_struct_body,
    print_struct_type_name,
)
from mir.data import DataValue, data_string
from mir.exceptions import FunctionExceptions
from mir.mifunction import MIFunction, prepare_value_names
from mir.mioperation import MIOperationName
from mir.mistate import StateType
from mir.parse import ParseError
from x86.gen.features import X86Feature
from x86.isel.legalize import pool_name_prefix
from x86.policy import (
    DEFAULT_POLICY,
    X86Policy,
    decide_frame_pointer,
    subtarget_features,
    x86_policy,
)


def _object(value: DataValue) -> dict[str, Any]:
    if not isinstance(value, dict):
        raise ValueError("expected a context object")
    return value


def _list(data: dict[str, DataValue], key: str) -> list[str]:
    value = data.get(key, [])
    if not isinstance(value, list) or any(not isinstance(v, str) for v in value):
        raise ValueError(f"context '{key}' must be a string array")
    return [v for v in value if isinstance(v, str)]


def _read_exceptions(value: DataValue) -> FunctionExceptions | None:
    """`{personality: "...", type_infos: ["...", null]}`, the function's
    exception table facts (mir/exceptions.py)."""
    if value is None:
        return None
    if not isinstance(value, dict):
        raise ValueError("context 'exceptions' must be an object")
    personality = value.get("personality")
    infos = value.get("type_infos", [])
    if not isinstance(personality, str) or not isinstance(infos, list):
        raise ValueError("context 'exceptions' needs a personality and type infos")
    if any(info is not None and not isinstance(info, str) for info in infos):
        raise ValueError("context 'exceptions' type infos are symbols or null")
    return FunctionExceptions(
        personality,
        tuple(info for info in infos if info is None or isinstance(info, str)),
    )


def _signature(source: Function) -> Function:
    stub = Function(
        type=source.type,
        name=source.name,
        linkage=Linkage.EXTERNAL,
        value_type=source.value_type,
        arguments=[
            Argument(type=arg.type, number=arg.number, attributes=arg.attributes)
            for arg in source.arguments
        ],
        return_attributes=source.return_attributes,
        attributes=tuple(
            a for group in source.attribute_groups for a in group.attributes
        )
        + source.attributes,
    )
    stub.calling_convention = source.calling_convention
    # Runtime callees synthesized during lowering have no source module.
    # A declaration needs only its signature; the capture's file-level target
    # restores layout/triple when this detached callee is parsed again.
    parent = source._parent
    module = Module(
        "mir",
        data_layout=parent.data_layout if parent is not None else b"",
        target_triple=parent.target_triple if parent is not None else b"",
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
    baseline = x86_policy(_policy_baseline(source))
    source_attributes = set(source.attributes)
    for group in source.attribute_groups:
        source_attributes.update(group.attributes)
    has_feature_override = any(
        attribute.name == "target-features" for attribute in source_attributes
    )
    for f in fields(policy):
        value = getattr(policy, f.name)
        if value == getattr(baseline, f.name):
            continue
        if f.name == "features" and not has_feature_override:
            # CPU and tuning feature sets are derived from their names.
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
    baseline = x86_policy(_policy_baseline(source))
    if "features" not in data and {"target_cpu", "tune_cpu"} & data.keys():
        data["features"] = subtarget_features(
            data.get("target_cpu", baseline.target_cpu),
            data.get("tune_cpu", baseline.tune_cpu),
            "",
        )
    for key in data:
        default = getattr(baseline, key)
        if key != "features" and isinstance(default, Enum):
            data[key] = type(default)[data[key]]
    return replace(baseline, **data)


def _policy_baseline(source: Function) -> Function:
    baseline = _signature(source)
    baseline.attributes = ()
    baseline.attribute_groups = []
    baseline.return_attributes = ()
    for argument in baseline.arguments:
        argument.attributes = ()
    return baseline


def _synthetic_source(function: MIFunction) -> Function:
    """Recover the scalar signature represented by pre-isel block arguments."""
    assert function.target is not None
    module = Module("mir", target_triple=function.target.triple.encode())
    module.data_layout = function.target.data_layout.encode()
    source_types = []
    source_arguments = []
    for value in function.entry().arguments:
        if isinstance(value.type, StateType):
            continue
        typ = value.type
        if isinstance(typ, LLVMValueType):
            source_type = typ.llvm_type
            extension = typ.abi_extension
        elif isinstance(typ, LegalizedScalarType):
            source_type = typ.source_type
            extension = typ.abi_extension
        else:
            break
        source_types.append(source_type)
        attributes = (Attribute(f"{extension.kind.value}ext"),) if extension else ()
        source_arguments.append(
            Argument(
                type=source_type,
                number=len(source_arguments),
                attributes=attributes,
            )
        )
    # An exit taking nothing but state returns from a void function.
    return_type: Type = typ_void
    for value in function.exit().arguments:
        if isinstance(value.type, StateType):
            continue
        typ = value.type
        if isinstance(typ, LLVMValueType):
            return_type = typ.llvm_type
        elif isinstance(typ, LegalizedScalarType):
            return_type = typ.source_type
        break
    source = Function(
        type=PointerType(0),
        name=function.name,
        linkage=Linkage.EXTERNAL,
        value_type=FunctionType(return_type, tuple(source_types), False),
        arguments=source_arguments,
    )
    module.add_global(source)
    return source


def _has_generic_mir(function: MIFunction) -> bool:
    """Generic opcodes still need selection, even without LLVM-typed values."""
    for block in function:
        values = [*block.arguments]
        for operation in block:
            if not isinstance(operation.name, MIOperationName):
                return True
            values.extend(operation.results)
        if any(
            isinstance(value.type, (LLVMValueType, LegalizedScalarType))
            for value in values
        ):
            return True
    return False


def capture_context(
    function: MIFunction,
    source: Function,
    policy: X86Policy,
    *,
    include_source: bool = False,
) -> None:
    """Attach a fresh context immediately before writing a captured function."""
    prepare_value_names(function)
    declarations: dict[str, str] = {}
    for block in function:
        for operation in block:
            if operation.name is ops.I_Global and operation.results:
                target = g.payload(operation.results[0])
                if isinstance(target, Function) and target.name != source.name:
                    declarations[target.name] = _declaration(target)
    metadata: dict[str, DataValue] = {}
    if include_source:
        metadata["source"] = _declaration(source)
    policy_data = _policy_data(policy, source)
    if policy_data:
        metadata["policy"] = policy_data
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
    # Pool naming steps around symbols of the module namespace, including
    # unused globals, but only those with its prefix can be in the way. Only
    # their names are needed, not initializers or other function bodies.
    prefix = pool_name_prefix(source.name)
    reserved = [name for name in source.parent.symbols if name.startswith(prefix)]
    if reserved:
        metadata["reserved_symbols"] = list[DataValue](sorted(reserved))
    if function.defined_values:
        metadata["defined_values"] = list[DataValue](
            sorted(str(v) for v in function.defined_values)
        )
    if function.exceptions is not None:
        metadata["exceptions"] = {
            "personality": function.exceptions.personality,
            "type_infos": list[DataValue](function.exceptions.type_infos),
        }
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
    if {"start_before", "start_occurrence"} & metadata.keys():
        raise ParseError("pass boundaries belong in RUN options, not MIR context")
    if not metadata and not function.blocks:
        return
    if not metadata and not _has_generic_mir(function):
        function.policy = decide_frame_pointer(function, DEFAULT_POLICY)
        return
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
            module = Module("mir")
        assert function.target is not None
        module.data_layout = function.target.data_layout.encode()
        module.target_triple = function.target.triple.encode()
        source = next(
            (
                candidate
                for candidate in module.functions
                if candidate.name == function.name
            ),
            None,
        )
        if source is None:
            source = _synthetic_source(function)
            module.add_global(source)
        function.source_signature = source
        function.policy = _read_policy(metadata.get("policy", {}), source)
        function.constant_pool = [
            g for g in module.globals if isinstance(g, GlobalVariable)
        ]
        values = {
            str(v): v
            for block in function
            for v in (*block.arguments, *(v for op in block for v in op.results))
        }
        function.defined_values = {
            values[name] for name in _list(metadata, "defined_values")
        }
        function.exceptions = _read_exceptions(metadata.get("exceptions"))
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
        # The plan is derived from the compact source declarations and call
        # attributes. Register constraints and materialized extension ops are
        # already present in the MIR graph.
    except (AttributeError, KeyError, TypeError, ValueError, IndexError) as error:
        raise ParseError(f"invalid MIR context: {error}") from error
