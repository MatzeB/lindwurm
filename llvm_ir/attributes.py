from __future__ import annotations

from dataclasses import dataclass, field

from .types import Type


@dataclass(frozen=True, slots=True)
class Attribute:
    """`name`, `name(argument)` or `name=argument`; a string attribute has
    `is_string` set and is written `"name"` or `"name"="argument"`."""

    name: str
    argument: Type | int | str | None = None
    is_string: bool = False


@dataclass(slots=True)
class AttributeGroup:
    """`attributes #number = { ... }`"""

    number: int
    attributes: tuple[Attribute, ...] = ()
    # False while only references have been seen.
    defined: bool = field(default=False, kw_only=True)

    __eq__ = object.__eq__
    __hash__ = object.__hash__
