"""Print generic MIR types, constant payloads, and operation attributes.

SSA operands and edges use MIR's normal syntax. LLVM constants print as quoted,
self-contained typed literals. Standalone function context is handled by
x86/mir_context.py.
"""

from __future__ import annotations

from dataclasses import MISSING, fields
from enum import Enum
from io import StringIO
from typing import Any, TextIO

from ir.ir import Operation, Type, Value
from ir.print import PrintContext
from isel import generic_ops as ops
from isel.generic_ops import (
    DEFAULT_ATTRIBUTES,
    DEFAULT_GLOBAL_ATTRIBUTES,
    AllocaProperties,
    AtomicAccessProperties,
    BinOpProperties,
    BranchProperties,
    CallProperties,
    CastProperties,
    CatchSwitchProperties,
    CompareProperties,
    FenceProperties,
    FNegProperties,
    GatherProperties,
    GenericAttributes,
    GetElementPtrProperties,
    IndicesProperties,
    LandingPadProperties,
    LegalizedScalarType,
    LLVMSourceProperties,
    LLVMValueType,
    MemoryAccessProperties,
    SelectProperties,
)
from isel.generic_symbols import SYMBOL_PREFIXES
from llvm_ir import types as lt
from llvm_ir.attributes import Attribute
from llvm_ir.constants import Constant
from llvm_ir.float_format import FORMATS, format_value_literal
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import (
    FLAG_KEYWORDS,
    InlineAsm,
    OperandBundle,
)
from llvm_ir.thread_local import ThreadLocalMode
from llvm_print.print import print_context as llvm_context
from llvm_print.print import print_type as llvm_print_type
from llvm_print.print import print_type_and_value
from mir.mifunction import MIFunction
from mir.mistate import StateType
from mir.print import (
    format_probabilities,
    format_register_type,
    format_successor_probabilities,
)
from mir.print import print_context as mir_print_context
from mir.print import print_type as mir_print_type
from mir.scan import (
    quote_string,
)

OMIT_FIELDS = frozenset(
    (
        "type",
        "name",
        "uses",
        "operands",
        "parent",
        "_parent",
        "metadata",
        "attribute_groups",
    )
)


def type_text(typ: lt.Type) -> str:
    out = StringIO()
    llvm_print_type(llvm_context(out), typ)
    return out.getvalue()


def llvm_type_spelling(typ: lt.Type) -> str:
    """`llvm<i32>`: an LLVM type in LLVM syntax, quoted inside the brackets
    where only LLVM's syntax spells it, as for function and target types."""
    text = type_text(typ)
    if isinstance(typ, lt.FunctionType) or text.startswith("target("):
        text = quote_string(text)
    return f"llvm<{text}>"


def _format_value(value: Any) -> str:
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, Enum):
        dialect, kind, unqualified = SYMBOL_PREFIXES[type(value)]
        alias = "g" if dialect == "generic" else "x"
        if unqualified:
            return f"${alias}.{value.name.lower()}"
        return f"${alias}.{kind}.{value.name.lower()}"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, str):
        return quote_string(value)
    if isinstance(value, bytes):
        return f"bytes({quote_string(value.hex())})"
    if isinstance(value, lt.Type):
        return llvm_type_spelling(value)
    if isinstance(value, (tuple, list)):
        return "(" + ", ".join(_format_value(item) for item in value) + ")"
    if isinstance(value, (Attribute, OperandBundle)):
        body = ", ".join(
            f"{f.name}={_format_value(getattr(value, f.name))}" for f in fields(value)
        )
        return f"{type(value).__name__}({body})"
    raise ValueError(f"unsupported generic MIR attribute: {type(value).__name__}")


def _logical_bits(value: Value) -> int | None:
    """An integer's own width, or a pointer carrier's."""
    typ = value.type
    if isinstance(typ, LegalizedScalarType):
        source = typ.source_type
        return source.bits if isinstance(source, lt.IntegerType) else typ.carrier_bits
    if isinstance(typ, LLVMValueType) and isinstance(typ.llvm_type, lt.IntegerType):
        return typ.llvm_type.bits
    return None


def implied_operation_bits(operation: Operation) -> int | None:
    """The width an operation computes in when `operation_bits` is missing:
    instruction selection takes the logical width of the result, and a
    comparison works in that of its operands."""
    if operation.name is ops.I_ICmp:
        values = [operand.value for operand in operation.operands]
    else:
        values = list(operation.results)
    return _logical_bits(values[0]) if values else None


def implied_memory_bits(operation: Operation) -> int | None:
    """The width a load or store accesses when `memory_bits` is missing: the
    logical width of the value loaded or stored."""
    if operation.name is ops.I_Load and operation.results:
        return _logical_bits(operation.results[0])
    if operation.name is ops.I_Store and operation.operands:
        return _logical_bits(operation.operands[0].value)
    return None


def implied_num_arguments(operation: Operation) -> int:
    """The arguments of a call without operand bundles: every operand but
    the callee and the state."""
    return sum(
        1
        for operand in operation.operands
        if not isinstance(operand.value.type, StateType)
    ) - (0 if operation.name in ops.SPECIAL_CALLS else 1)


def is_default_attribute(key: str, value: Any) -> bool:
    """Whether a missing attribute would read as `value`."""
    if value is None or value is False:
        return True
    if key not in DEFAULT_ATTRIBUTES:
        return False
    default = DEFAULT_ATTRIBUTES[key]
    if default == () and isinstance(value, (list, tuple)):
        return not value
    return value == default


def _attributes(operation: Operation) -> dict[str, Any]:
    source = operation.properties
    result: dict[str, Any] = {}
    while isinstance(source, GenericAttributes):
        if source.kind is None or source.kind is operation.name:
            for key, value in source.attributes.items():
                result.setdefault(key, value)
        source = source.source
    if isinstance(
        operation.properties,
        (
            GetElementPtrProperties,
            IndicesProperties,
            LandingPadProperties,
            AllocaProperties,
            AtomicAccessProperties,
            FenceProperties,
            GatherProperties,
            CallProperties,
            CastProperties,
            BinOpProperties,
            BranchProperties,
            CatchSwitchProperties,
            CompareProperties,
            FNegProperties,
            SelectProperties,
            MemoryAccessProperties,
        ),
    ):
        result = {
            item.name: getattr(operation.properties, item.name)
            for item in fields(operation.properties)
            if item.init
            and (
                item.default is MISSING
                or getattr(operation.properties, item.name) != item.default
            )
        }
    # The width only says something where the types do not; it prints as
    # `bits`, and parsing reads that back into `operation_bits`.
    bits = result.pop("operation_bits", None)
    if bits != implied_operation_bits(operation):
        result["bits"] = bits
    if result.get("memory_bits") == implied_memory_bits(operation):
        result.pop("memory_bits", None)
    if operation.name in ops.CALL_OPERATIONS:
        if not any(result.get("argument_attributes", ())):
            result.pop("argument_attributes", None)
        if not result.get("bundles") and result.get(
            "num_arguments"
        ) == implied_num_arguments(operation):
            result.pop("num_arguments")
    return {
        key: value
        for key, value in sorted(result.items())
        if not is_default_attribute(key, value)
    }


def _float_spelling(operation: Operation, bits: int) -> str:
    """A floating-point constant's value, or its encoding in hexadecimal where
    no value spells it: a non-canonical `x86_fp80` or any `ppc_fp128`."""
    value_type = operation.results[0].type if operation.results else None
    if isinstance(value_type, LLVMValueType):
        fmt = FORMATS.get(value_type.llvm_type)
        if fmt is not None and (text := format_value_literal(fmt, bits)) is not None:
            return text
    return f"0x{bits:x}"


def in_module_data(operation: Operation, symbol: GlobalValue) -> bool:
    """Whether `symbol` is a global of the data of the module that holds
    `operation`'s function, or an entry of that function's constant pool:
    what the file defines apart from the operation."""
    function = operation.block.parent
    if not isinstance(function, MIFunction) or not symbol.name:
        return False
    if any(entry is symbol for entry in function.constant_pool):
        # The function's constant pool says the rest.
        return True
    data = function.module.data if function.module is not None else None
    return data is not None and data.symbols.get(symbol.name) is symbol


def print_attributes(out: PrintContext, operation: Operation) -> None:
    details: dict[str, Any]
    source = operation.properties
    # A constant's value or encoding is its only property, so it has no key.
    if isinstance(source, ops.IConstProperties):
        out.write(f" [{source.value}]")
        return
    if isinstance(source, ops.FConstProperties):
        out.write(f" [{_float_spelling(operation, source.bits)}]")
        return
    if isinstance(source, LLVMSourceProperties) and isinstance(
        source.value, (Constant, InlineAsm)
    ):
        text = StringIO()
        print_type_and_value(llvm_context(text), source.value)
        if isinstance(source.value, GlobalValue):
            # The symbol comes first without a key, and its type only when it
            # is not plain `ptr`.
            symbol = text.getvalue()
            if symbol.startswith("ptr @"):
                symbol = symbol.removeprefix("ptr ")
            if in_module_data(operation, source.value):
                # The module's data block says the rest.
                out.write(f" [{symbol}]")
                return
            fields = [
                f"{name}={_format_value(getattr(source.value, name))}"
                for name, default in DEFAULT_GLOBAL_ATTRIBUTES.items()
                if getattr(source.value, name) != default
            ]
            mode = getattr(source.value, "thread_local_mode", None)
            if mode is not None and mode is not ThreadLocalMode.GENERAL_DYNAMIC:
                fields.append(f"tls={_format_value(mode)}")
            attributes = ", ".join(fields)
            out.write(f" [{symbol}, {attributes}]" if attributes else f" [{symbol}]")
            return
        details = {"constant": text.getvalue()}
    else:
        details = _attributes(operation)
        if (flags := details.get("flags")) is not None:
            details["flags"] = tuple(
                name for flag, name in FLAG_KEYWORDS.items() if flags & flag
            )
    select_probabilities = details.pop("probabilities", None)
    parts = [f"{key}={_format_value(value)}" for key, value in details.items()]
    probabilities = (
        format_probabilities(select_probabilities)
        if select_probabilities is not None
        else format_successor_probabilities(operation)
    )
    if probabilities is not None:
        parts.append(probabilities)
    if parts:
        out.write(" [" + ", ".join(parts) + "]")


def print_type(out: PrintContext, value_type: Type) -> None:
    if isinstance(value_type, LLVMValueType):
        # Unlegalized types are marked as such; a bare `i32` is the carrier
        # of an `i32`.
        out.write(f":{llvm_type_spelling(value_type.llvm_type)}")
    elif isinstance(value_type, LegalizedScalarType):
        out.write(f":i{value_type.carrier_bits}")
        source_type = value_type.source_type
        if not (
            isinstance(source_type, lt.IntegerType)
            and source_type.bits == value_type.carrier_bits
        ):
            out.write(f"<{type_text(source_type)}>")
    else:
        mir_print_type(out, value_type)
    if isinstance(value_type, (LLVMValueType, LegalizedScalarType)):
        details = []
        if (constraint := value_type.register_constraint) is not None:
            register = format_register_type(constraint.register)
            if constraint.subregister_index is not None:
                register += f"<{constraint.subregister_index.name}>"
            details.append(register)
        if (extension := value_type.abi_extension) is not None:
            details.append(f"{extension.kind.value}ext={extension.extent_bits}")
        if details:
            out.write(f"[{','.join(details)}]")


def print_context(out: TextIO) -> PrintContext:
    context = mir_print_context(out)
    context.print_type = print_type
    context.print_attributes = print_attributes
    return context
