"""The `data` block of a `.mi` file: the part of the module's data that its
functions refer to (doc/mir_self_contained.md).

The roots are the globals that operation properties refer to
(`ReferencesSymbols`, by object or by name), the personality and type infos
of exception tables and landing pads, and the symbols a constant-pool name
has to step around. `data_closure()` adds what their data refers to in turn.
"""

from __future__ import annotations

from collections.abc import Iterable, Iterator
from dataclasses import fields, is_dataclass
from io import StringIO
from typing import Protocol, runtime_checkable

from ir.ir import Operation
from llvm_ir.constants import Constant
from llvm_ir.globals import GlobalValue
from llvm_ir.module import Module
from llvm_print.print import data_closure, print_module_data

from .mifunction import MIBlockProperties, MIFunction
from .mimodule import MIModule


@runtime_checkable
class ReferencesSymbols(Protocol):
    """Operation properties, or a field of them, that refer to globals: as
    objects of the module's data, or by name."""

    def symbol_references(self) -> Iterable[GlobalValue | str]: ...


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


def _operation_references(operation: Operation) -> Iterator[GlobalValue | str]:
    properties = operation.properties
    if isinstance(properties, ReferencesSymbols):
        yield from properties.symbol_references()
    elif is_dataclass(properties):
        for field in fields(properties):
            value = getattr(properties, field.name)
            if isinstance(value, ReferencesSymbols):
                yield from value.symbol_references()


def _function_references(function: MIFunction) -> Iterator[GlobalValue | str]:
    for block in function:
        properties = block.properties
        if isinstance(properties, MIBlockProperties) and properties.actions:
            for clause in properties.actions.clauses:
                yield from (name for name in clause.type_infos if name is not None)
        for operation in block:
            yield from _operation_references(operation)
    if function.exceptions is not None:
        yield function.exceptions.personality
        yield from (name for name in function.exceptions.type_infos if name)


def _pool_symbols(data: Module, function_name: str) -> Iterator[GlobalValue]:
    """The symbols a constant-pool name of the function steps around
    (x86/isel/legalize.py)."""
    prefix = f"const.{function_name}."
    return (symbol for name, symbol in data.symbols.items() if name.startswith(prefix))


def referenced_globals(module: MIModule) -> set[GlobalValue]:
    """The globals of the module's data that its functions need."""
    data = module.data
    if data is None:
        return set()
    roots: list[GlobalValue] = []
    for function in module.functions:
        for reference in _function_references(function):
            symbol = (
                data.symbols.get(reference) if isinstance(reference, str) else reference
            )
            if symbol is not None and data.symbols.get(symbol.name) is symbol:
                roots.append(symbol)
        roots.extend(_pool_symbols(data, function.name))
    return data_closure(roots)


def data_block(module: MIModule) -> str:
    """The `data { ... }` block for the module's functions, or nothing when
    the module has no data they could need."""
    data = module.data
    if data is None:
        return ""
    text = StringIO()
    print_module_data(text, data, referenced_globals(module))
    return f"data {{\n{text.getvalue()}}}\n" if text.getvalue() else ""
