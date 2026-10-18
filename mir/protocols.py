"""`implements()`: `isinstance()` against a runtime-checkable protocol of
methods, decided once per type.

Such an `isinstance()` looks up each of the protocol's members statically on
every call, which the verifier and the symbol walk do for every operation's
properties and their fields. A protocol made only of methods is satisfied by
the class or not at all, so the answer for the first value of a type holds
for every other.
"""

from __future__ import annotations

from typing import TYPE_CHECKING

if TYPE_CHECKING:
    # In `typing` from Python 3.13 on.
    from typing_extensions import TypeIs

_IMPLEMENTS: dict[tuple[type, type], bool] = {}


def implements[T](value: object, protocol: type[T]) -> TypeIs[T]:
    """Whether `value` is an instance of `protocol`, which has only
    methods."""
    key = (protocol, type(value))
    result = _IMPLEMENTS.get(key)
    if result is None:
        result = _IMPLEMENTS[key] = isinstance(value, protocol)
    return result
