"""One lookup from a target triple to its backend.

The architecture component of the triple picks the backend; an input without
a triple compiles for x86-64, as it always has. Each backend is imported
locally, on the first input that names it, so that compiling for one target
loads nothing of another and the generic modules load none. There is no
registry and no selected target: the caller keeps what the lookup returns.

`Target` is what generic code needs of a backend before its driver takes
over: the MIR dialect, the parse context for MIR text and the completion of
a parsed module, and the defaults for LLVM input without target headers.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from importlib import import_module
from typing import TYPE_CHECKING, TextIO

from llvm_ir.target import UnsupportedTargetError
from mir.target_dialect import TargetDialect

if TYPE_CHECKING:
    from llvm_ir.data_layout import DataLayout
    from mir.mimodule import MIModule
    from mir.mitarget import MITarget
    from mir_parse.parse import ParseContext
    from passes.driver import TargetDriver


@dataclass(slots=True, frozen=True)
class Target:
    name: str
    dialect: TargetDialect
    # A fresh context for reading the target's MIR text.
    parse_context: Callable[[], ParseContext]
    # What reading a module leaves to the target, function by function.
    complete_parsed_module: Callable[[MIModule], None]
    # The triple and data layout of LLVM input, with the target's defaults
    # for those its headers leave out.
    resolve_target: Callable[[bytes, bytes], tuple[bytes, DataLayout]]
    # The record of the pass driver (passes/driver.py), imported on first
    # use; None while the backend cannot compile.
    driver: Callable[[], TargetDriver] | None


# The architecture component of a triple, as LLVM spells it, and the package
# of its backend. x86 keeps every spelling it accepted before the lookup.
_ARCHITECTURES = {
    b"x86_64": "x86",
    b"x86_64h": "x86",
    b"amd64": "x86",
    b"x86": "x86",
    b"i386": "x86",
    b"i486": "x86",
    b"i586": "x86",
    b"i686": "x86",
    b"aarch64": "aarch64",
    b"arm64": "aarch64",
}


def backend_name(triple: bytes | str) -> str:
    """The package of the backend for `triple`; x86 for none."""
    if isinstance(triple, str):
        triple = triple.encode("utf-8", "surrogateescape")
    if not triple:
        return "x86"
    architecture = triple.split(b"-", 1)[0].lower()
    name = _ARCHITECTURES.get(architecture)
    if name is None:
        raise UnsupportedTargetError(
            f"unsupported target triple {_spell(triple)}: no backend for the "
            f"architecture {_spell(architecture)}"
        )
    return name


def target_for_triple(triple: bytes | str) -> Target:
    """The backend for `triple`, imported on first use."""
    name = backend_name(triple)
    module_name = f"{name}.target"
    try:
        module = import_module(module_name)
    except ModuleNotFoundError as error:
        if error.name not in (name, module_name):
            raise
        raw = triple if isinstance(triple, bytes) else triple.encode()
        raise UnsupportedTargetError(
            f"unsupported target triple {_spell(raw)}: the {name} backend "
            "cannot compile yet"
        ) from None
    target = module.TARGET
    assert isinstance(target, Target)
    return target


def driver_for_triple(triple: bytes | str) -> TargetDriver:
    """The pass driver's record of the backend for `triple`."""
    target = target_for_triple(triple)
    if target.driver is None:
        raw = triple if isinstance(triple, bytes) else triple.encode()
        raise UnsupportedTargetError(
            f"unsupported target triple {_spell(raw)}: the {target.name} "
            "backend cannot compile yet"
        )
    return target.driver()


def resolve_target(triple: bytes, layout: bytes) -> tuple[bytes, DataLayout]:
    """The LLVM reader's target callback: the headers of `triple`'s backend."""
    return target_for_triple(triple).resolve_target(triple, layout)


def target_parse_context(target: MITarget) -> ParseContext:
    """The parse context for MIR text whose declarations name `target`."""
    return target_for_triple(target.triple).parse_context()


def _spell(text: bytes) -> str:
    return repr(text.decode("utf-8", "backslashreplace"))


def read_mir(fp: TextIO) -> MIModule:
    """A MIR file, read and completed by the backend its declarations name.
    Raises `ParseError` on bad input, an unsupported triple included."""
    from mir_parse.parse import parse_file  # noqa: PLC0415

    module = parse_file(target_parse_context, fp)
    target_for_triple(module.target.triple).complete_parsed_module(module)
    return module
