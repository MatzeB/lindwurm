"""`LookupTable`: what a function says about a key, worked out once per key.

For facts that never change, about opcodes, register classes or Python
types, in code as hot as the verifier's: `table[key]` is one look into a
dict, without a Python call once the key was asked for.

    _REFERS = LookupTable(lambda cls: issubclass(cls, ReferencesFrame))
    if _REFERS[type(value)]: ...
"""

from __future__ import annotations

from collections.abc import Callable


# A UserDict, as the rule wants, answers every lookup in Python code.
class LookupTable[K, V](dict[K, V]):  # noqa: FURB189
    __slots__ = ("compute",)

    def __init__(self, compute: Callable[[K], V]) -> None:
        super().__init__()
        self.compute = compute

    def __missing__(self, key: K) -> V:
        value = self[key] = self.compute(key)
        return value
