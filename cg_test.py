#!/usr/bin/env python3
"""Compile through generic MIR, legalization, x86 selection and machine passes.

Every phase is independently printable, and every MIR result is verified.
Stop options can inspect LLVM preparation, generic MIR, and selected MIR.
"""

from __future__ import annotations

# Before any other module of ours: LLPARSE_HASH_SEED (doc/determinism.md).
import llvm_ir.identity  # noqa: F401

# isort: split

import argparse
import importlib
import os
import re
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
from collections.abc import Callable, Iterator, Mapping
from contextlib import contextmanager
from functools import partial
from io import StringIO, TextIOWrapper
from pathlib import Path
from sys import stderr
from typing import BinaryIO, TextIO

import x86.options as x86_options
from asm_emit.addrsig import address_significant_symbols
from asm_emit.elf_sections import (
    ELFSections,
    SectionOptions,
    add_section_arguments,
    retained_names,
)
from asm_emit.stack_metadata import StackSizeSections
from debuginfo.metadata import emitted_units
from debuginfo.module import ModuleDebug, UnsupportedDebugInfoError
from debuginfo.verify import dump_object
from isel.rewrite_debug import (
    RewriteDebug,
    print_rewrite_limits,
    print_rewrite_statistics,
    rewrite_debugging,
)
from llvm_ir.keywords import InvalidKeywordError
from llvm_ir.module import Module
from llvm_ir.target import (
    ObjectFormat,
    UnsupportedTargetError,
    recommended_object_format,
)
from llvm_ir.transform import strip_debug_info
from llvm_parse.parser import parse
from mir.mimodule import MIModule
from mir.module_data import mir_symbol_uses
from mir.output_blocks import (
    OutputBlockError,
    check_text,
    read_test_file,
    split_marked_output,
    split_output,
    update_text,
)
from mir.targets import driver_for_triple, read_mir, resolve_target
from mir_parse.parse import ParseError
from passes.driver import (
    CGContext,
    TargetDriver,
    cg_function,
    cg_mir,
    emits,
    selected_stages,
    verify_each_default,
)
from passes.pipeline import stage_specifiers
from passes.refusal import RefusedInputError
from passes.run import PassRunContext
from x86.options import (
    add_codegen_arguments,
    capture_codegen_argument,
    codegen_argument_error,
    codegen_arguments,
)

# The lines that frame a function's assembly, which `--asm=body` leaves out:
# its section, symbol and alignment directives, not the indented ones that
# align blocks.
_FRAME_LINE = re.compile(r"\.(text|globl|p2align|type|size)\b|\.Lfunc_end\d+:$")


def asm_body(
    text: str, marks: list[tuple[str | None, int]]
) -> tuple[str, list[tuple[str | None, int]]]:
    """The view `--asm=body` gives of the output `text` and its `marks`
    (passes.driver.mark_output): each function's part without the lines
    that frame it. What comes before the first mark and the module's part
    stay whole."""
    if not marks:
        return text, marks
    starts = [offset for _, offset in marks] + [len(text)]
    pieces = [text[: starts[0]]]
    length = starts[0]
    viewed: list[tuple[str | None, int]] = []
    for (name, start), end in zip(marks, starts[1:], strict=True):
        part = text[start:end]
        if name is not None:
            part = "".join(
                line for line in part.splitlines(True) if not _FRAME_LINE.match(line)
            )
        viewed.append((name, length))
        pieces.append(part)
        length += len(part)
    return "".join(pieces), viewed


def _pass_name_argument(driver: TargetDriver, value: str) -> str:
    base, separator, occurrence = value.partition("@")
    name = _pass_specifier(driver, base)
    if not isinstance(name, str) or name == "*":
        raise argparse.ArgumentTypeError("expected a pass name")
    if separator:
        count = sum(stage.name == name for stage in driver.pipeline())
        if not occurrence.isdecimal() or not 1 <= int(occurrence) <= count:
            raise argparse.ArgumentTypeError(
                f"invalid occurrence '{occurrence}' for '{name}' (expected 1..{count})"
            )
        if int(occurrence) != 1:
            return f"{name}@{int(occurrence)}"
    return name


def _analysis_list(driver: TargetDriver, value: str) -> tuple[str, ...]:
    names = tuple(name for name in value.split(",") if name)
    for name in names:
        if name not in driver.analyses:
            raise argparse.ArgumentTypeError(
                f"unknown analysis '{name}' (known: {', '.join(driver.analyses)})"
            )
    return names


def _reparse_list(driver: TargetDriver, value: str) -> tuple[str, ...]:
    if value == "all":
        return ("all",)
    return _pass_list(driver, value)


def _pass_list(driver: TargetDriver, value: str) -> tuple[str, ...]:
    return tuple(_pass_name_argument(driver, name) for name in value.split(",") if name)


def _pass_specifier(driver: TargetDriver, value: str) -> str | int:
    """Resolve qualified names, unambiguous leaf names, aliases, or indexes."""
    if value.isdecimal():
        return int(value)
    if value == "*":
        return value
    names = {stage.name for stage in driver.pipeline()}
    name = driver.pass_aliases.get(value, value)
    if name in names:
        return name
    matches = [name for name in names if name.rsplit(".", 1)[-1] == value]
    if len(matches) == 1:
        return matches[0]
    raise argparse.ArgumentTypeError(f"unknown pass '{value}' (use --list-passes)")


# The options that name passes or analyses of the target's pipeline, read
# once the input has named its target, with what checks and resolves a value.
_PIPELINE_OPTIONS: tuple[tuple[str, Callable[[TargetDriver, str], object]], ...] = (
    ("--run-pass", _pass_list),
    ("--reparse-after", _reparse_list),
    ("--print-analysis", _analysis_list),
    ("--start-before", _pass_name_argument),
    ("--start-after", _pass_name_argument),
    ("--stop-after", _pass_specifier),
    ("--stop-before", _pass_specifier),
    ("--print-before", _pass_specifier),
    ("--print-after", _pass_specifier),
)


def _resolve_pipeline_options(
    parser: argparse.ArgumentParser, args: argparse.Namespace, driver: TargetDriver
) -> None:
    """Check and resolve the options of _PIPELINE_OPTIONS against the
    pipeline of `driver`, failing as argparse fails a bad value."""
    for option, resolve in _PIPELINE_OPTIONS:
        dest = option.removeprefix("--").replace("-", "_")
        value = getattr(args, dest)
        try:
            if isinstance(value, list):
                value = [resolve(driver, item) for item in value]
            elif value is not None:
                value = resolve(driver, value)
        except argparse.ArgumentTypeError as error:
            parser.error(f"argument {option}: {error}")
        setattr(args, dest, value)


def _x86_only_option(
    parser: argparse.ArgumentParser, args: argparse.Namespace, arguments: list[str]
) -> str | None:
    """An option only x86 reads that `arguments` give: by its spelling, also
    with its default value spelled out, or else by a value other than its
    default in `args`, as an abbreviation sets it."""
    names = x86_options.option_strings()
    for argument in arguments:
        name = argument.split("=", 1)[0]
        if name in names:
            return name
    for dest, option in x86_options.option_dests().items():
        if getattr(args, dest) != parser.get_default(dest):
            return option
    return None


def _header_options(text: str) -> list[str]:
    """A RUN header contains driver options, never a shell command."""
    headers = [
        line.removeprefix("// RUN:").strip()
        for line in text.splitlines()
        if line.startswith("// RUN:")
    ]
    if not headers:
        return []
    if len(headers) != 1:
        raise ValueError("expected at most one // RUN: header")
    options = shlex.split(headers[0])
    forbidden = {
        "--output",
        "--capture",
        "--capture-to-end",
        "--capture-data",
        "--check",
        "--update",
        "--list-passes",
        "--help",
        "--debug",
        "--preamble",
        "--postamble",
    }
    if any(
        (
            not option.startswith("--")
            and option
            not in (
                "-function-sections",
                "-data-sections",
                "-unique-section-names=false",
            )
            and not capture_codegen_argument(option)
        )
        or option.split("=", 1)[0] in forbidden
        for option in options
    ):
        raise ValueError("RUN headers accept driver options in --name=value form")
    return options


def _debug_symbol(symbol_names: Mapping[str, str], name: str) -> str:
    return symbol_names.get(name, name)


def _check_output_blocks(
    path: Path,
    text: str,
    actual: str,
    args: argparse.Namespace,
    marks: list[tuple[str | None, int]] | None = None,
) -> None:
    """Compare or replace the output blocks of a test.

    Both verify every requested pass first. A failed check leaves the file it
    would have written next to the test as `FILE.mi.err`.
    """
    error_path = path.with_name(path.name + ".err")
    parts = {"preamble": args.preamble, "postamble": args.postamble}
    try:
        test = read_test_file(text)
        # Assembly does not scan as MIR: the driver notes where each part
        # starts.
        output = split_marked_output(actual, marks) if marks else split_output(actual)
        if args.update:
            updated = update_text(test, output, **parts)
            if updated == text:
                return
            sys.stdout.writelines(
                check_text(test, output, str(path), str(path), **parts, updating=True)
            )
            temporary = path.with_name(path.name + ".tmp")
            temporary.write_text(updated, encoding="utf-8", errors="surrogateescape")
            temporary.replace(path)
            sys.stdout.write(f"{path}: updated\n")
            return
        problems = check_text(test, output, str(path), str(error_path), **parts)
        if not problems:
            error_path.unlink(missing_ok=True)
            return
        defined = {function.span.name for function in test.functions}
        output.functions = {
            name: lines for name, lines in output.functions.items() if name in defined
        }
        error_path.write_text(
            update_text(test, output, **parts),
            encoding="utf-8",
            errors="surrogateescape",
        )
    except OutputBlockError as error:
        sys.stderr.write(f"{path}: {error}\n")
        sys.exit(1)
    sys.stdout.writelines(problems)
    sys.stdout.write(f"{path}: output differs; see {error_path} or use --update\n")
    sys.exit(1)


def _with_dwarf_dump(output: str, marks: list[tuple[str | None, int]]) -> str:
    """`output` with the module's part replaced by the dump of the DWARF in
    the object that `as` makes of all of it."""
    starts = [offset for name, offset in marks if name is None]
    start = starts[-1] if starts else len(output)
    assembler = shutil.which("as")
    if assembler is None:
        sys.exit("--dwarf-dump needs the GNU assembler `as` on PATH")
    with tempfile.TemporaryDirectory() as directory:
        source = Path(directory) / "out.s"
        target = Path(directory) / "out.o"
        source.write_text(
            output, encoding="utf-8", errors="surrogateescape", newline="\n"
        )
        result = subprocess.run(
            [assembler, "--64", "-o", str(target), str(source)],
            capture_output=True,
            text=True,
            check=False,
        )
        if result.returncode != 0:
            sys.exit(f"--dwarf-dump: as failed:\n{result.stderr}")
        dump = dump_object(target.read_bytes())
    return output[:start] + dump


# Names that stand for an open descriptor rather than a file: following
# them leads to whatever the descriptor has open, which must be written
# through the descriptor, not replaced by name.
_DESCRIPTOR_PATH = re.compile(
    r"/dev/(?:std(?P<std>in|out|err)|fd/(?P<fd>\d+))"
    r"|/proc/(?P<process>self|thread-self|\d+)(?:/task/\d+)?/fd/(?P<number>\d+)"
)
_STANDARD_DESCRIPTORS = {"in": 0, "out": 1, "err": 2}

# As many links as the kernel follows in one lookup.
_MAX_LINKS = 40


def _through_descriptor(path: str) -> int | str | None:
    """The descriptor `path` names, directly or through symbolic links:
    its number if it is one of this process's, which is written through so
    that what others write to it stays in order (a group of commands
    redirected to one file); the path for another process's; None if
    `path` names no descriptor. Decided link by link before realpath()
    would follow one into the file behind the descriptor. Directories along
    the way are resolved first: none of them stands for a descriptor."""
    current = os.path.abspath(path)
    for _ in range(_MAX_LINKS):
        directory, name = os.path.split(current)
        current = os.path.join(os.path.realpath(directory), name)
        match = _DESCRIPTOR_PATH.fullmatch(current)
        if match is not None:
            if match["std"] is not None:
                return _STANDARD_DESCRIPTORS[match["std"]]
            if match["fd"] is not None:
                return int(match["fd"])
            if match["process"] not in ("self", "thread-self", str(os.getpid())):
                return path
            return int(match["number"])
        if not os.path.islink(current):
            return None
        current = os.path.join(os.path.dirname(current), os.readlink(current))
        current = os.path.normpath(current)
    return None


@contextmanager
def _replacement(path: str) -> Iterator[int | str]:
    """Where to write what replaces the file at `path`: a descriptor of a
    temporary file in the target's directory, renamed over the target once
    the block completes and removed if it raises, `SystemExit` too; or
    `path` itself if the target is no regular file (/dev/null, a pipe) or
    is reached through a descriptor (/dev/stdout, /dev/fd/1, also through a
    link to one): that writes to what the descriptor has open, even a
    regular file behind a redirect, and through a duplicate of the
    descriptor where it is this process's, at its offset. The temporary file
    gets the mode a plain open() would give, and a symbolic link keeps
    pointing at the new file."""
    descriptor = _through_descriptor(path)
    if isinstance(descriptor, int):
        # A duplicate, which closing the stream leaves the original open.
        yield os.dup(descriptor)
        return
    if descriptor is not None:
        yield descriptor
        return
    target = os.path.realpath(path)
    try:
        status: os.stat_result | None = os.stat(target)
    except FileNotFoundError:
        status = None
    if status is not None and not stat.S_ISREG(status.st_mode):
        yield path
        return
    directory, name = os.path.split(target)
    descriptor, temporary = tempfile.mkstemp(
        dir=directory, prefix=f".{name}.", suffix=".tmp"
    )
    try:
        if status is not None:
            os.fchmod(descriptor, stat.S_IMODE(status.st_mode))
        else:
            umask = os.umask(0)
            os.umask(umask)
            os.fchmod(descriptor, 0o666 & ~umask)
        yield descriptor
        os.replace(temporary, target)
    except BaseException:
        Path(temporary).unlink(missing_ok=True)
        raise


@contextmanager
def replaced_file(path: str) -> Iterator[TextIO]:
    """A text stream that replaces the file at `path` only once the block
    completes (`_replacement()`), in UTF-8 with surrogate escapes for the
    bytes LLVM names carry."""
    with (
        _replacement(path) as file,
        open(
            file, "w", encoding="utf-8", errors="surrogateescape", newline="\n"
        ) as stream,
    ):
        yield stream


@contextmanager
def replaced_binary_file(path: str) -> Iterator[BinaryIO]:
    """A binary stream that replaces the file at `path` only once the block
    completes (`_replacement()`)."""
    with _replacement(path) as file, open(file, "wb") as stream:
        yield stream


def _write_output(
    ctx: CGContext, args: argparse.Namespace, path: Path, text: str, asm_lines: str
) -> None:
    """Pass on the output collected in `ctx.asm_out`: with `asm_lines`
    "body" as the view asm_body() gives, compared with the test's output
    blocks or written into them with --check or --update, else to --output.
    Output written straight to --output is already there."""
    if args.stack_usage_file is not None:
        assert ctx.stack_usage is not None
        try:
            with replaced_binary_file(args.stack_usage_file) as stream:
                stream.write(b"".join(ctx.stack_usage))
        except OSError as error:
            sys.exit(f"error: cannot write stack usage file: {error}")
    if not isinstance(ctx.asm_out, StringIO):
        return
    output, marks = ctx.asm_out.getvalue(), ctx.output_marks
    if args.dwarf_dump:
        output = _with_dwarf_dump(output, marks)
    if asm_lines == "body":
        output, marks = asm_body(output, marks)
    if args.check or args.update:
        _check_output_blocks(path, text, output, args, marks)
    elif args.output == "-":
        sys.stdout.write(output)
    else:
        with replaced_file(args.output) as stream:
            stream.write(output)


def _rewrite_limit_argument(text: str) -> tuple[str, int]:
    name, separator, count = text.partition("=")
    if not name or not separator or not count.isdecimal():
        raise argparse.ArgumentTypeError(f"expected RULE=N, got {text!r}")
    return name, int(count)


@contextmanager
def _watched_rewrites(args: argparse.Namespace) -> Iterator[None]:
    """Watch the rewrite runners as the options ask, and report after a
    compilation that came to its end."""
    if not (args.check_rewrites or args.rewrite_statistics or args.rewrite_limit):
        yield
        return
    debug = RewriteDebug(check=args.check_rewrites, limits=dict(args.rewrite_limit))
    with rewrite_debugging(debug):
        yield
    if args.rewrite_statistics:
        print_rewrite_statistics(debug, sys.stderr)
    print_rewrite_limits(debug, sys.stderr)


# Analyses recurse along the values of a program: a description of a sum in
# `llvm_analysis/recurrence.py` takes four frames per merge it goes through, and
# generated serializers have hundreds of merges in a row. Calls between Python
# functions take no C stack since Python 3.12, so the limit is only there to
# stop a recursion without end.
RECURSION_LIMIT = 100_000


def main(argv: list[str] | None = None) -> None:
    """Run the driver on `argv`, or on the command line without one.

    Failures raise `SystemExit`, as from the command line.
    """
    sys.setrecursionlimit(max(sys.getrecursionlimit(), RECURSION_LIMIT))
    if argv is None:
        argv = sys.argv[1:]
    parser = argparse.ArgumentParser()
    parser.add_argument("llvm_ir", nargs="?")
    parser.add_argument("--list-passes", action="store_true")
    parser.add_argument(
        "--check",
        action="store_true",
        help="compare MIR test output with the output block after each function",
    )
    parser.add_argument(
        "--update",
        action="store_true",
        help="rewrite the MIR test's output blocks in place",
    )
    parser.add_argument(
        "--preamble",
        action="store_true",
        help="with --check/--update, also track the output before the first "
        "function where the test has no preamble block yet",
    )
    parser.add_argument(
        "--postamble",
        action="store_true",
        help="with --check/--update, also track the output after the last "
        "function where the test has no postamble block yet",
    )
    parser.add_argument(
        "--capture",
        action="store_true",
        help="write the RUN header that resumes the captured .mi output",
    )
    parser.add_argument(
        "--capture-to-end",
        action="store_true",
        help="with --capture, resume with the rest of the pipeline, emission "
        "included, rather than the next pass",
    )
    parser.add_argument(
        "--run-pass",
        metavar="NAME[,NAME]",
        help="run exactly these passes; NAME@N selects occurrence N (one-based)",
    )
    parser.add_argument(
        "--asm",
        choices=("body", "full"),
        help="which assembly lines to write: full (the default for LLVM "
        "input), or body (for MIR input), leaving out .text, .globl, "
        ".p2align, .type, .size and .Lfunc_end lines",
    )
    parser.add_argument(
        "--strip-debug-info",
        action="store_true",
        help="remove the LLVM input's debug information before compiling: the "
        "code must come out the same (doc/debug_info.md)",
    )
    parser.add_argument(
        "--dwarf-dump",
        action="store_true",
        help="assemble the output with `as` and write the module's DWARF as "
        "a normalized DIE tree, with the verifier's errors, in place of the "
        "module's assembly (doc/debug_info.md)",
    )
    parser.add_argument(
        "--split-dwarf-file",
        metavar="NAME",
        help="write split DWARF: a skeleton unit naming NAME (DW_AT_dwo_name) "
        "and the rest in .dwo sections of the same assembly, which the "
        "assembler moves to the .dwo file (doc/debug_info.md)",
    )
    parser.add_argument(
        "--split-dwarf-output",
        metavar="PATH",
        help="where the assembler is to write the .dwo file; accepted for "
        "LLVM's interface, never recorded, and nothing is written there",
    )
    parser.add_argument(
        "--capture-data",
        choices=("referenced", "all"),
        default="referenced",
        help="which globals the data block of a capture holds",
    )
    parser.add_argument(
        "--reparse-after",
        metavar="NAME[,NAME]|all",
        help="print and parse back the MIR after these passes, then go on",
    )
    parser.add_argument(
        "--print-analysis",
        metavar="NAME[,NAME]",
        help="print what these analyses say about the printed MIR, as comments",
    )
    starts = parser.add_mutually_exclusive_group()
    starts.add_argument("--start-before")
    starts.add_argument("--start-after")
    parser.add_argument("-v", "--verbose", default=False, action="store_true")
    parser.add_argument("-d", "--debug", metavar="MODULE", default=[], action="append")
    parser.add_argument("-o", "--output", default="-")
    parser.add_argument(
        "--function",
        metavar="NAME",
        action="append",
        help="compile only this LLVM function name (without @); repeat to select more",
    )
    parser.add_argument(
        "--object-format",
        choices=("auto", *(format.value for format in ObjectFormat)),
        default="auto",
        help="assembly/object format (default: infer Mach-O from the target triple)",
    )
    parser.add_argument(
        "--verify-each",
        default=verify_each_default(),
        action="store_true",
        help="fully verify MIR and cached analyses after every pass "
        "(default with LLPARSE_VERIFY_EACH=1)",
    )
    parser.add_argument(
        "--check-regalloc",
        default=False,
        action="store_true",
        help="check that register allocation preserves value flow (slow)",
    )
    parser.add_argument(
        "--check-rewrites",
        default=False,
        action="store_true",
        help="check after every rewrite rule call that a declining rule left "
        "the function alone and an accepting one changed it (slow: a walk of "
        "the function per call; isel/rewrite_debug.py)",
    )
    parser.add_argument(
        "--rewrite-statistics",
        default=False,
        action="store_true",
        help="report the applications and calls of each rewrite rule to stderr",
    )
    parser.add_argument(
        "--rewrite-limit",
        action="append",
        type=_rewrite_limit_argument,
        default=[],
        metavar="RULE=N",
        help="let the rewrite rule RULE (an R_* constant, or a callback's "
        "name) apply N times and skip it from then on, 0 switching it off; "
        "reports its last application to stderr; repeat for more rules",
    )
    parser.add_argument(
        "--stop-after",
        metavar="PASS_OR_INDEX",
        help="end after this pass and write verified MIR",
    )
    parser.add_argument(
        "--stop-before",
        metavar="PASS_OR_INDEX",
        help="end before this pass and write its input IR",
    )
    for option, when in (("--print-before", "before"), ("--print-after", "after")):
        parser.add_argument(
            option,
            metavar="PASS_OR_INDEX",
            action="append",
            default=[],
            help=f"print IR to stderr {when} this pass (repeatable)",
        )
    x86_options.add_options(parser)
    parser.add_argument(
        "--llvm-intrinsic-attributes",
        action=argparse.BooleanOptionalAction,
        default=False,
        help="replace the function attributes of intrinsic declarations "
        "with those LLVM gives them, as LLVM's reader does; by default only "
        "an intrinsic declared without attributes takes them",
    )
    x86_options.add_more_options(parser)
    add_section_arguments(parser)
    add_codegen_arguments(parser)
    args = parser.parse_args(argv)
    if args.list_passes:
        print("\n".join(stage_specifiers(driver_for_triple(b"").pipeline())))
        return
    if args.llvm_ir is None:
        parser.error("an input file is required")
    text = Path(args.llvm_ir).read_text(encoding="utf-8", errors="surrogateescape")
    try:
        header = _header_options(text)
    except ValueError as error:
        parser.error(str(error))
    if args.run_pass is not None or args.start_before or args.start_after:
        header = [
            option
            for option in header
            if option.split("=", 1)[0]
            not in ("--run-pass", "--start-before", "--start-after")
        ]
    if header:
        args = parser.parse_args([*header, *argv])
    if error := codegen_argument_error(args):
        parser.exit(1, f"{parser.prog}: error: {error}\n")
    if args.stop_before == "*" or args.stop_after == "*":
        parser.error("'*' is only supported by the print options")
    if (args.preamble or args.postamble) and not (args.check or args.update):
        parser.error("--preamble/--postamble require --check or --update")
    if (args.check or args.update) and args.output != "-":
        parser.error("--check/--update cannot be combined with --output")
    if args.capture and args.stop_before is None and args.stop_after is None:
        parser.error("--capture requires --stop-before or --stop-after")

    for d in args.debug:
        try:
            module = importlib.import_module(d)
        except Exception:
            stderr.write(f"Warning: Could not import module {d}\n")
            continue
        if hasattr(module, "DEBUG"):
            module.DEBUG = True  # ty: ignore[unresolved-attribute]
        else:
            stderr.write(f"Warning: Module {d} has no DEBUG variable\n")

    llvm_ir = args.llvm_ir
    if Path(llvm_ir).suffix == ".mir":
        parser.error(
            f"{llvm_ir}: .mir is reserved for LLVM MIR; rename llparse MIR "
            "text files to .mi"
        )
    mir_module: MIModule | None = None
    first_line = next(
        (
            line.strip()
            for line in text.splitlines()
            if line.strip() and not line.lstrip().startswith("//")
        ),
        "",
    )
    if (
        Path(llvm_ir).suffix == ".mi"
        or first_line.startswith("func ")
        or (
            Path(llvm_ir).suffix != ".ll"
            and any(line.lstrip().startswith("func @") for line in text.splitlines())
        )
    ):
        try:
            mir_module = read_mir(StringIO(text))
        except ParseError as error:
            sys.stderr.write(f"{llvm_ir}: {error}\n")
            sys.exit(1)
        # The module output of emission comes from the module's data.
        llvm_module = (
            mir_module.data
            if mir_module.data is not None
            else Module("mir", target_triple=mir_module.target.triple.encode())
        )
    else:
        errors: list[str] = []
        llvm_module = parse(
            StringIO(text),
            resolve_target=resolve_target,
            llvm_intrinsic_attributes=args.llvm_intrinsic_attributes,
            errors=errors,
        )
        if llvm_module is None:
            # Name the cause last too, where a caller that keeps only the
            # last line (scripts/bench.py) finds it.
            if len(errors) > 1:
                sys.stderr.write(f"{len(errors)} errors, the first: {errors[0]}\n")
            sys.exit(1)
        if args.strip_debug_info:
            strip_debug_info(llvm_module)
    triple = (
        mir_module.target.triple.encode()
        if mir_module is not None
        else llvm_module.target_triple
    )
    try:
        driver = driver_for_triple(triple)
    except UnsupportedTargetError as error:
        sys.stderr.write(f"{llvm_ir}: {error}\n")
        sys.exit(1)
    if driver.name != "x86" and (
        option := _x86_only_option(parser, args, [*header, *argv])
    ):
        parser.error(
            f"{option} is an option of x86, not of target triple "
            f"'{triple.decode(errors='backslashreplace')}'"
        )
    _resolve_pipeline_options(parser, args, driver)
    if args.run_pass is not None and (args.start_before or args.start_after):
        parser.error("--run-pass cannot be combined with --start-before/--start-after")
    if mir_module is None and (args.start_before or args.start_after):
        parser.error("--start-before/--start-after require MIR input")

    selected_functions = set(args.function) if args.function is not None else None
    if selected_functions is not None:
        definitions = (
            {f.name for f in mir_module.functions}
            if mir_module is not None
            else {f.name for f in llvm_module.functions if f.basic_blocks}
        )
        missing = selected_functions - definitions
        if missing:
            parser.error(
                "function definitions not found: " + ", ".join(sorted(missing))
            )

    if (args.check or args.update) and mir_module is None:
        parser.error("--check/--update require MIR input")
    asm_lines = args.asm or ("body" if mir_module is not None else "full")
    # Inline asm and names carry arbitrary LLVM bytes through the text emitter
    # as UTF-8 with surrogate escapes. Restore those bytes at the output.
    if isinstance(sys.stdout, TextIOWrapper):
        sys.stdout.reconfigure(encoding="utf-8", errors="surrogateescape", newline="\n")
    # Output blocks are compared, and the lines that frame each function's
    # assembly left out, once all of it is there.
    if args.check or args.update or asm_lines == "body" or args.dwarf_dump:
        asm_out = StringIO()
    elif args.output == "-":
        asm_out = sys.stdout
    else:
        asm_out = None

    print_after = ["*"] if args.verbose else args.print_after
    # Streamed function by function, and in place only once all is written.
    with (
        replaced_file(args.output) if asm_out is None else asm_out as asm_out,
        _watched_rewrites(args),
    ):
        object_format = (
            recommended_object_format(llvm_module.target_triple)
            if args.object_format == "auto"
            else ObjectFormat(args.object_format)
        )
        if driver.name == "aarch64" and object_format is not recommended_object_format(
            triple
        ):
            parser.error(
                f"--object-format={args.object_format} conflicts with "
                f"'{triple.decode(errors='backslashreplace')}'"
            )
        section_options = SectionOptions(
            functions=args.function_sections,
            data=args.data_sections,
            unique_names=args.unique_section_names == "true",
            nozero_bss=args.nozero_initialized_in_bss,
            separate_named=args.separate_named_sections,
        )
        if section_options.enabled and object_format is not ObjectFormat.ELF:
            parser.error("section layout options require an ELF target")
        if object_format is not ObjectFormat.ELF and any(
            (args.addrsig, args.stack_size_section, args.use_ctors)
        ):
            parser.exit(
                1,
                f"{parser.prog}: error: specified codegen flags require ELF\n",
            )
        if (
            driver.name == "aarch64"
            and object_format is ObjectFormat.MACHO
            and args.split_dwarf_file is not None
        ):
            parser.exit(1, f"{parser.prog}: error: --split-dwarf-file requires ELF\n")
        llvm_module.name_unnamed_globals()
        addrsig = None
        if args.addrsig:
            if mir_module is None:
                addrsig = address_significant_symbols(llvm_module)
            else:
                addrsig = mir_module.addrsig
                if addrsig is None:
                    addrsig = address_significant_symbols(
                        llvm_module, mir_symbol_uses(mir_module)
                    )
                    mir_module.addrsig = addrsig
        symbol_names = driver.symbol_names(llvm_module.globals, object_format)
        cg_context = CGContext(
            asm_out,
            symbol_names,
            object_format,
            elf_sections=(
                ELFSections(
                    section_options,
                    retained_names(llvm_module),
                )
                if section_options.enabled
                else None
            ),
            addrsig=addrsig,
            capture_codegen_flags=tuple(codegen_arguments(args)),
            stack_sizes=StackSizeSections() if args.stack_size_section else None,
            stack_usage=[] if args.stack_usage_file is not None else None,
            input_name=llvm_ir,
            use_ctors=args.use_ctors,
            capture=args.capture,
            run_passes=args.run_pass,
            reparse_after=args.reparse_after,
            capture_all_data=args.capture_data == "all",
            capture_to_end=args.capture_to_end,
            print_analyses=args.print_analysis or (),
            start_before=args.start_before,
            start_after=args.start_after,
            pass_context=PassRunContext(
                print_out=sys.stderr,
                stop_after=args.stop_after
                if isinstance(args.stop_after, str)
                else None,
                stop_before=args.stop_before
                if isinstance(args.stop_before, str)
                else None,
                stop_after_index=args.stop_after
                if isinstance(args.stop_after, int)
                else None,
                stop_before_index=args.stop_before
                if isinstance(args.stop_before, int)
                else None,
                print_before=[
                    name for name in args.print_before if isinstance(name, str)
                ],
                print_after=[name for name in print_after if isinstance(name, str)],
                print_before_index=[
                    index for index in args.print_before if isinstance(index, int)
                ],
                print_after_index=[
                    index for index in print_after if isinstance(index, int)
                ],
            ),
            verify_each=args.verify_each,
            target=driver,
            options=driver.options(args, section_options),
        )
        if units := emitted_units(llvm_module):
            if driver.debug_target is None:
                raise RefusedInputError(
                    f"{llvm_ir}: the {driver.name} backend cannot write debug "
                    "information yet"
                )
            debug_target = driver.debug_target(
                partial(_debug_symbol, symbol_names), object_format
            )
            if debug_target is not None:
                try:
                    cg_context.debug = ModuleDebug(
                        llvm_module,
                        debug_target,
                        units,
                        split_dwarf_file=(
                            os.fsencode(args.split_dwarf_file)
                            if args.split_dwarf_file is not None
                            else None
                        ),
                    )
                except UnsupportedDebugInfoError as error:
                    parser.error(str(error))
        if mir_module is not None:
            # Reparse moves each processed function to its own module.
            # The footer still needs the original set of definitions.
            defined = {f.name for f in mir_module.functions}
            for number, function in enumerate(list(mir_module.functions)):
                if selected_functions is None or function.name in selected_functions:
                    cg_mir(cg_context, function, number)
            if cg_context.emitted or (
                not defined
                and (llvm_module.module_asm or args.addrsig)
                and args.stop_before is None
                and args.stop_after is None
                and emits(selected_stages(cg_context, mir=True))
            ):
                cg_context.target.emit_module(
                    cg_context,
                    llvm_module,
                    defined,
                    None,
                )
            _write_output(cg_context, args, Path(llvm_ir), text, asm_lines)
            return
        module_globals = list(llvm_module.globals)
        # Before code generation drops the bodies.
        defined = {f.name for f in llvm_module.functions if f.basic_blocks}
        cg_context.data_definitions = [
            f
            for f in llvm_module.functions
            if f.basic_blocks
            and (selected_functions is None or f.name in selected_functions)
        ]
        function_number = 0
        for llvm_function in llvm_module.functions:
            if not llvm_function.basic_blocks:
                continue
            if selected_functions is None or llvm_function.name in selected_functions:
                cg_function(cg_context, llvm_function, function_number, footer=False)
            function_number += 1
        if cg_context.emitted or (
            args.stop_after is None
            and args.stop_before is None
            and args.run_pass is None
        ):
            cg_context.target.emit_module(
                cg_context,
                llvm_module,
                defined,
                module_globals,
            )
        _write_output(cg_context, args, Path(llvm_ir), text, asm_lines)


if __name__ == "__main__":
    try:
        main()
    except (InvalidKeywordError, RefusedInputError) as error:
        sys.exit(f"error: {error}")
