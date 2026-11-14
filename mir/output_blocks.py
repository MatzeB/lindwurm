"""Expected output interleaved with the functions of a `.mi` test.

Running a test's RUN line prints a MIR file: a preamble (target declarations
and dialect imports), the functions, and possibly lines after the last one.
The test file keeps each part next to what it belongs to, as fenced blocks of
comment lines:

    // RUN: --run-pass=...
    target triple = "..."
    g = import generic
    // ```preamble
    // target triple = "..."
    // x = import x86
    // ```
    func @abs {
      ...
    }
    // ```output
    // func @abs {
    //   ...
    // }
    // ```

Each `output` block follows its function. The preamble and postamble repeat
little more than the input's header, so a test tracks them only on request:
then the `preamble` block follows the input's own declarations and imports,
and the `postamble` block, for whatever the output prints after its last
function, follows the last function's block. Only blank lines may come in
between. Block lines are the output lines prefixed
with `// `, or `//` alone for an empty line, so a test with blocks reads as
the same input. Output lines between two functions stay with the first.

Function boundaries come from the MIR scanner, so braces, `//` and fences in
strings or comments cannot move them. A function starts with `func` as the
first token of a line and ends with the brace that closes it, which must be
the last token of its line. Files use `\\n` line endings; a carriage return is
an error rather than something to preserve.

See doc/mir_tests.md for the workflow around this module.
"""

from __future__ import annotations

import difflib
import re
from dataclasses import dataclass, field
from io import StringIO

from mir_parse.scan import (
    AT,
    EOS,
    ERROR,
    LBRACE,
    NEWLINE,
    RBRACE,
    Name,
    QuotedName,
    Scanner,
)

PREAMBLE = "preamble"
OUTPUT = "output"
POSTAMBLE = "postamble"
OPEN_FENCES = {f"// ```{kind}": kind for kind in (PREAMBLE, OUTPUT, POSTAMBLE)}
CLOSE_FENCE = "// ```"


class OutputBlockError(ValueError):
    """A test file or an output that the block format cannot represent."""


@dataclass(slots=True, frozen=True)
class FunctionSpan:
    """Zero-based indexes of a function's `func` line and closing-brace line."""

    name: str
    first: int
    last: int


@dataclass(slots=True, frozen=True)
class FileSpans:
    """The functions of a MIR file, and the last line of its header.

    `header_last` is the line of the last declaration or import before the
    first function, -1 if there is none.
    """

    header_last: int
    functions: list[FunctionSpan]


@dataclass(slots=True, frozen=True)
class OutputBlock:
    """Zero-based indexes of the fence lines, and the unprefixed lines between."""

    kind: str
    first: int
    last: int
    lines: tuple[str, ...]


@dataclass(slots=True, frozen=True)
class TestFunction:
    span: FunctionSpan
    block: OutputBlock | None


@dataclass(slots=True, frozen=True)
class TestFile:
    """A test file's lines, its functions and blocks, and blocks out of place."""

    lines: tuple[str, ...]
    header_last: int
    preamble: OutputBlock | None
    functions: tuple[TestFunction, ...]
    postamble: OutputBlock | None
    orphans: tuple[OutputBlock, ...]


@dataclass(slots=True)
class Output:
    """A printed MIR file in the parts its blocks hold."""

    preamble: list[str] = field(default_factory=list)
    functions: dict[str, list[str]] = field(default_factory=dict)
    postamble: list[str] = field(default_factory=list)


def _lines(text: str) -> list[str]:
    if "\r" in text:
        raise OutputBlockError("carriage returns are not supported; use \\n")
    return text.split("\n")


def scan_spans(text: str) -> FileSpans:
    """The header end and every top-level function of `text`, in order."""
    scanner = Scanner(StringIO(text))
    scanner.begin()
    spans: list[FunctionSpan] = []
    names: set[str] = set()
    header_last = -1
    previous = NEWLINE
    depth = 0
    name: str | None = None
    first = 0
    while True:
        token = scanner.scan()
        line = scanner.token_line - 1
        if token is ERROR:
            raise OutputBlockError("; ".join(scanner.errors))
        if token is EOS:
            break
        if (
            depth == 0
            and name is None
            and previous is NEWLINE
            and type(token) is Name
            and token.text == "data"
        ):
            # The module's data, in LLVM syntax up to a `}` alone on a line:
            # part of the header, or of the gap before a function.
            if scanner.scan() is not LBRACE:
                raise OutputBlockError(f"line {line + 1}: expected '{{' after data")
            scanner.raw_block()
            token = scanner.scan()
            if token is ERROR:
                raise OutputBlockError("; ".join(scanner.errors))
            if not spans:
                header_last = scanner.token_line - 1
            if token is EOS:
                break
        elif depth == 0 and type(token) is Name and token.text == "func":
            if name is not None:
                raise OutputBlockError(f"line {line + 1}: expected '{{' after @{name}")
            if previous is not NEWLINE:
                raise OutputBlockError(f"line {line + 1}: 'func' must start its line")
            if scanner.scan() is not AT:
                raise OutputBlockError(f"line {line + 1}: expected '@' after 'func'")
            symbol = scanner.scan()
            if not isinstance(symbol, (Name, QuotedName)):
                raise OutputBlockError(f"line {line + 1}: expected a function name")
            if symbol.text in names:
                raise OutputBlockError(
                    f"line {line + 1}: function @{symbol.text} is defined twice"
                )
            names.add(symbol.text)
            name = symbol.text
            first = line
            token = symbol
        elif token is LBRACE:
            if name is None:
                raise OutputBlockError(f"line {line + 1}: '{{' outside a function")
            depth += 1
        elif token is RBRACE:
            if depth == 0:
                raise OutputBlockError(f"line {line + 1}: unmatched '}}'")
            depth -= 1
            if depth == 0:
                assert name is not None
                following = scanner.scan()
                if following is ERROR:
                    raise OutputBlockError("; ".join(scanner.errors))
                if following is not NEWLINE and following is not EOS:
                    raise OutputBlockError(
                        f"line {line + 1}: the closing '}}' of @{name} must end "
                        "its line"
                    )
                spans.append(FunctionSpan(name, first, line))
                name = None
                token = following
                if token is EOS:
                    break
        elif not spans and name is None and token is not NEWLINE:
            header_last = line
        previous = token
    if name is not None:
        raise OutputBlockError(f"line {first + 1}: function @{name} is not closed")
    return FileSpans(header_last, spans)


def function_spans(text: str) -> list[FunctionSpan]:
    """Every top-level function of `text`, in order."""
    return scan_spans(text).functions


def _read_block(lines: list[str], kind: str, first: int) -> OutputBlock:
    contents: list[str] = []
    for index in range(first + 1, len(lines)):
        line = lines[index]
        if line == CLOSE_FENCE:
            return OutputBlock(kind, first, index, tuple(contents))
        if line == "//":
            contents.append("")
        elif line.startswith("// "):
            contents.append(line[3:])
        else:
            raise OutputBlockError(
                f"line {index + 1}: {kind} block opened on line {first + 1} is "
                f"not closed; its lines start with '// ' up to '{CLOSE_FENCE}'"
            )
    raise OutputBlockError(f"line {first + 1}: {kind} block is not closed")


def _attached(
    lines: list[str], blocks: dict[int, OutputBlock], after: int, kind: str
) -> OutputBlock | None:
    """The `kind` block that follows line `after`, past blank lines only."""
    index = after + 1
    while index < len(lines) and not lines[index].strip():
        index += 1
    block = blocks.get(index)
    if block is None or block.kind != kind:
        return None
    del blocks[index]
    return block


def read_test_file(text: str) -> TestFile:
    """Functions, their blocks, and the blocks that are out of place."""
    lines = _lines(text)
    spans = scan_spans(text)
    inside = [False] * len(lines)
    for span in spans.functions:
        for index in range(span.first, span.last + 1):
            inside[index] = True

    blocks: dict[int, OutputBlock] = {}
    index = 0
    while index < len(lines):
        kind = OPEN_FENCES.get(lines[index])
        if kind is not None and not inside[index]:
            block = _read_block(lines, kind, index)
            blocks[index] = block
            index = block.last
        index += 1

    preamble = _attached(lines, blocks, spans.header_last, PREAMBLE)
    functions: list[TestFunction] = []
    for span in spans.functions:
        block = _attached(lines, blocks, span.last, OUTPUT)
        functions.append(TestFunction(span, block))
    postamble = None
    if functions:
        last = functions[-1]
        end = last.block.last if last.block is not None else last.span.last
        postamble = _attached(lines, blocks, end, POSTAMBLE)
    return TestFile(
        tuple(lines),
        spans.header_last,
        preamble,
        tuple(functions),
        postamble,
        tuple(blocks.values()),
    )


def split_output(text: str) -> Output:
    """The printed output in the parts the blocks of a test hold."""
    if text and not text.endswith("\n"):
        raise OutputBlockError("output does not end with a newline")
    lines = _lines(text)[:-1]
    for line in lines:
        if line == "```":
            raise OutputBlockError("an output line '```' would close its block")
    spans = function_spans(text)
    if not spans:
        return Output(preamble=lines)
    result = Output(preamble=lines[: spans[0].first])
    for position, span in enumerate(spans):
        stop = spans[position + 1].first if position + 1 < len(spans) else span.last + 1
        result.functions[span.name] = lines[span.first : stop]
    result.postamble = lines[spans[-1].last + 1 :]
    return result


def split_marked_output(text: str, marks: list[tuple[str | None, int]]) -> Output:
    """The printed output in parts at `marks`, where the driver noted that
    the output of a function, or with None the module's, starts: for
    output such as assembly that does not scan as MIR."""
    if text and not text.endswith("\n"):
        raise OutputBlockError("output does not end with a newline")
    for line in _lines(text):
        if line == "```":
            raise OutputBlockError("an output line '```' would close its block")
    starts = [offset for _, offset in marks] + [len(text)]
    result = Output(preamble=_lines(text[: starts[0]])[:-1] if marks else [])
    for (name, start), end in zip(marks, starts[1:], strict=True):
        lines = _lines(text[start:end])[:-1]
        if name is None:
            result.postamble.extend(lines)
        else:
            result.functions.setdefault(name, []).extend(lines)
    return result


def format_block(kind: str, output: list[str]) -> list[str]:
    """The fenced comment lines that hold `output`."""
    return [
        f"// ```{kind}",
        *(f"// {line}" if line else "//" for line in output),
        CLOSE_FENCE,
    ]


def _edit(
    edits: list[tuple[int, int, list[str]]],
    block: OutputBlock | None,
    after: int,
    kind: str,
    output: list[str],
    keep: bool,
) -> None:
    """Replace `block` by one for `output`, or insert one after line `after`.

    Without output, the block goes unless `keep` asks for an empty one.
    """
    lines = format_block(kind, output) if output or keep else []
    if block is not None:
        edits.append((block.first, block.last + 1, lines))
    elif lines:
        edits.append((after + 1, after + 1, lines))


def update_text(
    test: TestFile, output: Output, *, preamble: bool = False, postamble: bool = False
) -> str:
    """The test file with every block replaced by `output`.

    A function's missing block is inserted after it; blocks of functions
    without output, and blocks out of place, go. The preamble and postamble
    are tracked only where the test has their block already or `preamble`
    and `postamble` ask for one; a tracked one keeps its block even when
    empty. Every other line stays as it is.
    """
    unknown = set(output.functions) - {
        function.span.name for function in test.functions
    }
    if unknown:
        raise OutputBlockError(
            "output for functions the test does not define: "
            + ", ".join(f"@{name}" for name in sorted(unknown))
        )

    # Each edit replaces lines[first:stop]; an insertion has first == stop.
    # Sorting is stable, so a postamble goes after the last function's block.
    edits: list[tuple[int, int, list[str]]] = []

    if preamble or test.preamble is not None:
        _edit(edits, test.preamble, test.header_last, PREAMBLE, output.preamble, True)
    end = test.header_last
    for function in test.functions:
        lines = output.functions.get(function.span.name, [])
        _edit(edits, function.block, function.span.last, OUTPUT, lines, False)
        end = function.span.last if function.block is None else function.block.last
    if postamble or test.postamble is not None:
        _edit(edits, test.postamble, end, POSTAMBLE, output.postamble, True)
    edits.extend((orphan.first, orphan.last + 1, []) for orphan in test.orphans)
    edits.sort(key=lambda edit: edit[0])

    result: list[str] = []
    index = 0
    for first, stop, new in edits:
        result.extend(test.lines[index:first])
        result.extend(new)
        index = stop
    result.extend(test.lines[index:])
    return "\n".join(result)


_HUNK = re.compile(r"^@@ -(\d+)(,\d+)? \+(\d+)(,\d+)? @@")


def _shift_hunks(diff: list[str], expected: int, actual: int) -> list[str]:
    """Hunk headers that count lines of the files rather than of the blocks."""
    result: list[str] = []
    for line in diff:
        match = _HUNK.match(line)
        if match is not None:
            old, old_count, new, new_count = match.groups()
            line = (
                f"@@ -{int(old) + expected}{old_count or ''} "
                f"+{int(new) + actual}{new_count or ''} @@" + line[match.end() :]
            )
        result.append(line)
    return result


@dataclass(slots=True, frozen=True)
class _Part:
    """One block's worth of a test and of its updated version."""

    label: str
    anchor: int
    expected: OutputBlock | None
    actual: OutputBlock | None


def _parts(test: TestFile, updated: TestFile) -> list[_Part]:
    end = test.functions[-1].span.last if test.functions else test.header_last
    parts = [_Part("preamble", test.header_last, test.preamble, updated.preamble)]
    parts.extend(
        _Part(f"@{function.span.name}", function.span.last, function.block, new.block)
        for function, new in zip(test.functions, updated.functions, strict=True)
    )
    parts.append(_Part("postamble", end, test.postamble, updated.postamble))
    return parts


def check_text(
    test: TestFile,
    output: Output,
    path: str,
    actual_path: str,
    *,
    preamble: bool = False,
    postamble: bool = False,
    updating: bool = False,
) -> list[str]:
    """Differences between the blocks of `test` and `output`, as lines.

    `actual_path` names the file `update_text()` would write; diff headers
    point at the block lines of both files. `preamble` and `postamble` are
    those of `update_text()`. With `updating`, the messages describe what an
    update does rather than what a check finds.
    """
    defined = {function.span.name for function in test.functions}
    known = Output(
        output.preamble,
        {name: lines for name, lines in output.functions.items() if name in defined},
        output.postamble,
    )
    updated = read_test_file(
        update_text(test, known, preamble=preamble, postamble=postamble)
    )
    problems = [
        f"{path}: output for @{name}, which the test lacks\n"
        for name in output.functions
        if name not in defined
    ]
    problems.extend(
        f"{path}:{orphan.first + 1}: {orphan.kind} block out of place"
        + (", removed\n" if updating else "\n")
        for orphan in test.orphans
    )
    for part in _parts(test, updated):
        expected = part.expected
        actual = part.actual
        if expected is None and actual is None:
            continue
        if expected is None:
            assert actual is not None
            problems.append(
                f"{path}:{actual.first + 1}: {part.label}: block added\n"
                if updating
                else f"{path}:{part.anchor + 1}: {part.label} has no output block; "
                "use --update\n"
            )
            continue
        if actual is None:
            problems.append(
                f"{path}:{expected.first + 1}: {part.label} printed no output, "
                + ("block removed\n" if updating else "but has a block\n")
            )
            continue
        if expected.lines == actual.lines:
            continue
        diff = difflib.unified_diff(
            list(test.lines[expected.first : expected.last + 1]),
            list(updated.lines[actual.first : actual.last + 1]),
            fromfile=(
                f"{path}:{expected.first + 1}-{expected.last + 1} {part.label} expected"
            ),
            tofile=(
                f"{actual_path}:{actual.first + 1}-{actual.last + 1} "
                f"{part.label} actual"
            ),
            lineterm="",
        )
        problems.extend(
            line + "\n"
            for line in _shift_hunks(list(diff), expected.first, actual.first)
        )
    return problems
