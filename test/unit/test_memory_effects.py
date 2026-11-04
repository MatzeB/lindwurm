"""A function's or call's memory attributes as mod/ref kinds per location."""

from __future__ import annotations

import pytest

from llvm_ir.attributes import Attribute
from llvm_ir.intrinsics import _table, intrinsic_attributes
from llvm_ir.memory_effects import (
    LOCATIONS,
    UNKNOWN_EFFECTS,
    MemoryEffects,
    ModRef,
    argument_mod_ref,
    memory_effects,
    parse_memory,
)

N, R, W, RW = ModRef.NONE, ModRef.REF, ModRef.MOD, ModRef.MODREF


def _effects(**kinds: ModRef) -> MemoryEffects:
    default = kinds.pop("default", N)
    return MemoryEffects(tuple(kinds.get(location, default) for location in LOCATIONS))


@pytest.mark.parametrize(
    "text,expected",
    [
        ("none", _effects()),
        ("read", _effects(default=R)),
        ("argmem: readwrite", _effects(argmem=RW)),
        ("read, argmem: readwrite", _effects(default=R, argmem=RW)),
        ("errnomem: write", _effects(errnomem=W)),
        (
            "argmem: read, inaccessiblemem: readwrite",
            _effects(argmem=R, inaccessiblemem=RW),
        ),
        ("readwrite, target_mem0: none", _effects(default=RW, target_mem0=N)),
    ],
)
def test_memory_spellings(text: str, expected: MemoryEffects) -> None:
    assert parse_memory(text) == expected


@pytest.mark.parametrize("text", ["sometimes", "read, write", "heap: read", "argmem"])
def test_unknown_spellings_restrict_nothing(text: str) -> None:
    assert parse_memory(text) is None
    assert memory_effects([Attribute("memory", text)]) == UNKNOWN_EFFECTS


@pytest.mark.parametrize(
    "names,expected",
    [
        (("readnone",), _effects()),
        (("readonly",), _effects(default=R)),
        (("writeonly",), _effects(default=W)),
        (("argmemonly",), _effects(argmem=RW)),
        (("readonly", "argmemonly"), _effects(argmem=R)),
        (("inaccessiblememonly",), _effects(inaccessiblemem=RW)),
        (
            ("inaccessiblemem_or_argmemonly",),
            _effects(argmem=RW, inaccessiblemem=RW),
        ),
        (("nounwind",), UNKNOWN_EFFECTS),
    ],
)
def test_older_attributes(names: tuple[str, ...], expected: MemoryEffects) -> None:
    assert memory_effects([Attribute(name) for name in names]) == expected


def test_attributes_restrict_together() -> None:
    attributes = [Attribute("memory", "read, argmem: readwrite"), Attribute("readonly")]
    assert memory_effects(attributes) == _effects(default=R)
    assert not memory_effects(attributes).writes()


def test_string_attributes_are_ignored() -> None:
    assert memory_effects([Attribute("readnone", is_string=True)]) == UNKNOWN_EFFECTS


def test_argument_attributes() -> None:
    assert argument_mod_ref([]) == RW
    assert argument_mod_ref([Attribute("readonly")]) == R
    assert argument_mod_ref([Attribute("writeonly")]) == W
    assert argument_mod_ref([Attribute("readnone"), Attribute("noalias")]) == N


def test_intrinsic_table_spellings_parse() -> None:
    """Every `memory(...)` the generated table gives an intrinsic is one this
    module reads, so no intrinsic loses its restriction."""
    for name in _table().names:
        for attribute in intrinsic_attributes(name) or ():
            if attribute.name == "memory":
                assert isinstance(attribute.argument, str)
                assert parse_memory(attribute.argument) is not None, (name, attribute)
    memcpy = memory_effects(intrinsic_attributes("llvm.memcpy") or ())
    assert memcpy == _effects(argmem=RW)
