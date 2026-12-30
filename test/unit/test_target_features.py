from __future__ import annotations

import re
from enum import Flag, auto
from typing import NoReturn

import pytest

from llvm_ir.target_features import apply_target_features


class _UnknownError(Exception):
    pass


def _unknown(flag: str) -> NoReturn:
    raise _UnknownError(flag)


class _F(Flag):
    A = auto()
    B = auto()
    C = auto()


_NONE = _F(0)
_FLAGS = {"a": _F.A, "b": _F.B, "c": _F.C}
# c implies b, which implies a.
_FLAG_IMPLIES = {"c": _F.B | _F.A, "b": _F.A}
_SETS = {name: frozenset({name}) for name in "abc"}
_SET_IMPLIES = {"c": frozenset("ba"), "b": frozenset("a")}


def _flags(start: _F, string: str) -> _F:
    return apply_target_features(start, string, _FLAGS, _FLAG_IMPLIES, _unknown)


def _sets(start: frozenset[str], string: str) -> frozenset[str]:
    return apply_target_features(start, string, _SETS, _SET_IMPLIES, _unknown)


def test_enabling_enables_what_is_implied() -> None:
    assert _flags(_NONE, "+c") == _F.A | _F.B | _F.C
    assert _sets(frozenset(), "+c") == frozenset("abc")


def test_disabling_disables_what_implies_it() -> None:
    assert _flags(_F.A | _F.B | _F.C, "-a") == _NONE
    assert _sets(frozenset("abc"), "-b") == frozenset("a")


def test_flags_apply_in_order() -> None:
    assert _flags(_NONE, "+c,-b") == _F.A
    assert _sets(frozenset(), "-b,+b") == frozenset("ab")


def test_an_unknown_disabled_feature_is_skipped() -> None:
    assert _flags(_F.A, "-newer,") == _F.A
    assert _sets(frozenset("a"), "-newer") == frozenset("a")


@pytest.mark.parametrize("flag", ["+newer", "a", "*a"])
def test_an_unknown_enabled_feature_or_sign_is_refused(flag: str) -> None:
    with pytest.raises(_UnknownError, match=f"^{re.escape(flag)}$"):
        _flags(_NONE, flag)
    with pytest.raises(_UnknownError):
        _sets(frozenset(), flag)
