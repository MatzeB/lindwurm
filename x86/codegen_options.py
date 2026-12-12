"""LLVM command-line options shared by the pass driver and external backend."""

from __future__ import annotations

import argparse

_CAPTURE_SWITCHES = (
    "-addrsig",
    "-use-ctors",
    "-nozero-initialized-in-bss",
    "-stack-size-section",
    "-separate-named-sections",
    "-trap-unreachable",
)
_UNSUPPORTED_FLAGS = (
    "-basic-block-address-map",
    "-unique-basic-block-section-names",
    "-partition-static-data-sections",
    "-call-graph-section",
)
_UNSUPPORTED_VALUES = ("-basic-block-sections",)


_HELP = {
    "-trap-unreachable": "end every block that LLVM ends in unreachable with "
    "ud2, also behind a call that does not return; by default only llvm.trap "
    "emits one, and on Mach-O an unreachable without such a call before it",
}


def add_codegen_arguments(parser: argparse.ArgumentParser) -> None:
    for option in (*_CAPTURE_SWITCHES, *_UNSUPPORTED_FLAGS):
        # With one dash or two, as LLVM takes them.
        parser.add_argument(
            option, f"-{option}", action="store_true", help=_HELP.get(option)
        )
    for option in _UNSUPPORTED_VALUES:
        parser.add_argument(option)
    parser.add_argument("-align-loops", type=int)
    parser.add_argument("-stack-usage-file")
    parser.add_argument("-function-splitting", default="none")
    parser.add_argument("-x86-asm-syntax", default="att")


def _destination(option: str) -> str:
    return option[1:].replace("-", "_")


def codegen_argument_error(args: argparse.Namespace) -> str | None:
    for option in (*_UNSUPPORTED_FLAGS, *_UNSUPPORTED_VALUES):
        value = getattr(args, _destination(option))
        if value is not None and value is not False:
            return f"unsupported option {option}" + (
                "" if value is True else f"={value}"
            )
    if args.function_splitting != "none":
        return f"unsupported option -function-splitting={args.function_splitting}"
    if args.x86_asm_syntax not in ("att", "intel"):
        return f"unsupported option -x86-asm-syntax={args.x86_asm_syntax}"
    alignment = args.align_loops
    if alignment is not None and (
        not 0 <= alignment < 1 << 32 or alignment & (alignment - 1)
    ):
        return "-align-loops requires zero or a 32-bit power of two"
    return None


def codegen_arguments(
    args: argparse.Namespace, *, include_output: bool = False
) -> list[str]:
    """Forward section-independent backend flags, omitting process-local paths
    from persistent captures."""
    result = [
        option for option in _CAPTURE_SWITCHES if getattr(args, _destination(option))
    ]
    if args.align_loops:
        result.append(f"-align-loops={args.align_loops}")
    if args.x86_asm_syntax == "intel":
        result.append("-x86-asm-syntax=intel")
    if include_output and args.stack_usage_file is not None:
        result.append(f"-stack-usage-file={args.stack_usage_file}")
    return result


def capture_codegen_argument(option: str) -> bool:
    return (
        option in _CAPTURE_SWITCHES
        or option.startswith("-align-loops=")
        or option == "-x86-asm-syntax=intel"
    )
