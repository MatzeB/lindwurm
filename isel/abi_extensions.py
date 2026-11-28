"""What a legalized integer's carrier holds above its source bits.

An integer carrier defines the low source bits of its value; above them
its bits are unspecified unless its type declares an `Extension`
(`LegalizedScalarType.extension`): the bits up to `extent_bits` copy the
sign bit (SIGN), are zero (ZERO), or both, which a nonnegative value whose
top source bit is clear satisfies at once. For example a constant 1 of
type `i32<i8>` is BOTH to 32 bits, -1 only SIGN.

The ABI states what it requires of arguments and return values by the
same record (x86/isel/abi_phases.py), with SIGN or ZERO. A value
satisfies a requirement it `covers()`. Legalization asks `known_extended()`
(isel/legalize.py) before it extends a value, and the verifier asks that
what reads the carrier above the source bits gets a value that covers it
(isel/generic_type_verify.py). doc/mir_verify.md, "Extensions", has the
producers and consumers.
"""

from __future__ import annotations

from dataclasses import dataclass
from enum import Enum


class ExtensionKind(Enum):
    SIGN = "sign"
    ZERO = "zero"
    # A known nonnegative source value. It has a clear sign bit and the
    # result is both zero-extended and sign-extended.
    BOTH = "both"


@dataclass(slots=True, frozen=True)
class Extension:
    kind: ExtensionKind
    source_bits: int
    extent_bits: int

    def covers(self, kind: ExtensionKind, width: int) -> bool:
        """Whether the value is extended by `kind` to at least `width` bits:
        the same kind, or BOTH, which covers either."""
        return (
            self.kind is kind or self.kind is ExtensionKind.BOTH
        ) and self.extent_bits >= width


def constant_extension(value: int, source_bits: int, carrier_bits: int) -> Extension:
    """The extension of an integer constant `value` of `source_bits` in a
    carrier, which holds `value` itself (selection materializes it so): the
    parser's signed value, a sign extension, and a zero extension as well
    where it is not negative. An `i1` true stays 1, which sets the top
    source bit: only a zero extension."""
    if value < 0:
        kind = ExtensionKind.SIGN
    elif value >> (source_bits - 1):
        kind = ExtensionKind.ZERO
    else:
        kind = ExtensionKind.BOTH
    return Extension(kind, source_bits, carrier_bits)
