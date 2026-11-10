"""analysis/copy_inventory.py: both of its tables count the same copies."""

from __future__ import annotations

from pathlib import Path

import pytest

from analysis.copy_inventory import READERS, REASONS, main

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
