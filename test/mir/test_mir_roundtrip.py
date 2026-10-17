"""Every MIR dump has to parse back into exactly the same text, and a
compilation that goes on from the text read back after every pass has to
give the same assembly: MIR holds everything the passes read
(doc/mir_self_contained.md).

Run in-process rather than as a `.t` file: the dump and the reparse each cost
about 0.2s of work behind 1.4s of importing the generated `x86/gen/instructions.py`,
so driving the two scripts once per input costs two minutes for six seconds of
testing.
"""

from __future__ import annotations

from io import StringIO
from pathlib import Path
from typing import Any

import pytest

from cg_test import CGContext, cg_function
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.print import print_file, print_function, print_target
from mir.verify import MIVerifyContext, check_function
from passes.run import PassRunContext
from x86.emit import name_unnamed_globals, x86_symbol_names
from x86.parse import parse_mir
from x86.print import print_context
from x86.target_info import effective_target

TEST_DIR = Path(__file__).parents[1]

# Inputs instruction selection cannot compile yet, so there is no dump to check.
# They raise from instruction selection or LLVM IR preparation.
# `globals` is a parser test whose functions use constant expression operands,
# and `instruction_flags` one that divides: "No ISEL pattern for value UDiv".
# `vector_ops`, `instruction_types`, `misc_instructions` and `function_headers`
# are parser tests as well: no vector registers, aggregates or other conventions.
# `vector_fma_rejected` checks that llvm.fma is refused.
UNSUPPORTED = frozenset(
    {
        "address_spaces",
        "calls",
        "exceptions",
        "fannkuch",
        "globals",
        "function_headers",
        "heapsort",
        "instruction_flags",
        "instruction_types",
        "memory_ops",
        "misc_instructions",
        "queens",
        "vector_fma_rejected",
        "vector_ops",
    }
)


# Runtime checkers and the feature-level variants of an input exercise the same
# printed forms as the input they are made from, and cost most of the file's
# time: they are compiled by their own tests, which compare the assembly.
VARIANT_SUFFIXES = ("_check", "_sse4", "_avx")


def _is_variant(path: Path) -> bool:
    """Whether `path` repeats another input with a runtime check or other
    target features."""
    return any(
        path.stem.endswith(suffix)
        and path.with_name(path.stem[: -len(suffix)] + ".ll").exists()
        for suffix in VARIANT_SUFFIXES
    )


def _dump_mir(ctx: PassRunContext, _name: str, value: object) -> None:
    if isinstance(value, MIFunction):
        print_function(print_context(ctx.print_out), value)


def _compile(path: Path, **options: Any) -> str:
    """The assembly of `path`, with the LLVM functions left declarations
    after their transfer, as on the command line."""
    with path.open(encoding="utf-8") as fp:
        module = parse(fp)
    assert module is not None, f"{path} did not parse"
    name_unnamed_globals(module.globals)
    assembly = StringIO()
    context = CGContext(
        asm_out=assembly,
        symbol_names=x86_symbol_names(module.globals),
        strip_definitions=True,
        **options,
    )
    function_number = 0
    for llvm_function in module.functions:
        if not llvm_function:
            continue
        cg_function(context, llvm_function, function_number)
        function_number += 1
    return assembly.getvalue()


def _dump(path: Path) -> tuple[str, str]:
    """Every MIR phase, excluding the LLVM preparation dump, and the
    assembly."""
    with path.open(encoding="utf-8") as fp:
        module = parse(fp)
    assert module is not None, f"{path} did not parse"

    debug_out = StringIO()
    print_target(
        print_context(debug_out),
        effective_target(module.target_triple, module.data_layout),
    )
    name_unnamed_globals(module.globals)
    assembly = StringIO()
    context = CGContext(
        asm_out=assembly,
        pass_context=PassRunContext(print_out=debug_out, hooks_after=[_dump_mir]),
        symbol_names=x86_symbol_names(module.globals),
    )
    function_number = 0
    for llvm_function in module.functions:
        if not llvm_function:
            continue
        cg_function(context, llvm_function, function_number)
        function_number += 1
    return debug_out.getvalue(), assembly.getvalue()


def _reprint(text: str) -> str:
    out = StringIO()
    module = parse_mir(StringIO(text))
    for function in module.functions:
        verify = MIVerifyContext()
        check_function(verify, function)
        assert not verify.errors
    print_file(print_context(out), module)
    return out.getvalue()


@pytest.mark.parametrize(
    "path",
    sorted(path for path in TEST_DIR.rglob("*.ll") if "unit" not in path.parts),
    ids=lambda path: path.stem,
)
def test_roundtrip(path: Path) -> None:
    if path.stem in UNSUPPORTED:
        pytest.skip("instruction selection does not support this input yet")
    if _is_variant(path):
        pytest.skip("repeats another input; its own tests compile it")

    dump, assembly = _dump(path)
    # The pass headers are comments; the printer does not write them back.
    printed = "".join(
        line for line in dump.splitlines(True) if not line.startswith("//")
    )
    lines = printed.splitlines(keepends=True)
    first_function = next(
        index for index, line in enumerate(lines) if line.startswith("func ")
    )
    lines[first_function:first_function] = [
        "g = import generic\n",
        "x = import x86\n",
    ]
    printed = "".join(lines)
    assert printed, f"{path} produced no MIR"
    assert _reprint(printed) == printed
    assert _compile(path, reparse_after=("all",)) == assembly
