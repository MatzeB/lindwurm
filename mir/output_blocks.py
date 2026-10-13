"""Expected output interleaved with the functions of a `.mi` test.

Each `func @name { ... }` of a test file may be followed by the output that
running the file's RUN line prints for that function, as a fenced block of
comment lines:

    func @abs {
      ...
    }
    // ```output
    // func @abs {
    //   ...
    // }
    // ```

Only blank lines may separate a function from its block. The block's lines are
the output lines prefixed with `// `, or `//` alone for an empty line. The
first function of the output also carries the output's file preamble (target
declarations and dialect imports) at the top of its block, so the blocks
concatenated in output order are exactly the printed output.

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
from dataclasses import dataclass
from io import StringIO

from .scan import AT, EOS, ERROR, LBRACE, NEWLINE, RBRACE, Name, QuotedName, Scanner

OPEN_FENCE = "// ```output"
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
class OutputBlock:
    """Zero-based indexes of the fence lines, and the unprefixed lines between."""

    first: int
    last: int
    lines: tuple[str, ...]


@dataclass(slots=True, frozen=True)
class TestFunction:
    span: FunctionSpan
    block: OutputBlock | None


@dataclass(slots=True, frozen=True)
class TestFile:
    """A test file's lines, its functions, and blocks that follow none."""

    lines: tuple[str, ...]
    functions: tuple[TestFunction, ...]
    orphans: tuple[OutputBlock, ...]


def _lines(text: str) -> list[str]:
    if "\r" in text:
        raise OutputBlockError("carriage returns are not supported; use \\n")
    return text.split("\n")


def function_spans(text: str) -> list[FunctionSpan]:
    """Every top-level function of `text`, in order."""
    scanner = Scanner(StringIO(text))
    scanner.begin()
    spans: list[FunctionSpan] = []
    names: set[str] = set()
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
        if depth == 0 and type(token) is Name and token.text == "func":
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
        previous = token
    if name is not None:
        raise OutputBlockError(f"line {first + 1}: function @{name} is not closed")
    return spans


def _read_block(lines: list[str], first: int) -> OutputBlock:
    contents: list[str] = []
    for index in range(first + 1, len(lines)):
        line = lines[index]
        if line == CLOSE_FENCE:
            return OutputBlock(first, index, tuple(contents))
        if line == "//":
            contents.append("")
        elif line.startswith("// "):
            contents.append(line[3:])
        else:
            raise OutputBlockError(
                f"line {index + 1}: output block opened on line {first + 1} is "
                f"not closed; its lines start with '// ' up to '{CLOSE_FENCE}'"
            )
    raise OutputBlockError(f"line {first + 1}: output block is not closed")


def read_test_file(text: str) -> TestFile:
    """Functions, their output blocks, and blocks that follow no function."""
    lines = _lines(text)
    spans = function_spans(text)
    inside = [False] * len(lines)
    for span in spans:
        for index in range(span.first, span.last + 1):
            inside[index] = True

    blocks: dict[int, OutputBlock] = {}
    index = 0
    while index < len(lines):
        if not inside[index] and lines[index] == OPEN_FENCE:
            block = _read_block(lines, index)
            blocks[index] = block
            index = block.last
        index += 1

    functions: list[TestFunction] = []
    for span in spans:
        index = span.last + 1
        while index < len(lines) and not lines[index].strip():
            index += 1
        functions.append(TestFunction(span, blocks.pop(index, None)))
    return TestFile(tuple(lines), tuple(functions), tuple(blocks.values()))


def split_output(text: str) -> dict[str, list[str]]:
    """The printed output by function, preamble included with the first.

    Lines between two functions stay with the one before them, so joining the
    pieces in order gives `text` back.
    """
    if text and not text.endswith("\n"):
        raise OutputBlockError("output does not end with a newline")
    lines = _lines(text)[:-1]
    for line in lines:
        if line == "```":
            raise OutputBlockError("an output line '```' would close its block")
    spans = function_spans(text)
    result: dict[str, list[str]] = {}
    for position, span in enumerate(spans):
        first = 0 if position == 0 else span.first
        last = spans[position + 1].first if position + 1 < len(spans) else len(lines)
        result[span.name] = lines[first:last]
    if not spans and lines:
        raise OutputBlockError("output contains no function")
    return result


def format_block(output: list[str]) -> list[str]:
    """The fenced comment lines for one function's output lines."""
    return [
        OPEN_FENCE,
        *(f"// {line}" if line else "//" for line in output),
        CLOSE_FENCE,
    ]


def update_text(test: TestFile, outputs: dict[str, list[str]]) -> str:
    """The test file with every block replaced by `outputs`.

    A function without a block gets one right after its closing brace;
    blocks of functions without output and blocks after no function go.
    Every other line stays as it is.
    """
    unknown = set(outputs) - {function.span.name for function in test.functions}
    if unknown:
        raise OutputBlockError(
            "output for functions the test does not define: "
            + ", ".join(f"@{name}" for name in sorted(unknown))
        )
    # Each edit replaces lines[first:stop]; an insertion has first == stop.
    edits: list[tuple[int, int, list[str]]] = []
    for function in test.functions:
        output = outputs.get(function.span.name)
        new = format_block(output) if output is not None else []
        block = function.block
        if block is not None:
            edits.append((block.first, block.last + 1, new))
        elif new:
            edits.append((function.span.last + 1, function.span.last + 1, new))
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


def check_text(
    test: TestFile,
    outputs: dict[str, list[str]],
    path: str,
    actual_path: str,
) -> list[str]:
    """Differences between the blocks of `test` and `outputs`, as diff lines.

    `actual_path` names the file `update_text()` would write; the headers
    point at the block lines of both files.
    """
    defined = {function.span.name for function in test.functions}
    known = {name: output for name, output in outputs.items() if name in defined}
    updated = read_test_file(update_text(test, known))
    actual_blocks = {
        function.span.name: function.block for function in updated.functions
    }
    problems: list[str] = []
    for name in outputs:
        if name not in defined:
            problems.append(f"{path}: output for @{name}, which the test lacks\n")
    for orphan in test.orphans:
        problems.append(
            f"{path}:{orphan.first + 1}: output block follows no function\n"
        )
    for function in test.functions:
        name = function.span.name
        block = function.block
        actual = actual_blocks[name]
        if block is None and actual is None:
            continue
        if block is None:
            problems.append(
                f"{path}:{function.span.last + 1}: @{name} has no output block; "
                "use --update\n"
            )
            continue
        if actual is None:
            problems.append(
                f"{path}:{block.first + 1}: @{name} printed no output, "
                "but has an output block\n"
            )
            continue
        if block.lines == actual.lines:
            continue
        expected_lines = list(test.lines[block.first : block.last + 1])
        actual_lines = list(updated.lines[actual.first : actual.last + 1])
        diff = difflib.unified_diff(
            expected_lines,
            actual_lines,
            fromfile=(f"{path}:{block.first + 1}-{block.last + 1} @{name} expected"),
            tofile=f"{actual_path}:{actual.first + 1}-{actual.last + 1} @{name} actual",
            lineterm="",
        )
        problems.extend(
            line + "\n" for line in _shift_hunks(list(diff), block.first, actual.first)
        )
    return problems
