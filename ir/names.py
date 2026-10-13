"""LLVM-style quoted names and byte strings, shared by IR dialect printers."""

from __future__ import annotations

import re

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
