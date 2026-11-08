from __future__ import annotations

import gc
import weakref
from dataclasses import dataclass

from llvm_ir.identity import identity_key


@dataclass(slots=True, weakref_slot=True)
class _EqualValue:
    number: int


def test_equal_unhashable_objects_have_distinct_identity_keys() -> None:
    first = _EqualValue(1)
    second = _EqualValue(1)
    assert first == second
    keys = {identity_key(first): "first", identity_key(second): "second"}
    assert len(keys) == 2
    assert keys[identity_key(first)] == "first"
    assert keys[identity_key(second)] == "second"
    first.number = 2
    assert keys[identity_key(first)] == "first"
    assert identity_key(first) != first


def test_identity_key_keeps_object_alive_until_key_is_removed() -> None:
    value = _EqualValue(1)
    reference = weakref.ref(value)
    keys = {identity_key(value)}
    del value
    gc.collect()
    assert reference() is not None
    keys.clear()
    gc.collect()
    assert reference() is None


def test_identity_keys_support_lists_and_composite_keys() -> None:
    value: list[int] = []
    keys = {(identity_key(value), "before"): 7}
    value.append(1)
    assert keys[identity_key(value), "before"] == 7
    assert identity_key(value).value is value
    assert identity_key([]) != identity_key(value)
