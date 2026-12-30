"""Parse generic MIR types, constant payloads, and operation attributes.

Core and extension operations register in the same generic dialect.
SSA operands and edges use MIR's normal syntax. LLVM constants are quoted,
self-contained typed literals; parsing them never evaluates Python code.
Registers read in the dialect of the context's target
(mir/target_dialect.py).
"""

from __future__ import annotations

from dataclasses import replace
from functools import partial
from io import StringIO
from typing import Any

from ir.ir import TERMINATOR, Block, Operation, OperationName, Type
from ir.print import format_name, format_operation_name, format_string
from isel import generic_ops as ops
from isel.calls import build_call_properties
from isel.extensions import Extension, ExtensionKind
from isel.generic_ext_ops import GENERIC_EXTENSION_OPERATION_NAMES
from isel.generic_ops import (
    DEFAULT_GLOBAL_ATTRIBUTES,
    CallProperties,
    CompareProperties,
    LegalizedScalarType,
    LLVMSourceProperties,
    LLVMValueType,
)
from isel.generic_print import implied_num_arguments, type_text
from llvm_ir import types as lt
from llvm_ir.alias_metadata import TBAATag
from llvm_ir.attributes import Attribute
from llvm_ir.constants import Constant
from llvm_ir.float_format import (
    FORMATS,
    FloatLiteralError,
    float_type_bits,
    parse_double_double_literal,
    parse_float_literal,
    with_hex_point,
)
from llvm_ir.globals import GlobalAlias, GlobalValue, GlobalVariable
from llvm_ir.instructions import (
    FLAG_KEYWORDS,
    MetadataAsValue,
    OperandBundle,
    Predicate,
)
from llvm_ir.thread_local import ThreadLocalMode
from llvm_parse.fragments import Fragments, continue_module, module_fragments
from llvm_parse.parser import parse as parse_llvm_module
from mir.mifunction import set_successor_probabilities
from mir.mioperation import FixedRegisterResult, MIOperationName, MIOperationProperties
from mir_parse.parse import Parser
from mir_parse.scan import (
    AT,
    COMMA,
    DOLLAR,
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
    FloatNumber,
    HexFloat,
    Name,
    Number,
    QuotedBytes,
    QuotedName,
    Token,
    encode_quoted_bytes,
)

OPERATIONS = ops.GENERIC_OPERATION_NAMES | GENERIC_EXTENSION_OPERATION_NAMES


_BASIC_TYPES = {
    name.removeprefix("typ_"): value
    for name, value in vars(lt).items()
    if name.startswith("typ_") and isinstance(value, lt.Type)
}


_RECORDS = {cls.__name__: cls for cls in (Attribute, OperandBundle, TBAATag)}


_FLAGS = {name: flag for flag, name in FLAG_KEYWORDS.items()}


def parse_data(parse: Parser, text: str, line: int) -> None:
    """Read the LLVM text of a `data` block into the module, after what
    earlier blocks held, and resolve the payloads of the functions after it
    against the module."""
    shared = parse.module_state.get("llvm_fragments")
    if isinstance(shared, Fragments):
        try:
            continue_module(shared, text)
        except ValueError as error:
            raise parse.fail(f"in the data block from line {line}: {error}") from error
        return
    target = parse.module.target
    header = (
        f"target datalayout = {format_string(target.data_layout.encode())}\n"
        f"target triple = {format_string(target.triple.encode())}\n"
    )
    try:
        data, fragments = module_fragments(header + text, detached_block_labels=True)
    except ValueError as error:
        raise parse.fail(f"in the data block from line {line}: {error}") from error
    parse.module.data = data
    parse.module_state["llvm_fragments"] = fragments


def parse_llvm(parse: Parser, kind: str, text: str) -> Any:
    """LLVM text of a function entry: its attributes, a constant, or the
    global variables of its constant pool, which belong to the function
    rather than to the module's data."""
    try:
        if kind == "attributes":
            return _fragments(parse).attributes(text)
        if kind == "globals":
            target = parse.module.target
            module = parse_llvm_module(
                StringIO(
                    f"target datalayout = {format_string(target.data_layout.encode())}"
                    f"\ntarget triple = {format_string(target.triple.encode())}\n"
                    + text
                )
            )
            if module is None:
                raise ValueError("invalid constant pool")
            return [g for g in module.globals if isinstance(g, GlobalVariable)]
        assert kind == "constant", kind
        return _fragments(parse).constant(text)
    except ValueError as error:
        raise parse.fail(str(error)) from error


def _pool_entry(parse: Parser, payload: object) -> GlobalVariable | None:
    name = getattr(payload, "name", None)
    if not isinstance(payload, GlobalValue) or not name:
        return None
    return next(
        (
            entry
            for entry in parse.function.constant_pool
            if isinstance(entry, GlobalVariable) and entry.name == name
        ),
        None,
    )


def _fragments(parse: Parser) -> Fragments:
    shared = parse.module_state.get("llvm_fragments")
    if shared is not None:
        assert isinstance(shared, Fragments)
        return shared
    context = parse.dialect_state.get("llvm_fragments")
    if context is None:
        context = Fragments()
        context.parser.detached_block_labels = True
        parse.dialect_state["llvm_fragments"] = context
    assert isinstance(context, Fragments)
    return context


def _llvm_value_type(parse: Parser) -> lt.Type:
    """`<i32>` after `llvm`, or `<"i32 (i64)">` for a type that only LLVM's
    own syntax spells, such as a function or `target(...)` type."""
    if not parse.maybe(LESS):
        raise parse.fail(
            "LLVM value types are written 'llvm<type>', or 'llvm<\"type\">' "
            "for a function or target type"
        )
    if isinstance(parse.token, QuotedName):
        text = parse.expect_name("an LLVM type string")
        try:
            typ = _fragments(parse).type(text)
        except ValueError as error:
            raise parse.fail(str(error)) from error
    else:
        typ = _type_atom(parse)
    parse.expect(GREATER)
    return typ


def _type_atom(parse: Parser) -> lt.Type:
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
        return _fragments(parse).type("%" + format_name(name))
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


def _names_target_register(parse: Parser) -> bool:
    """Whether the next name is in the target's dialect, as `x.rdi` is in
    the ABI register of `llvm<i64>[x.rdi]`."""
    token = parse.token
    target = parse.context.dialect
    if not isinstance(token, Name) or target is None:
        return False
    alias, dot, _ = token.text.partition(".")
    return bool(dot) and (
        alias == target.alias or parse.dialect_imports.get(alias) == target.name
    )


def parse_value_type(parse: Parser) -> Type | None:
    """A generic value type: `llvm<i32>` is the unlegalized LLVM type, `i32`
    the 32-bit carrier of an `i32`, and `i32<i8>` that of an `i8`. Types that
    are never carriers, such as `double` or `ptr`, need no `llvm<...>`."""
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
    result: LLVMValueType | LegalizedScalarType
    if parse.maybe_name("llvm"):
        result = LLVMValueType(_llvm_value_type(parse))
        typ = None
    else:
        typ = _type_atom(parse)
        result = LLVMValueType(typ)
        if isinstance(typ, lt.IntegerType) and parse.token is not LESS:
            result = LegalizedScalarType(typ, typ.bits)
    if typ is not None and parse.maybe(LESS):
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
            if parse.token is DOLLAR or _names_target_register(parse):
                key = "register"
                constraint = parse.context.parse_constraint(parse, True)
                if not isinstance(constraint, FixedRegisterResult):
                    raise parse.fail("expected an ABI register constraint")
                result = replace(result, register_constraint=constraint)
            else:
                key = "extension"
                name = parse.expect_name("signext, zeroext or bothext")
                kinds = {f"{kind.value}ext": kind for kind in ExtensionKind}
                if name not in kinds:
                    raise parse.fail(f"unknown extension '{name}'")
                parse.expect(EQUAL)
                extent = parse.expect_number("an extension width")
                source = (
                    result.source_type
                    if isinstance(result, LegalizedScalarType)
                    else result.llvm_type
                )
                if not isinstance(source, lt.IntegerType) or extent < source.bits:
                    raise parse.fail("invalid extension width or source type")
                result = replace(
                    result, extension=Extension(kinds[name], source.bits, extent)
                )
            if key in seen:
                raise parse.fail(f"duplicate ABI {key}")
            seen.add(key)
            if not parse.maybe(COMMA):
                parse.expect(RBRACKET)
                break
    return result


def _parse_value(parse: Parser) -> Any:
    if parse.token is PERCENT:
        raise parse.fail("named constants use '$namespace.name', not '%'")
    if parse.token is DOLLAR:
        return parse.parse_symbol()
    if isinstance(parse.token, QuotedName):
        return parse.expect_name("a string")
    if isinstance(parse.token, QuotedBytes):
        data = encode_quoted_bytes(parse.token.text)
        parse.advance()
        return data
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
    if name == "llvm":
        return _llvm_value_type(parse)
    if parse.maybe(LPAREN):
        if name in _RECORDS:
            values = _parse_fields(parse, RPAREN)
            try:
                return _RECORDS[name](**values)
            except TypeError as error:
                raise parse.fail(f"invalid {name} fields") from error
        parse.expect_name("a type")
        parse.expect(RPAREN)
        if name == "type":
            raise parse.fail("LLVM types are written 'llvm<i32>', not 'type(\"i32\")'")
        if name == "bytes":
            raise parse.fail('byte strings are written b"...", not \'bytes("...")\'')
        raise parse.fail(f"unknown attribute kind '{name}'")
    if name == "none":
        raise parse.fail("'none' is obsolete in MIR; use 'null'")
    return {"null": None, "true": True, "false": False}.get(name, name)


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
        result[key] = (
            parse.successor_probabilities()
            if key == "probabilities"
            else parse.pseudo_probe()
            if key == "pseudo_probe"
            else _parse_value(parse)
        )
        if not parse.maybe(COMMA):
            if parse.token is not closing:
                raise parse.fail("expected end of attributes")
            parse.advance()
            return result


_FLOAT_NAMES = frozenset(
    sign + name for sign in ("", "-", "+") for name in ("inf", "qnan")
)
_NAN_NAMES = frozenset(
    sign + name for sign in ("", "-", "+") for name in ("nan", "snan")
)


def _float_literal(parse: Parser) -> str | None:
    """A floating-point value as `parse_float_literal()` reads it, or None
    if what follows is not one."""
    token = parse.token
    if isinstance(token, (HexFloat, FloatNumber)):
        parse.advance()
        return with_hex_point(token.text)
    if type(token) is not Name:
        return None
    if token.text in _FLOAT_NAMES:
        parse.advance()
        return token.text
    if token.text in _NAN_NAMES:
        parse.advance()
        parse.expect(LPAREN)
        payload = parse.token
        if not isinstance(payload, Number) or not payload.text.startswith("0x"):
            raise parse.fail("a NaN payload is hexadecimal, as in 'nan(0x1)'")
        parse.advance()
        parse.expect(RPAREN)
        return f"{token.text}({payload.text})"
    return None


def _parse_float(parse: Parser) -> int:
    """The encoding `g.fconst` holds, from its value in its result type's
    format, or written out in hexadecimal where no value spells it."""
    types = parse.result_types
    llvm_type = (
        types[0].llvm_type
        if len(types) == 1 and isinstance(types[0], LLVMValueType)
        else None
    )
    if llvm_type is not lt.typ_ppc_fp128 and llvm_type not in FORMATS:
        raise parse.fail("g.fconst needs one floating-point 'llvm<...>' result")
    text = _float_literal(parse)
    if text is not None:
        try:
            if llvm_type is lt.typ_ppc_fp128:
                return parse_double_double_literal(text)
            return parse_float_literal(FORMATS[llvm_type], text)
        except FloatLiteralError as error:
            raise parse.fail(str(error)) from error
    token = parse.token
    if not isinstance(token, Number) or not token.text.startswith("0x"):
        raise parse.fail(
            "g.fconst takes a value such as '0x1.8p+0', 'inf' or 'qnan', or an "
            "encoding in hexadecimal"
        )
    bits = parse.expect_number("an encoding")
    if bits >> float_type_bits(llvm_type):
        raise parse.fail("encoding too wide for its type")
    return bits


def _parse_constant(parse: Parser, name: OperationName) -> object:
    """`[-7]` after `g.iconst`, `[0x1.8p+0]` after `g.fconst`: the value is
    the only property, so it has no key."""
    spelling = format_operation_name(name)
    if not parse.maybe(LBRACKET) or (
        name is ops.I_IConst and not isinstance(parse.token, Number)
    ):
        raise parse.fail(
            f"{spelling} takes its value alone in brackets, as in "
            f"'{spelling} [{'7' if name is ops.I_IConst else '0x1.8p+0'}]'"
        )
    if name is ops.I_IConst:
        result: object = ops.IConstProperties(parse.expect_number("the value"))
    else:
        result = ops.FConstProperties(_parse_float(parse))
    parse.expect(RBRACKET)
    return result


def _parse_global(parse: Parser, name: OperationName) -> dict[str, Any]:
    """`[@x]` after `g.global`, or `[ptr addrspace(1) @x]` for a pointer type
    other than `ptr`, followed by any symbol attributes."""
    spelling = format_operation_name(name)
    if not parse.maybe(LBRACKET) or parse.token == Name("global"):
        raise parse.fail(
            f"{spelling} takes its symbol first in brackets, as in "
            f"'{spelling} [@name]' or '{spelling} [ptr addrspace(1) @name]'"
        )
    typ = "ptr" if parse.token is AT else type_text(_type_atom(parse))
    parse.expect(AT)
    symbol = parse.expect_name("a global symbol")
    values: dict[str, Any] = {"global": f"{typ} @{format_name(symbol)}"}
    if not parse.maybe(COMMA):
        parse.expect(RBRACKET)
        return values
    attributes = _parse_fields(parse, RBRACKET)
    if "global" in attributes:
        raise parse.fail(f"{spelling} names its symbol once")
    values.update(attributes)
    return values


def _thread_local_variable(
    symbol: GlobalValue, mode: ThreadLocalMode
) -> GlobalVariable:
    """A declaration of the thread-local variable `symbol` names, with the
    model its IR declared: all that lowering reads of it. The type of its
    contents is not recorded; i8 stands in."""
    assert isinstance(symbol.type, lt.PointerType)
    return GlobalVariable(
        lt.IntegerType(8),
        symbol.name,
        symbol.linkage,
        mode,
        False,
        None,
        visibility=symbol.visibility,
        dll_storage_class=symbol.dll_storage_class,
        dso_local=symbol.dso_local,
        unnamed_addr=symbol.unnamed_addr,
        address_space_id=symbol.type.address_space_id,
    )


def _fill_num_arguments(operation: Operation, properties: CallProperties) -> None:
    if properties.num_arguments < 0:
        properties.num_arguments = implied_num_arguments(operation)


def finish_operation(parse: Parser, operation: Operation) -> None:
    """Fill in what the printer left out because the operands imply it, once
    their values, and with them their types, are known."""
    properties = operation.properties
    if isinstance(properties, CallProperties):
        parse.defer(partial(_fill_num_arguments, operation, properties))


def parse_properties(parse: Parser, name: OperationName, block: Block) -> object:
    if name in (ops.I_IConst, ops.I_FConst):
        return _parse_constant(parse, name)
    if name in (ops.I_Global, ops.I_ThreadLocal):
        values = _parse_global(parse, name)
    else:
        values = _parse_fields(parse, RBRACKET) if parse.maybe(LBRACKET) else {}
    if name is ops.I_MetadataAsValue:
        if values:
            raise parse.fail("g.metadata_as_value takes no attributes")
        # Its textual form retains the metadata type, without debug payloads.
        return LLVMSourceProperties(MetadataAsValue(lt.typ_metadata, None))
    if name in (ops.I_Constant, ops.I_Global, ops.I_ThreadLocal):
        key = "global" if name in (ops.I_Global, ops.I_ThreadLocal) else "constant"
        if key not in values or not isinstance(values[key], str):
            raise parse.fail(f"{format_operation_name(name)} needs a '{key}' payload")
        try:
            payload = _fragments(parse).constant(values.pop(key))
            data = parse.module.data
            pool = _pool_entry(parse, payload)
            if pool is not None and name is ops.I_Global:
                # An entry of the function's own constant pool.
                if values:
                    raise parse.fail(
                        f"the attributes of @{pool.name} are in the constant pool"
                    )
                return LLVMSourceProperties(pool)
            if (
                name in (ops.I_Global, ops.I_ThreadLocal)
                and data is not None
                and isinstance(payload, GlobalValue)
                and payload.name
                and data.symbols.get(payload.name) is payload
            ):
                if values:
                    raise parse.fail(
                        f"the attributes of @{payload.name} are in the data block"
                    )
                if name is ops.I_ThreadLocal and not (
                    isinstance(payload, (GlobalVariable, GlobalAlias))
                    and payload.thread_local_mode is not None
                ):
                    raise parse.fail(f"@{payload.name} is not thread-local")
            elif name in (ops.I_Global, ops.I_ThreadLocal):
                mode = ThreadLocalMode.GENERAL_DYNAMIC
                if name is ops.I_ThreadLocal:
                    mode = values.pop("tls", mode)
                if (
                    not isinstance(payload, GlobalValue)
                    or not values.keys() <= DEFAULT_GLOBAL_ATTRIBUTES.keys()
                    or not isinstance(mode, ThreadLocalMode)
                ):
                    raise parse.fail("invalid global payload or symbol attributes")
                for field_name, default in DEFAULT_GLOBAL_ATTRIBUTES.items():
                    value = values.get(field_name, default)
                    if type(value) is not type(default):
                        raise parse.fail(f"invalid global attribute '{field_name}'")
                    setattr(payload, field_name, value)
                if name is ops.I_ThreadLocal:
                    payload = _thread_local_variable(payload, mode)
            elif values or (
                name is ops.I_Constant and not isinstance(payload, Constant)
            ):
                raise parse.fail("invalid constant payload")
            elif (
                name is ops.I_Constant
                and isinstance(payload, Constant)
                and (native := ops.constant_operation_name(payload))
                is not ops.I_Constant
            ):
                raise parse.fail(
                    f"{type(payload).__name__} is defined by "
                    f"{format_operation_name(native)}, not by g.constant"
                )
            return LLVMSourceProperties(payload)
        except ValueError as error:
            raise parse.fail(str(error)) from error
    if "operation_bits" in values:
        raise parse.fail("the width an operation computes in is written 'bits=32'")
    if "bits" in values:
        bits = values.pop("bits")
        if type(bits) is not int or bits <= 0:
            raise parse.fail("'bits' is a positive width")
        values["operation_bits"] = bits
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
    if name in (ops.I_UndefValue, ops.I_PoisonValue) and not values:
        # As llvm2mir makes them: nothing to say beyond the type.
        return MIOperationProperties()
    probabilities = values.pop("probabilities", None)
    # A terminator's `profiled` marks its probabilities; a select's is a field.
    profiled = (
        values.pop("profiled", False)
        if name is not ops.I_Select and name.has_trait(TERMINATOR)
        else False
    )
    if type(profiled) is not bool or (profiled and probabilities is None):
        raise parse.fail("'profiled=true' requires probabilities")
    if isinstance(name, MIOperationName) and issubclass(
        name.properties_type, CallProperties
    ):
        if name in (ops.I_BuiltinCall, ops.I_BuiltinCallBr):
            # An LLVM intrinsic, or a builtin of the target's own dialect,
            # as `aarch64.overflow.sadd` (aarch64/isel/overflow.py).
            callee_name = values.get("callee_name")
            target = parse.context.dialect
            prefixes = ("llvm.",) if target is None else ("llvm.", f"{target.name}.")
            if not isinstance(callee_name, str) or not callee_name.startswith(prefixes):
                raise parse.fail(
                    "builtin call requires an LLVM intrinsic or target builtin "
                    "callee_name"
                )
        elif name in (ops.I_InlineAsmCall, ops.I_InlineAsmCallBr):
            if not isinstance(values.get("asm_string"), bytes) or not isinstance(
                values.get("constraints"), bytes
            ):
                raise parse.fail(
                    "inline assembly requires asm_string and constraints bytes"
                )
            for flag in ("side_effects", "align_stack", "intel_dialect", "can_unwind"):
                if flag in values and not isinstance(values[flag], bool):
                    raise parse.fail(f"inline assembly flag {flag} must be boolean")
        if not isinstance(values.get("function_type"), lt.FunctionType):
            raise parse.fail("call requires a function_type")
        try:
            properties = build_call_properties(name, values)
        except TypeError as error:
            raise parse.fail(str(error)) from error
    else:
        if name is ops.I_GetElementPtr and not isinstance(
            values.get("source_element_type"), lt.Type
        ):
            raise parse.fail("GEP requires an LLVM source_element_type")
        if name is ops.I_Alloca and not isinstance(
            values.get("allocated_type"), lt.Type
        ):
            raise parse.fail("alloca requires an LLVM allocated_type")
        if (
            isinstance(name, MIOperationName)
            and issubclass(name.properties_type, CompareProperties)
            and not isinstance(values.get("pred"), Predicate)
        ):
            raise parse.fail("comparison requires an LLVM Predicate in 'pred='")
        try:
            properties = ops.generic_properties(name, values)
        except TypeError as error:
            raise parse.fail(str(error)) from error
    if isinstance(properties, ops.MemoryAccessProperties):
        pool = parse.module.alias_fact_pool
        properties.tbaa = pool.intern_tag(properties.tbaa)
        properties.alias_scopes = pool.intern_scopes(properties.alias_scopes)
        properties.noalias_scopes = pool.intern_scopes(properties.noalias_scopes)
    if probabilities is not None:
        if name is ops.I_Select:
            assert isinstance(properties, ops.SelectProperties)
            properties.probabilities = probabilities
        elif name.has_trait(TERMINATOR):
            set_successor_probabilities(block, probabilities, profiled)
        else:
            raise parse.fail("probabilities require a terminator or g.select")
    return properties
