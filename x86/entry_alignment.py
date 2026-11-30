"""Align the entry of a small function the profile enters very often.

`x86_align_hot_entry(function, default)` raises the preferred alignment of
a `HOT_ENTRY` function's declaration (`prefalign`, which emission honours)
to 32 or 64 bytes where the code its entries run lies within that many
bytes of its start: the blocks from the entry to the last one that runs on
at least half of the entries. Such code then never crosses a 64-byte line,
which on Intel's recent cores costs a cycle each time a fetch block
straddles one: Shootout's `Ack` (ackermann with a profile) runs a fifth
slower where its entry lands 48 bytes into a line. Nothing executes the
padding in front of a function, so a misjudged size costs code size only.

Byte sizes are not known before emission; as for small loops
(doc/block_layout.md, "Loop alignment"), instructions count about four
bytes each. A preferred alignment the function already has, from the
front end or an attribute, stays, and so does a default of 1 (optimizing
for size). Runs last before emission, after every pass that adds or
removes code; doc/x86_emit.md, "Function alignment".

Example: `Ack` entered 357 million times, its entry block and the block
after its recursive call 11 instructions, gets `prefalign(64)`.
"""

from __future__ import annotations

from analysis.block_frequency import compute_block_frequencies
from graph.loops import compute_loopinfo
from ir.ir import Block, predecessor_blocks, successor_blocks
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import HOT_ENTRY, MIFunction, block_alignment
from mir.mioperation import ControlFlowShape, MIOperationName
from mir.traits import NO_CODE

# A block runs on the hot path when it runs at least this share of entries.
_HOT_SHARE = 0.5
# Instructions per alignment, at about four bytes each.
_INSTRUCTIONS = ((8, 32), (16, 64))


def _emitted_instructions(block: Block, next_block: Block | None) -> int:
    """How many instructions emission writes for `block`, as `x86/emit.py`
    does: a jump to the next block is none, a conditional branch neither of
    whose targets follows is two."""
    count = 0
    for operation in block.operations:
        name = operation.name
        if not isinstance(name, MIOperationName) or name.has_trait(NO_CODE):
            continue
        if operation is block.terminator():
            targets = [edge.dest for edge in block.outs]
            shape = name.control_flow
            if shape in (ControlFlowShape.JUMP, ControlFlowShape.ALWAYS):
                count += targets[0] is not next_block
                continue
            if shape is ControlFlowShape.CONDITIONAL:
                count += 1 if next_block in targets else 2
                continue
        count += 1
    return count


def hot_entry_alignment(function: MIFunction) -> int | None:
    """The alignment that keeps the code `function`'s entries run within
    one line, or None where that code is too large or holds an aligned
    block."""
    blocks = [block for block in function.blocks if block is not function.exit()]
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    frequencies = compute_block_frequencies(loops, mir_branch_probabilities(loops))
    entry = frequencies.frequency(blocks[0])
    hot = [
        index
        for index, block in enumerate(blocks)
        if frequencies.frequency(block) >= _HOT_SHARE * entry
    ]
    last = hot[-1]
    if any(block_alignment(block) > 1 for block in blocks[1 : last + 1]):
        return None
    count = sum(
        _emitted_instructions(
            block, blocks[index + 1] if index + 1 < len(blocks) else None
        )
        for index, block in enumerate(blocks[: last + 1])
    )
    for limit, alignment in _INSTRUCTIONS:
        if count <= limit:
            return alignment
    return None


def x86_align_hot_entry(function: MIFunction, default: int) -> None:
    """Raise the preferred alignment of a small `HOT_ENTRY` function to keep
    the code its entries run within a 64-byte line."""
    declaration = function.declaration
    if (
        not function.has_property(HOT_ENTRY)
        or default <= 1
        or declaration is None
        or declaration.preferred_alignment
    ):
        return
    alignment = hot_entry_alignment(function)
    if alignment is not None and alignment > max(default, declaration.alignment):
        declaration.preferred_alignment = alignment
