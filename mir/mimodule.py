"""`MIModule`: one compilation unit in MIR.

It holds the target declarations and the functions that code is generated
for (doc/mir_self_contained.md). A `.mi` file is one module:
`parse_file()` reads one and `print_file()` writes one. A function belongs
to at most one module, and `MIFunction.module` leads back to it. A driver
that compiles one function at a time adds each function as it transfers it
and removes the function once it is done, so the module never holds more
than the functions in flight.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import TYPE_CHECKING

from llvm_ir.data_layout import DataLayout

from .target import MIRTarget

if TYPE_CHECKING:
    from .mifunction import MIFunction


@dataclass(slots=True, eq=False)
class MIModule:
    target: MIRTarget
    functions: list[MIFunction] = field(default_factory=list, repr=False)
    # The target's data layout, parsed once for every pass that asks.
    data_layout: DataLayout = field(init=False, repr=False)

    def __post_init__(self) -> None:
        self.data_layout = DataLayout(self.target.data_layout.encode())

    def add(self, function: MIFunction) -> None:
        assert function.module is None, f"{function.name} already has a module"
        function.module = self
        self.functions.append(function)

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
