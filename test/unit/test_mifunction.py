from __future__ import annotations

from mir.mifunction import MIFunction


def test_functions_compare_and_hash_by_identity() -> None:
    first, second = MIFunction(container=None), MIFunction(container=None)
    assert first != second
    assert len({first, second}) == 2
