"""What analyses say about MIR, printed along with it (doc/mir_tests.md).

An analysis that tests should see returns `Notes`: lines of text for the
blocks and operations they describe. `--print-analysis=NAME` prints them
under the block's label or after the operation as comment lines, headed by
the analysis's short name, so the MIR still parses and a `.mi` test checks
them like the rest of its output. Data that cannot be attached to a block
or an operation of the printed function has no place in the format, which
is the point: what an analysis derives has to be about the MIR it reads.
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass, field

from ir.ir import Block, Operation
from ir.print import PrintContext

from .mifunction import MIFunction


@dataclass(slots=True)
class Notes:
    """Lines about blocks and operations of one function."""

    lines: dict[Block | Operation, list[str]] = field(default_factory=dict)

    def add(self, item: Block | Operation, line: str) -> None:
        self.lines.setdefault(item, []).append(line)


type Analysis = Callable[[MIFunction], Notes]


@dataclass(slots=True)
class NotesPrinter:
    """The `print_notes` hook: each analysis's lines, in order, headed by its
    name."""

    analyses: Sequence[tuple[str, Notes]]

    def __call__(self, out: PrintContext, item: Block | Operation) -> None:
        for name, notes in self.analyses:
            for line in notes.lines.get(item, ()):
                out.write(f"    // {name}: {line}\n")
