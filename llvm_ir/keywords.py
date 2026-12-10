"""Decode LLVM strings that contain language keywords."""

from __future__ import annotations


class InvalidKeywordError(ValueError):
    """A keyword string cannot be interpreted as text."""


def decode_keyword(value: bytes, what: str) -> str:
    try:
        return value.decode("utf-8")
    except UnicodeDecodeError:
        raise InvalidKeywordError(f"invalid {what}: expected UTF-8") from None
