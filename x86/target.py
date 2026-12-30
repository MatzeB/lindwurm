"""The x86 backend as the target lookup sees it (mir/targets.py)."""

from __future__ import annotations

from typing import TYPE_CHECKING

from mir.targets import Target
from x86.dialect import X86_DIALECT
from x86.target_info import resolve_target

if TYPE_CHECKING:
    from mir.mimodule import MIModule
    from mir_parse.parse import ParseContext
    from passes.driver import TargetDriver


def _parse_context() -> ParseContext:
    from x86.parse import parse_context  # noqa: PLC0415

    return parse_context()


def _complete_parsed_module(module: MIModule) -> None:
    from x86.parsed_mir import complete_parsed_function  # noqa: PLC0415

    for function in module.functions:
        complete_parsed_function(function)


def _driver() -> TargetDriver:
    from x86.driver import X86_DRIVER  # noqa: PLC0415

    return X86_DRIVER


TARGET = Target(
    name="x86",
    dialect=X86_DIALECT,
    parse_context=_parse_context,
    complete_parsed_module=_complete_parsed_module,
    resolve_target=resolve_target,
    driver=_driver,
)
