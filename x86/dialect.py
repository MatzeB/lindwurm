"""The x86 dialect's spelling in MIR: `x = import x86`, registers such as
`$x.rdi`, classes such as `x.gr64`, condition codes `$x.sign` and segments
`$x.segment.fs`."""

from __future__ import annotations

from mir.target_dialect import TargetDialect
from x86.operands import CCODE, Segment

X86_DIALECT = TargetDialect(
    name="x86",
    alias="x",
    example_register="rdi",
    symbol_namespaces={"cc": (CCODE, True), "segment": (Segment, False)},
    legacy_symbol_kinds={"CC": "cc"},
    legacy_registers=True,
)
