from __future__ import annotations

from dataclasses import dataclass, field

from .function import Function
from .globals import GlobalValue, GlobalVariable


@dataclass(slots=True)
class Module:
    module_id: str
    source_filename: str = ""
    target_triple: str = ""
    globals: list[GlobalVariable] = field(init=False, default_factory=list)
    functions: list[Function] = field(init=False, default_factory=list)
    symbols: dict[str, GlobalValue] = field(init=False, default_factory=dict)

    def add_global(self, global_: GlobalValue) -> None:
        if isinstance(global_, Function):
            self.functions.append(global_)
        elif isinstance(global_, GlobalVariable):
            self.globals.append(global_)
        name = global_.name
        assert name not in self.symbols
        self.symbols[name] = global_

    def _add_symbol(self, global_: GlobalValue) -> None:
        name = global_.name
        self.symbols[name] = global_
