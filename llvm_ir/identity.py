"""Strong identity keys for objects that do not already hash by identity.

Use ordinary object keys for MIR/LLVM values, operations, blocks and slots.
For unhashable or value-equal objects, ``identity_key(obj)`` is a hashable
wrapper that compares its contents with ``is`` and keeps the object alive.
It works in ordinary dictionaries, sets and composite keys without a separate
container API. Never unwrap it to an integer address for storage: a raw
``id(obj)`` does not retain the object, so its address can be reused while a
stale key survives. scripts/check_identity.py, which lint runs, rejects it.
"""

from __future__ import annotations

from dataclasses import dataclass, field


@dataclass(slots=True, frozen=True, eq=False)
class IdentityKey[T]:
    value: T = field(repr=False)

    def __hash__(self) -> int:
        # Bypass value-based or disabled hashing on the retained object.
        return object.__hash__(self.value)

    def __eq__(self, other: object) -> bool:
        return isinstance(other, IdentityKey) and self.value is other.value


def identity_key[T](value: T) -> IdentityKey[T]:
    """A strong key comparing ``value`` by identity, regardless of its class."""
    return IdentityKey(value)
