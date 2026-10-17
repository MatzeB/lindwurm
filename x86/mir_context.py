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

from isel.generic_ops import (
    LegalizedScalarType,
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


def _policy_data(policy: X86Policy, triple: str) -> dict[str, Any]:
    result = {}
    baseline = x86_policy(_policy_baseline(triple))
    # Features follow from the CPU names unless target-features changed them.
    has_feature_override = policy.features != subtarget_features(
        policy.target_cpu, policy.tune_cpu, ""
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


def _read_policy(value: DataValue, triple: str) -> X86Policy:
    if not isinstance(value, dict):
        raise ValueError("context policy must be an object")
    data: dict[str, Any] = dict(value)
    if "features" in data:
        features = X86Feature(0)
        for name in data["features"]:
            features |= X86Feature[name]
        data["features"] = features
    baseline = x86_policy(_policy_baseline(triple))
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


def _policy_baseline(triple: str) -> Function:
    """A function without attributes in a module of `triple` and nothing
    else: what the policy of a capture is told apart from."""
    baseline = Function(
        type=PointerType(0),
        name="baseline",
        linkage=Linkage.EXTERNAL,
        value_type=FunctionType(typ_void, (), False),
    )
    Module("mir", target_triple=triple.encode()).add_global(baseline)
    return baseline


def _synthetic_source(function: MIFunction, data: Module | None) -> Function:
    """Recover the scalar signature represented by pre-isel block arguments,
    for a function whose declaration the module's data does not hold. It is
    alone in a module of its own, with the symbols of the data that its pool
    names have to step around."""
    assert function.target is not None
    module = Module("mir", target_triple=function.target.triple.encode())
    module.data_layout = function.target.data_layout.encode()
    prefix = pool_name_prefix(function.name)
    for name in data.symbols if data is not None else ():
        if name.startswith(prefix):
            module.symbols[name] = GlobalValue(
                type=PointerType(0), name=name, linkage=Linkage.EXTERNAL
            )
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


def capture_context(function: MIFunction, policy: X86Policy) -> None:
    """Attach a fresh context immediately before writing a captured function."""
    prepare_value_names(function)
    # The function's own declaration, those of its callees, the identified
    # types and the symbols that pool names step around are in the module's
    # data, written beside it.
    metadata: dict[str, DataValue] = {}
    assert function.target is not None
    policy_data = _policy_data(policy, function.target.triple)
    if policy_data:
        metadata["policy"] = policy_data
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


def _struct_types(data: Module) -> str:
    """The definitions of the identified types of `data`, which the source
    declaration and the pool may name."""
    out = StringIO()
    context = print_context(out)
    for typ in data.struct_types:
        print_struct_type_name(context, typ)
        out.write(" = type ")
        if typ.opaque:
            out.write("opaque")
        else:
            print_struct_body(context, typ)
        out.write("\n")
    return out.getvalue()


def restore_context(function: MIFunction) -> None:
    """Restore target facts after the parser has resolved SSA references."""
    metadata = function.capture_metadata
    if {"start_before", "start_occurrence"} & metadata.keys():
        raise ParseError("pass boundaries belong in RUN options, not MIR context")
    if not metadata and not function.blocks:
        return
    data = function.module.data if function.module is not None else None
    if function.declaration is None:
        function.declaration = _synthetic_source(function, data)
    if not metadata and not _has_generic_mir(function):
        function.policy = decide_frame_pointer(function, DEFAULT_POLICY)
        return
    target = function.target
    assert target is not None
    try:
        pool = data_string(metadata, "constant_pool")
        module = parse(
            StringIO(("" if data is None else _struct_types(data)) + "\n" + pool)
        )
        if module is None:
            raise ValueError("invalid constant pool")
        # Pool entries belong to the function, not to the module's data.
        function.constant_pool = [
            g for g in module.globals if isinstance(g, GlobalVariable)
        ]
        function.policy = _read_policy(metadata.get("policy", {}), target.triple)
        values = {
            str(v): v
            for block in function
            for v in (*block.arguments, *(v for op in block for v in op.results))
        }
        function.defined_values = {
            values[name] for name in _list(metadata, "defined_values")
        }
        function.exceptions = _read_exceptions(metadata.get("exceptions"))
    except (AttributeError, KeyError, TypeError, ValueError, IndexError) as error:
        raise ParseError(f"invalid MIR context: {error}") from error
