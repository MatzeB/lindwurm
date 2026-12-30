"""The `"target-features"` string of a function applied to a CPU's features,
as LLVM's MCSubtargetInfo applies it, for every target.

`apply_target_features()` takes the target's tables by feature name: each
name's feature, and what enabling it enables as well. A feature set is any
value with `|`, `&` and `^`, such as a `Flag` or a `frozenset`.
"""

from __future__ import annotations

from collections.abc import Callable, Mapping
from typing import NoReturn, Protocol, Self


class FeatureSet(Protocol):
    def __or__(self, other: Self, /) -> Self: ...
    def __and__(self, other: Self, /) -> Self: ...
    def __xor__(self, other: Self, /) -> Self: ...


def apply_target_features[F: FeatureSet](
    features: F,
    feature_string: str,
    members: Mapping[str, F],
    implies: Mapping[str, F],
    unknown: Callable[[str], NoReturn],
) -> F:
    """`features` with each `+name` or `-name` of `feature_string` applied in
    order. Enabling a feature enables what it implies; disabling one
    disables what implies it. A `-name` the tables do not know is skipped:
    newer than our tables and turned off, so nothing we know implies it and
    turning it off enables nothing; Clang lists every feature it knows this
    way. `unknown` raises for a `+name` the tables do not know, or a flag
    without a sign."""
    for flag in filter(None, feature_string.split(",")):
        sign, name = flag[0], flag[1:]
        member = members.get(name)
        if sign == "-" and member is None:
            continue
        if sign not in "+-" or member is None:
            unknown(flag)
        if sign == "+":
            features = features | member
            if (implied := implies.get(name)) is not None:
                features = features | implied
            continue
        features = features ^ (features & member)
        for other, implied in implies.items():
            if implied & member:
                dropped = members[other]
                features = features ^ (features & dropped)
    return features
