"""Little-endian LP64 Linux and macOS targets for the integer backend."""

from __future__ import annotations

import re
from typing import TYPE_CHECKING

from llvm_ir.data_layout import DataLayout
from llvm_ir.target import UnsupportedTargetError
from mir.targets import Target
from mir_parse.parse import ParseError

from .dialect import AARCH64_DIALECT
from .parse import parse_context

if TYPE_CHECKING:
    from mir.mimodule import MIModule
    from passes.driver import TargetDriver

# Clang's default layouts, including its non-default pointer address spaces.
_LINUX = (
    b"e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-"
    b"i64:64-i128:128-n32:64-S128-Fn32"
)
_MACOS = b"e-m:o-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-n32:64-S128-Fn32"


def resolve_target(triple: bytes, layout: bytes) -> tuple[bytes, DataLayout]:
    """Recognize the ABI as well as the architecture picked by the lookup."""
    _, _, system = triple.lower().partition(b"-")
    name = triple.decode("utf-8", "backslashreplace")
    if re.fullmatch(rb"(?:[a-z0-9_]+-)?linux(?:-gnu|-musl)?", system):
        default = _LINUX
    elif re.fullmatch(rb"(?:apple-|unknown-)?(?:darwin|macosx?)[0-9.]*", system):
        default = _MACOS
    else:
        raise UnsupportedTargetError(f"unsupported AArch64 target triple {name!r}")
    data = DataLayout(layout or default)
    if not data.little_endian or data.pointer_size_bits() != 64:
        raise UnsupportedTargetError(
            f"unsupported layout for {name!r}: expected little-endian LP64"
        )
    return triple, data


def _complete_parsed_module(module: MIModule) -> None:
    target = module.target
    try:
        resolve_target(target.triple.encode(), target.data_layout.encode())
    except UnsupportedTargetError as error:
        raise ParseError(str(error)) from None


def _driver() -> TargetDriver:
    from .driver import AARCH64_DRIVER  # noqa: PLC0415

    return AARCH64_DRIVER


TARGET = Target(
    name="aarch64",
    dialect=AARCH64_DIALECT,
    parse_context=parse_context,
    complete_parsed_module=_complete_parsed_module,
    resolve_target=resolve_target,
    driver=_driver,
)
