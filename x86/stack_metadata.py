"""ELF stack-size records and LLVM-compatible stack-usage text."""

from __future__ import annotations

import os
from dataclasses import dataclass, field
from typing import TextIO

from debuginfo.metadata import DI
from mir.mifunction import DYNAMIC_STACK, MIFunction


@dataclass(slots=True)
class StackSizeSections:
    """Share one link-ordered stack-size section per input text section."""

    anchors: dict[str, str] = field(default_factory=dict)

    def emit(
        self,
        out: TextIO,
        function: MIFunction,
        text_section: str,
        begin: str,
        group: str | None,
    ) -> None:
        if function.has_property(DYNAMIC_STACK):
            return
        # Using a defined label as the link-order operand also works for
        # text sections with the same name and different unique IDs.
        anchor = self.anchors.setdefault(text_section, begin)
        flags = "o" if group is None else "oG"
        suffix = "" if group is None else f",{group}"
        out.write(
            f'\t.pushsection\t.stack_sizes,"{flags}",@progbits,{anchor}{suffix}\n'
            f"\t.quad\t{begin}\n"
            f"\t.uleb128\t{function.frame_size}\n"
            "\t.popsection\n"
        )


def stack_usage_entry(function: MIFunction, input_name: str) -> bytes:
    """One .su row, excluding the return address from the frame size."""
    if function.debug is not None:
        subprogram = DI(function.debug.subprogram)
        file = subprogram.node("file")
        filename = DI(file).string("filename") if file is not None else b""
        location = filename + b":" + str(subprogram.integer("line")).encode()
    else:
        location = os.fsencode(input_name)
    kind = "dynamic" if function.has_property(DYNAMIC_STACK) else "static"
    return location + f":{function.name}\t{function.frame_size}\t{kind}\n".encode(
        "utf-8", "surrogateescape"
    )
