from __future__ import annotations

from enum import Enum


class UnsupportedTargetError(ValueError):
    """A target triple whose architecture has no backend."""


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


def is_darwin(triple: bytes) -> bool:
    """Whether `triple` names one of Apple's operating systems, as LLVM's
    Triple::isOSDarwin: macOS, iOS, tvOS, watchOS, visionOS, DriverKit."""
    components = triple.lower().split(b"-")
    return any(
        component.startswith(
            (b"darwin", b"macos", b"ios", b"tvos", b"watchos", b"xros", b"driverkit")
        )
        for component in components[1:]
    )
