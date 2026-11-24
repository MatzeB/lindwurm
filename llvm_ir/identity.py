"""Strong identity keys for objects that do not already hash by identity,
and the identity hash that the determinism check perturbs.

Use ordinary object keys for MIR/LLVM values, operations, blocks and slots.
For unhashable or value-equal objects, ``identity_key(obj)`` is a hashable
wrapper that compares its contents with ``is`` and keeps the object alive.
It works in ordinary dictionaries, sets and composite keys without a separate
container API. Never unwrap it to an integer address for storage: a raw
``id(obj)`` does not retain the object, so its address can be reused while a
stale key survives. scripts/check_identity.py, which lint runs, rejects it.

An identity hash is the object's address, so the order in which a set of
such objects iterates changes from run to run; nothing that reaches the
output may depend on it (doc/determinism.md). With ``LLPARSE_HASH_SEED`` set
in the environment, importing this module first makes every identity hash of
the repository's classes a seeded mix of the address, so each seed iterates
sets in another order and scripts/determinism_check.py can compare outputs:

    LLPARSE_HASH_SEED=3 python cg_test.py test/x86/isel/loops.ll

The entry points (cg_test.py, simplify_test.py, conftest.py) import it
before anything else; a class defined before it is imported keeps the plain
hash. ``identity_hash()`` is the hash in force, for code that hashes an
object by identity explicitly.
"""

from __future__ import annotations

import builtins
import dataclasses
import os
import sys
from collections.abc import Callable
from dataclasses import dataclass, field
from functools import partial
from pathlib import Path
from typing import Any

_MASK64 = (1 << 64) - 1
_ROOT = str(Path(__file__).resolve().parents[1])


_hash: Callable[[object], int] = object.__hash__


def identity_hash(value: object) -> int:
    """The identity hash of `value`, perturbed when ``LLPARSE_HASH_SEED`` is
    set."""
    return _hash(value)


@dataclass(slots=True, frozen=True, eq=False)
class IdentityKey[T]:
    value: T = field(repr=False)

    def __hash__(self) -> int:
        # Bypass value-based or disabled hashing on the retained object.
        return identity_hash(self.value)

    def __eq__(self, other: object) -> bool:
        return isinstance(other, IdentityKey) and self.value is other.value


def identity_key[T](value: T) -> IdentityKey[T]:
    """A strong key comparing ``value`` by identity, regardless of its class."""
    return IdentityKey(value)


@dataclass(slots=True)
class _Perturbation:
    """The seeded identity hash, and what installing it replaced."""

    seed: int
    build_class: Callable[..., Any]
    dataclass: Callable[..., Any]
    # Classes whose identity hash the class statement replaced, and whether
    # their body had named `__hash__` itself (`__hash__ = object.__hash__`).
    replaced: dict[type, bool] = field(default_factory=dict)


_perturbation: _Perturbation | None = None


def _perturbed_hash(value: object) -> int:
    assert _perturbation is not None
    # id-ok: hashed at once, never stored.
    mixed = ((id(value) >> 4) ^ _perturbation.seed) * 0x9E3779B97F4A7C15 & _MASK64
    return (mixed ^ (mixed >> 29)) >> 3


def _ours(cls: type) -> bool:
    module = sys.modules.get(cls.__module__)
    path = getattr(module, "__file__", None)
    return path is not None and str(Path(path).resolve()).startswith(_ROOT)


def _hashes_by_identity(cls: type) -> bool:
    return cls.__hash__ is object.__hash__ and cls.__eq__ is object.__eq__


def _build_class(*args: Any, **kwargs: Any) -> Any:
    assert _perturbation is not None
    cls = _perturbation.build_class(*args, **kwargs)
    if isinstance(cls, type) and _hashes_by_identity(cls) and _ours(cls):
        _perturbation.replaced[cls] = "__hash__" in cls.__dict__
        cls.__hash__ = _perturbed_hash
    return cls


def _decorate(options: dict[str, Any], cls: type) -> type:
    """`dataclass(cls, **options)` deciding the hash as for the class's own
    body, then the perturbed hash if the result still hashes by identity."""
    assert _perturbation is not None
    explicit = _perturbation.replaced.pop(cls, None)
    if explicit is True:
        cls.__hash__ = object.__hash__
    elif explicit is False:
        del cls.__hash__
    result = _perturbation.dataclass(cls, **options)
    if _hashes_by_identity(result):
        result.__hash__ = _perturbed_hash
    return result


def _dataclass(cls: type | None = None, /, **options: Any) -> Any:
    if cls is None:
        return partial(_decorate, options)
    return _decorate(options, cls)


def _install(seed: int) -> None:
    """Make the classes defined from now on hash by a mix of their address
    and `seed`: `__build_class__` gives them the hash, and `dataclass` takes
    it back before deciding the hash itself."""
    global _perturbation, _hash
    _perturbation = _Perturbation(seed, builtins.__build_class__, dataclasses.dataclass)
    builtins.__build_class__ = _build_class  # ty: ignore[invalid-assignment]
    dataclasses.dataclass = _dataclass  # ty: ignore[invalid-assignment]
    _hash = _perturbed_hash


if (_seed := os.environ.get("LLPARSE_HASH_SEED")) is not None:
    _install(int(_seed, 0))
