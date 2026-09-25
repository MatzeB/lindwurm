"""Fresh value names for instructions a pass adds to a function."""

from __future__ import annotations

from llvm_ir.function import Function


class Namer:
    """Names unused in a function: `base`, then `base1`, `base2`, ..., the
    way LLVM uniquifies them."""

    def __init__(self, function: Function) -> None:
        names = {value.name for value in function.arguments}
        names.update(block.name for block in function.basic_blocks)
        names.update(inst.name for block in function.basic_blocks for inst in block)
        self._names: set[str | None] = names
        self._serials: dict[str, int] = {}

    def __call__(self, base: str) -> str:
        name = base
        serial = self._serials.get(base, 0)
        while name in self._names:
            serial += 1
            name = f"{base}{serial}"
        self._serials[base] = serial
        self._names.add(name)
        return name
