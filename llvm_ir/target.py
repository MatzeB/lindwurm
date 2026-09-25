from __future__ import annotations

from enum import Enum


class ObjectFormat(Enum):
    ELF = "elf"
    MACHO = "macho"
    COFF = "coff"


def recommended_object_format(triple: bytes) -> ObjectFormat:
    """Return the conventional object format for an LLVM target triple.

    Unknown and empty triples retain the project's historical ELF default.
    """
    components = triple.lower().split(b"-")
    if b"apple" in components or any(
        component.startswith((b"darwin", b"macos")) for component in components
    ):
        return ObjectFormat.MACHO
    if any(
        component.startswith((b"windows", b"win32", b"mingw", b"cygwin"))
        for component in components
    ):
        return ObjectFormat.COFF
    return ObjectFormat.ELF
