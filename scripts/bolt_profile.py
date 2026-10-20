"""Executed instruction counts from BOLT's instrumentation of an executable.

`llvm-bolt EXE -instrument` rewrites an executable linked with relocations
(`--emit-relocs`) so that it counts its control-flow edges; at exit, the
instrumented program writes them as an fdata profile: per line, a source
and a target as function name and offset, and how often control went from
one to the other. This module turns that profile into exclusive counts per
instruction of the original executable, in the shape callgrind gives
bench.py: a count for every instruction, and taken and fallthrough counts
for every conditional branch.

The inputs are the function listing `llvm-bolt -print-cfg
-print-dyno-stats-only` prints while instrumenting (name, address, size,
whether BOLT could build a control-flow graph), the fdata profile and
objdump's instructions as `asm_summary.Instruction` rows. The instruction
offsets in BOLT's printed graphs are sums of re-encoded instruction sizes
and drift from the input, so counts are rebuilt from the fdata edges, whose
offsets are those of the input, and objdump's instructions:

* An instruction runs as often as edges lead to it, plus as often as
  control falls through from the instruction before it.
* An edge from the instruction before to this one is recorded fallthrough;
  without one, a call falls through every time it runs, a jump, return or
  trap never, any other instruction as often as it runs less its recorded
  edges elsewhere (the taken branches). BOLT records fallthroughs only
  between its blocks; a conditional branch followed by a jump forms one
  block, and that jump's count is the branch's fallthrough.
* Calls into a function from other code, from the loader or from functions
  BOLT left alone, are edges from `[unknown]` to its entry.

BOLT counts only the functions it rewrites. It leaves alone those whose
control flow it cannot follow, mostly indirect jumps whose jump table it
does not recognize (see doc/bench.md); their instructions get count zero and
`uncovered` names them with the number of entries the profile saw. Code
outside BOLT's functions, such as PLT stubs, and shared libraries are not
counted at all.
"""

from __future__ import annotations

import re
from collections import Counter, defaultdict
from collections.abc import Sequence
from dataclasses import dataclass, field

from scripts import asm_summary

FUNCTION = re.compile(r'^Binary Function "(.*)" after building cfg \{$')
# A name with aliases prints as `name(*N)`; the profile uses the name alone.
ALIASES = re.compile(r"\(\*\d+\)$")
NEVER_FALLS_THROUGH = frozenset(["hlt", "ud2", "int3"])


@dataclass(slots=True, frozen=True)
class Function:
    name: str
    address: int
    size: int
    section: str
    covered: bool


@dataclass(slots=True)
class Profile:
    """Exclusive counts by instruction address, conditional branch counts,
    and the functions BOLT did not count with their entry counts."""

    counts: dict[int, int] = field(default_factory=dict)
    branches: dict[int, tuple[int, int]] = field(default_factory=dict)
    uncovered: dict[str, int] = field(default_factory=dict)


def read_functions(listing: str) -> list[Function]:
    """The functions of `llvm-bolt -print-cfg -print-dyno-stats-only` output.

    BOLT counts a function it built a control-flow graph for and found
    simple, that is with every jump target known."""
    functions = []
    fields: dict[str, str] = {}
    name = None
    for line in listing.splitlines():
        match = FUNCTION.match(line)
        if match:
            name = ALIASES.sub("", match[1])
            fields = {}
        elif name is not None and line.startswith("  ") and ":" in line:
            key, _, value = line.partition(":")
            fields[key.strip()] = value.strip()
        elif name is not None and line == "}":
            functions.append(
                Function(
                    name,
                    int(fields["Address"], 16),
                    int(fields["Size"], 16),
                    fields.get("Section", ""),
                    fields.get("State") == "CFG constructed"
                    and fields.get("IsSimple") == "1",
                )
            )
            name = None
    return functions


def read_edges(
    fdata: str, functions: Sequence[Function]
) -> tuple[dict[int, Counter[int]], Counter[int]]:
    """Edges by source address, and the sum of edges into each address.

    A source or target outside the functions BOLT lists (`[unknown]`, a
    PLT stub) has no address: edges from it count only into their target,
    edges to it only out of their source, under the key -1."""
    addresses = {function.name: function.address for function in functions}
    out: dict[int, Counter[int]] = defaultdict(Counter)
    into: Counter[int] = Counter()
    for line in fdata.splitlines():
        words = line.split()
        if not words or words[0] == "no_lbr":
            continue
        if len(words) != 8:
            raise ValueError(f"unexpected fdata line: {line}")
        source = _address(words[0:3], addresses)
        if source is None and words[0] == "1":
            raise ValueError(f"fdata names a function BOLT did not list: {words[1]}")
        target = _address(words[3:6], addresses)
        count = int(words[7])
        if target is not None:
            into[target] += count
        if source is not None:
            out[source][-1 if target is None else target] += count
    return out, into


def _address(words: list[str], addresses: dict[str, int]) -> int | None:
    is_symbol, name, offset = words
    if is_symbol == "0" or name not in addresses:
        return None
    return addresses[name] + int(offset, 16)


def read_profile(
    listing: str, fdata: str, rows: Sequence[asm_summary.Instruction]
) -> Profile:
    """Per-instruction counts of `rows`, the executable's instructions in
    address order, from BOLT's function listing and fdata profile."""
    functions = read_functions(listing)
    out, into = read_edges(fdata, functions)
    profile = Profile()
    ranges = sorted(
        (f.address, f.address + f.size, f) for f in functions if f.section == ".text"
    )
    current: Function | None = None
    position = 0
    previous: asm_summary.Instruction | None = None
    for index, row in enumerate(rows):
        while position < len(ranges) and ranges[position][1] <= row.address:
            position += 1
        function = None
        if position < len(ranges) and ranges[position][0] <= row.address:
            function = ranges[position][2]
        if function is not current:
            current, previous = function, None
            if function is not None and not function.covered:
                profile.uncovered[function.name] = into.get(function.address, 0)
        if function is None or not function.covered:
            continue
        count = into.get(row.address, 0)
        if previous is not None:
            count += _fallthrough(previous, row.address, profile, out)
        profile.counts[row.address] = count
        if asm_summary.is_conditional(row.mnemonic):
            following = rows[index + 1].address if index + 1 < len(rows) else -1
            edges = out.get(row.address, Counter())
            taken = sum(edges.values()) - edges.get(following, 0)
            profile.branches[row.address] = (taken, max(count - taken, 0))
        previous = row
    return profile


def _fallthrough(
    previous: asm_summary.Instruction,
    address: int,
    profile: Profile,
    out: dict[int, Counter[int]],
) -> int:
    """How often control falls from `previous` to the next instruction at
    `address` without a recorded edge."""
    edges = out.get(previous.address, Counter())
    mnemonic = previous.mnemonic
    if address in edges:
        return 0  # Recorded, and counted among the edges into `address`.
    count = profile.counts[previous.address]
    if mnemonic.startswith("call"):
        return count
    if mnemonic.startswith(("jmp", "ret")) or mnemonic in NEVER_FALLS_THROUGH:
        return 0
    return max(count - sum(edges.values()), 0)
