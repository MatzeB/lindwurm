#!/usr/bin/env python3
"""Compare our strength reduction decisions with LLVM's.

    LSR_OPT=/path/to/opt python scripts/lsr_compare.py FILE.ll... [-v]

`LSR_OPT` must be an `opt` built with assertions, which prints what LSR
decides with `-debug-only=loop-reduce`. Loops pair by function and header
name, so the files should name every value (`opt -passes=instnamer`):
LLVM prints names as they are when it gets to a loop, after rewriting the
loops before it. We rewrite them too, so that a loop sees the phis that
expanding the loops before it added to an enclosing loop. For every loop
both consider, in module order, this prints the cost of LLVM's solution and
of ours, and the formulas each chose where the costs differ (with -v
always). The x86 policy is that of `-mcpu=generic`, as for opt.
"""

from __future__ import annotations

import os
import re
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from isel.preparation import lower_geps
from llvm_ir.basic_block import BasicBlock
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.types import typ_void
from llvm_ir.values import Value
from llvm_parse.parser import parse
from llvm_transform.strength_reduction import LSRPlan, strength_reduce
from x86.gen.features import CPUS
from x86.policy import X86Policy
from x86.strength_reduction import X86StrengthReductionPolicy


@dataclass(slots=True)
class Decision:
    header: str
    cost: str | None
    formulas: list[str] = field(default_factory=list)
    # The operands the counter uses read, sorted.
    operands: list[str] = field(default_factory=list)


def llvm_decisions(opt: str, path: Path) -> list[Decision]:
    result = subprocess.run(
        [
            opt,
            "-disable-output",
            "-mtriple=x86_64-unknown-linux-gnu",
            "-mcpu=generic",
            # Our backend emits position-independent code.
            "-relocation-model=pic",
            "-passes=loop-reduce",
            "-debug-only=loop-reduce",
            "-debug-pass-manager",
            str(path),
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    decisions: list[Decision] = []
    current: Decision | None = None
    in_solution = False
    function = ""
    for line in result.stderr.splitlines():
        match = re.match(
            r"Running pass: LoopStrengthReducePass .* in function (\S+)", line
        )
        if match:
            function = match.group(1)
            continue
        match = re.match(r"LSR on loop %(\S+?):?$", line)
        if match:
            current = Decision(f"{function}:%{match.group(1)}", None)
            decisions.append(current)
            in_solution = False
            continue
        if line.startswith("LSR skipping outer loop"):
            if decisions and decisions[-1].cost is None and not decisions[-1].formulas:
                decisions.pop()
            current = None
            continue
        if current is None:
            continue
        match = re.match(r"  UserInst=.*, OperandValToReplace=%(\S+?)(,|$)", line)
        if match:
            current.operands.append(match.group(1))
            continue
        match = re.match(r"The chosen solution requires (.*):$", line)
        if match:
            current.cost = match.group(1)
            in_solution = True
            continue
        if in_solution:
            if line.startswith(("    ", "  LSR Use")):
                current.formulas.append(line.strip())
            else:
                in_solution = False
    return decisions


def _name_unnamed(function: Function) -> None:
    """Give unnamed values the numbers LLVM prints for them."""
    number = 0
    values: list[Value] = [*function.arguments]
    for block in function.basic_blocks:
        values.append(block)
        values.extend(inst for inst in block if inst.type is not typ_void)
    for value in values:
        if value.name is None:
            value.name = str(number)
            number += 1


def our_decisions(path: Path) -> list[Decision]:
    module = parse(path.open(encoding="utf-8"))
    assert module is not None
    isa, tune = CPUS["generic"]
    policy = X86StrengthReductionPolicy(X86Policy(features=isa | tune))
    decisions: list[Decision] = []
    for function in module.symbols.values():
        if not isinstance(function, Function) or not function.basic_blocks:
            continue
        _name_unnamed(function)
        lower_geps(function, DataLayout())

        def record(
            header: BasicBlock, plan: LSRPlan | None, function: Function = function
        ) -> None:
            name = f"{function.name}:%{header.name}"
            if plan is None:
                decisions.append(Decision(name, None))
                return
            lines = plan.format().splitlines()
            operands = [str(use.operand.name) for use in plan.fixup_uses()]
            decisions.append(
                Decision(name, lines[0].removeprefix("cost "), lines[1:], operands)
            )

        # As LLVM, each loop sees the rewrites of the loops before it, such
        # as a phi that expanding a recurrence of an enclosing loop added.
        strength_reduce(function, policy, record)
    return decisions


def main() -> int:
    verbose = "-v" in sys.argv
    paths = [Path(arg) for arg in sys.argv[1:] if arg != "-v"]
    opt = os.environ.get("LSR_OPT")
    if opt is None:
        print("set LSR_OPT to an opt built with assertions", file=sys.stderr)
        return 2
    same = different = 0
    for path in paths:
        theirs = llvm_decisions(opt, path)
        ours = our_decisions(path)
        # Pair loops by function and header name. LLVM prints the names as
        # they are when it gets to a loop, and rewriting earlier loops
        # renumbers unnamed values: name them first (opt -passes=instnamer).
        remaining = list(theirs)
        for decision in ours:
            match = next((d for d in remaining if d.header == decision.header), None)
            if match is None:
                continue
            remaining.remove(match)
            if match.cost is None and decision.cost is None:
                continue
            match.operands.sort()
            decision.operands.sort()
            if match.operands != decision.operands and decision.cost is not None:
                print(f"{path.name} {decision.header}: uses differ")
                print(f"  llvm: {' '.join(match.operands)}")
                print(f"  ours: {' '.join(decision.operands)}")
            equal = match.cost == decision.cost
            same += equal
            different += not equal
            if equal and not verbose:
                continue
            mark = "==" if equal else "!="
            print(f"{path.name} {decision.header}: {mark}")
            print(f"  llvm: {match.cost}")
            for formula in match.formulas:
                print(f"        {formula}")
            print(f"  ours: {decision.cost}")
            for formula in decision.formulas:
                print(f"        {formula}")
    print(f"{same} loops alike, {different} differ")
    return 0


if __name__ == "__main__":
    sys.exit(main())
