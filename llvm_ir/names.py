"""Quoting of LLVM names and strings, and fresh value names for passes."""

from __future__ import annotations

import re

from llvm_ir.function import Function

PLAIN_NAME = re.compile(r"[-a-zA-Z$._][-a-zA-Z$._0-9]*")


def format_string(data: bytes) -> str:
    """`data` between quotes, with everything but plain characters escaped."""
    chars = []
    for byte in data:
        if 0x20 <= byte < 0x7F and byte not in (ord('"'), ord("\\")):
            chars.append(chr(byte))
        else:
            chars.append(f"\\{byte:02X}")
    return '"' + "".join(chars) + '"'


def format_name(name: str) -> str:
    """A global, local, comdat or metadata name, quoted if it has to be."""
    if PLAIN_NAME.fullmatch(name) is not None:
        return name
    return format_string(name.encode("utf-8", errors="surrogateescape"))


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
