"""Function analyses shared between passes. See doc/analysis_manager.md.

A builder queries its dependencies through the manager and treats all
published results as read-only. Only a pass may mark preservation. Each
pass starts with empty marks and drops all unmarked results on return.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field
from enum import Enum, auto
from typing import cast


class Preservation(Enum):
    CFG = auto()


CFG = Preservation.CFG
type _Builder = Callable[..., object]
type _Key = tuple[_Builder, tuple[object, ...]]


@dataclass(slots=True, frozen=True)
class _Spec:
    groups: tuple[Preservation, ...]
    compare: Callable[..., str | None]


def analysis[T: _Builder](
    *, compare: Callable[..., str | None], preserved_by: tuple[Preservation, ...] = ()
) -> Callable[[T], T]:
    """Attach verification and preservation metadata without wrapping the builder."""

    def decorate(build: T) -> T:
        build.__dict__["_analysis"] = _Spec(preserved_by, compare)
        return build

    return decorate


def _name(build: _Builder) -> str:
    return getattr(build, "__qualname__", type(build).__name__)


def _spec(build: _Builder) -> _Spec:
    spec = getattr(build, "_analysis", None)
    if not isinstance(spec, _Spec):
        raise TypeError(f"Missing @analysis on {_name(build)}")
    return spec


@dataclass(slots=True)
class _Entry:
    result: object = field(repr=False)
    dependencies: tuple[_Key, ...]


@dataclass(slots=True)
class AnalysisCache:
    """One IR function's completed results in dependency order."""

    entries: dict[_Key, _Entry] = field(default_factory=dict, repr=False)


@dataclass(slots=True)
class AnalysisManager[F]:
    """One pass's view of a function cache, or a standalone manager for tests."""

    function: F = field(repr=False)
    _cache: AnalysisCache = field(default_factory=AnalysisCache, repr=False)
    _active: dict[_Key, dict[_Key, None]] = field(default_factory=dict, init=False)
    _all: bool = field(default=False, init=False)
    _groups: set[Preservation] = field(default_factory=set, init=False)
    _named: set[_Builder] = field(default_factory=set, init=False)
    _closed: bool = field(default=False, init=False)

    def _check(self, *, writing: bool = False) -> None:
        if self._closed:
            raise RuntimeError("Analysis manager used after pass")
        if writing and self._active:
            raise RuntimeError("An analysis cannot change preservation or invalidate")

    def _query(self, key: _Key, cached_only: bool) -> object:
        self._check()
        entries = self._cache.entries
        entry = entries.get(key)
        if entry is None:
            if cached_only:
                return None
            build, args = key
            _spec(build)
            if key in self._active:
                names = [_name(fn) for fn, _ in self._active]
                names.append(_name(build))
                raise RuntimeError("Analysis cycle: " + " -> ".join(names))
            dependencies: dict[_Key, None] = {}
            self._active[key] = dependencies
            try:
                result = build(self.function, self, *args)
                if result is None:
                    raise TypeError(f"{_name(build)} returned None")
                entry = entries[key] = _Entry(result, tuple(dependencies))
            finally:
                del self._active[key]
        if self._active:
            # Hits count too, including hits from get_cached_analysis().
            next(reversed(self._active.values()))[key] = None
        return entry.result

    def get_analysis[R, *Args](
        self, build: Callable[[F, AnalysisManager[F], *Args], R], /, *args: *Args
    ) -> R:
        return cast("R", self._query((build, args), False))

    def get_cached_analysis[R, *Args](
        self, build: Callable[[F, AnalysisManager[F], *Args], R], /, *args: *Args
    ) -> R | None:
        return cast("R | None", self._query((build, args), True))

    def mark_all_analyses_preserved(self) -> None:
        self._check(writing=True)
        self._all = True

    def mark_cfg_analyses_preserved(self) -> None:
        self._check(writing=True)
        self._groups.add(CFG)

    def mark_analyses_preserved(self, *analyses: _Builder) -> None:
        self._check(writing=True)
        self._named.update(analyses)

    def invalidate_all(self) -> None:
        """Forget results and marks before querying after a destructive edit."""
        self._check(writing=True)
        self._cache.entries.clear()
        self._named.clear()
        self._groups.clear()
        self._all = False

    def finish(self) -> None:
        """Dependencies completed first, so one forward walk suffices."""
        self._check(writing=True)
        self._closed = True
        if self._all:
            return
        surviving: dict[_Key, _Entry] = {}
        for key, entry in self._cache.entries.items():
            build, _ = key
            if (
                build in self._named or not self._groups.isdisjoint(_spec(build).groups)
            ) and all(dep in surviving for dep in entry.dependencies):
                surviving[key] = entry
        self._cache.entries = surviving

    def audit(self, fresh: AnalysisManager[F]) -> str | None:
        """Rebuild the whole cache, sharing only fresh dependencies."""
        self._check()
        if (
            fresh.function is not self.function
            or fresh._cache is self._cache
            or fresh._cache.entries
        ):
            raise ValueError("Audit requires a fresh manager for the same function")
        for key, entry in self._cache.entries.items():
            build, args = key
            result = fresh._query(key, False)
            diff = _spec(build).compare(self.function, entry.result, result)
            if diff is not None:
                return f"Stale analysis {_name(build)}{args!r}: {diff}"
        return None
