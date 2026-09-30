"""Text support for generic MIR types, constant payloads and operation attributes.

SSA operands and edges use MIR's normal syntax. LLVM constants are quoted,
self-contained typed literals; parsing them never evaluates Python code.
Function ABI plans and LLVM module/debug context are not serialized here.
"""

from __future__ import annotations

from dataclasses import fields, replace
from enum import Enum
from io import StringIO
from typing import Any

from ir.ir import Operation, OperationName, Type
from ir.print import PrintContext
from isel import generic_ops as ops
from isel.abi_extensions import ABIExtension, ExtensionKind
from isel.model import (
    DEFAULT_ATTRIBUTES,
    GeneratedSource,
    GenericAttributes,
    LegalizedScalarType,
    LLVMSource,
    LLVMValueType,
)
from llvm_ir import types as lt
from llvm_ir.attributes import Attribute
from llvm_ir.basic_block import Instruction
from llvm_ir.constants import Constant
from llvm_ir.dll_storage_class import DLLStorageClass
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import (
    FLAG_KEYWORDS,
    AtomicOrdering,
    InlineAsm,
    LandingPadClause,
    OperandBundle,
    Predicate,
    TailCallKind,
)
from llvm_ir.linkage import Linkage
from llvm_ir.unnamed_addr import UnnamedAddr
from llvm_ir.visibility import Visibility
from llvm_parse.fragments import Fragments
from llvm_print.print import print_context as llvm_context
from llvm_print.print import print_type as llvm_print_type
from llvm_print.print import print_type_and_value
from mir.mioperation import FixedRegisterResult
from mir.parse import Parser
from mir.scan import (
    COMMA,
    EQUAL,
    GREATER,
    LBRACE,
    LBRACKET,
    LESS,
    LPAREN,
    PERCENT,
    RBRACE,
    RBRACKET,
    RPAREN,
    Name,
    Number,
    QuotedName,
    Token,
    quote_string,
)

OPERATIONS = {
    value.name: value
    for value in vars(ops).values()
    if isinstance(value, OperationName)
}
_BASIC_TYPES = {
    name.removeprefix("typ_"): value
    for name, value in vars(lt).items()
    if name.startswith("typ_") and isinstance(value, lt.Type)
}
_ENUMS = {
    cls.__name__: cls
    for cls in (
        Predicate,
        Linkage,
        Visibility,
        DLLStorageClass,
        UnnamedAddr,
        AtomicOrdering,
        TailCallKind,
        LandingPadClause,
    )
}
_RECORDS = {cls.__name__: cls for cls in (Attribute, OperandBundle)}
_GLOBAL_DEFAULTS = {
    "linkage": Linkage.EXTERNAL,
    "visibility": Visibility.DEFAULT,
    "dll_storage_class": DLLStorageClass.DEFAULT,
    "dso_local": False,
    "unnamed_addr": UnnamedAddr.NONE,
}
_FLAGS = {name: flag for flag, name in FLAG_KEYWORDS.items()}
# Graph links and LLVM-only bookkeeping are never attributes of a MIR operation.
_OMIT_FIELDS = frozenset(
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


def _fragments(parse: Parser) -> Fragments:
    context = parse.dialect_state.get("llvm_fragments")
    if context is None:
        context = Fragments()
        parse.dialect_state["llvm_fragments"] = context
    assert isinstance(context, Fragments)
    return context


def _type_atom(parse: Parser) -> lt.Type:
    if parse.maybe_name("llvm"):
        parse.expect(LPAREN)
        text = parse.expect_name("an LLVM type string")
        parse.expect(RPAREN)
        try:
            return _fragments(parse).type(text)
        except ValueError as error:
            raise parse.fail(str(error)) from error
    if parse.maybe(LBRACKET):
        count = parse.expect_number("an array length")
        if count < 0 or not parse.maybe_name("x"):
            raise parse.fail("expected a nonnegative array length followed by 'x'")
        element = _type_atom(parse)
        parse.expect(RBRACKET)
        return lt.ArrayType(element, count)
    if parse.maybe(LESS):
        if parse.token is LBRACE:
            typ = _type_atom(parse)
            assert isinstance(typ, lt.StructType)
            parse.expect(GREATER)
            return lt.StructType(typ.element_types, packed=True)
        scalable = parse.maybe_name("vscale")
        if scalable and not parse.maybe_name("x"):
            raise parse.fail("expected 'x' after vscale")
        count = parse.expect_number("a vector length")
        if count <= 0 or not parse.maybe_name("x"):
            raise parse.fail("expected a positive vector length followed by 'x'")
        element = _type_atom(parse)
        parse.expect(GREATER)
        return lt.VectorType(element, count, scalable)
    if parse.maybe(LBRACE):
        elements: list[lt.Type] = []
        if not parse.maybe(RBRACE):
            while True:
                elements.append(_type_atom(parse))
                if not parse.maybe(COMMA):
                    parse.expect(RBRACE)
                    break
        return lt.StructType(elements)
    if parse.maybe(PERCENT):
        name = parse.expect_name("an identified struct name")
        return _fragments(parse).type("%" + quote_string(name))
    name = parse.expect_name("an LLVM type")
    if name == "ptr":
        space = 0
        if parse.maybe_name("addrspace"):
            parse.expect(LPAREN)
            space = parse.expect_number("an address space")
            parse.expect(RPAREN)
            if space < 0:
                raise parse.fail("negative address space")
        return lt.PointerType(space)
    if name[:1] in ("i", "b") and name[1:].isdigit():
        bits = int(name[1:])
        if bits <= 0:
            raise parse.fail("nonpositive integer width")
        return lt.IntegerType(bits) if name[0] == "i" else lt.ByteType(bits)
    if name in _BASIC_TYPES:
        return _BASIC_TYPES[name]
    raise parse.fail(f"unknown LLVM type '{name}'")


def parse_value_type(parse: Parser) -> Type | None:
    token = parse.token
    if token not in (LESS, LBRACKET, LBRACE) and not (
        isinstance(token, Name)
        and (
            token.text in _BASIC_TYPES
            or token.text in ("ptr", "llvm")
            or (token.text[:1] in ("i", "b") and token.text[1:].isdigit())
        )
    ):
        return None
    typ = _type_atom(parse)
    result: LLVMValueType | LegalizedScalarType = LLVMValueType(typ)
    if parse.maybe(LESS):
        source = _type_atom(parse)
        parse.expect(GREATER)
        if not isinstance(typ, lt.IntegerType) or not isinstance(
            source, (lt.IntegerType, lt.PointerType)
        ):
            raise parse.fail("a scalar carrier requires integer/pointer source type")
        if isinstance(source, lt.IntegerType) and typ.bits < source.bits:
            raise parse.fail("carrier is narrower than its source type")
        result = LegalizedScalarType(source, typ.bits)
    if parse.maybe(LBRACKET):
        seen: set[str] = set()
        while True:
            if parse.token is PERCENT:
                key = "register"
                constraint = parse.context.parse_constraint(parse, True)
                if not isinstance(constraint, FixedRegisterResult):
                    raise parse.fail("expected an ABI register constraint")
                result = replace(result, register_constraint=constraint)
            else:
                key = "extension"
                name = parse.expect_name("signext or zeroext")
                if name not in ("signext", "zeroext"):
                    raise parse.fail(f"unknown ABI extension '{name}'")
                parse.expect(EQUAL)
                extent = parse.expect_number("an ABI extension width")
                source = (
                    result.source_type
                    if isinstance(result, LegalizedScalarType)
                    else result.llvm_type
                )
                if not isinstance(source, lt.IntegerType) or extent < source.bits:
                    raise parse.fail("invalid ABI extension width or source type")
                result = replace(
                    result,
                    abi_extension=ABIExtension(
                        ExtensionKind.SIGN if name == "signext" else ExtensionKind.ZERO,
                        source.bits,
                        extent,
                    ),
                )
            if key in seen:
                raise parse.fail(f"duplicate ABI {key}")
            seen.add(key)
            if not parse.maybe(COMMA):
                parse.expect(RBRACKET)
                break
    return result


def _format_value(value: Any) -> str:
    if value is None:
        return "none"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, Enum):
        return f"{type(value).__name__}({value.name})"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, str):
        return quote_string(value)
    if isinstance(value, bytes):
        return f"bytes({quote_string(value.hex())})"
    if isinstance(value, lt.Type):
        return f"type({quote_string(type_text(value))})"
    if isinstance(value, (tuple, list)):
        return "(" + ", ".join(_format_value(item) for item in value) + ")"
    if type(value).__name__ in _RECORDS:
        body = ", ".join(
            f"{f.name}={_format_value(getattr(value, f.name))}" for f in fields(value)
        )
        return f"{type(value).__name__}({body})"
    raise ValueError(f"unsupported generic MIR attribute: {type(value).__name__}")


def _parse_value(parse: Parser) -> Any:
    if isinstance(parse.token, QuotedName):
        return parse.expect_name("a string")
    if isinstance(parse.token, Number):
        return parse.expect_number("an attribute value")
    if parse.maybe(LPAREN):
        result = []
        if not parse.maybe(RPAREN):
            while True:
                result.append(_parse_value(parse))
                if not parse.maybe(COMMA):
                    parse.expect(RPAREN)
                    break
        return tuple(result)
    name = parse.expect_name("an attribute value")
    if parse.maybe(LPAREN):
        if name in _RECORDS:
            values = _parse_fields(parse, RPAREN)
            try:
                return _RECORDS[name](**values)
            except TypeError as error:
                raise parse.fail(f"invalid {name} fields") from error
        text = parse.expect_name("a type, enum, or byte string")
        parse.expect(RPAREN)
        try:
            if name == "type":
                return _fragments(parse).type(text)
            if name == "bytes":
                return bytes.fromhex(text)
            if name in _ENUMS:
                return _ENUMS[name][text]
        except (ValueError, KeyError) as error:
            raise parse.fail(f"invalid {name} value '{text}'") from error
        raise parse.fail(f"unknown attribute kind '{name}'")
    return {"none": None, "true": True, "false": False}.get(name, name)


def _parse_fields(parse: Parser, closing: Token) -> dict[str, Any]:
    result: dict[str, Any] = {}
    if parse.token is closing:
        parse.advance()
        return result
    while True:
        key = parse.expect_name("an attribute name")
        if key in result:
            raise parse.fail(f"duplicate attribute '{key}'")
        parse.expect(EQUAL)
        result[key] = _parse_value(parse)
        if not parse.maybe(COMMA):
            if parse.token is not closing:
                raise parse.fail("expected end of attributes")
            parse.advance()
            return result


def _attributes(operation: Operation) -> dict[str, Any]:
    source = operation.properties
    overrides: dict[str, Any] = {}
    while isinstance(source, GenericAttributes):
        for key, value in source.attributes.items():
            overrides.setdefault(key, value)
        source = source.source
    generated = source if isinstance(source, GeneratedSource) else None
    if isinstance(source, LLVMSource):
        source = source.value
    elif generated is not None:
        source = generated.origin
    result = {}
    if isinstance(source, Instruction):
        result = {
            f.name: getattr(source, f.name)
            for f in fields(source)
            if f.name not in _OMIT_FIELDS
        }
        if hasattr(source, "attribute_groups"):
            result["attributes"] = tuple(result.get("attributes", ())) + tuple(
                attr for group in source.attribute_groups for attr in group.attributes
            )
    if generated is not None:
        result["flags"] = generated.flags
        result["pred"] = generated.predicate
        result["operation_bits"] = generated.operation_bits
        result["memory_bits"] = generated.memory_bits
    result.update(overrides)
    # Metadata still refers to the LLVM module rather than MIR value names.
    result.pop("metadata", None)
    return {
        key: value
        for key, value in sorted(result.items())
        if key not in DEFAULT_ATTRIBUTES or value != DEFAULT_ATTRIBUTES[key]
    }


def print_attributes(out: PrintContext, operation: Operation) -> None:
    source = operation.properties
    if isinstance(source, ops.IntConstant):
        details = {"value": source.value}
    elif isinstance(source, ops.FloatConstant):
        out.write(f" [bits=0x{source.bits:x}]")
        return
    elif isinstance(source, LLVMSource) and isinstance(
        source.value, (Constant, InlineAsm)
    ):
        text = StringIO()
        print_type_and_value(llvm_context(text), source.value)
        key = "global" if isinstance(source.value, GlobalValue) else "constant"
        details = {key: text.getvalue()}
        if isinstance(source.value, GlobalValue):
            details.update(
                (name, getattr(source.value, name))
                for name, default in _GLOBAL_DEFAULTS.items()
                if getattr(source.value, name) != default
            )
    else:
        details = _attributes(operation)
        if (flags := details.get("flags")) is not None:
            details["flags"] = tuple(
                name for name, flag in _FLAGS.items() if flags & flag
            )
    if details:
        out.write(
            " ["
            + ", ".join(
                f"{key}={_format_value(value)}" for key, value in details.items()
            )
            + "]"
        )


def parse_properties(parse: Parser, name: OperationName) -> object:
    values = _parse_fields(parse, RBRACKET) if parse.maybe(LBRACKET) else {}
    if name in (ops.I_IntConstant, ops.I_FloatConstant):
        key = "value" if name is ops.I_IntConstant else "bits"
        if set(values) != {key} or type(values[key]) is not int:
            raise parse.fail(f"{name.name} needs an integer '{key}' attribute")
        if name is ops.I_FloatConstant and values[key] < 0:
            raise parse.fail("negative floating-point encoding")
        return (
            ops.IntConstant(values[key])
            if name is ops.I_IntConstant
            else ops.FloatConstant(values[key])
        )
    if name in (ops.I_Constant, ops.I_Global, ops.I_InlineAsm):
        key = "global" if name is ops.I_Global else "constant"
        if key not in values or not isinstance(values[key], str):
            raise parse.fail(f"{name.name} needs a '{key}' payload")
        try:
            payload = _fragments(parse).constant(values.pop(key))
            if name is ops.I_Global:
                if (
                    not isinstance(payload, GlobalValue)
                    or not values.keys() <= _GLOBAL_DEFAULTS.keys()
                ):
                    raise parse.fail("invalid global payload or symbol attributes")
                for field_name, default in _GLOBAL_DEFAULTS.items():
                    value = values.get(field_name, default)
                    if type(value) is not type(default):
                        raise parse.fail(f"invalid global attribute '{field_name}'")
                    setattr(payload, field_name, value)
            elif (
                values
                or (name is ops.I_InlineAsm and not isinstance(payload, InlineAsm))
                or (name is ops.I_Constant and not isinstance(payload, Constant))
            ):
                raise parse.fail("invalid constant payload")
            return LLVMSource(payload)
        except ValueError as error:
            raise parse.fail(str(error)) from error
    if "flags" in values:
        flags = values["flags"]
        if not isinstance(flags, tuple):
            raise parse.fail("expected an instruction flag list")
        bits = 0
        for flag in flags:
            if not isinstance(flag, str) or flag not in _FLAGS:
                raise parse.fail("unknown generic instruction flag")
            bits |= _FLAGS[flag]
        values["flags"] = bits
    return GenericAttributes(attributes=values)
