"""Output blocks interleaved with the functions of `.mi` tests."""

from __future__ import annotations

import pytest

from mir.output_blocks import (
    FunctionSpan,
    OutputBlockError,
    check_text,
    format_block,
    function_spans,
    read_test_file,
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
# quoted symbol and a function keyword.
TWO_FUNCTIONS = (
    HEADER
    + """\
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

OUTPUT = """\
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e"
x = import x86
func @first {

  x.RET64
}
func @"second one" scheduled {
  x.RET64
}
"""


def test_spans_follow_tokens_not_text() -> None:
    assert function_spans(TWO_FUNCTIONS) == [
        FunctionSpan("first", 4, 16),
        FunctionSpan("second one", 17, 22),
    ]


def test_split_output_gives_the_preamble_to_the_first_function() -> None:
    outputs = split_output(OUTPUT)
    assert outputs == {
        "first": [
            'target triple = "x86_64-unknown-linux-gnu"',
            'target datalayout = "e"',
            "x = import x86",
            "func @first {",
            "",
            "  x.RET64",
            "}",
        ],
        "second one": ['func @"second one" scheduled {', "  x.RET64", "}"],
    }
    assert "".join(line + "\n" for lines in outputs.values() for line in lines) == (
        OUTPUT
    )


def test_format_block_prefixes_lines_and_leaves_empty_ones_bare() -> None:
    assert format_block(["func @f {", "", "}"]) == [
        "// ```output",
        "// func @f {",
        "//",
        "// }",
        "// ```",
    ]


def test_update_inserts_blocks_after_each_function() -> None:
    test = read_test_file(TWO_FUNCTIONS)
    updated = update_text(test, split_output(OUTPUT))
    lines = updated.split("\n")
    assert lines[17:28] == [
        "// ```output",
        '// target triple = "x86_64-unknown-linux-gnu"',
        '// target datalayout = "e"',
        "// x = import x86",
        "// func @first {",
        "//",
        "//   x.RET64",
        "// }",
        "// ```",
        'func @"second one" scheduled {',
        "  ^entry(%0:state):",
    ]
    assert updated.endswith(
        '// func @"second one" scheduled {\n//   x.RET64\n// }\n// ```\n'
    )
    # The blocks are comments: the input reads as before.
    assert function_spans(updated) == [
        FunctionSpan("first", 4, 16),
        FunctionSpan("second one", 26, 31),
    ]
    reread = read_test_file(updated)
    assert [function.block is not None for function in reread.functions] == [
        True,
        True,
    ]
    assert not check_text(reread, split_output(OUTPUT), "t.mi", "t.mi.err")
    # Updating twice changes nothing.
    assert update_text(reread, split_output(OUTPUT)) == updated


def test_update_replaces_a_block_and_keeps_everything_else() -> None:
    text = (
        HEADER
        + "func @f {\n}\n\n\n// ```output\n// old\n// ```\n"
        + "// trailing comment\n"
    )
    updated = update_text(read_test_file(text), {"f": ["new", ""]})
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
    problems = check_text(test, {"f": ["old"]}, "t.mi", "t.mi.err")
    assert problems == [
        "t.mi:8: output block follows no function\n",
        "t.mi:6: @f has no output block; use --update\n",
    ]
    # Updating drops the stray block and attaches a fresh one.
    assert update_text(test, {"f": ["old"]}) == (
        HEADER + "func @f {\n}\n// ```output\n// old\n// ```\n// note\n"
    )


def test_last_function_without_newline_gets_a_block() -> None:
    text = HEADER + "func @f {\n}"
    assert update_text(read_test_file(text), {"f": ["out"]}) == (
        HEADER + "func @f {\n}\n// ```output\n// out\n// ```"
    )


def test_block_of_a_function_without_output_is_reported_and_removed() -> None:
    text = HEADER + "func @f {\n}\n// ```output\n// old\n// ```\n"
    test = read_test_file(text)
    assert check_text(test, {}, "t.mi", "t.mi.err") == [
        "t.mi:7: @f printed no output, but has an output block\n"
    ]
    assert update_text(test, {}) == HEADER + "func @f {\n}\n"


def test_output_for_an_unknown_function_is_an_error() -> None:
    test = read_test_file(HEADER + "func @f {\n}\n")
    assert check_text(test, {"g": ["x"]}, "t.mi", "t.mi.err") == [
        "t.mi: output for @g, which the test lacks\n",
    ]
    with pytest.raises(OutputBlockError, match="@g"):
        update_text(test, {"g": ["x"]})


def test_diff_headers_name_the_function_and_file_lines() -> None:
    text = HEADER + "func @f {\n}\n// ```output\n// a\n// b\n// ```\n"
    problems = check_text(read_test_file(text), {"f": ["a", "c"]}, "t.mi", "t.mi.err")
    assert problems == [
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
        ("// only a comment\n", "no function"),
        ('func @f {\n  "x"\n```\n}\n', "close its block"),
    ],
)
def test_unrepresentable_output(output: str, message: str) -> None:
    with pytest.raises(OutputBlockError, match=message):
        split_output(output)
