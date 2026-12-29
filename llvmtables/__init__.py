"""Readers for LLVM TableGen's --dump-json records."""

from __future__ import annotations

from typing import Any

type Record = dict[str, Any]


def def_name(value: str | dict[str, Any]) -> str:
    """A reference to a record: a plain name, or `{"def": name, ...}`."""
    if isinstance(value, dict):
        name = value["def"]
        assert isinstance(name, str)
        return name
    return value
