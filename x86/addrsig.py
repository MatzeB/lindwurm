"""ELF address-significance metadata, emitted at the end of a module."""

from __future__ import annotations

from collections.abc import Collection, Mapping
from itertools import chain
from typing import TextIO

from llvm_ir.dll_storage_class import DLLStorageClass
from llvm_ir.globals import GlobalAlias, GlobalIFunc, GlobalVariable
from llvm_ir.module import Module
from llvm_ir.unnamed_addr import UnnamedAddr


def address_significant_symbols(
    module: Module, extra_uses: Collection[str] = ()
) -> tuple[str, ...]:
    """LLVM AsmPrinter's used, address-significant globals in emission order.

    Even a direct call counts as a use. Take the snapshot before codegen
    strips each LLVM function body and removes its operand uses.
    """
    return tuple(
        value.name
        for value in chain(
            module.functions,
            (value for value in module.globals if isinstance(value, GlobalVariable)),
            (value for value in module.globals if isinstance(value, GlobalAlias)),
            (value for value in module.globals if isinstance(value, GlobalIFunc)),
        )
        if (value.uses or value.name in extra_uses)
        and value.unnamed_addr is UnnamedAddr.NONE
        and value.dll_storage_class is not DLLStorageClass.DLLIMPORT
        and not value.name.startswith("llvm.")
        and not (
            isinstance(value, GlobalVariable) and value.thread_local_mode is not None
        )
    )


def emit_addrsig(
    out: TextIO, names: tuple[str, ...], symbol_names: Mapping[str, str]
) -> None:
    out.write("\t.addrsig\n")
    out.writelines(f"\t.addrsig_sym {symbol_names[name]}\n" for name in names)
