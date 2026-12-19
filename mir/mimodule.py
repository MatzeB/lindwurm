"""`MIModule`: one compilation unit in MIR.

It holds the target declarations, the functions that code is generated
for, and the module's data: an LLVM module with the global variables,
aliases, comdats, identified types, module flags, and declarations of the
symbols the code refers to (doc/mir_self_contained.md). A `.mi` file is one module:
`parse_file()` reads one and `print_file()` writes one. A function belongs
to at most one module, and `MIFunction.module` leads back to it. A driver
that compiles one function at a time adds each function as it transfers it
and removes the function once it is done, so the module never holds more
than the functions in flight.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import TYPE_CHECKING

from llvm_ir.alias_metadata import AliasFactPool
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.module import Module

from .mitarget import MITarget

if TYPE_CHECKING:
    from .mifunction import MIFunction


@dataclass(slots=True, eq=False)
class MIModule:
    target: MITarget
    functions: list[MIFunction] = field(default_factory=list, repr=False)
    # The LLVM module the data is in; None for MIR that refers to no data.
    data: Module | None = field(default=None, repr=False)
    alias_fact_pool: AliasFactPool = field(
        init=False, default_factory=AliasFactPool, repr=False
    )
    # The LLVM use-list snapshot for ELF address-significance emission.
    addrsig: tuple[str, ...] | None = None
    # The declared MIR target is authoritative. Reuse the LLVM module's
    # parsed layout when its specification matches; otherwise parse it once.
    data_layout: DataLayout = field(init=False, repr=False)

    def __post_init__(self) -> None:
        specification = self.target.data_layout.encode()
        self.data_layout = (
            self.data.data_layout
            if self.data is not None
            and self.data.data_layout.specification_bytes == specification
            else DataLayout(specification)
        )

    def add(self, function: MIFunction) -> None:
        assert function.module is None, f"{function.name} already has a module"
        function.module = self
        self.functions.append(function)
        if function.declaration is None and self.data is not None:
            declaration = self.data.symbols.get(function.name)
            if isinstance(declaration, Function):
                function.declaration = declaration

    def replace(self, old: MIFunction, new: MIFunction) -> None:
        """Put `new` in the place of `old`, as selection does with its result."""
        assert old.module is self and new.module is None
        self.functions[self.functions.index(old)] = new
        old.module = None
        new.module = self

    def remove(self, function: MIFunction) -> None:
        assert function.module is self
        self.functions.remove(function)
        function.module = None
