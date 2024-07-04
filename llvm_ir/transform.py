from __future__ import annotations

from .values import Value


def replace_all_uses_with(value: Value, replacement: Value) -> None:
    if value is replacement:
        return

    for use in value.uses:
        user = use.user
        user.operands[use.index] = replacement
        replacement.uses.append(use)
    value.uses.clear()
