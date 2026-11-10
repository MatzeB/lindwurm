"""analysis/copy_inventory.py: its tables count the same copies."""

from __future__ import annotations

from pathlib import Path

import pytest

from analysis.copy_groups import OUTCOMES
from analysis.copy_inventory import ANEW, READERS, REASONS, main

_INPUTS = [
    str(Path(__file__).parent.parent / "inputs" / name)
    for name in ("queens.ll", "euclid.ll")
]


def _rows(capsys: pytest.CaptureFixture[str], *options: str) -> list[list[str]]:
    main([*options, *_INPUTS])
    lines = capsys.readouterr().out.splitlines()
    return [line.split("\t") for line in lines]


def test_readers_split_the_reasons(capsys: pytest.CaptureFixture[str]) -> None:
    header, *functions = _rows(capsys)
    assert header == ["file", "function", "weight", "copies", *REASONS]
    assert {row[1] for row in functions} == {"main", "gcd"}
    by_reason = {
        (row[1], reason): float(weight)
        for row in functions
        for reason, weight in zip(REASONS, row[4:], strict=True)
    }
    copies = {row[1]: int(row[3]) for row in functions}

    header, *split = _rows(capsys, "--readers")
    assert header == ["file", "function", "reason", "reader", "weight", "copies"]
    summed: dict[tuple[str, str], float] = {}
    counted: dict[str, int] = {}
    for _, function, reason, reader, weight, count in split:
        assert reason in REASONS
        assert reader in READERS
        key = function, reason
        summed[key] = summed.get(key, 0.0) + float(weight)
        counted[function] = counted.get(function, 0) + int(count)
    assert counted == copies
    for key, weight in by_reason.items():
        # Each line rounds to three places.
        assert summed.get(key, 0.0) == pytest.approx(weight, abs=0.01)


def test_groups_split_the_readers(capsys: pytest.CaptureFixture[str]) -> None:
    _, *readers = _rows(capsys, "--readers")
    by_reader = {
        (function, reason, reader): (float(weight), int(count))
        for _, function, reason, reader, weight, count in readers
    }

    header, *split = _rows(capsys, "--groups")
    assert header == [
        "file",
        "function",
        "reason",
        "reader",
        "group",
        "weight",
        "copies",
    ]
    summed: dict[tuple[str, str, str], float] = {}
    counted: dict[tuple[str, str, str], int] = {}
    anew: dict[str, float] = {}
    for _, function, reason, reader, outcome, weight, count in split:
        if (reason, reader, outcome) == ANEW:
            assert function not in anew
            anew[function] = float(weight)
            continue
        assert outcome in OUTCOMES
        key = function, reason, reader
        summed[key] = summed.get(key, 0.0) + float(weight)
        counted[key] = counted.get(key, 0) + int(count)
    assert set(anew) == {"main", "gcd"}
    assert set(summed) == set(by_reader)
    for key, (weight, count) in by_reader.items():
        assert counted[key] == count
        assert summed[key] == pytest.approx(weight, abs=0.01)
    # A function with a divisor that lives on keeps its copies whatever
    # the homes.
    assert anew["gcd"] > 0.0
