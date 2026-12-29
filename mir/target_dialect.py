"""How a target's dialect is spelled in MIR text and in diagnostics.

Generic MIR is `g = import generic`; a target adds its own dialect, such as
`x = import x86`, for its operations, physical registers, register classes
and named constants. The parse, print and verify contexts carry the
target's `TargetDialect`, so the generic layers never name a target: what
they write or read for a register comes from here.
"""

from __future__ import annotations

from collections.abc import Mapping
from dataclasses import dataclass, field
from enum import Enum

from mir.registers import Register, RegisterClass


@dataclass(slots=True, frozen=True)
class TargetDialect:
    # The dialect's name in `alias = import name`, and the alias the printer
    # writes for it.
    name: str
    alias: str
    # A register named in parser hints: `'$x.rdi' as an operand`.
    example_register: str
    # The target's named constants by kind (`$x.segment.fs`), and whether
    # a kind's members also spell without it (`$x.sign`).
    symbol_namespaces: Mapping[str, tuple[type[Enum], bool]] = field(
        default_factory=dict
    )
    # Kinds of an older text form, `$CC.SIGN`, that the parser names the
    # replacement of, and whether it hints at the replacement of uppercase
    # registers (`$RDI`).
    legacy_symbol_kinds: Mapping[str, str] = field(default_factory=dict)
    legacy_registers: bool = False

    def register(self, register: Register) -> str:
        """A physical register as an operand: `$x.rdi`."""
        return f"${self.alias}.{register.name.lower()}"

    def register_type(self, register: Register) -> str:
        """A physical register as a type constraint: `x.rdi`."""
        return f"{self.alias}.{register.name.lower()}"

    def register_class(self, register_class: RegisterClass) -> str:
        """A register class: `x.gr64`."""
        return f"{self.alias}.{register_class.name.lower()}"

    def symbol(self, value: Enum) -> str:
        """One of the target's named constants: `$x.sign`, `$x.segment.fs`."""
        for kind, (enum, unqualified) in self.symbol_namespaces.items():
            if isinstance(value, enum):
                member = value.name.lower()
                if unqualified:
                    return f"${self.alias}.{member}"
                return f"${self.alias}.{kind}.{member}"
        raise ValueError(f"not a named constant of {self.name}: {value!r}")


def unqualified_symbols(
    dialect: str, namespaces: Mapping[str, tuple[type[Enum], bool]]
) -> dict[str, Enum]:
    """The members of the kinds that spell without their kind, by lowercase
    name; two such kinds must not share a name."""
    result: dict[str, Enum] = {}
    for enum, unqualified in namespaces.values():
        if not unqualified:
            continue
        for member in enum:
            name = member.name.lower()
            if name in result:
                raise ValueError(
                    f"colliding unqualified MIR symbol {(dialect, name)!r}"
                )
            result[name] = member
    return result
