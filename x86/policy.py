"""Per-function x86 choices shared by passes, kept separate from MIR.

Build a policy from LLVM attributes and pass the same immutable object to
allocation, late combining, frame layout and prologue/epilogue lowering.
Computed facts such as whether a function calls out or its frame size belong
to the IR and analyses.
"""

from __future__ import annotations

from dataclasses import dataclass
from enum import Enum

from llvm_ir.function import Function
from mir.mifunction import DYNAMIC_STACK, MIFunction
from mir.mioperation import MI_CLOBBERS
from x86.gen.features import CPUS, FEATURE_NAMES, IMPLIES, X86Feature


class FramePointerKind(Enum):
    """The `"frame-pointer"` attribute, as LLVM's TargetOptions reads it."""

    NONE = "none"
    # No frame record, but RBP stays the caller's.
    RESERVED = "reserved"
    # A frame record in functions that call out; RBP reserved everywhere.
    NON_LEAF = "non-leaf"
    # A frame record in functions that call out; RBP reserved only there.
    NON_LEAF_NO_RESERVE = "non-leaf-no-reserve"
    ALL = "all"


NO_FEATURES = X86Feature(0)
# This backend emits 64-bit code. The table's generic CPU describes tuning,
# while the architectural default ISA is x86-64, including SSE and SSE2.
BASELINE_FEATURES = CPUS["x86-64"][0]


@dataclass(slots=True, frozen=True)
class X86Policy:
    frame_pointer: FramePointerKind = FramePointerKind.NONE
    # Late combining may form INC/DEC; not on CPUs where they are slower than
    # ADD/SUB (TuningSlowIncDec), unless the function is optimized for size.
    use_inc_dec: bool = True
    # The `target-cpu` the function is compiled for and the `tune-cpu` it is
    # tuned for, and the subtarget features that result, as LLVM computes them
    # (subtarget_features()): ISA features and tuning flags in one set.
    target_cpu: str = "generic"
    tune_cpu: str = "generic"
    features: X86Feature = BASELINE_FEATURES
    # Bytes to align the function to, and its hot loop blocks (block layout
    # decides which ones); 1 aligns nothing.
    function_alignment: int = 16
    loop_alignment: int = 16


class UnsupportedAttributeError(Exception):
    """A function attribute that asks for code we do not generate."""


# Function attributes the policy acts on.
_HANDLED = frozenset(
    ("frame-pointer", "target-cpu", "tune-cpu", "target-features", "optsize", "minsize")
)
# Function attributes that are facts about the function or permissions to
# optimize more: code that ignores them is still correct.
_NO_EFFECT = frozenset(
    (
        # Facts the optimizer established or the frontend promises.
        "nounwind",
        "memory",
        "mustprogress",
        "nofree",
        "nosync",
        "willreturn",
        "norecurse",
        "noreturn",
        "nocallback",
        "nomerge",
        "speculatable",
        "cold",
        "hot",
        "noinline",
        "alwaysinline",
        "inlinehint",
        "optnone",
        "local_unnamed_addr",
        # Permissions about floating point.
        "no-trapping-math",
        "no-infs-fp-math",
        "no-nans-fp-math",
        "no-signed-zeros-fp-math",
        "approx-func-fp-math",
        "unsafe-fp-math",
        "less-precise-fpmad",
        # A width hint; internal vectors use SSE2, vector ABI types are rejected.
        "min-legal-vector-width",
        # Only takes effect together with a stack protector, which is rejected.
        "stack-protector-buffer-size",
    )
)
# Accepted although we do not honor them, because every function clang
# compiles for Linux carries them. Each is a gap to close.
_KNOWN_GAPS = frozenset(
    (
        # No unwind tables are emitted: an exception cannot unwind through
        # our frames, and debuggers cannot walk them.
        "uwtable",
    )
)


def check_attributes(function: Function) -> None:
    """Refuse a function whose attributes ask for what we do not do.

    Attributes of the definition only; parameter and return attributes, and
    those of called declarations, are not checked yet.
    """
    for attribute in (
        *(a for group in function.attribute_groups for a in group.attributes),
        *function.attributes,
    ):
        name = attribute.name
        if name not in _HANDLED and name not in _NO_EFFECT and name not in _KNOWN_GAPS:
            spelling = f'"{name}"' if attribute.is_string else name
            raise UnsupportedAttributeError(
                f"@{function.name}: unsupported function attribute {spelling}"
            )


# Alignment by tuning CPU, as (function, loop) bytes. LLVM's x86 backend uses
# 16 and 16 for every CPU (X86TargetLowering sets them unconditionally, and
# X86.td has no alignment tuning); GCC keeps per-CPU values. An entry here
# overrides the default for one CPU.
_ALIGNMENT_BY_CPU: dict[str, tuple[int, int]] = {}
_DEFAULT_ALIGNMENT = (16, 16)


DEFAULT_POLICY = X86Policy()


def _cpu(name: str) -> tuple[X86Feature, X86Feature]:
    entry = CPUS.get(name)
    if entry is None:
        raise UnsupportedAttributeError(
            f"unknown CPU '{name}'; x86/gen/features.py may be older than the IR"
        )
    return entry


def subtarget_features(
    target_cpu: str, tune_cpu: str, feature_string: str
) -> X86Feature:
    """The features a function compiles with, as LLVM's MCSubtargetInfo sets
    them: the target CPU's features and the tuning CPU's tuning flags, then
    each `+name` or `-name` of `"target-features"` in order. Enabling a
    feature enables what it implies; disabling one disables what implies it.
    """
    features = _cpu(target_cpu)[0] | _cpu(tune_cpu)[1]
    if target_cpu == "generic":
        features |= BASELINE_FEATURES
    for flag in filter(None, feature_string.split(",")):
        sign, name = flag[0], flag[1:]
        member = FEATURE_NAMES.get(name)
        if sign == "-" and member is None:
            # Newer than our tables, and turned off: nothing we know implies
            # it, and turning it off enables nothing. Clang lists every
            # feature it knows this way.
            continue
        if sign not in "+-" or member is None:
            raise UnsupportedAttributeError(
                f"unknown target feature '{flag}'; x86/gen/features.py may be older "
                "than the IR"
            )
        if sign == "+":
            features |= member | IMPLIES.get(member, NO_FEATURES)
        else:
            features &= ~member
            for other, implied in IMPLIES.items():
                if member in implied:
                    features &= ~other
    return features


def x86_policy(function: Function) -> X86Policy:
    """Resolve group attributes followed by attributes directly on the function.

    Alignment follows LLVM: the tuning CPU's preference, and none at all in a
    function optimized for size (MachineFunction::getPreferredAlignment(),
    MachineBlockPlacement::alignBlocks()). Raises UnsupportedAttributeError for an
    attribute that asks for code we do not generate (check_attributes()).
    """
    check_attributes(function)
    frame_pointer = FramePointerKind.NONE
    target_cpu = "generic"
    tune_cpu: str | None = None
    feature_string = ""
    optimize_for_size = False
    for attribute in (
        *(a for group in function.attribute_groups for a in group.attributes),
        *function.attributes,
    ):
        if attribute.name == "frame-pointer":
            try:
                frame_pointer = FramePointerKind(attribute.argument)
            except ValueError:
                raise UnsupportedAttributeError(
                    f'@{function.name}: unsupported "frame-pointer"='
                    f'"{attribute.argument}"'
                ) from None
        elif attribute.name == "target-cpu" and isinstance(attribute.argument, str):
            target_cpu = attribute.argument
        elif attribute.name == "tune-cpu" and isinstance(attribute.argument, str):
            tune_cpu = attribute.argument
        elif attribute.name == "target-features" and isinstance(
            attribute.argument, str
        ):
            feature_string = attribute.argument
        elif attribute.name in ("optsize", "minsize"):
            optimize_for_size = True
    # As X86TargetMachine: "x86-64", the default of many front ends, asks for
    # generic tuning unless a tune-cpu says otherwise.
    if tune_cpu is None:
        tune_cpu = "generic" if target_cpu == "x86-64" else target_cpu
    features = subtarget_features(target_cpu, tune_cpu, feature_string)
    function_alignment, loop_alignment = _ALIGNMENT_BY_CPU.get(
        tune_cpu, _DEFAULT_ALIGNMENT
    )
    if optimize_for_size:
        function_alignment = loop_alignment = 1
    return X86Policy(
        frame_pointer=frame_pointer,
        # As X86ISelDAGToDAG and X86FixupLEAs: size wins over speed here.
        use_inc_dec=optimize_for_size or X86Feature.TuningSlowIncDec not in features,
        target_cpu=target_cpu,
        tune_cpu=tune_cpu,
        features=features,
        function_alignment=function_alignment,
        loop_alignment=loop_alignment,
    )


def has_calls(function: MIFunction) -> bool:
    """Ordinary selected calls; tail jumps do not require a caller's frame."""
    return any(
        operation.has_trait(MI_CLOBBERS)
        for block in function.blocks
        for operation in block.operations
    )


def has_frame_pointer(function: MIFunction, policy: X86Policy) -> bool:
    """Whether the current fixed-size frame needs a frame record
    (TargetOptions::DisableFramePointerElim())."""
    if function.has_property(DYNAMIC_STACK):
        # The stack pointer moves in the body; only RBP stays put.
        return True
    kind = policy.frame_pointer
    return kind is FramePointerKind.ALL or (
        kind in (FramePointerKind.NON_LEAF, FramePointerKind.NON_LEAF_NO_RESERVE)
        and has_calls(function)
    )


def reserve_frame_pointer(function: MIFunction, policy: X86Policy) -> bool:
    """Whether RBP must keep the caller's value (or the frame record) and so
    stays out of allocation (TargetOptions::FramePointerIsReserved()). NON_LEAF
    reserves it even where no record is needed; NON_LEAF_NO_RESERVE only where
    one is."""
    if function.has_property(DYNAMIC_STACK):
        return True
    kind = policy.frame_pointer
    if kind is FramePointerKind.NON_LEAF_NO_RESERVE:
        return has_calls(function)
    return kind is not FramePointerKind.NONE
