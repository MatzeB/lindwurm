"""Print integer instruction fields in TableGen order before the operands,
and a branch's successor probabilities after them."""

from __future__ import annotations

from typing import TextIO

from ir.ir import Operation
from ir.print import PrintContext, format_name
from isel import generic_print
from mir.arbitrary import ArbitraryProperties
from mir.jump_table import MIJumpTable, jump_tables
from mir.mifunction import operation_function
from mir.mioperation import MIOperationName
from mir_parse.scan import quote_string
from mir_print.print import (
    MIPrintContext,
    format_stack_object_name,
    format_successor_probabilities,
)
from mir_print.print import print_context as mir_print_context

from .calls import CallProperties
from .dialect import AARCH64_DIALECT
from .inline_asm import AsmProperties
from .isel.jump_tables import JumpTableDestProperties
from .operands import (
    ImmediateOperand,
    LogicalImmediateOperand,
    MemoryProperties,
    PageOperand,
    PageReference,
    ShiftOperand,
)
from .stack import StackProperties


def print_attributes(out: PrintContext, operation: Operation) -> None:
    name = operation.name
    if isinstance(operation.properties, ArbitraryProperties):
        cls = operation.properties.register_class
        if cls is not None:
            out.write(f" [{AARCH64_DIALECT.register_class(cls)}]")
        return
    if name.namespace != AARCH64_DIALECT.name:
        generic_print.print_attributes(out, operation)
        return
    assert isinstance(name, MIOperationName)
    props = operation.props(name.properties_type)
    values = []
    if isinstance(props, AsmProperties):
        values.extend([quote_string(props.template), str(props.clobbers)])
        values.extend(quote_string(b.text()) for b in props.asm.entries)
    for spec in name.operands_results:
        if isinstance(
            spec, (ImmediateOperand, LogicalImmediateOperand, ShiftOperand, PageOperand)
        ):
            assert spec.name is not None
            value = getattr(props, spec.name)
            if isinstance(value, PageReference):
                prefix = "got " if value.got else "private " if value.private else ""
                suffix = f" plus {value.addend}" if value.addend else ""
                values.append(f"{prefix}@{format_name(value.symbol)}{suffix}")
            else:
                values.append(str(value))
    if isinstance(props, JumpTableDestProperties):
        values.append(_table_name(operation, props.table.table))
    if isinstance(props, CallProperties) and props.symbol is not None:
        values.append(
            ("private " if props.private else "") + "@" + format_name(props.symbol)
        )
    if isinstance(props, MemoryProperties):
        if props.align:
            values.append(f"align {props.align}")
        if props.volatile:
            values.append("volatile")
    if isinstance(props, StackProperties):
        values.append(
            format_stack_object_name(operation_function(operation), props.slot)
        )
        if props.displacement:
            values.append(str(props.displacement))
    probabilities = format_successor_probabilities(operation)
    if probabilities is not None:
        values.append(probabilities)
    if values:
        out.write(f" [{', '.join(values)}]")


def _table_name(operation: Operation, table: MIJumpTable | None) -> str:
    """`jt(N)`, N the table's place in the function's `jump_tables`."""
    function = operation_function(operation)
    tables = [t for _, t in jump_tables(function)] if function is not None else []
    return f"jt({tables.index(table)})" if table in tables else "jt(?)"


def print_context(out: TextIO) -> MIPrintContext:
    context = mir_print_context(out, AARCH64_DIALECT)
    assert isinstance(context, MIPrintContext)
    context.print_type = generic_print.print_type
    context.print_attributes = print_attributes
    return context
