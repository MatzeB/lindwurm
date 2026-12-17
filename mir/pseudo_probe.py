"""Pseudo probes: what a sampled profile is counted by.

`-fpseudo-probe-for-profiling` gives each block and each call of a function
a number. The assembly names it where the block's or call's code is, in
`.pseudoprobe` directives that emit no instruction, and llvm-profgen turns
the samples of a profile into counts of these numbers, independent of line
numbers and of what the compiler did to the code.

A probe is data on what it counts, never an operation: `block_probes()` are
the probes of a block, in its `MIBlockProperties`, and `call_probe()` is the
one of a call, in the field `pseudo_probe` of its properties. That field
takes no part in comparisons, so no pass decides anything by it, and code
with probes is the code without them.

Every change of blocks and calls that concerns probes is here:

- `append_block_probes()`: a block is joined to another, or copied into it.
- `merge_block_probes()` and `merge_call_probes()`: one copy of the code
  stands for both from now on. A probe that only one of them had would
  count the runs of both, so it is dropped.
- A block that is split keeps its probes at its start, and one that is
  removed takes them along: neither needs a call.

Probes print as the directive writes them, the text of `probe_text()`, read
by `parse_probe()`. See doc/pseudo_probes.md.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from enum import IntEnum
from typing import Protocol, cast

from ir.ir import Block, Operation

from .mifunction import MIBlockProperties


class ProbeKind(IntEnum):
    """LLVM's `PseudoProbeType`."""

    BLOCK = 0
    INDIRECT_CALL = 1
    DIRECT_CALL = 2


@dataclass(slots=True, frozen=True)
class PseudoProbe:
    """Probe `index` of the function with the GUID `guid`, as inlined
    through `inline_stack`: the GUID of each caller and the index of the
    call there, the function the code is in first. `attributes` are LLVM's
    `PseudoProbeAttributes`."""

    guid: int
    index: int
    kind: ProbeKind = ProbeKind.BLOCK
    attributes: int = 0
    inline_stack: tuple[tuple[int, int], ...] = ()


class ProbedProperties(Protocol):
    """The properties of a call or of a jump to another function."""

    pseudo_probe: PseudoProbe | None


_PROBE = re.compile(r"(\d+) (\d+) (\d+) (\d+)((?: @ \d+:\d+)*)")


def probe_text(probe: PseudoProbe) -> str:
    """The operands of `.pseudoprobe`, without the function's symbol."""
    stack = "".join(f" @ {guid}:{index}" for guid, index in probe.inline_stack)
    return f"{probe.guid} {probe.index} {probe.kind:d} {probe.attributes}{stack}"


def parse_probe(text: str) -> PseudoProbe:
    """`probe_text()` read backwards; ValueError where it is no such text."""
    match = _PROBE.fullmatch(text)
    if match is None:
        raise ValueError(
            f"expected a probe 'guid index kind attributes @ guid:index', not '{text}'"
        )
    guid, index, kind, attributes, stack = match.groups()
    return PseudoProbe(
        int(guid),
        int(index),
        ProbeKind(int(kind)),
        int(attributes),
        tuple(
            (int(caller), int(site))
            for caller, site in (pair.split(":") for pair in stack.split(" @ ")[1:])
        ),
    )


def block_probes(block: Block) -> tuple[PseudoProbe, ...]:
    properties = block.properties
    if not isinstance(properties, MIBlockProperties):
        return ()
    return properties.pseudo_probes


def set_block_probes(block: Block, probes: tuple[PseudoProbe, ...]) -> None:
    properties = block.properties
    if properties is None:
        if not probes:
            return
        properties = MIBlockProperties()
        block.properties = properties
    assert isinstance(properties, MIBlockProperties)
    properties.pseudo_probes = probes


def append_block_probes(block: Block, joined: Block) -> None:
    """The code of `joined`, or a copy of it, now runs at the end of `block`.

    A probe both have stays twice: the copies of an unrolled loop's body are
    in one block then, and llvm-profgen adds up what it counts at each.
    """
    probes = block_probes(joined)
    if probes:
        set_block_probes(block, block_probes(block) + probes)


def merge_block_probes(kept: Block, removed: Block, head: Block | None = None) -> None:
    """The code of `kept` now also runs in place of that of `removed`, which
    is the end of `head` if that is given, split off it without probes.

    `kept` keeps the probes both have: it runs as often as those two did
    together. They move there from `head`, which would count its runs a
    second time, and which keeps its other ones.
    """
    probes = block_probes(kept)
    source = removed if head is None else head
    others = block_probes(source)
    if not probes or (head is None and probes == others):
        return
    left = list(others)
    common: list[PseudoProbe] = []
    for probe in probes:
        if probe in left:
            left.remove(probe)
            common.append(probe)
    set_block_probes(kept, tuple(common))
    if head is not None:
        set_block_probes(head, tuple(left))


def has_call_probe(operation: Operation) -> bool:
    """Whether `operation` is one that can have a probe: a call or a jump
    to another function."""
    return hasattr(operation.properties, "pseudo_probe")


def call_probe(operation: Operation) -> PseudoProbe | None:
    probe = getattr(operation.properties, "pseudo_probe", None)
    assert probe is None or isinstance(probe, PseudoProbe)
    return probe


def set_call_probe(operation: Operation, probe: PseudoProbe | None) -> None:
    assert has_call_probe(operation)
    cast(ProbedProperties, operation.properties).pseudo_probe = probe


def merge_call_probes(kept: Operation, removed: Operation) -> None:
    """The call `kept` now also stands for the call `removed`; nothing for
    other operations."""
    if call_probe(kept) != call_probe(removed):
        set_call_probe(kept, None)
