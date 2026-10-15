from __future__ import annotations

import pytest

from scripts.check_identity import violations


@pytest.mark.parametrize(
    "source",
    [
        "names[id(value)] = name",
        "sorted(values, key=id)",
        "address = id",
        "keys = {(node, id(before)): result}",
        "import builtins\naddress = builtins.id(value)",
        "import builtins as b\naddress = b.id(value)",
        "from builtins import id as address",
        "from builtins import *",
        "def f():\n return id(value)",
        "def f[T](value: T):\n return id(value)",
        "keys = [id(value) for value in values]",
        "keys = {id(value) for value in values}",
        "keys = {id(value): value for value in values}",
        "keys = (id(value) for value in values)",
        "[id for id in values]\nkey = id(value)",
        "def f():\n [id for id in values]\n return id(value)",
        "keys = [id for id in id(values)]",
        "from __future__ import annotations\ndef f(x: id(value)): pass",
        "callback = lambda value: id(value)",
        "def f(id=id(value)):\n return id",
        "import builtins as b\ndef f():\n return b.id(value)",
        "id(value)  # id-ok:",
        "id(value)  # explanation but no explicit exception",
        "id(value)  # noqa: TID251",
    ],
)
def test_raw_identity_uses_are_rejected(source: str) -> None:
    assert violations(source)


@pytest.mark.parametrize(
    "source",
    [
        'text = "id(value)"',
        "# id(value)",
        "values[value] = name",
        "def f(id):\n return id",
        "def f(id):\n return id(value)",
        "def f[T](id: T):\n return id(value)",
        "def f(id):\n return lambda: id",
        "callback = lambda id: id",
        "[id for id in values]",
        "[id(value) for id in functions]",
        "id(value)  # id-ok: The wrapper retains value.",
        "# id-ok: The wrapper retains value.\nid(value)",
        "class Value:\n id = 1\nresult = value.id",
        "import builtins as b\ndef f(b):\n return b.id(value)",
    ],
)
def test_non_builtin_uses_and_reviewed_exceptions_are_allowed(source: str) -> None:
    assert not violations(source)


def test_exception_requires_adjacent_comment_and_reason() -> None:
    assert violations("# id-ok: Used for repr.\n\nid(value)") == [3]
    assert violations('text = "# id-ok: Not a comment"\nid(value)') == [2]
    assert violations("id(first)\nid(second)  # id-ok: Used for repr.") == [1]
