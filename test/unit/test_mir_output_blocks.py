"""Output blocks interleaved with the functions of `.mi` tests."""

from __future__ import annotations

import pytest

from mir.output_blocks import (
    FunctionSpan,
    Output,
    OutputBlockError,
    check_text,
    format_block,
    function_spans,
    read_test_file,
    scan_spans,
    split_output,
    update_text,
)

HEADER = """\
// RUN: --run-pass=x86.isel.x86_select_instructions
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e"
g = import generic
"""

# Braces, `//` and fences inside strings and comments, a nested context, a
# quoted symbol, a function keyword, and a comment above a function.
TWO_FUNCTIONS = (
    HEADER
    + """\
// The first function.
func @first {
  context {
    policy: {
      target_cpu: "} // ```output",
    },
    declarations: "declare void @f() { }",
  }
  // } func @fake {
  ^entry(%0:state):
    g.return
    > ^exit %0
  ^exit(%1:state):
}
func @"second one" scheduled {
  ^entry(%0:state):
    g.return
    > ^exit %0
  ^exit(%1:state):
}
"""
)

PRINTED = """\
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e"
x = import x86
func @first {

  x.RET64
}
// between
func @"second one" scheduled {
  x.RET64
}
// after
"""

FIRST_BLOCK = [
    "// ```output",
    "// func @first {",
    "//",
    "//   x.RET64",
    "// }",
    "// // between",
    "// ```",
]
SECOND_BLOCK = [
    "// ```output",
    '// func @"second one" scheduled {',
    "//   x.RET64",
    "// }",
    "// ```",
]


def test_spans_follow_tokens_not_text() -> None:
    spans = scan_spans(TWO_FUNCTIONS)
    assert spans.header_last == 3
    assert spans.functions == [
        FunctionSpan("first", 5, 17),
        FunctionSpan("second one", 18, 23),
    ]
    assert scan_spans("// only comments\n").header_last == -1


def test_split_output_into_preamble_functions_and_postamble() -> None:
    output = split_output(PRINTED)
    assert output.preamble == [
        'target triple = "x86_64-unknown-linux-gnu"',
        'target datalayout = "e"',
        "x = import x86",
    ]
    # Lines between two functions stay with the first.
    assert output.functions == {
        "first": ["func @first {", "", "  x.RET64", "}", "// between"],
        "second one": ['func @"second one" scheduled {', "  x.RET64", "}"],
    }
    assert output.postamble == ["// after"]
    pieces = [output.preamble, *output.functions.values(), output.postamble]
    assert "".join(line + "\n" for lines in pieces for line in lines) == PRINTED
    assert split_output("") == Output()


def test_format_block_prefixes_lines_and_leaves_empty_ones_bare() -> None:
    assert format_block("output", ["func @f {", "", "}"]) == [
        "// ```output",
        "// func @f {",
        "//",
        "// }",
        "// ```",
    ]


def test_update_adds_function_blocks_only_by_default() -> None:
    test = read_test_file(TWO_FUNCTIONS)
    updated = update_text(test, split_output(PRINTED))
    lines = TWO_FUNCTIONS.split("\n")
    assert updated.split("\n") == [
        *lines[:18],
        *FIRST_BLOCK,
        *lines[18:24],
        *SECOND_BLOCK,
        "",
    ]
    # The blocks are comments: the input reads as before.
    assert function_spans(updated) == [
        FunctionSpan("first", 5, 17),
        FunctionSpan("second one", 25, 30),
    ]
    reread = read_test_file(updated)
    assert reread.preamble is None
    assert reread.postamble is None
    assert not check_text(reread, split_output(PRINTED), "t.mi", "t.mi.err")
    # Updating twice changes nothing.
    assert update_text(reread, split_output(PRINTED)) == updated


def test_preamble_and_postamble_on_request() -> None:
    test = read_test_file(TWO_FUNCTIONS)
    output = split_output(PRINTED)
    updated = update_text(test, output, preamble=True, postamble=True)
    lines = TWO_FUNCTIONS.split("\n")
    assert updated.split("\n") == [
        *lines[:4],
        "// ```preamble",
        '// target triple = "x86_64-unknown-linux-gnu"',
        '// target datalayout = "e"',
        "// x = import x86",
        "// ```",
        *lines[4:18],
        *FIRST_BLOCK,
        *lines[18:24],
        *SECOND_BLOCK,
        "// ```postamble",
        "// // after",
        "// ```",
        "",
    ]
    # Once there, the blocks are tracked without asking.
    reread = read_test_file(updated)
    assert reread.preamble is not None
    assert reread.postamble is not None
    assert not check_text(reread, output, "t.mi", "t.mi.err")
    assert update_text(reread, output) == updated
    changed = Output(["x = import x86"], output.functions, [])
    assert check_text(reread, changed, "t.mi", "t.mi.err") == [
        "--- t.mi:5-9 preamble expected\n",
        "+++ t.mi.err:5-7 preamble actual\n",
        "@@ -5,5 +5,3 @@\n",
        " // ```preamble\n",
        '-// target triple = "x86_64-unknown-linux-gnu"\n',
        '-// target datalayout = "e"\n',
        " // x = import x86\n",
        " // ```\n",
        "--- t.mi:42-44 postamble expected\n",
        "+++ t.mi.err:40-41 postamble actual\n",
        "@@ -42,3 +40,2 @@\n",
        " // ```postamble\n",
        "-// // after\n",
        " // ```\n",
    ]
    # A tracked part keeps its block when it has no lines.
    assert update_text(reread, changed).endswith("// ```postamble\n// ```\n")


def test_requested_preamble_without_a_block_fails_the_check() -> None:
    test = read_test_file(HEADER + "func @f {\n}\n// ```output\n// f\n// ```\n")
    output = Output(["p"], {"f": ["f"]}, [])
    assert not check_text(test, output, "t.mi", "t.mi.err")
    assert check_text(test, output, "t.mi", "t.mi.err", preamble=True) == [
        "t.mi:4: preamble has no output block; use --update\n"
    ]


def test_update_replaces_a_block_and_keeps_everything_else() -> None:
    text = (
        HEADER
        + "func @f {\n}\n\n\n// ```output\n// old\n// ```\n"
        + "// trailing comment\n"
    )
    updated = update_text(read_test_file(text), Output([], {"f": ["new", ""]}, []))
    assert updated == (
        HEADER
        + "func @f {\n}\n\n\n// ```output\n// new\n//\n// ```\n"
        + "// trailing comment\n"
    )


def test_text_between_function_and_fence_detaches_the_block() -> None:
    text = HEADER + "func @f {\n}\n// note\n// ```output\n// old\n// ```\n"
    test = read_test_file(text)
    assert test.functions[0].block is None
    assert [orphan.first for orphan in test.orphans] == [7]
    output = Output([], {"f": ["old"]}, [])
    assert check_text(test, output, "t.mi", "t.mi.err") == [
        "t.mi:8: output block out of place\n",
        "t.mi:6: @f has no output block; use --update\n",
    ]
    # Updating drops the stray block and attaches a fresh one.
    assert update_text(test, output) == (
        HEADER + "func @f {\n}\n// ```output\n// old\n// ```\n// note\n"
    )


def test_blocks_of_the_wrong_kind_are_out_of_place() -> None:
    text = HEADER + "func @f {\n}\n// ```preamble\n// ```\n"
    test = read_test_file(text)
    assert test.functions[0].block is None
    assert [orphan.kind for orphan in test.orphans] == ["preamble"]


def test_last_function_without_newline_gets_a_block() -> None:
    text = HEADER + "func @f {\n}"
    assert update_text(read_test_file(text), Output([], {"f": ["out"]}, [])) == (
        HEADER + "func @f {\n}\n// ```output\n// out\n// ```"
    )


def test_block_of_a_function_without_output_is_reported_and_removed() -> None:
    text = HEADER + "func @f {\n}\n// ```output\n// old\n// ```\n"
    test = read_test_file(text)
    assert check_text(test, Output(), "t.mi", "t.mi.err") == [
        "t.mi:7: @f printed no output, but has a block\n"
    ]
    assert update_text(test, Output()) == HEADER + "func @f {\n}\n"


def test_output_for_an_unknown_function_is_an_error() -> None:
    test = read_test_file(HEADER + "func @f {\n}\n")
    output = Output([], {"g": ["x"]}, [])
    assert check_text(test, output, "t.mi", "t.mi.err") == [
        "t.mi: output for @g, which the test lacks\n",
    ]
    with pytest.raises(OutputBlockError, match="@g"):
        update_text(test, output)


def test_diff_headers_name_the_function_and_file_lines() -> None:
    text = HEADER + "func @f {\n}\n// ```output\n// a\n// b\n// ```\n"
    output = Output([], {"f": ["a", "c"]}, [])
    assert check_text(read_test_file(text), output, "t.mi", "t.mi.err") == [
        "--- t.mi:7-10 @f expected\n",
        "+++ t.mi.err:7-10 @f actual\n",
        "@@ -7,4 +7,4 @@\n",
        " // ```output\n",
        " // a\n",
        "-// b\n",
        "+// c\n",
        " // ```\n",
    ]


@pytest.mark.parametrize(
    ("text", "message"),
    [
        (HEADER + "func @f {\n", "@f is not closed"),
        (HEADER + "}\n", "unmatched '}'"),
        (HEADER + "func @f {\n} func @g {\n}\n", "must end its line"),
        (HEADER + "x func @f {\n}\n", "'func' must start its line"),
        (HEADER + "func @f {\n}\nfunc @f {\n}\n", "defined twice"),
        (HEADER + "func {\n}\n", "expected '@'"),
        (HEADER + "func @f\nfunc @g {\n}\n", "expected '{' after @f"),
        (HEADER + "func @f {\r\n}\r\n", "carriage returns"),
        (HEADER + 'func @f {\n  "open\n}\n', "unterminated"),
        (HEADER + "func @f {\n}\n// ```output\n// a\n", "is not closed"),
        (
            HEADER + "func @f {\n}\n// ```output\nx\n// ```\n",
            "opened on line 7 is not closed",
        ),
    ],
)
def test_malformed_files(text: str, message: str) -> None:
    with pytest.raises(OutputBlockError, match=message):
        read_test_file(text)


@pytest.mark.parametrize(
    ("output", "message"),
    [
        ("func @f {\n}", "newline"),
        ('func @f {\n  "x"\n```\n}\n', "close its block"),
    ],
)
def test_unrepresentable_output(output: str, message: str) -> None:
    with pytest.raises(OutputBlockError, match=message):
        split_output(output)
