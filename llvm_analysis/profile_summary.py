"""What a module's profile summary calls hot and cold, as LLVM's
ProfileSummaryInfo.

`profile_thresholds(module)` reads the `ProfileSummary` module flag (the
context-sensitive one first) into the counts that decide: a count of at
least `hot` is hot, one of at most `cold` is cold. For

    !{!"DetailedSummary", !{!{i32 990000, i64 1190, i32 2908},
                            !{i32 999999, i64 1, i32 2698}}}

`hot` is 1190, the smallest count among those that make up 99% of all
executions, and `cold` is 1, the smallest among those that make up 99.9999%.

In a program with few different counts that can be the count of a hot loop,
333333333 of 4333333340 executions for one that has only loops of 1000000000
and 333333333 rounds. `cold_code` is therefore `cold`, but at most a
millionth of all executions, 4333 here: what is not among the 99.9999% cannot
have run more often. It decides what is compiled for size. The sections follow
`cold`, as LLVM's do.

A sample profile may undercount a function's entries, so there the calls
the function was seen to make count too (`sampled_calls()`).
"""

from __future__ import annotations

from dataclasses import dataclass

from llvm_analysis.branch_probability import (
    COLD_CUTOFF,
    HOT_CUTOFF,
    branch_weights,
    profile_count_at_cutoff,
    profile_summary,
    profile_total_count,
)
from llvm_ir.constants import ConstantInt
from llvm_ir.function import Function
from llvm_ir.instructions import Call, Invoke
from llvm_ir.metadata import MDString, MDTuple, ValueAsMetadata
from llvm_ir.metadata_kinds import MD_PROF
from llvm_ir.module import Module

# The cutoffs of a detailed summary are millionths of all executions.
_ALL = 1_000_000


@dataclass(slots=True, frozen=True)
class ProfileThresholds:
    hot: int | None
    cold: int | None
    # `cold`, but at most the share of all executions that COLD_CUTOFF leaves.
    cold_code: int | None
    # The profile comes from sampling rather than from instrumentation.
    sample: bool


def profile_thresholds(module: Module) -> ProfileThresholds | None:
    """The thresholds of `module`'s profile summary, None without one."""
    flags = next(
        (
            named.operands
            for named in module.named_metadata
            if named.name == "llvm.module.flags"
        ),
        (),
    )
    summary = profile_summary(flags, b"CSProfileSummary") or profile_summary(flags)
    if summary is None:
        return None
    hot = profile_count_at_cutoff(summary, HOT_CUTOFF)
    cold = profile_count_at_cutoff(summary, COLD_CUTOFF)
    # No count is both: ProfileSummaryInfo::computeThresholds().
    if hot is not None and hot == cold:
        if cold > 0:
            cold -= 1
        else:
            hot += 1
    cold_code = cold
    total = profile_total_count(summary)
    if cold is not None and total is not None:
        cold_code = min(cold, total * (_ALL - COLD_CUTOFF) // _ALL)
    sample = any(
        isinstance(node, MDTuple)
        and len(node.operands) == 2
        and isinstance(name := node.operands[0], MDString)
        and name.value == b"ProfileFormat"
        and isinstance(value := node.operands[1], MDString)
        and value.value == b"SampleProfile"
        for node in summary.operands
    )
    return ProfileThresholds(hot, cold, cold_code, sample)


def sampled_calls(function: Function) -> int:
    """Sample PGO may count calls in a function with a low entry count."""
    total = 0
    for block in function:
        for instruction in block:
            if not isinstance(instruction, (Call, Invoke)):
                continue
            if (weights := branch_weights(instruction.metadata)) is not None:
                total += sum(weights)
                continue
            for key, node in instruction.metadata:
                if (
                    key == MD_PROF
                    and isinstance(node, MDTuple)
                    and len(node.operands) > 3
                ):
                    name, _, count = node.operands[:3]
                    if (
                        isinstance(name, MDString)
                        and name.value == b"VP"
                        and isinstance(count, ValueAsMetadata)
                        and isinstance(count.value, ConstantInt)
                    ):
                        total += count.value.value & ((1 << 64) - 1)
    return total
