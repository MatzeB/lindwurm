"""Every MIR dump has to parse back into exactly the same text, and a
compilation that goes on from the text read back after every pass has to
give the same assembly: MIR holds everything the passes read
(doc/mir_self_contained.md). Both checks share one compilation
(`--reparse-after=all` with `CGContext.check_reparse`); a second, plain one
gives the reference assembly.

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

from aarch64.driver import AARCH64_DRIVER
from aarch64.passes import AArch64Options
from asm_emit.format import global_symbol_names
from llvm_parse.parser import parse
from passes.driver import CGContext, cg_function
from x86.driver import context as x86_context

TEST_DIR = Path(__file__).parents[1]

# Inputs instruction selection cannot compile yet, so there is no dump to check.
# They raise from instruction selection or LLVM IR preparation.
# `globals` is a parser test whose functions use constant expression operands,
# and `instruction_flags` one that divides: "No ISEL pattern for value UDiv".
# `vector_ops`, `instruction_types`, `misc_instructions` and `function_headers`
# are parser tests as well: no vector registers, aggregates or other conventions,
# and so is `newer_llvm`, with addrspacecast to another address space.
UNSUPPORTED = frozenset(
    {
        "address_spaces",
        # Each of its functions is refused, by design (cg.tail_dispatch.t).
        "calling_convention_reject",
        "calls",
        "exceptions",
        "fannkuch",
        "globals",
        "function_headers",
        "heapsort",
        # Its second function is refused, by design (cg.inline_asm_registers.t).
        "inline_asm_registers_reject",
        # Refused at emission, by design (cg.inline_asm_qr.t).
        "inline_asm_qr_reject",
        # Refused by allocation, by design (cg.inline_asm_qr.t).
        "inline_asm_qr_first_reject",
        "instruction_flags",
        "instruction_types",
        "memory_ops",
        "misc_instructions",
        "newer_llvm",
        "parameter_attributes_reject",
        # Refused in selection, by design (cg.unsupported_intrinsic.t).
        "unsupported_intrinsic_reject",
        "queens",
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


# The functions of an input are split into up to this many tests, which
# workers run side by side: the largest inputs take half a minute each.
SHARDS = 4


# AArch64 inputs live with the run tests in test/unit/, which the x86 cases
# leave out; these few cover frames, calls, flags, wide values and the
# constants expanded after allocation, in a few seconds.
AARCH64_INPUTS = (
    "early_return",
    "dynamic_stack",
    "with_overflow",
    "constants",
    "frame_sharing",
    "results_in_memory",
    "wide_carry",
    "compare_shift",
    "strength_reduction",
)


def _compile(path: Path, shard: int, shards: int, **options: Any) -> str:
    """The assembly of the functions of `path` whose number leaves `shard`
    divided by `shards`."""
    with path.open(encoding="utf-8") as fp:
        module = parse(fp)
    assert module is not None, f"{path} did not parse"
    module.name_unnamed_globals()
    assembly = StringIO()
    context = x86_context(
        asm_out=assembly, symbol_names=global_symbol_names(module.globals), **options
    )
    function_number = 0
    for llvm_function in module.functions:
        if not llvm_function.basic_blocks:
            continue
        if function_number % shards == shard:
            cg_function(context, llvm_function, function_number)
        function_number += 1
    return assembly.getvalue()


def _cases() -> list[Any]:
    cases = []
    for path in sorted(
        path for path in TEST_DIR.rglob("*.ll") if "unit" not in path.parts
    ):
        with path.open(encoding="utf-8") as stream:
            definitions = sum(line.startswith("define") for line in stream)
        shards = max(1, min(SHARDS, definitions))
        for shard in range(shards):
            name = path.stem if shards == 1 else f"{path.stem}/{shard}"
            cases.append(pytest.param(path, shard, shards, id=name))
    return cases


@pytest.mark.parametrize(("path", "shard", "shards"), _cases())
def test_roundtrip(path: Path, shard: int, shards: int) -> None:
    if path.stem in UNSUPPORTED:
        pytest.skip("instruction selection does not support this input yet")
    if _is_variant(path):
        pytest.skip("repeats another input; its own tests compile it")

    # After every pass the MIR is printed, read back, printed again to the
    # same text, and compilation goes on from what was read, with the LLVM
    # definitions left declarations: the assembly is that of compiling on
    # the objects themselves.
    # The reparsed compilation verifies every pass result; the reference
    # need not as well.
    reference = _compile(path, shard, shards, verify=False)
    reparsed = _compile(
        path,
        shard,
        shards,
        reparse_after=("all",),
        check_reparse=True,
        strip_definitions=True,
    )
    assert reparsed == reference


def _compile_aarch64(path: Path, **options: Any) -> str:
    with path.open(encoding="utf-8") as fp:
        module = parse(fp)
    assert module is not None, f"{path} did not parse"
    module.name_unnamed_globals()
    assembly = StringIO()
    strip = bool(options.pop("strip_definitions", False))
    context = CGContext(
        assembly,
        global_symbol_names(module.globals),
        target=AARCH64_DRIVER,
        options=AArch64Options(strip_definitions=strip),
        **options,
    )
    functions = [function for function in module.functions if function.basic_blocks]
    for number, llvm_function in enumerate(functions):
        cg_function(context, llvm_function, number)
    return assembly.getvalue()


@pytest.mark.parametrize("name", AARCH64_INPUTS)
def test_roundtrip_aarch64(name: str) -> None:
    """The same for AArch64: a different instruction set and its own MIR
    forms, such as the instructions expanded after allocation."""
    path = TEST_DIR / "unit" / "aarch64_run" / f"{name}.ll"
    reference = _compile_aarch64(path, verify=False)
    reparsed = _compile_aarch64(
        path, reparse_after=("all",), check_reparse=True, strip_definitions=True
    )
    assert reparsed == reference
