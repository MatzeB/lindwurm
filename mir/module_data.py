"""The `data` block of a `.mi` file: the part of the module's data that its
functions refer to (doc/mir_self_contained.md).

The roots are the functions' own declarations, the globals that operation
properties refer to
(`ReferencesSymbols`, by object or by name), the personality and type infos
of exception tables and landing pads, and the symbols a constant-pool name
has to step around. `data_closure()` adds what their data refers to in turn.
A file may have several data blocks, each before the first function that
needs what it holds, as the driver writes them; they make up one module.
"""

from __future__ import annotations

from collections.abc import Iterable, Iterator
from dataclasses import fields, is_dataclass
from io import StringIO
from itertools import chain
from typing import Protocol, runtime_checkable

from ir.ir import Operation, OperationName
from llvm_ir.constants import Constant
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue
from llvm_ir.module import Module
from llvm_print.print import DataPrinter, data_closure
from mir.protocols import implements
from mir.symbol import SymbolName

from .mifunction import MIBlockProperties, MIFunction
from .mimodule import MIModule


@runtime_checkable
class ReferencesSymbols(Protocol):
    """Operation properties, or a field of them, that refer to globals: as
    objects of the module's data, or by name."""

    def symbol_references(
        self, kind: OperationName
    ) -> Iterable[GlobalValue | SymbolName]:
        """Those of an operation of `kind`, which these properties are of."""
        ...


def constant_globals(value: object) -> Iterator[GlobalValue]:
    """The globals in a constant, or in a tuple or list of them."""
    if isinstance(value, GlobalValue):
        yield value
    elif isinstance(value, Constant):
        for operand in value.operands:
            yield from constant_globals(operand)
    elif isinstance(value, (tuple, list)):
        for item in value:
            yield from constant_globals(item)


def _operation_references(operation: Operation) -> Iterator[GlobalValue | SymbolName]:
    properties = operation.properties
    if implements(properties, ReferencesSymbols):
        yield from properties.symbol_references(operation.name)
    elif is_dataclass(properties):
        for field in fields(properties):
            value = getattr(properties, field.name)
            if implements(value, ReferencesSymbols):
                yield from value.symbol_references(operation.name)


def _function_references(function: MIFunction) -> Iterator[GlobalValue | SymbolName]:
    for block in function:
        properties = block.properties
        if isinstance(properties, MIBlockProperties) and properties.actions:
            for clause in properties.actions.clauses:
                yield from (
                    SymbolName(name) for name in clause.type_infos if name is not None
                )
        for operation in block:
            yield from _operation_references(operation)
    yield from constant_globals(function.personality)
    if function.exceptions is not None:
        yield SymbolName(function.exceptions.personality)
        yield from (SymbolName(name) for name in function.exceptions.type_infos if name)


def _pool_symbols(data: Module, function_name: str) -> Iterator[GlobalValue]:
    """The symbols a constant-pool name of the function steps around
    (x86/isel/legalize.py)."""
    prefix = f"const.{function_name}."
    return (symbol for name, symbol in data.symbols.items() if name.startswith(prefix))


def llvm_references(functions: Iterable[Function]) -> list[GlobalValue]:
    """The globals that LLVM definitions refer to, themselves included: what
    their MIR will refer to once they are transferred, for a driver that
    writes the data before it compiles them."""
    roots: list[GlobalValue] = []
    for function in functions:
        roots.append(function)
        roots.extend(constant_globals(list(function.operands)))
        for block in function.basic_blocks:
            for instruction in block:
                roots.extend(constant_globals(list(instruction.operands)))
    return roots


def mir_symbol_uses(module: MIModule) -> set[str]:
    """Symbol uses when hand-written MIR has no LLVM use-list snapshot."""
    return {
        str(value) if isinstance(value, str) else value.name
        for function in module.functions
        for value in _function_references(function)
    }


def referenced_globals(
    module: MIModule,
    functions: Iterable[MIFunction] | None = None,
    extra: Iterable[GlobalValue] = (),
) -> set[GlobalValue]:
    """The globals of the module's data that `functions`, by default all of
    the module's, and `extra` need."""
    data = module.data
    if data is None:
        return set()
    roots: list[GlobalValue] = [
        symbol for symbol in extra if data.symbols.get(symbol.name) is symbol
    ]
    for function in module.functions if functions is None else functions:
        declaration = function.declaration
        if (
            declaration is not None
            and data.symbols.get(declaration.name) is declaration
        ):
            roots.append(declaration)
        for reference in _function_references(function):
            symbol = (
                data.symbols.get(reference) if isinstance(reference, str) else reference
            )
            if symbol is not None and data.symbols.get(symbol.name) is symbol:
                roots.append(symbol)
        roots.extend(_pool_symbols(data, function.name))
    return data_closure(roots)


def data_block(
    module: MIModule,
    functions: Iterable[MIFunction] | None = None,
    printer: DataPrinter | None = None,
    extra: Iterable[GlobalValue] = (),
) -> str:
    """The `data { ... }` block for `functions`, by default all of the
    module's, or nothing when they need no data. A file written function by
    function passes the same `printer` each time, so that each block holds
    only what no earlier one did."""
    data = module.data
    if data is None:
        return ""
    if printer is None:
        printer = DataPrinter(data)
    assert printer.module is data
    if not printer.started and module.addrsig is not None:
        extra = chain(
            extra,
            (data.symbols[name] for name in module.addrsig if name in data.symbols),
        )
    if not printer.started and data.module_asm:
        # Assembler text can name any of the module's symbols.
        extra = chain(extra, data.globals)
    text = StringIO()
    chosen = module.functions if functions is None else list(functions)
    debug_nodes = [
        node
        for function in chosen
        if function.debug is not None
        for node in (function.debug.subprogram, *function.debug.variables)
    ]
    printer.print(text, referenced_globals(module, functions, extra), debug_nodes)
    return f"data {{\n{text.getvalue()}}}\n" if text.getvalue() else ""
