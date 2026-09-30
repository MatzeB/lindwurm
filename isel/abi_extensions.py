"""Extension requirements shared by ABI planning and integer legalization."""

from __future__ import annotations

from dataclasses import dataclass
from enum import Enum


class ExtensionKind(Enum):
    SIGN = "sign"
    ZERO = "zero"


@dataclass(slots=True, frozen=True)
class ABIExtension:
    kind: ExtensionKind
    source_bits: int
    extent_bits: int
