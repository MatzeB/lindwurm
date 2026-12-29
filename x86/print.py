from __future__ import annotations

from dataclasses import Field, fields, is_dataclass
from typing import Any, TextIO

from ir.ir import Operation
from ir.print import PrintContext, format_name
from isel.generic_print import print_attributes as print_generic_attributes
from isel.generic_print import print_type as print_generic_type
from mir.jump_table import MIJumpTable, jump_tables
from mir.mifunction import MIFunction, operation_function
from mir.mioperation import is_mi_operation
from mir.mistack import StackObject
from mir.pseudo_probe import call_probe, probe_text
from mir.registers import RegisterClass
from mir_parse.scan import quote_string
from mir_print.print import (
    format_probabilities,
    format_stack_object_name,
    format_successor_probabilities,
)
from mir_print.print import print_context as mir_print_context

from .dialect import X86_DIALECT
from .fp80_expression import ExpressionProgram
from .inline_asm import InlineAsmProperties
from .operands import (
    CCODE,
    AddressProperties,
    ConstantAddress,
    RelocationType,
    select_hints,
)
from .trap import TrapProperties


def _constant_address_str(address: ConstantAddress, function: MIFunction | None) -> str:
    """A symbol/relocation/offset triple, printed as the assembler would.

    Unlike `x86/emit.py` this keeps the relocation explicit rather than turning
    it into a `$rip` base, and never raises: a debug printer has to survive
    every intermediate state, including a STACK_ADDRESS that prologue/epilogue
    lowering has not resolved yet.
    """
    symbol = address.symbol_or_stackaddress
    relocation = address.relocation
    show_relocation = relocation is not RelocationType.ABSOLUTE
    if isinstance(symbol, StackObject):
        result = format_stack_object_name(function, symbol)
        # The name already says this is a frame slot, so STACK_ADDRESS adds
        # nothing. Any other relocation on one is a bug worth seeing.
        show_relocation = relocation is not RelocationType.STACK_ADDRESS
    elif isinstance(symbol, MIJumpTable):
        tables = [table for _, table in jump_tables(function)] if function else []
        result = f"jt({tables.index(symbol)})" if symbol in tables else "jt(?)"
    elif isinstance(symbol, str):
        result = "@" + format_name(symbol)
    else:
        result = ""

    if show_relocation:
        result += f"@{relocation.name}"

    offset = address.offset
    if not result:
        result = f"{offset:d}"
    elif offset != 0:
        result += f" {offset:+d}"
    return result


def _address_str(
    address_properties: AddressProperties, function: MIFunction | None
) -> str:
    """An addressing mode in AT&T layout, `base`/`index` as operand indices.

    Those are indices into the operation's own operand list, so they print as
    `#index` rather than as the value they currently point at -- what the
    properties store is exactly what `remap_mi_operands()` has to keep correct.
    """
    address = address_properties.address
    result = _constant_address_str(address, function) if address is not None else ""
    segment = address_properties.segment
    if segment is not None:
        result = f"$x.segment.{segment.name.lower()}:{result or '0'}"

    base = address_properties.base
    index = address_properties.index
    if base < 0 and index < 0:
        return result or "()"

    result += "("
    if base >= 0:
        result += f"#{base}"
    if index >= 0:
        result += f",#{index}"
        scale = address_properties.scale
        if scale > 0:
            result += f",{1 << scale}"
    result += ")"
    return result


def _property_str(field: Field[Any], value: Any, function: MIFunction | None) -> str:
    """Render one properties field, dispatching on its declared type.

    `from __future__ import annotations` leaves annotations as strings, so this
    matches on the source text. That is not just a shortcut: `RegisterUnits` is
    a plain `int` alias, and only the annotation tells a clobber mask from an
    immediate. Properties types are generated from a fixed set of operand kinds
    (see `x86/llvmtables/make_instruction_defs.py`), so the set of strings to
    match is small and closed.
    """
    match field.type:
        case "ExpressionProgram":
            assert isinstance(value, ExpressionProgram)
            return quote_string(value.code)
        case "RegisterUnits":
            assert isinstance(value, int)
            return hex(value)
        case (
            "AddressProperties"
            | "NoRexAddress"
            | "XMMIndexAddress"
            | "YMMIndexAddress"
            | "EVEXXMMIndexAddress"
            | "EVEXYMMIndexAddress"
            | "ZMMIndexAddress"
        ):
            assert isinstance(value, AddressProperties)
            return _address_str(value, function)
        case "ConstantAddress":
            assert isinstance(value, ConstantAddress)
            return _constant_address_str(value, function)
        case "CCODE":
            assert isinstance(value, CCODE)
            return X86_DIALECT.symbol(value)
        case "RegisterClass | None":
            # ARBITRARY of the state type has no register class.
            if value is None:
                return "state"
            assert isinstance(value, RegisterClass)
            return f"x.{value.name.lower()}"
        case "int":
            assert isinstance(value, int)
            return f"{value:d}"
        case "int | ConstantAddress":
            if isinstance(value, ConstantAddress):
                return _constant_address_str(value, function)
            assert isinstance(value, int)
            return f"{value:d}"
        case _:
            return repr(value)


def _asm_operands_text(
    properties: InlineAsmProperties, function: MIFunction | None
) -> str:
    """How MIR writes the template's operands: `("m1:16", "r1:32")`, then
    the ties of operands to results, `ties=(2: 1)`."""
    entries = []
    for entry in properties.asm.entries:
        address = entry.address
        if address is None:
            entries.append(quote_string(entry.text()))
        elif (
            address.base >= 0
            and address.index < 0
            and address.address is None
            and address.segment is None
        ):
            entries.append(quote_string(f"m{address.base}:{entry.bits}"))
        else:
            frame = f":{entry.index}" if entry.index >= 0 else ""
            entries.append(f'"m:{entry.bits}{frame}" {_address_str(address, function)}')
    text = "(" + ", ".join(entries) + ")"
    if properties.asm.ties:
        ties = ", ".join(
            f"{operand}: {result}" for operand, result in properties.asm.ties
        )
        text += f", ties=({ties})"
    return text


def print_attributes(out: PrintContext, operation: Operation) -> None:
    """The `print_attributes` hook: x86 keeps immediates and addresses here.

    These print in brackets ahead of the operands, like generic attributes.
    Field order is fixed by the operation's properties type, so the values
    print bare rather than as `name=value`.
    """
    if not is_mi_operation(operation):
        print_generic_attributes(out, operation)
        return
    properties = operation.properties
    if not is_dataclass(properties) or isinstance(properties, type):
        return
    if isinstance(properties, InlineAsmProperties):
        # `INLINEASM_BR` is a terminator: its successors' probabilities follow.
        probabilities = format_successor_probabilities(operation)
        tail = "" if probabilities is None else f", {probabilities}"
        dialect = "intel, " if properties.intel_dialect else ""
        out.write(
            f" [{quote_string(properties.template)}, "
            f"{_asm_operands_text(properties, operation_function(operation))}, "
            f"{dialect}"
            f"{hex(properties.clobbers)}{tail}]"
        )
        return
    if isinstance(properties, TrapProperties):
        if properties.slots:
            function = operation_function(operation)
            kept = ", ".join(
                f"{position}: {format_stack_object_name(function, slot)}"
                for position, slot in zip(
                    properties.folded, properties.slots, strict=True
                )
            )
            out.write(f" [{kept}]")
        return

    function = operation_function(operation)
    parts: list[str] = []
    for field in fields(properties):
        name = field.name
        # The parallel operand constraints already print next to the operands.
        if (
            name == "operand_constraints"
            or field.metadata.get("hint")
            or field.metadata.get("probe")
        ):
            continue
        parts.append(_property_str(field, getattr(properties, name), function))
    probe = call_probe(operation)
    if probe is not None:
        parts.append(f"pseudo_probe={quote_string(probe_text(probe))}")
    hints = format_select_hints(properties)
    if hints is not None:
        parts.append(hints)
    probabilities = format_successor_probabilities(operation)
    if probabilities is not None:
        parts.append(probabilities)

    if parts:
        out.write(f" [{', '.join(parts)}]")


def format_select_hints(properties: object) -> str | None:
    """A conditional move's select hints (`SelectHintProperties`), in the
    spelling of a branch's successor probabilities; None without any."""
    hints = select_hints(properties)
    if hints is None:
        return None
    parts: list[str] = []
    if hints.probabilities is not None:
        parts.append(format_probabilities(hints.probabilities))
        if hints.profiled:
            parts.append("profiled=true")
    if hints.unpredictable:
        parts.append("unpredictable=true")
    return ", ".join(parts) or None


def print_context(out: TextIO) -> PrintContext:
    context = mir_print_context(out, X86_DIALECT)
    context.print_type = print_generic_type
    context.print_attributes = print_attributes
    return context
