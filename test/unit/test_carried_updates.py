"""Direct edge relationships used by constant rewriting and address matching."""

from __future__ import annotations

from pathlib import Path

import pytest

from ir.ir import Value
from isel.generic_analysis.loop_values import is_tested_carried_add
from llvm_parse.parser import parse
from mir.mifunction import get_value_name
from test.mir.fixtures import transfer_to_mir


@pytest.fixture(scope="module")
def values() -> dict[tuple[str, str], Value]:
    result: dict[tuple[str, str], Value] = {}
    directory = Path(__file__).resolve().parents[1] / "x86" / "loops"
    for filename in ("carried_update_exit.ll", "carried_update_query.ll"):
        with (directory / filename).open() as file:
            module = parse(file)
        assert module is not None
        for function in module.functions:
            if not function.basic_blocks:
                continue
            graph = transfer_to_mir(function)
            for block in graph.blocks:
                for operation in block.operations:
                    for value in operation.results:
                        result[function.name, get_value_name(value)] = value
    return result


@pytest.mark.parametrize(
    ("function", "value", "expected"),
    [
        ("post_increment_exit", "next", True),
        ("post_increment_exit32", "next", True),
        ("descending_exit", "next", True),
        ("wrapping_exit", "next", True),
        ("old_value_exit", "next", True),
        ("ordinary_nested", "inner", False),
        ("different_carried_argument", "next_i", True),
        ("different_carried_argument", "next_j", False),
        ("commuted_step", "next", True),
        ("zero_step", "next", False),
        ("variable_step", "next", False),
        ("vector_step", "next", False),
        ("untested_step", "next", False),
        ("untested_exit", "next", False),
    ],
)
def test_branch_tested_carried_add(
    values: dict[tuple[str, str], Value], function: str, value: str, expected: bool
) -> None:
    assert is_tested_carried_add(values[function, value]) is expected
