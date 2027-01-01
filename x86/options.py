"""The command-line options of the x86 pipeline, declared without loading it.

The driver declares these for every input, so that `--help` lists them and
the command line parses before the target is known; this module imports
nothing of the backend. Choices that the backend keeps in tables and enums
are spelled here as plain values, which test/unit/test_x86_options.py checks
against the real ones. An option of these given for another target is
refused once the input names it.

It also holds the LLVM command-line options that the pass driver and the
external backend (llpc_backend.py) share, in LLVM's spelling.
"""

from __future__ import annotations

import argparse

# regalloc.context.REGALLOC_EXPERIMENTS, sorted.
REGALLOC_EXPERIMENTS = (
    "call-exchange",
    "defer-guarded-recipes",
    "dispatch-counts-any-read",
    "dispatch-keeps-rare-reads",
    "dispatch-keeps-recipes",
    "dispatch-nearest-reader",
    "entry-admits-unread",
    "entry-takes-clobbered",
    "entry-unread-to-memory",
    "homes-side-exits",
    "join-constants-light",
    "join-drops-slot",
    "join-hint-any-edge",
    "join-skips-memory",
    "join-slot-whole-chain",
    "join-takes-arrivals",
    "keep-addresses",
    "unread-out-first",
)
# The keys of isel.memory_disambiguate.DISAMBIGUATION_CHOICES.
DISAMBIGUATION_CHOICES = (
    "all",
    "no-calls",
    "no-metadata",
    "same-base",
    "objects",
    "metadata",
    "none",
)
# The values of scheduler.block_layout.LayoutTies.
LAYOUT_TIES = (
    "not-taken",
    "taken",
    "taken-diamonds",
    "ladders",
)
# x86.passes.PLACE_FOLDS.
PLACE_FOLDS = ("vector", "scalar-local", "scalar-loop", "compare", "broadcast")


def add_options(parser: argparse.ArgumentParser) -> None:
    """The first part, up to the LLVM reader's options."""
    parser.add_argument(
        "--x86-isel-am-protect",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="protect pointer values from address-mode folding (default: on)",
    )
    parser.add_argument(
        "--x86-isel-am-latency-folds",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="fold shared pointer sums into latency-critical loads of their "
        "block in loops (default: on, off when optimizing for size)",
    )
    parser.add_argument(
        "--loop-latency-order",
        action=argparse.BooleanOptionalAction,
        default=None,
        help="order the bodies of innermost one-block loops by earliest start "
        "after register allocation (default: on when tuning for Zen 5)",
    )
    parser.add_argument(
        "--x86-stack-argument-homes",
        action=argparse.BooleanOptionalAction,
        default=False,
        help="load stack arguments where they are needed, so that allocation "
        "recreates them from their incoming slots (default: off)",
    )
    parser.add_argument(
        "--scheduler",
        choices=("current", "pressure"),
        default="pressure",
        help="block scheduler (default: pressure, which reorders the current "
        "scheduler's result by register pressure; current stops there)",
    )
    parser.add_argument(
        "--carry-loop-invariants",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="keep the invariants a loop has room for in registers of their "
        "own through it (regalloc/loop_invariants.py; default: on)",
    )
    parser.add_argument(
        "--regalloc-experiment",
        action="append",
        choices=REGALLOC_EXPERIMENTS,
        default=[],
        metavar="NAME",
        help="enable a default-off allocator alternative; "
        'repeatable (doc/regalloc.md, "Experiments"): '
        + ", ".join(REGALLOC_EXPERIMENTS),
    )
    parser.add_argument(
        "--stack-coloring",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="share frame space between noninterfering private slots (default: on)",
    )
    parser.add_argument(
        "--register-pressure",
        action="store_true",
        help="report block/function register pressure before allocation to "
        "stderr, and what the pressure scheduler did",
    )
    parser.add_argument(
        "--disambiguation",
        choices=DISAMBIGUATION_CHOICES,
        default="all",
        help="the proofs memory queries may use to tell a store from a load's "
        "bytes: all, same-base distances only, distinct objects only, or none "
        "(doc/memory_disambiguation.md)",
    )
    parser.add_argument(
        "--serial-state",
        dest="parallel_loads",
        action="store_false",
        help="keep ordinary loads on a serial state chain for comparison",
    )
    parser.add_argument(
        "--constant-load-state",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="detach safe loads of local constant globals from memory state",
    )
    parser.add_argument(
        "--pure-call-state",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="detach speculatable memory-free calls from memory state",
    )
    parser.add_argument(
        "--safe-div-state",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="detach integer divisions proved unable to trap",
    )
    parser.add_argument(
        "--fixed-alloca-state",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="omit state dependencies from fixed-size entry allocas",
    )
    parser.add_argument(
        "--transparent-intrinsics",
        dest="no_code_intrinsic_state",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="omit state dependencies from selected no-code intrinsics",
    )


def add_more_options(parser: argparse.ArgumentParser) -> None:
    """The rest, after the LLVM reader's options."""
    parser.add_argument(
        "--parallel-read-calls",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="group eligible read-only and target intrinsic calls with ordinary loads",
    )
    parser.add_argument(
        "--no-select-diamonds",
        dest="select_diamonds",
        action="store_false",
        help="keep selects branchless for comparison",
    )
    parser.add_argument(
        "--fp80-stack-regions",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="retain profitable shared extended values on the x87 stack",
    )
    parser.add_argument(
        "--carried-readers-unreached",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="leave a reader of a loop-carried value that its next value "
        "depends on to the register-need order where putting it first would "
        "leave more values waiting than a register bank holds (default: on)",
    )
    parser.add_argument(
        "--reassociate",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="reassociate scheduled integer sums for the critical path (default: on)",
    )
    parser.add_argument(
        "--reassociate-lengthen",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="also reassociate where a register stays busy longer, if the "
        "block's register pressure still fits (default: on)",
    )
    parser.add_argument(
        "--no-cmov-conversion",
        dest="cmov_conversion",
        action="store_false",
        help="keep every cmov instead of branching in hot loops",
    )
    parser.add_argument(
        "--no-merge-blocks",
        dest="merge_blocks",
        action="store_false",
        help="keep every copy of blocks that emit the same instructions",
    )
    parser.add_argument(
        "--layout-ties",
        choices=list(LAYOUT_TIES),
        default="ladders",
        help="which edge of a branch block layout lets fall through on a "
        "frequency tie: the one not taken except for the next test of an "
        "else-if ladder (ladders, the default), always the one not taken (the "
        "rule before 2026-11-30), the taken one, or that in simple diamonds too",
    )
    parser.add_argument(
        "--line-run-rounds",
        type=int,
        metavar="N",
        help="keep a hot innermost loop within its fetch lines only where it "
        "runs at least N rounds per fall-through into it (default 5)",
    )
    parser.add_argument(
        "--line-run-entry-jump",
        type=int,
        metavar="MIN",
        help="jump over a line run's padding on a fall-through only where "
        "the fetch-line directive may add at least MIN bytes beyond the "
        "block's own alignment, else fall through it; 0 jumps wherever "
        "it pads; -1 (default) drops the fetch-line directive of a row "
        "entered by falling through",
    )
    parser.add_argument(
        "--no-prologue-spill-pushes",
        dest="prologue_spill_pushes",
        action="store_false",
        help="store spills at the top of the frame's setup block instead of "
        "pushing them",
    )
    parser.add_argument(
        "--compact-frame",
        action="store_true",
        help="push spills at the frame setup only where the frame keeps its "
        "size: not those whose slot stack coloring shares",
    )
    parser.add_argument(
        "--relocation-model",
        choices=("pic", "static"),
        default="pic",
        help="use small-model absolute addressing for ELF in static mode",
    )
    parser.add_argument(
        "--enable-tlsdesc",
        dest="tls_descriptors",
        action="store_true",
        help="reach thread-local variables through TLS descriptors where "
        "__tls_get_addr would be called (-mtls-dialect=gnu2)",
    )
    parser.add_argument(
        "--early-tail-duplication",
        type=int,
        metavar="N",
        help="copy blocks that return, of at most N instructions, into their "
        "predecessors before register allocation (0: none)",
    )
    parser.add_argument(
        "--tail-duplication",
        type=int,
        metavar="N",
        help="copy blocks that return, of at most N instructions with the "
        "epilogue, into the predecessors jumping there (0: none)",
    )
    parser.add_argument(
        "--branch-tail-duplication",
        type=int,
        metavar="N",
        help="after layout, copy blocks in loops that end in a "
        "conditional branch, of at most N instructions, into the frequent "
        "predecessors jumping there (0: none)",
    )
    parser.add_argument(
        "--common-tails",
        type=int,
        metavar="N",
        help="share N or more instructions that blocks end in, the "
        "terminator included (0: none, 1 is raised to 2)",
    )
    parser.add_argument(
        "--common-tail-frequency",
        type=float,
        metavar="F",
        help="only blocks that run at most F times per call jump to a shared tail",
    )
    parser.add_argument(
        "--common-short-tails",
        type=int,
        metavar="N",
        help="outside loops, share N or more instructions at any frequency "
        "that blocks end in with a jump, and with a return for blocks a "
        "profile calls rare (0: none, 1 is raised to 2)",
    )
    parser.add_argument(
        "--early-tail-duplication-frame-frequency",
        type=float,
        metavar="F",
        help="in functions with calls, copy blocks that return only into "
        "predecessors running at least F times per call (0: all)",
    )
    parser.add_argument(
        "--regalloc-cost",
        action="store_true",
        help="report estimated instruction costs before/after regalloc to stderr",
    )
    parser.add_argument(
        "--demand-placement",
        action=argparse.BooleanOptionalAction,
        default=False,
        help="enable experimental code splitting with demand placement (default: off)",
    )
    parser.add_argument(
        "--merge-equal-arguments",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="after placement's CSE, replace block arguments that hold what "
        "another value holds on every edge (default: on)",
    )
    parser.add_argument(
        "--no-place-fold",
        dest="disabled_place_folds",
        action="append",
        choices=PLACE_FOLDS,
        default=[],
        help="leave out one of the load folds after placement; repeatable",
    )
    parser.add_argument(
        "--no-flag-reuse",
        action="store_true",
        help="compare against zero with `test` even where the instruction "
        "computing the value set the flags already",
    )
    parser.add_argument(
        "--emit-cost",
        action="store_true",
        help="report costs after block layout, including stack adjustments, to stderr",
    )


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


# Declared with the options of the x86 pipeline for --help's order, but
# common to every target, which reads it or not.
COMMON_OPTIONS = frozenset({"--relocation-model", "--regalloc-experiment"})
# The x86 options among the LLVM-style flags of add_codegen_arguments().
_X86_CODEGEN_OPTIONS = frozenset({"-x86-asm-syntax"})


def _x86_actions() -> list[argparse.Action]:
    parser = argparse.ArgumentParser(add_help=False)
    add_options(parser)
    add_more_options(parser)
    pipeline = [
        action
        for action in parser._actions
        if not COMMON_OPTIONS.intersection(action.option_strings)
    ]
    codegen = argparse.ArgumentParser(add_help=False)
    add_codegen_arguments(codegen)
    return pipeline + [
        action
        for action in codegen._actions
        if _X86_CODEGEN_OPTIONS.intersection(action.option_strings)
    ]


def option_strings() -> frozenset[str]:
    """Every spelling of the options only x86 reads, which other targets
    refuse: those of the x86 pipeline (add_options(), add_more_options())
    but COMMON_OPTIONS, and the x86 ones of add_codegen_arguments()."""
    return frozenset(
        option for action in _x86_actions() for option in action.option_strings
    )


def option_dests() -> dict[str, str]:
    """The destination of each option only x86 reads, with its first
    spelling, to tell an option given in an abbreviation by its value."""
    return {action.dest: action.option_strings[0] for action in _x86_actions()}
