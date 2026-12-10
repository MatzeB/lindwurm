#!/usr/bin/env python3
"""Simplify generic MIR (isel/generic_simplify.py) of LLVM IR functions.

By default every function defined in the input `.ll` file (or stdin) is
transferred to generic MIR, simplified, freed of dead code and printed.

`--combinespec` instead checks the simplification against combinespec's
examples. Each example module pairs an input function `f` with
`f.simplified`, the result LLVM's instsimplify should give. Both are
transferred to generic MIR; the input is simplified and both lose their dead
code, duplicate constants and the names of their values other than function
arguments and block labels, and their constants are put in one order. A
pair passes if the two print alike. Without
file arguments this mode checks all of `<combinespec>/examples/*.ll`, or
those of the specifications named by `--spec` (`--spec casts` for
`doc/combine/casts.md`). Only pairs whose input has an operation with a
simplification rule are checked; `--all` checks every pair. A pair marked
`instsimplify-missing` that does not match is reported as MISSING rather
than as a failure, and one in KNOWN_DIFFERENCES as KNOWN.
"""

from __future__ import annotations

# Before any other module of ours: LLPARSE_HASH_SEED (doc/determinism.md).
import llvm_ir.identity  # noqa: F401

# isort: split

import argparse
import contextlib
import difflib
import os
import re
import sys
from io import StringIO
from pathlib import Path

from ir.ir import Block, Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel.cse import cse_constants
from isel.generic_ops import BuiltinCallProperties
from isel.generic_print import print_attributes, print_context
from isel.generic_simplify import (
    SIMPLIFY_RULES,
    simplify_context,
    simplify_generic_mir,
)
from isel.llvm2mir import llvm2mir
from llvm_ir.function import Function
from llvm_ir.keywords import InvalidKeywordError, decode_keyword
from llvm_ir.module import Module
from llvm_parse.parser import parse
from mir.arbitrary import ARBITRARY
from mir.dead_code import remove_dead_code
from mir.mifunction import MIFunction
from mir.mimodule import MIModule
from mir.mistate import STATE_JOIN, type_state
from mir.mitarget import MITarget
from mir_print.print import print_function

SUFFIX = ".simplified"
DIVISIONS = frozenset((ops.I_UDiv, ops.I_SDiv, ops.I_URem, ops.I_SRem))
# Functions LLVM knows to allocate, deleting an unused call.
ALLOCATION_FUNCTIONS = frozenset(("malloc", "calloc", "_Znwm", "_Znam"))
# Intrinsics LLVM keeps although unused.
EFFECTFUL_INTRINSICS = (
    "llvm.assume",
    "llvm.experimental.constrained.",
    "llvm.mem",
    "llvm.lifetime.",
    "llvm.dbg.",
    "llvm.stack",
    "llvm.trap",
    "llvm.debugtrap",
    "llvm.va_",
    "llvm.sideeffect",
    "llvm.prefetch",
    "llvm.experimental.guard",
    "llvm.experimental.deopt",
)
CONSTANT_NAMES = frozenset(
    (
        ops.I_Constant,
        ops.I_IConst,
        ops.I_FConst,
        ops.I_UndefValue,
        ops.I_PoisonValue,
        ops.I_Global,
        ops.I_ThreadLocal,
    )
)
# Pairs where generic MIR deliberately simplifies differently than LLVM.
KNOWN_DIFFERENCES = {
    "addrspacecast.nonnull.null.ll:valid_null": "LLVM folds to a constant "
    "expression, which x86 selection does not take in code",
    **{
        f"{family}.ll:{name}": "LLVM does not check that the byte difference "
        "is a multiple of the element size (get_element_pointer.md)"
        for family in ("gep.pointer-difference-shift", "gep.pointer-difference-div")
        for name in ("ptrtoint_unaligned", "ptrtoaddr_unaligned")
    },
    **{
        f"{family}.invalid-index.ll:narrow_undef_index": "an undef i1 index "
        "of two lanes cannot be out of range (vectors.md)"
        for family in ("insertelt", "extractelt")
    },
    "shuffle.existing-splat.ll:undef_second_lane": "the splat may be poison "
    "where the undef operand is selected (vectors.md)",
    "vector.insert-roundtrip.ll:undef_base": "the lanes past the subvector "
    "are undef, not the possibly poison lanes of the vector (vectors.md)",
}
_RULE = re.compile(r"^; Rule: doc/combine/([^/]+)\.md,", re.MULTILINE)
_MISSING = re.compile(
    r"^; instsimplify-missing:.*\n(?:;.*\n)*define [^@]*@([^(\s]+)\(", re.MULTILINE
)


def _default_combinespec() -> Path:
    path = os.environ.get("COMBINESPEC")
    return Path(path) if path else Path.home() / "dev" / "combinespec"


def _transfer(function: Function, name: str) -> MIFunction:
    source = function.parent
    target = MITarget(
        decode_keyword(
            source.target_triple or b"unknown-unknown-unknown", "target triple"
        ),
        decode_keyword(
            source.data_layout.specification_bytes or b"e", "target datalayout"
        ),
    )
    mir = llvm2mir(function, module=MIModule(target, data=source))
    mir.name = name
    return mir


def _print_text(function: MIFunction) -> str:
    out = StringIO()
    print_function(print_context(out), function)
    return out.getvalue()


def _canonical_text(function: MIFunction) -> str:
    # The parser does not unique constants: share equal ones on both sides,
    # and order their definitions, which have no position of their own yet.
    cse_constants(function)
    remove_dead_code(function)
    while _remove_dead_divisions(function):
        _fold_state_joins(function)
        remove_dead_code(function)
    entry = function.entry()
    # An ARBITRARY state is kept even when nothing reads it any more.
    for operation in list(entry.operations):
        if operation.name is ARBITRARY and not operation.results[0].uses:
            invalidate_operation(operation)
    entry.operations.sort(key=_constant_order)
    arguments: set[Value | Block] = set(function.entry().arguments[1:])
    kept = arguments | set(function.blocks)
    names = function.value_names
    for key in [key for key in names if key not in kept]:
        del names[key]
    function.names = {name for key, name in names.items() if key in arguments}
    return _print_text(function)


def _removable(operation: Operation) -> bool:
    """Whether LLVM deletes the operation once it is unused, though it
    threads state here: a division, whose trap would be undefined, or a call
    of an intrinsic without effects, as the examples declare them without
    the attributes LLVM gives intrinsics."""
    if operation.name in DIVISIONS:
        return True
    if operation.name is ops.I_Load:
        source = operation.properties
        load = source.value if isinstance(source, ops.LLVMSourceProperties) else None
        return (
            load is not None
            and not getattr(load, "volatile", False)
            and getattr(load, "ordering", None) is None
        )
    if operation.name is ops.I_BuiltinCall:
        return not operation.props(BuiltinCallProperties).callee_name.startswith(
            EFFECTFUL_INTRINSICS
        )
    if operation.name is not ops.I_Call:
        return False
    callee = operation.operands[0].value.owner
    if callee.name is not ops.I_Global:
        return False
    assert isinstance(callee, Operation)
    source = callee.properties
    if not isinstance(source, ops.LLVMSourceProperties) or not isinstance(
        source.value, Function
    ):
        return False
    function = source.value
    name = function.name
    if name in ALLOCATION_FUNCTIONS or _allocates(function):
        return True
    return name.startswith("llvm.") and not name.startswith(EFFECTFUL_INTRINSICS)


def _allocates(function: Function) -> bool:
    attributes = list(function.attributes) + [
        a for group in function.attribute_groups for a in group.attributes
    ]
    return any(
        a.name == "allockind"
        and isinstance(a.argument, str)
        and "alloc" in a.argument.strip('"').split(",")
        for a in attributes
    )


def _fold_state_joins(function: MIFunction) -> None:
    """A state join left with one distinct input is that input."""
    for block in function:
        for operation in list(block.operations):
            if operation.name is not STATE_JOIN:
                continue
            inputs = {o.value: o.value for o in operation.operands}
            if len(inputs) == 1:
                (state,) = inputs.values()
                replace_uses_with(operation.results[0], state)
                invalidate_operation(operation)


def _remove_dead_divisions(function: MIFunction) -> bool:
    """Remove what `_removable()` allows once nothing reads its data;
    return whether anything went."""
    removed = False
    changed = True
    while changed:
        changed = False
        for block in function:
            for operation in list(block.operations):
                if not _removable(operation):
                    continue
                data = [r for r in operation.results if r.type is not type_state]
                if any(result.uses for result in data):
                    continue
                state = [
                    o.value for o in operation.operands if o.value.type is type_state
                ]
                for result in operation.results:
                    if result.type is type_state:
                        replace_uses_with(result, state[0])
                invalidate_operation(operation)
                changed = removed = True
    return removed


def _constant_order(operation: Operation) -> tuple[int, str]:
    if operation.operands or operation.name not in CONSTANT_NAMES:
        return 1, ""
    out = StringIO()
    print_attributes(print_context(out), operation)
    return 0, operation.name.name + out.getvalue()


def _has_rule(function: MIFunction) -> bool:
    """Whether some operation of `function` has a rule, or it has a PHI."""
    exit_block = function.exit()
    return any(
        operation.name in SIMPLIFY_RULES
        for block in function
        for operation in block.operations
    ) or any(
        len(block.arguments) > 1 and block.ins and block is not exit_block
        for block in function
    )


class Counts:
    def __init__(self) -> None:
        self.counts: dict[str, int] = {}

    def add(self, status: str) -> None:
        self.counts[status] = self.counts.get(status, 0) + 1


def _check_file(path: Path, check_all: bool, verbose: bool, counts: Counts) -> None:
    text = path.read_text(encoding="utf-8", errors="surrogateescape")
    missing = set(_MISSING.findall(text))
    module = _parse(text, path.name)
    if module is None:
        counts.add("ERROR")
        return
    functions = {f.name: f for f in module.functions if f.basic_blocks}
    for name, function in functions.items():
        if name.endswith(SUFFIX):
            continue
        label = f"{path.name}:{name}"
        expected_function = functions.get(name + SUFFIX)
        if expected_function is None:
            print(f"ERROR {label}: no {name}{SUFFIX}")
            counts.add("ERROR")
            continue
        try:
            actual = _transfer(function, name)
            if not check_all and not _has_rule(actual):
                counts.add("SKIP")
                if verbose:
                    print(f"SKIP {label}")
                continue
            context = simplify_context(actual, function)
            simplify_generic_mir(actual, context)
            actual_text = _canonical_text(actual)
            expected_text = _canonical_text(_transfer(expected_function, name))
        except Exception as error:
            print(f"ERROR {label}: {type(error).__name__}: {error}")
            counts.add("ERROR")
            continue
        if actual_text == expected_text:
            counts.add("PASS")
            if verbose:
                print(f"PASS {label}")
            continue
        status = "MISSING" if name in missing else "FAIL"
        if label in KNOWN_DIFFERENCES:
            status = "KNOWN"
        counts.add(status)
        reason = KNOWN_DIFFERENCES.get(label)
        print(f"{status} {label}" + (f": {reason}" if reason else ""))
        if status == "FAIL" or verbose:
            sys.stdout.writelines(
                difflib.unified_diff(
                    expected_text.splitlines(keepends=True),
                    actual_text.splitlines(keepends=True),
                    "expected",
                    "simplified",
                )
            )


def _parse(text: str, label: str) -> Module | None:
    messages = StringIO()
    with contextlib.redirect_stdout(messages), contextlib.redirect_stderr(messages):
        module = parse(StringIO(text))
    if module is None:
        first = messages.getvalue().partition("\n")[0]
        print(f"ERROR {label}: does not parse: {first}")
    return module


def _simplify_module(text: str, label: str) -> int:
    module = _parse(text, label)
    if module is None:
        return 1
    for function in module.functions:
        if not function.basic_blocks:
            continue
        mir = _transfer(function, function.name)
        context = simplify_context(mir, function)
        simplify_generic_mir(mir, context)
        remove_dead_code(mir)
        sys.stdout.write(_print_text(mir))
    return 0


def _spec(path: Path) -> str | None:
    """The specification an example file's `; Rule:` header names."""
    match = _RULE.search(path.read_text(encoding="utf-8", errors="surrogateescape"))
    return match.group(1) if match else None


def _check_combinespec(args: argparse.Namespace) -> int:
    files = args.files or sorted((args.combinespec_dir / "examples").glob("*.ll"))
    if args.spec:
        files = [path for path in files if _spec(path) in args.spec]
    if not files:
        print(f"no examples found in {args.combinespec_dir}", file=sys.stderr)
        return 2
    counts = Counts()
    for path in files:
        _check_file(path, args.all, args.verbose, counts)
    print(", ".join(f"{count} {status}" for status, count in counts.counts.items()))
    return 1 if counts.counts.get("FAIL") or counts.counts.get("ERROR") else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[1])
    parser.add_argument("files", nargs="*", type=Path)
    parser.add_argument(
        "--combinespec",
        action="store_true",
        help="check example pairs of combinespec instead of printing",
    )
    parser.add_argument(
        "--combinespec-dir",
        type=Path,
        default=_default_combinespec(),
        help="combinespec checkout (default: $COMBINESPEC or ~/dev/combinespec)",
    )
    parser.add_argument(
        "--spec",
        action="append",
        help="only examples of this specification, e.g. casts (repeatable)",
    )
    parser.add_argument(
        "--all", action="store_true", help="check pairs without applicable rules"
    )
    parser.add_argument("-v", "--verbose", action="store_true")
    args = parser.parse_args()
    if args.combinespec:
        return _check_combinespec(args)
    if not args.files:
        return _simplify_module(sys.stdin.read(), "<stdin>")
    status = 0
    for path in args.files:
        status |= _simplify_module(
            path.read_text(encoding="utf-8", errors="surrogateescape"), str(path)
        )
    return status


if __name__ == "__main__":
    try:
        sys.exit(main())
    except InvalidKeywordError as error:
        sys.exit(f"error: {error}")
