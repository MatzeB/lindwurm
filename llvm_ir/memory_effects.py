"""The memory a function or call may touch, from its LLVM attributes.

`memory(...)` (LLVM 16 onwards) gives a mod/ref kind per location: `argmem`,
memory reached through pointer arguments; `inaccessiblemem`, memory no
pointer visible to the IR reaches; `errnomem`, errno; `target_mem0` and
`target_mem1`, target-defined; and `other`, everything else. A leading kind
without a location is the default of the locations not named:
`memory(read, argmem: readwrite)`. The attributes it replaced, `readnone`,
`readonly`, `writeonly`, `argmemonly`, `inaccessiblememonly` and
`inaccessiblemem_or_argmemonly`, still appear in older IR and mean the same
restrictions. Several of them restrict together.

A pointer parameter's `readnone`, `readonly` and `writeonly` restrict what
the function does through that argument (argument_mod_ref()).

memory_effects() reads the attributes of one function or call site; the
effects of a call are those of its call site intersected with its callee's.
A spelling this module does not know restricts nothing.
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass
from enum import IntFlag

from .attributes import Attribute


class ModRef(IntFlag):
    NONE = 0
    REF = 1
    MOD = 2
    MODREF = 3


LOCATIONS = (
    "argmem",
    "inaccessiblemem",
    "errnomem",
    "other",
    "target_mem0",
    "target_mem1",
)

_KINDS = {
    "none": ModRef.NONE,
    "read": ModRef.REF,
    "write": ModRef.MOD,
    "readwrite": ModRef.MODREF,
}


@dataclass(frozen=True, slots=True)
class MemoryEffects:
    """A mod/ref kind for each of LOCATIONS, in that order."""

    kinds: tuple[ModRef, ...] = (ModRef.MODREF,) * len(LOCATIONS)

    def kind(self, location: str) -> ModRef:
        return self.kinds[LOCATIONS.index(location)]

    def intersect(self, other: MemoryEffects) -> MemoryEffects:
        return MemoryEffects(
            tuple(a & b for a, b in zip(self.kinds, other.kinds, strict=True))
        )

    def only(self, *locations: str) -> MemoryEffects:
        """These effects restricted to `locations`."""
        return MemoryEffects(
            tuple(
                kind if location in locations else ModRef.NONE
                for location, kind in zip(LOCATIONS, self.kinds, strict=True)
            )
        )

    def writes(self) -> bool:
        return any(kind & ModRef.MOD for kind in self.kinds)


UNKNOWN_EFFECTS = MemoryEffects()


def parse_memory(text: str) -> MemoryEffects | None:
    """The effects `memory(text)` describes, or None for a spelling not
    known here."""
    default: ModRef | None = None
    named: dict[str, ModRef] = {}
    for part in text.split(","):
        part = part.strip()
        location, colon, kind_name = part.partition(":")
        if not colon:
            kind = _KINDS.get(part)
            if kind is None or default is not None:
                return None
            default = kind
            continue
        location, kind_name = location.strip(), kind_name.strip()
        kind = _KINDS.get(kind_name)
        if kind is None or location not in LOCATIONS:
            return None
        named[location] = kind
    base = ModRef.NONE if default is None else default
    return MemoryEffects(tuple(named.get(location, base) for location in LOCATIONS))


def memory_effects(attributes: Iterable[Attribute]) -> MemoryEffects:
    """The effects a function's or call site's attributes allow."""
    effects = UNKNOWN_EFFECTS
    for attribute in attributes:
        if attribute.is_string:
            continue
        name = attribute.name
        if name == "memory" and isinstance(attribute.argument, str):
            parsed = parse_memory(attribute.argument)
            if parsed is not None:
                effects = effects.intersect(parsed)
        elif name == "readnone":
            effects = effects.intersect(MemoryEffects((ModRef.NONE,) * len(LOCATIONS)))
        elif name == "readonly":
            effects = effects.intersect(MemoryEffects((ModRef.REF,) * len(LOCATIONS)))
        elif name == "writeonly":
            effects = effects.intersect(MemoryEffects((ModRef.MOD,) * len(LOCATIONS)))
        elif name == "argmemonly":
            effects = effects.only("argmem")
        elif name == "inaccessiblememonly":
            effects = effects.only("inaccessiblemem")
        elif name == "inaccessiblemem_or_argmemonly":
            effects = effects.only("argmem", "inaccessiblemem")
    return effects


def argument_mod_ref(attributes: Iterable[Attribute]) -> ModRef:
    """What a function may do to memory through one pointer argument with
    these parameter attributes."""
    kind = ModRef.MODREF
    for attribute in attributes:
        if attribute.is_string:
            continue
        if attribute.name == "readnone":
            kind &= ModRef.NONE
        elif attribute.name == "readonly":
            kind &= ModRef.REF
        elif attribute.name == "writeonly":
            kind &= ModRef.MOD
    return kind
