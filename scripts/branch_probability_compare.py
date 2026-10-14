#!/usr/bin/env python3
"""Compare our static branch probabilities with LLVM's.

    python scripts/branch_probability_compare.py FILE.ll... [-v]

Runs `opt -passes='print<branch-prob>'` (`BPI_OPT`, by default `opt` on
PATH) on each file and `llvm_branch_probabilities()` on what our parser
makes of it, and compares the probability of every edge. LLVM prints the
edges of each block in block and successor order, a successor that occurs
twice twice with the sum of its slots, and so do we, so the two lists pair
up by position. Prints each block that differs (-v: every block) and a
count of the blocks with several successors that agree.
"""

from __future__ import annotations

import os
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from analysis.branch_probability import DENOMINATOR, probability
from llvm_analysis.branch_probability import llvm_branch_probabilities
from llvm_ir.basic_block import BasicBlock
from llvm_parse.parser import parse

_FUNCTION = re.compile(r"Printing analysis .* for function '(.*)':")
_EDGE = re.compile(r"\s*edge (\S+) -> (\S+) probability is (0x[0-9a-f]+) /")


def llvm_edges(opt: str, path: Path) -> dict[str, list[tuple[str, str, int]]]:
    result = subprocess.run(
        [opt, "-disable-output", "-passes=print<branch-prob>", str(path)],
        capture_output=True,
        text=True,
    )
    if result.returncode:
        raise ValueError(result.stderr.strip().splitlines()[0])
    functions: dict[str, list[tuple[str, str, int]]] = {}
    edges: list[tuple[str, str, int]] = []
    for line in result.stderr.splitlines():
        if match := _FUNCTION.match(line):
            edges = functions.setdefault(match.group(1), [])
        elif match := _EDGE.match(line):
            edges.append((match.group(1), match.group(2), int(match.group(3), 16)))
    return functions


def our_edges(
    blocks: list[BasicBlock], probabilities: dict[BasicBlock, tuple[int, ...]]
) -> list[tuple[BasicBlock, int]]:
    edges = []
    for block in blocks:
        successors = block.successors()
        slots = probabilities.get(block)
        for successor in successors:
            if slots is None:
                # What LLVM answers for a block it has no probabilities of.
                share = probability(successors.count(successor), len(successors))
            else:
                share = sum(
                    probability
                    for other, probability in zip(successors, slots, strict=True)
                    if other is successor
                )
            edges.append((successor, share))
    return edges


def _percent(numerator: int) -> str:
    return f"{numerator / DENOMINATOR * 100:6.2f}%"


def compare(opt: str, path: Path, verbose: bool) -> tuple[int, int]:
    with path.open(encoding="utf-8") as file:
        module = parse(file)
    assert module is not None
    try:
        expected = llvm_edges(opt, path)
    except ValueError as error:
        print(f"{path}: skipped, opt: {error}", file=sys.stderr)
        return 0, 0
    agree = total = 0
    for function in module.functions:
        if not function.basic_blocks:
            continue
        theirs = expected.get(function.name, [])
        probabilities = llvm_branch_probabilities(function)
        ours = our_edges(function.basic_blocks, probabilities)
        if len(theirs) != len(ours):
            print(f"{path}: @{function.name}: {len(theirs)} edges, we have {len(ours)}")
            continue
        position = 0
        for block in function.basic_blocks:
            count = len(block.successors())
            pairs = list(
                zip(
                    theirs[position : position + count],
                    ours[position : position + count],
                    strict=True,
                )
            )
            position += count
            if count < 2:
                continue
            total += 1
            same = all(their[2] == our[1] for their, our in pairs)
            agree += same
            if same and not verbose:
                continue
            source = pairs[0][0][0]
            print(f"{path}: @{function.name} {source}{'' if same else '  DIFFERS'}")
            for their, our in pairs:
                print(
                    f"    -> {their[1]:8} llvm {_percent(their[2])}"
                    f"  ours {_percent(our[1])}"
                )
    return agree, total


def main() -> int:
    arguments = sys.argv[1:]
    verbose = "-v" in arguments
    paths = [Path(argument) for argument in arguments if argument != "-v"]
    opt = os.environ.get("BPI_OPT", "opt")
    agree = total = 0
    for path in paths:
        file_agree, file_total = compare(opt, path, verbose)
        agree += file_agree
        total += file_total
    print(f"{agree} of {total} branching blocks agree")
    return 0 if agree == total else 1


if __name__ == "__main__":
    sys.exit(main())
