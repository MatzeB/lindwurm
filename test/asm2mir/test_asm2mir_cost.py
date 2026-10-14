from __future__ import annotations

import sys
from io import StringIO
from pathlib import Path

import pytest

from asm2mir import parse_assembly
from asm2mir.__main__ import main
from asm2mir.cost import imported_function_cost, print_function_cost


@pytest.mark.parametrize(
    ("body", "expected"),
    [
        ("leal (%rdi,%rsi), %eax\nretq", 2.0),
        ("movl (%rdi), %eax\nretq", 3.0),
        ("movl %esi, (%rdi)\nretq", 3.0),
        ("movl $0, %eax\ntestl %esi, %esi\ncmovsl %edi, %eax\nretq", 4.0),
        ("movl $0, %eax\ntestl %esi, %esi\ncmovsl (%rdi), %eax\nretq", 5.0),
    ],
)
def test_imported_instruction_costs(body: str, expected: float) -> None:
    function = parse_assembly(StringIO("example:\n" + body))[0]
    cost = imported_function_cost(function)
    assert cost.static == expected
    assert cost.weighted == expected
    assert cost.capped_blocks == 0


def test_euclid_frequency_weighted_cost() -> None:
    with Path(__file__).with_name("asm2mir.euclid.s").open(encoding="utf-8") as stream:
        function = parse_assembly(stream)[0]
    cost = imported_function_cost(function)
    assert cost.static == 10.0
    assert cost.weighted == pytest.approx(100.0)
    # Imported assembly carries no probabilities, so the structural estimate
    # applies: the entry conditional enters the loop half of the time, and
    # the loop continues 31 times as often as it exits, for 16 expected
    # visits per function entry.
    assert cost.blocks[function.blocks[1]].frequency == pytest.approx(16.0)


def test_closed_loop_report_includes_frequency_cap() -> None:
    function = parse_assembly(StringIO("spin:\njmp spin"))[0]
    report = StringIO()
    print_function_cost(function, report)
    # Before layout, both the entry trampoline and loop backedge count.
    assert "static: 2.000" in report.getvalue()
    assert "weighted per entry: 1000001.000" in report.getvalue()
    assert "frequency cap applied to 1 blocks" in report.getvalue()


@pytest.mark.parametrize("flag", [None, "--cost", "--cost-only"])
def test_cli_cost_output_channels(
    flag: str | None,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    monkeypatch.setattr(sys, "argv", ["asm2mir"] + ([flag] if flag else []))
    monkeypatch.setattr(
        sys,
        "stdin",
        StringIO(
            "first:\nmovl $42, %eax\nretq\n.size first, .-first\n"
            "second:\nmovl (%rdi), %eax\nretq\n"
        ),
    )
    main()
    captured = capsys.readouterr()
    if flag == "--cost-only":
        assert "func @" not in captured.out
        assert captured.err == ""
        report = captured.out
    else:
        assert "func @first" in captured.out
        assert "func @second" in captured.out
        assert "Imported function cost" not in captured.out
        report = captured.err
    if flag:
        assert "Imported function cost for first (heuristic units):" in report
        assert "Imported function cost for second (heuristic units):" in report
        assert "static: 2.000" in report
        assert "static: 3.000" in report
    else:
        assert report == ""
