"""Structural checks of an LLVM IR function, for the passes that change LLVM
IR before the transfer to generic MIR (x86/strength_reduction.py).

`verify_function(function)` raises `ValueError` naming the function and block
where LLVM's verifier would reject the IR:

- every block ends in its only terminator;
- its phis come first, before any other instruction or debug record (a
  record is attached to the instruction after it, which LLVM does not
  allow to be a phi);
- each phi has one incoming value per edge into its block (two from a
  block that branches here twice);
- a landing pad is the first instruction after the phis and debug records.

The parser accepts only such IR, so the checks find what a transform broke,
as an add among the phis once did.
"""

from __future__ import annotations

from collections import Counter

from .basic_block import BasicBlock
from .function import Function
from .instructions import DbgRecord, LandingPad, Phi
from .transform import block_labels


def verify_function(function: Function) -> None:
    names = block_labels(function)
    for block in function.basic_blocks:
        problem = _block_problem(block)
        if problem is not None:
            raise ValueError(
                f"Invalid IR in @{function.name}, block %{names[block]}: {problem}"
            )


def _block_problem(block: BasicBlock) -> str | None:
    instructions = block.instructions
    if not instructions or not instructions[-1].is_terminator:
        return "no terminator at its end"
    if any(instruction.is_terminator for instruction in instructions[:-1]):
        return "a terminator before its end"
    phis = True
    first = True
    predecessors: Counter[BasicBlock] | None = None
    for instruction in instructions:
        if isinstance(instruction, Phi):
            if not phis:
                return f"phi {instruction.name!r} after other instructions"
            if predecessors is None:
                predecessors = Counter(block.predecessors())
            if Counter(instruction.operands[1::2]) != predecessors:
                return f"phi {instruction.name!r} does not match the predecessors"
            continue
        phis = False
        if isinstance(instruction, DbgRecord):
            continue
        if isinstance(instruction, LandingPad) and not first:
            return "a landing pad after other instructions"
        first = False
    return None
