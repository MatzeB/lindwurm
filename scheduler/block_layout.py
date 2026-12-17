"""
Block layout: the order in which the blocks of a function are emitted.

## Interface

`layout_blocks()` rewrites forwarding edges and reorders `MIFunction.blocks`
in place, leaving the entry first and the ABI exit last. It removes unreachable
and forwarded blocks and sets `BLOCKS_LAYOUTED`. Emission turns a
branch to the block that comes next into a fall-through, so that such an edge
costs nothing, going by the `ControlFlowShape` of the block's terminator:

- `JUMP`: when `outs[0]` leads to the next block, the jump is left out.
- `CONDITIONAL`: when `outs[1]`, the target not taken, is the next block, only
  the branch to `outs[0]` is emitted. When `outs[0]` is the next block, the
  branch goes to `outs[1]` on the opposite condition instead. When neither is,
  the branch needs a conditional branch and an unconditional jump. Given
  successor probabilities, emission can branch directly to the hotter target.
  When both edges lead to the same block, the branch is a jump.
- `CONDITIONAL_FIXED`: only `outs[1]` can fall through. The instruction and
  its explicit target `outs[0]` stay even when the two targets coincide.
  When `outs[1]` does not come next, emission adds a jump to it.
- `INVOKE`, `ALWAYS` and `ASM_GOTO`: only `outs[0]` can fall through, and
  a jump to it follows when it does not come next. The other edges of an
  `ASM_GOTO` are jumps of its template, taken wherever their targets are.
- `EXIT` and `NORETURN` leave the function or do not continue, so nothing
  falls through from them, and the order does not matter to them.

Forwarding composes block-edge arguments along jump chains and updates their
use lists. Blocks with additional operations or arguments used outside their
outgoing edge stay in the function; operations that emit nothing and only
pass state on do not count, and a bypassing edge passes the state they read
(`forwarded_value()`). Rings of jump blocks stay as well. The ABI
exit remains in the function but is not emitted.

With `loop_alignment` above 1, blocks of hot loops that are mostly entered by
a jump get that alignment in their `MIBlockProperties`, provided fall-through
traffic is at most one visit per function entry; emission pads in front of them.
The first block of an innermost loop of a few instructions takes
`small_loop_alignment` instead where that is larger. With `line_runs`, the
first block of each hot innermost loop records how many blocks of the loop
follow in a row (`line_run`), for emission to keep them within as few fetch
lines as their bytes need.

The pass requires `SCHEDULED` and `REGISTERS_ASSIGNED`. It is a no-op when
`BLOCKS_LAYOUTED` is already set; callers changing the CFG or block order must
clear that property before running layout again.

Leaving out an empty block is only sound once nothing will add instructions
to it any more, and once an edge implies no work of its own, so that a block
holding nothing but its jump does nothing. Run layout close to emission, when
both are guaranteed.

How the order is chosen — libfirm's greedy block scheduler, with a
preference for fall-through loop exits — and why, is in doc/block_layout.md.
Forward joins require a strong bias before outlining their arms, a weaker
one at branches whose probabilities come from profile weights in functions
with profile data (`PROFILED`); loop chains are compacted from inner scopes
outward, and each loop is rotated to take the fewest branches within it.
"""

from __future__ import annotations

import heapq
from collections.abc import Callable, Mapping
from dataclasses import dataclass
from enum import Enum
from itertools import pairwise

from analysis.block_frequency import (
    BlockFrequencyInfo,
    compute_block_frequencies,
)
from graph.dfs import postorder
from graph.dominance import compute_dominator_tree
from graph.loops import Loop, LoopInfo, compute_loopinfo
from ir.ir import (
    Block,
    BlockEdgeOperand,
    Operand,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import invalidate_operation, remove_edge, set_edge_destination
from llvm_ir.identity import IdentityKey, identity_key
from mir.arbitrary import ARBITRARY, is_arbitrary, localize_unallocated_arbitrary
from mir.branch_probability import estimate_zero_back_edges, mir_branch_probabilities
from mir.cold_blocks import is_cold_frequency
from mir.mifunction import (
    BLOCKS_LAYOUTED,
    PROFILED,
    REGISTERS_ASSIGNED,
    SCHEDULED,
    MIFunction,
    block_address,
    block_alignment,
    has_profiled_probabilities,
    is_abnormal_entry,
    is_landing_pad,
    set_block_alignment,
    set_block_line_run,
)
from mir.mioperation import (
    IS_CALL,
    MI_CLOBBERS,
    ControlFlowShape,
    MIOperationName,
    ReadState,
    WriteState,
)
from mir.pseudo_probe import append_block_probes, block_probes
from mir.traits import NO_CODE

# The odds by which a forward edge must beat a competing predecessor of its
# target before layout breaks CFG order for it, LLVM's MachineBlockPlacement
# thresholds (`getLayoutSuccessorProbThreshold()`) as likely : other. Without
# profile data, 80% (`StaticLikelyProb`), 4 : 1.
STATIC_ODDS = 4.0
# With it, 51% (`ProfileLikelyProb`).
PROFILE_ODDS = 51 / 49
# With it, from a branch to a triangle, whose arm needs a jump back once
# outlined: two thirds of 102%, 68%.
PROFILE_TRIANGLE_ODDS = 102 / 48
# A join that is its loop's latch keeps STATIC_ODDS even with profile data
# where the competing arm runs more often than the loop is entered (twice as
# often for a diamond's arm): rotation then lets either way into the latch
# take one branch per iteration, for a branch into and one out of the loop
# per entry, where the arm outlined from the loop takes two more each time
# it runs. LLVM weighs the same in `findBestLoopTop()` (`FallThroughGains()`).


class LayoutTies(Enum):
    """Which edge of a conditional branch wins a frequency tie: the one not
    taken (the IR branch's false target), the taken one (its true target,
    LLVM's choice) in the order of edges, or that in simple diamonds too;
    LADDERS, the default, the one not taken except for the next test of an
    else-if ladder (doc/block_layout.md, "Ties between the arms of a
    branch")."""

    NOT_TAKEN = "not-taken"
    TAKEN = "taken"
    TAKEN_DIAMONDS = "taken-diamonds"
    # Not taken, but an edge into a block whose branch tests the same value
    # as the source's (an else-if ladder of tests on one value) first.
    LADDERS = "ladders"


@dataclass(slots=True)
class _Edge:
    source: Block
    target: Block
    # Index among the outgoing edges of `source`.
    index: int
    frequency: float
    # Negative for an edge that leaves a loop, the more so the hotter the
    # loop; 0 for every other edge.
    exit_penalty: float = 0.0
    # Whether this is the most frequent edge into `target`.
    hottest_in: bool = False


@dataclass(slots=True)
class _JoinOdds:
    """The odds a forward edge needs over a competing predecessor of its
    target, by the function's profile and the shape around the edge."""

    profiled: bool
    # Blocks branching to a triangle: one target is a successor of the other.
    triangles: set[Block]
    # Blocks with an edge back to the header of their loop, and how often
    # that loop is entered.
    latches: dict[Block, float]

    def of(self, source: Block, join: Block, other: float) -> float:
        """The odds for an edge from `source` to `join` against a competing
        predecessor whose edge into `join` runs `other` times. A branch
        whose probabilities are the static estimate, one training never
        reached or a pass made without weights, keeps STATIC_ODDS."""
        if not self.profiled or not has_profiled_probabilities(source):
            return STATIC_ODDS
        triangle = source in self.triangles
        entries = self.latches.get(join)
        if entries is not None and other > (1 if triangle else 2) * entries:
            return STATIC_ODDS
        return PROFILE_TRIANGLE_ODDS if triangle else PROFILE_ODDS


def _join_odds(
    function: MIFunction,
    blocks: list[Block],
    loops: LoopInfo[Block],
    frequencies: BlockFrequencyInfo[Block],
    successors: Callable[[Block], list[Block]],
) -> _JoinOdds:
    if not function.has_property(PROFILED):
        return _JoinOdds(False, set(), {})
    triangles: set[Block] = set()
    latches: dict[Block, float] = {}
    entries: dict[Loop[Block], float] = {}
    for block in blocks:
        targets = successors(block)
        if len(block.outs) == 2 and len(targets) == 2:
            first, second = targets
            if first in successors(second) or second in successors(first):
                triangles.add(block)
        loop = loops.node2loop[block]
        if loop.depth == 0 or loop.members[0] not in targets:
            continue
        if loop not in entries:
            entries[loop] = _loop_entries(loop, loops, frequencies)
        latches[block] = entries[loop]
    return _JoinOdds(True, triangles, latches)


def _loop_entries(
    loop: Loop[Block], loops: LoopInfo[Block], frequencies: BlockFrequencyInfo[Block]
) -> float:
    """How often control enters `loop` at its header from outside it."""
    header = loop.members[0]
    assert isinstance(header, Block)
    total = 0.0
    for edge in header.ins:
        source = edge.source
        if loop in _ancestors(loops.node2loop.get(source)):
            continue
        for index, out in enumerate(source.outs):
            if out is edge:
                total += frequencies.scaled_edge_weight(source, index)
    return total


def _diamond_constraints(
    edges: list[_Edge],
    incoming: dict[Block, list[_Edge]],
    loops: LoopInfo[Block],
    odds: _JoinOdds,
    ties: LayoutTies = LayoutTies.NOT_TAKEN,
) -> tuple[set[tuple[Block, Block]], set[tuple[Block, Block]]]:
    """Keep simple diamond arms inline with the likely arm next to the join.

    Either arm needs one jump over its sibling. Give that jump to the
    less frequent arm, using the original not-taken arm on a frequency tie
    as the likely one (the taken one with `LayoutTies.TAKEN_DIAMONDS`). A
    diamond whose likely arm carries more than its `odds` times the other
    keeps the outlining rule.
    """
    outgoing: dict[Block, list[_Edge]] = {}
    for edge in edges:
        outgoing.setdefault(edge.source, []).append(edge)
    preferred: set[tuple[Block, Block]] = set()
    rejected: set[tuple[Block, Block]] = set()
    for source, branches in outgoing.items():
        if len(branches) != 2:
            continue
        first, second = branches
        arms = [outgoing.get(edge.target, []) for edge in branches]
        if any(len(arm) != 1 for arm in arms):
            continue
        join = arms[0][0].target
        if (
            arms[1][0].target is not join
            or len({source, first.target, second.target, join}) != 4
            or len(incoming[join]) != 2
            or any(len(edge.target.outs) != 1 for edge in branches)
            or any(len(incoming[edge.target]) != 1 for edge in branches)
            or any(
                loops.node2loop[block] is not loops.node2loop[source]
                for block in (first.target, second.target, join)
            )
        ):
            continue
        taken_likely = (
            first.frequency >= second.frequency
            if ties is LayoutTies.TAKEN_DIAMONDS
            else first.frequency > second.frequency
        )
        likely, other = (first, second) if taken_likely else (second, first)
        if likely.frequency > odds.of(source, join, other.frequency) * other.frequency:
            continue
        preferred.add((likely.target, join))
        rejected.add((other.target, join))
        rejected.add((source, likely.target))
    return preferred, rejected


def _edge_block_target(
    block: Block,
    incoming: dict[Block, list[_Edge]],
    outgoing: dict[Block, list[_Edge]],
) -> _Edge | None:
    """The edge out of `block` if it is the block of one edge: one way in,
    one jump out, and nothing but what the edge alone needs, copies and
    constants allocation put there. A branch into it is a branch into where
    it jumps; an arm that computes something is an arm of its own."""
    ins = incoming.get(block, [])
    outs = outgoing.get(block, [])
    if len(ins) != 1 or len(outs) != 1 or len(block.outs) != 1:
        return None
    if not all(_edge_move(operation) for operation in block.operations[:-1]):
        return None
    return outs[0]


def _edge_move(operation: Operation) -> bool:
    """Whether `operation` is a copy or constant: one result from at most
    one operand, no state, no clobbers."""
    name = operation.name
    return (
        isinstance(name, MIOperationName)
        and len(operation.results) == 1
        and len(operation.operands) <= 1
        and not name.has_trait(MI_CLOBBERS)
        and not any(
            isinstance(spec, (ReadState, WriteState)) for spec in name.operands_results
        )
    )


def _preserves_join_order(
    edge: _Edge,
    incoming: dict[Block, list[_Edge]],
    outgoing: dict[Block, list[_Edge]],
    position: dict[Block, int],
    loops: LoopInfo[Block],
    odds: _JoinOdds,
) -> bool:
    """Keep forward join predecessors inline absent a strong frequency bias.

    Outlining an ordinary triangle arm introduces a jump back to the join.
    Like LLVM's placement rule, require a candidate to carry more than
    its `odds` times a competing edge before breaking the CFG order. Loop
    backedges and exits keep the separate rotation/exit policy.

    A conditional edge into the block of an edge counts as an edge into the
    block it jumps to, and so does that block's jump, which then stands or
    falls with it. The join may be the header of a loop nested in the
    source's: a search that ends in a linear scan loop enters the loop
    from its arm or straight from the test in front of the arm.
    """
    source = edge.source
    frequency = edge.frequency
    if len(source.outs) == 1:
        # The block of an edge from a conditional branch: judge the
        # branch's edge, through this block, to where it jumps.
        ins = incoming.get(source, [])
        if (
            len(ins) != 1
            or _edge_block_target(source, incoming, outgoing) is not edge
            or len(ins[0].source.outs) == 1
        ):
            # An unconditional predecessor cannot bypass a conditional arm
            # itself. Preserve its greedy fall-through choice for complex
            # diamonds; imposing RPO on their sibling arms can put the jump
            # on the more frequent path.
            return True
        bypass = edge
        source, frequency = ins[0].source, ins[0].frequency
        join = edge.target
    else:
        through = _edge_block_target(edge.target, incoming, outgoing)
        bypass = through if through is not None else edge
        join = bypass.target
    loop = loops.node2loop[source]
    join_loop = loops.node2loop[join]
    if join_loop is not loop and not (
        join_loop.parent is loop and join_loop.members[0] is join
    ):
        return True
    start, end = position[source], position[join]
    if len(incoming[join]) > 1000:
        return True  # Bound predecessor scans for unusually large joins.
    for other in incoming[join]:
        if (
            other is not bypass
            and start < position[other.source] < end
            and loops.node2loop[other.source] is loop
            and frequency <= odds.of(source, join, other.frequency) * other.frequency
        ):
            return False
    return True


def _passed_state(operation: Operation) -> Value | None:
    """The state that `operation` reads, if it emits nothing, passes that
    state on as its only result with uses, and is no terminator; None
    otherwise."""
    name = operation.name
    if not isinstance(name, MIOperationName) or not name.has_trait(NO_CODE):
        return None
    if name.control_flow is not ControlFlowShape.NONE:
        return None
    reads = [s.operand_index for s in name.operands_results if isinstance(s, ReadState)]
    writes = [
        s.result_index for s in name.operands_results if isinstance(s, WriteState)
    ]
    if len(reads) != 1 or len(writes) != 1:
        return None
    if any(
        result.uses
        for index, result in enumerate(operation.results)
        if index != writes[0]
    ):
        return None
    return operation.operands[reads[0]].value


def _definitions(block: Block) -> list[Value]:
    return [
        *block.arguments,
        *(result for operation in block.operations for result in operation.results),
    ]


def _local_use(use: Operand, block: Block) -> bool:
    """Whether `use` is in `block` or on its edges out."""
    if isinstance(use, BlockEdgeOperand):
        return use.owner.source is block
    return isinstance(use, OpOperand) and use.owner.block is block


def _edge_arbitrary(operation: Operation, block: Block) -> bool:
    """An uncommitted ARBITRARY that only the edge out of `block` reads: the
    edges that bypass `block` read bits of their own instead."""
    return (
        operation.name is ARBITRARY
        and is_arbitrary(operation.results[0])
        and all(
            isinstance(use, BlockEdgeOperand) and use.owner.source is block
            for use in operation.results[0].uses
        )
    )


def forwarded_value(value: Value, block: Block) -> Value:
    """What an edge that bypasses the jump-only `block` passes for `value`,
    which the edge out of `block` passes: the state read by the operations
    that `forwarding_blocks()` let stay in it, not their results."""
    while isinstance(value.owner, Operation) and value.owner.block is block:
        if value.owner.name is ARBITRARY:
            # The bypassing edge reads it; localize_unallocated_arbitrary()
            # gives that read an instance of its own.
            return value
        passed = _passed_state(value.owner)
        assert passed is not None
        value = passed
    return value


def forwarding_blocks(function: MIFunction) -> dict[Block, Block]:
    """Blocks that hold nothing but a jump, each mapped to where following
    such jumps ends up.

    The entry block stays, as what the function begins with, and so does a
    ring of such blocks, which has nowhere else to go.
    """
    entry = function.entry()
    jumps: dict[Block, Block] = {}
    for block in function.blocks:
        if block is entry or len(block.outs) != 1 or not block.operations:
            continue
        # The unwinder lands there, whatever it holds, an indirect branch, or
        # a second return.
        if (
            is_landing_pad(block)
            or is_abnormal_entry(block)
            or block_address(block) is not None
        ):
            continue
        terminator = block.terminator()
        name = terminator.name
        if not isinstance(name, MIOperationName):
            continue
        if name.control_flow is not ControlFlowShape.JUMP:
            continue
        # Keep definitions with uses outside the block and its outgoing edge:
        # bypassing the block must not leave a value without a dominating
        # definition. Operations that emit nothing and pass state on, such as
        # the end of a stack object's lifetime, may stay behind; a bypassing
        # edge passes the state they read.
        outgoing = block.outs[0]
        if terminator.results or not all(
            _passed_state(operation) is not None or _edge_arbitrary(operation, block)
            for operation in block.operations[:-1]
        ):
            continue
        if any(
            not _local_use(use, block)
            for value in _definitions(block)
            for use in value.uses
        ):
            continue
        jumps[block] = outgoing.dest

    # Resolve each jump once, including paths into rings. None means that the
    # path never reaches a non-jump block, so every block on it stays.
    resolved: dict[Block, Block | None] = {}
    for block in jumps:
        if block in resolved:
            continue
        seen: set[Block] = set()
        target = block
        while target in jumps and target not in resolved and target not in seen:
            seen.add(target)
            target = jumps[target]
        destination = None if target in seen else resolved.get(target, target)
        for member in seen:
            resolved[member] = destination
    return {block: target for block in jumps if (target := resolved[block]) is not None}


def _ancestors(loop: Loop[Block] | None) -> list[Loop[Block]]:
    """`loop` and every loop around it."""
    result: list[Loop[Block]] = []
    while loop is not None:
        result.append(loop)
        loop = loop.parent
    return result


def _can_fall_through(block: Block, index: int) -> bool:
    name = block.terminator().name
    assert isinstance(name, MIOperationName)
    return name.control_flow.can_fall_through(index)


# The header of an innermost loop is aligned even when it is entered by
# falling through more than once per function entry, if it runs at least
# this many times for each fall-through, which executes the padding.
_PADDED_ITERATIONS = 8

# An innermost loop of at most this many instructions, about four bytes
# each, fits in 32 bytes: aligned to 32 rather than 16, it never straddles a
# 64-byte line (`small_loop_alignment`).
_SMALL_LOOP_INSTRUCTIONS = 8

# A block runs less than this share of the entry or of its loop's header is
# cold, and so is a fall-through edge carrying less than this share of the
# block's visits (LLVM's MachineBlockPlacement::alignBlocks()).
_COLD = 0.2


def _align_loop_blocks(
    placed: list[Block],
    loops: LoopInfo[Block],
    frequencies: BlockFrequencyInfo[Block],
    alignment: int,
    small_loop_alignment: int = 1,
    loop_size: Callable[[Block], tuple[int, int] | None] | None = None,
    line_runs: bool = False,
    line_run_rounds: int = 5,
) -> None:
    """Align the blocks in loops that are mostly entered by a jump.

    Limit executed padding to at most one estimated visit per function entry.
    A nested loop's back edges can dominate its visits even when its entry
    fall-through is hot; comparing only with the target hides that cost.
    The header of an innermost loop running `_PADDED_ITERATIONS` times per
    fall-through or more is aligned all the same. An innermost loop of at
    most `_SMALL_LOOP_INSTRUCTIONS`, its blocks in a row, whose first block
    is aligned with padding that runs at most once per entry, takes
    `small_loop_alignment` there where that is more. With `line_runs`,
    hot innermost loops are marked for emission to keep within their lines
    (`_mark_line_runs()`). Loops a profile calls cold are not aligned at all
    (mir/cold_blocks.py).
    """
    for block in placed:
        if block_alignment(block) != 1:
            set_block_alignment(block, 1)
        set_block_line_run(block, 0)
    if alignment == 1:
        return
    function = placed[0].parent
    assert isinstance(function, MIFunction)
    if line_runs:
        _mark_line_runs(placed, loops, frequencies, line_run_rounds)
    entry_frequency = frequencies.scaled_weight(placed[0])
    # The blocks whose padding runs at most once per function entry.
    jumped_to: set[Block] = set()
    for previous, block in pairwise(placed):
        loop = loops.node2loop.get(block)
        if loop is None or loop.depth == 0:
            continue
        frequency = frequencies.scaled_weight(block)
        header = loop.members[0]
        assert isinstance(header, Block)
        if frequency < entry_frequency * _COLD:
            continue
        if is_cold_frequency(function, frequencies.frequency(block)):
            continue
        if frequency < frequencies.scaled_weight(header) * _COLD:
            continue
        fallthrough = sum(
            frequencies.scaled_edge_weight(previous, index)
            for index, edge in enumerate(previous.outs)
            if edge.dest is block and _can_fall_through(previous, index)
        )
        innermost = not any(isinstance(member, Loop) for member in loop.members)
        if fallthrough <= min(frequency * _COLD, entry_frequency):
            set_block_alignment(block, alignment)
            jumped_to.add(block)
        elif (
            innermost
            and header is block
            and fallthrough * _PADDED_ITERATIONS <= frequency
        ):
            set_block_alignment(block, alignment)
    if small_loop_alignment > alignment:
        _align_small_loops(placed, loops, jumped_to, small_loop_alignment)
        if loop_size is not None:
            _align_fitting_loops(
                placed, loops, alignment, small_loop_alignment, loop_size
            )


# An innermost loop is kept within its lines (`_mark_line_runs()`) when it
# runs at least this many rounds for each fall-through entry, unless the
# target asks for another bound. This bounds the cost of the entry jump that
# emission can put around the padding.
_LINE_RUN_ROUNDS = 5


def _mark_line_runs(
    placed: list[Block],
    loops: LoopInfo[Block],
    frequencies: BlockFrequencyInfo[Block],
    rounds: int = _LINE_RUN_ROUNDS,
) -> None:
    """Mark the first block of each hot innermost loop whose blocks, as far
    as they are hot, come in a row and do not call, with the number of
    blocks in that row up to the last that branches back to the first
    (`line_run`), for emission to keep them within as few fetch lines as
    their bytes need.

    Whether a loop crosses a line depends on the bytes before it, which
    layout does not know: emission estimates the row's bytes and has the
    assembler pad only where it would cross one more line, which an
    unconditional alignment cannot express. A fall-through into a padded
    row uses an entry jump, so the loop must run `rounds` rounds per
    fall-through.
    """
    entry_frequency = frequencies.scaled_weight(placed[0])
    function = placed[0].parent
    assert isinstance(function, MIFunction)
    position = {block: index for index, block in enumerate(placed)}
    seen: set[IdentityKey[Loop[Block]]] = set()
    for block in placed:
        loop = loops.node2loop.get(block)
        if loop is None or loop.depth == 0 or identity_key(loop) in seen:
            continue
        seen.add(identity_key(loop))
        if any(isinstance(member, Loop) for member in loop.members):
            continue
        header = loop.members[0]
        assert isinstance(header, Block)
        header_frequency = frequencies.scaled_weight(header)
        if header_frequency < entry_frequency * _COLD or is_cold_frequency(
            function, frequencies.frequency(header)
        ):
            continue
        members = [
            member
            for member in loop.members
            if isinstance(member, Block) and member in position
        ]
        start = min(position[member] for member in members)
        member_set = set(members)
        end = start
        while end < len(placed) and placed[end] in member_set:
            end += 1
        run = placed[start:end]
        if any(
            member not in run
            and frequencies.scaled_weight(member) >= header_frequency * _COLD
            for member in members
        ):
            continue
        if any(
            operation.has_trait(IS_CALL)
            for member in run
            for operation in member.operations
        ):
            continue
        first = run[0]
        fallthrough = 0.0
        if start > 0:
            previous = placed[start - 1]
            fallthrough = sum(
                frequencies.scaled_edge_weight(previous, index)
                for index, edge in enumerate(previous.outs)
                if edge.dest is first and _can_fall_through(previous, index)
            )
        if fallthrough * rounds > header_frequency:
            continue
        # The cycle ends with the last block branching back to the first;
        # blocks behind it, such as a side path jumping back in, take no
        # part in where the cycle's bytes lie.
        last = max(
            index
            for index, member in enumerate(run)
            if any(edge.dest is first for edge in member.outs)
        )
        set_block_line_run(first, last + 1)


def _align_fitting_loops(
    placed: list[Block],
    loops: LoopInfo[Block],
    alignment: int,
    small_alignment: int,
    loop_size: Callable[[Block], tuple[int, int] | None],
) -> None:
    """Extend alignment only to proven single-block, intermediate-size loops.

    The ordinary hotness and padding-amortization gates have already run.
    A target supplies conservative byte bounds, including later encoding
    changes. Unknown encodings and loops already fitting the smaller boundary
    retain their old alignment. The exit must fall through so the sole local
    backedge is a short branch when the bound fits.
    """
    present = set(placed)
    for block, following in pairwise(placed):
        if block_alignment(block) != alignment:
            continue
        loop = loops.node2loop.get(block)
        if loop is None or loop.depth == 0:
            continue
        members = [member for member in loop.members if member in present]
        if any(isinstance(member, Loop) for member in loop.members):
            continue
        if len(members) != 1 or members[0] is not block or len(block.outs) != 2:
            continue
        if not any(edge.dest is block for edge in block.outs):
            continue
        if not any(
            edge.dest is following and _can_fall_through(block, index)
            for index, edge in enumerate(block.outs)
        ):
            continue
        size = loop_size(block)
        if size is not None and alignment < size[0] <= size[1] <= small_alignment:
            set_block_alignment(block, small_alignment)


def _align_small_loops(
    placed: list[Block],
    loops: LoopInfo[Block],
    jumped_to: set[Block],
    small_loop_alignment: int,
) -> None:
    """Give the first block of each small innermost loop whose blocks come
    in a row `small_loop_alignment`, where it is aligned and its padding
    runs at most once per function entry (`jumped_to`): a loop that fits in
    that many bytes then stays within one fetch line of twice that. A loop
    fallen into on every outer iteration keeps the smaller padding, which
    runs each time, and so does a loop that calls: the call leaves the
    line anyway."""
    position = {block: index for index, block in enumerate(placed)}
    for block in placed:
        if block not in jumped_to:
            continue
        loop = loops.node2loop.get(block)
        if loop is None or loop.depth == 0:
            continue
        if any(isinstance(member, Loop) for member in loop.members):
            continue
        # Blocks that forwarding took out emit nothing.
        members = [
            member
            for member in loop.members
            if isinstance(member, Block) and member in position
        ]
        indices = sorted(position[member] for member in members)
        if (
            indices[0] != position[block]
            or indices[-1] - indices[0] != len(indices) - 1
        ):
            continue
        instructions = sum(
            _passed_state(operation) is None
            for member in members
            for operation in member.operations
        )
        calls = any(
            operation.has_trait(IS_CALL)
            for member in members
            for operation in member.operations
        )
        if instructions <= _SMALL_LOOP_INSTRUCTIONS and not calls:
            set_block_alignment(block, small_loop_alignment)


def _edge_weight(
    frequencies: BlockFrequencyInfo[Block], block: Block, index: int
) -> float:
    return frequencies.scaled_edge_weight(block, index)


def _branch_cost(
    block: Block,
    following: Block | None,
    inside: set[Block],
    forward: dict[Block, Block],
    frequencies: BlockFrequencyInfo[Block],
) -> tuple[float, float, float]:
    """How often the branches ending `block` are taken to blocks in `inside`,
    taken to other blocks, and not taken, when `following` comes next.

    A conditional branch that falls through into neither target needs a jump
    behind it, taken whenever the branch is not.
    """
    name = block.terminator().name
    assert isinstance(name, MIOperationName)
    shape = name.control_flow
    targets = [forward.get(edge.dest, edge.dest) for edge in block.outs]
    weights = [_edge_weight(frequencies, block, index) for index in range(len(targets))]
    taken: list[int] = []
    not_taken = 0.0
    if shape is ControlFlowShape.JUMP or (
        shape is ControlFlowShape.CONDITIONAL and targets[0] is targets[1]
    ):
        if targets[0] is not following:
            taken = list(range(len(targets)))
    elif shape in (ControlFlowShape.INVOKE, ControlFlowShape.ALWAYS):
        if targets[0] is not following:
            taken = [0]
    elif shape is ControlFlowShape.ASM_GOTO:
        # The template's jumps are taken wherever their targets are.
        taken = [
            index
            for index in range(len(targets))
            if index or targets[0] is not following
        ]
    elif shape is ControlFlowShape.CONDITIONAL and targets[0] is following:
        taken, not_taken = [1], weights[0]
    elif shape in (ControlFlowShape.CONDITIONAL, ControlFlowShape.CONDITIONAL_FIXED):
        taken, not_taken = ([0] if targets[1] is following else [0, 1]), weights[1]
    return (
        sum(weights[index] for index in taken if targets[index] in inside),
        sum(weights[index] for index in taken if targets[index] not in inside),
        not_taken,
    )


def _exit_target(
    block: Block,
    inside: set[Block],
    forward: dict[Block, Block],
    frequencies: BlockFrequencyInfo[Block],
) -> Block | None:
    """The most frequent target outside `inside` that `block` can fall into."""
    best, best_weight = None, -1.0
    for index, edge in enumerate(block.outs):
        target = forward.get(edge.dest, edge.dest)
        weight = _edge_weight(frequencies, block, index)
        if (
            target not in inside
            and _can_fall_through(block, index)
            and weight > best_weight
        ):
            best, best_weight = target, weight
    return best


# Relative tolerance for comparing sums of frequencies.
_EPSILON = 1e-9


def _rotate_loop(
    order: list[Block],
    boundaries: list[int],
    preferred: int,
    fallthrough_in: dict[Block, list[tuple[Block, float]]],
    greedy_next: dict[Block, Block],
    forward: dict[Block, Block],
    frequencies: BlockFrequencyInfo[Block],
) -> list[Block]:
    """Rotate a compacted loop to take the fewest branches.

    The loop's cyclic order stays, and inner loops stay whole. Every cut in
    front of a member makes the edge across it a taken branch, lets the new
    last block fall out of the loop and a block outside fall into the new
    first one, unless greedy placement put behind that block another one
    outside the loop that it falls into (`greedy_next`). Choose the cut that
    takes the fewest branches within the loop, then the fewest into and out
    of it, then executes the fewest branches not taken, then puts the most
    frequent block first, the one loop alignment pads; on a tie the
    `preferred` cut.
    """
    inside = set(order)
    size = len(order)
    # Only the tails of members change their successor between rotations.
    cyclic = [
        _branch_cost(
            order[boundary - 1], order[boundary % size], inside, forward, frequencies
        )
        for boundary in boundaries
    ]
    base = [sum(cost[part] for cost in cyclic) for part in range(3)]
    tolerance = _EPSILON * max(1.0, sum(base))
    best: list[float] = []
    best_cut = preferred % size
    for position, boundary in enumerate(boundaries):
        cut = boundary % size
        tail, first = order[cut - 1], order[cut]
        outside = _exit_target(tail, inside, forward, frequencies)
        cost = _branch_cost(tail, outside, inside, forward, frequencies)
        entry = max(
            (
                weight
                for source, weight in fallthrough_in.get(first, ())
                if source not in inside
                and not _falls_elsewhere(source, inside, greedy_next, forward)
            ),
            default=0.0,
        )
        key = [base[part] - cyclic[position][part] + cost[part] for part in range(3)]
        key[1] -= entry
        key.append(-frequencies.scaled_weight(first))
        if not best or _less(key, best, tolerance):
            best, best_cut = key, cut
        elif cut == preferred % size and not _less(best, key, tolerance):
            best_cut = cut
    return order[best_cut:] + order[:best_cut]


def _falls_elsewhere(
    source: Block,
    inside: set[Block],
    greedy_next: dict[Block, Block],
    forward: dict[Block, Block],
) -> bool:
    """Whether greedy placement put a block outside `inside` behind `source`
    that `source` can fall into: then `source` jumps into the loop wherever
    it is cut."""
    following = greedy_next.get(source)
    return (
        following is not None
        and following not in inside
        and any(
            forward.get(edge.dest, edge.dest) is following
            and _can_fall_through(source, index)
            for index, edge in enumerate(source.outs)
        )
    )


def _less(key: list[float], other: list[float], tolerance: float) -> bool:
    """Whether `key` is lexicographically less than `other`, as far as the
    tolerance tells them apart."""
    for value, other_value in zip(key, other, strict=True):
        if value < other_value - tolerance:
            return True
        if value > other_value + tolerance:
            return False
    return False


def _falls_into(
    previous: Block | None, target: Block, tail: Block, forward: dict[Block, Block]
) -> bool:
    """Whether `previous`, the block greedy placement put in front of
    `target`, is another block than `tail` and can fall into it."""
    return (
        previous is not None
        and previous is not tail
        and any(
            forward.get(edge.dest, edge.dest) is target
            and _can_fall_through(previous, index)
            for index, edge in enumerate(previous.outs)
        )
    )


def _fall_frequency(
    previous: Block | None,
    target: Block,
    forward: dict[Block, Block],
    frequencies: BlockFrequencyInfo[Block],
) -> float:
    """How often `previous` falls into `target` where it is placed in front
    of it, or -1 where it cannot."""
    if previous is None:
        return -1.0
    return max(
        (
            frequencies.edge_frequency(previous, index)
            for index, edge in enumerate(previous.outs)
            if forward.get(edge.dest, edge.dest) is target
            and _can_fall_through(previous, index)
        ),
        default=-1.0,
    )


def _fallthrough_member(
    tail: Block,
    pending: dict[Block | Loop[Block], None],
    heads: dict[Block, Block | Loop[Block]],
    greedy_prev: dict[Block, Block],
    forward: dict[Block, Block],
    frequencies: BlockFrequencyInfo[Block],
) -> Block | Loop[Block] | None:
    """A pending member for the block `tail` to fall into, when it cannot fall
    into the next one in greedy order.

    A rotated loop no longer begins with the block a branch in front of it
    enters, and that branch would need a jump behind it. Take a member that
    the branch's other edge enters instead, provided its greedy predecessor
    does not fall into it: moving a block away from a predecessor that falls
    into it trades one fall-through for another on estimates alone.
    """
    targets = [
        (forward.get(edge.dest, edge.dest), _edge_weight(frequencies, tail, index))
        for index, edge in enumerate(tail.outs)
        if _can_fall_through(tail, index)
    ]
    following = next(iter(pending), None)
    if following is None or any(
        heads.get(target) is following for target, _ in targets
    ):
        return None
    best: Block | Loop[Block] | None = None
    best_weight = 0.0
    for target, weight in targets:
        candidate = heads.get(target)
        if candidate not in pending or weight <= best_weight:
            continue
        if _falls_into(greedy_prev.get(target), target, tail, forward):
            continue
        best, best_weight = candidate, weight
    return best


def _called_loop_iterations(
    placed: list[Block], loops: LoopInfo[Block], candidates: set[Loop[Block]]
) -> set[Loop[Block]]:
    """Natural innermost loops with a call on every completed iteration.

    A call block must dominate every backedge and every exit, not merely
    occur on a rare recovery path. Keep irreducible loops unchanged.
    """
    candidates = {
        loop
        for loop in candidates
        if not any(isinstance(member, Loop) for member in loop.members)
    }
    if not candidates:
        return set()
    calls = {
        block
        for block in placed
        if any(operation.has_trait(IS_CALL) for operation in block.operations)
    }
    if not calls:
        return set()
    scopes: dict[Loop[Block], set[Block]] = {loop: set() for loop in candidates}
    for block, owner in loops.node2loop.items():
        for loop in _ancestors(owner):
            if loop in scopes:
                scopes[loop].add(block)
    tree = compute_dominator_tree(placed[0], predecessor_blocks, successor_blocks)
    eligible: set[Loop[Block]] = set()
    for loop, inside in scopes.items():
        header = loop.members[0]
        assert isinstance(header, Block)
        if not all(tree.dominates(header, block) for block in inside):
            continue
        boundary = [
            block
            for block in inside
            if not block.outs
            or any(
                edge.dest not in inside or edge.dest is header for edge in block.outs
            )
        ]
        if not boundary:
            continue
        common = boundary[0]
        for block in boundary[1:]:
            common = tree.nearest_common_dominator(common, block)
        if any(tree.dominates(call, common) for call in calls & inside):
            eligible.add(loop)
    return eligible


def _compact_loops(
    placed: list[Block],
    loops: LoopInfo[Block],
    forward: dict[Block, Block],
    frequencies: BlockFrequencyInfo[Block],
    recursive: set[Block],
) -> list[Block]:
    """Keep each loop contiguous, treating an inner loop as one outer member.

    Preserve the greedy cyclic order within every scope. When a completed inner
    loop can fall through to a remaining member, put that member next; a
    block only when it could not fall into the member that follows otherwise.
    Building scopes inside out prevents early exits from splitting a loop
    into several distant chains.
    """
    # Greedy placement has already put exceptionally cold arms at the end.
    # Pulling them back into a loop can separate its entry from its hot body
    # and make every entry jump over a path almost never executed. Keep that
    # suffix out of rotation, then attach each arm after the hot members of
    # its own loop. Keeping it nearby also limits long conditional branches.
    # Restrict this to innermost loops with a call on every completed
    # iteration. A broad policy can lengthen branches in tight arithmetic
    # loops enough to outweigh its entry-jump savings. Loop headers, even
    # when forwarded, stay with their scopes.
    headers: set[Block] = set()
    for loop in set(loops.node2loop.values()):
        header = loop.members[0]
        assert isinstance(header, Block)
        headers.add(forward.get(header, header))
    cut = len(placed)
    entry_frequency = frequencies.scaled_weight(placed[0])
    while cut > 1:
        block = placed[cut - 1]
        loop = loops.node2loop[block]
        if (
            loop.parent is None
            or block in headers
            or frequencies.scaled_weight(block) >= entry_frequency * _COLD
        ):
            break
        cut -= 1
    eligible = _called_loop_iterations(
        placed, loops, {loops.node2loop[block] for block in placed[cut:]}
    )
    for block in recursive:
        eligible.difference_update(_ancestors(loops.node2loop[block]))
    end = len(placed)
    while end > cut and loops.node2loop[placed[end - 1]] in eligible:
        end -= 1
    cut = end
    cold = placed[cut:]
    placed = placed[:cut]
    greedy_next = dict(pairwise(placed))
    greedy_prev = {following: block for block, following in greedy_next.items()}
    fallthrough_in: dict[Block, list[tuple[Block, float]]] = {}
    for block in placed:
        for index, edge in enumerate(block.outs):
            if _can_fall_through(block, index):
                target = forward.get(edge.dest, edge.dest)
                weight = _edge_weight(frequencies, block, index)
                fallthrough_in.setdefault(target, []).append((block, weight))
    members: dict[Loop[Block], dict[Block | Loop[Block], None]] = {}
    for block in placed:
        scope = loops.node2loop[block]
        member: Block | Loop[Block] = block
        while True:
            members.setdefault(scope, {})[member] = None
            if scope.parent is None:
                break
            member, scope = scope, scope.parent
    orders: dict[Loop[Block], list[Block]] = {}
    for scope in sorted(members, key=lambda loop: -loop.depth):
        pending = members[scope].copy()
        heads = {
            orders[member][0] if isinstance(member, Loop) else member: member
            for member in pending
        }
        result: list[Block] = []
        boundaries: list[int] = []
        chosen: Block | Loop[Block] | None = None
        while pending:
            member = chosen if chosen is not None else next(iter(pending))
            del pending[member]
            chosen = None
            if isinstance(member, Block):
                result.append(member)
                boundaries.append(len(result))
                chosen = _fallthrough_member(
                    member, pending, heads, greedy_prev, forward, frequencies
                )
                continue
            result.extend(orders[member])
            boundaries.append(len(result))
            tail = result[-1]
            best_frequency = -1.0
            for index, edge in enumerate(tail.outs):
                target = forward.get(edge.dest, edge.dest)
                candidate = heads.get(target)
                frequency = frequencies.edge_frequency(tail, index)
                previous = greedy_prev.get(target)
                if (
                    candidate in pending
                    and _can_fall_through(tail, index)
                    and frequency > best_frequency
                    # The block greedy placement put in front of the target
                    # keeps falling into it where it does so more often.
                    and (
                        previous is tail
                        or _fall_frequency(previous, target, forward, frequencies)
                        <= frequency
                    )
                ):
                    chosen, best_frequency = candidate, frequency
        # A loop around a call of the function itself is entered once per
        # call: its entries are as frequent as its iterations, whatever the
        # estimates say, and it keeps the greedy cut, which enters it and
        # leaves it by falling through.
        if (
            scope.parent is not None
            and placed[0] not in result
            and recursive.isdisjoint(result)
        ):
            _close_ring(result, boundaries, fallthrough_in, loops, scope)
            # Compaction can put an outlined arm after the selected exit.
            # Prefer the cut that restores the greedy fall-through exit
            # at the end where the costs are equal.
            inside = set(result)
            cut, best_frequency = len(result), -1.0
            for boundary in boundaries:
                tail = result[boundary - 1]
                following = greedy_next.get(tail)
                if following is None or following in inside:
                    continue
                for index, edge in enumerate(tail.outs):
                    frequency = frequencies.edge_frequency(tail, index)
                    if (
                        forward.get(edge.dest, edge.dest) is following
                        and _can_fall_through(tail, index)
                        and frequency > best_frequency
                    ):
                        cut, best_frequency = boundary, frequency
            result = _rotate_loop(
                result,
                boundaries,
                cut,
                fallthrough_in,
                greedy_next,
                forward,
                frequencies,
            )
        orders[scope] = result
    if not cold:
        return orders[loops.root]
    cold_loops: dict[Loop[Block], list[Block]] = {}
    for block in cold:
        cold_loops.setdefault(loops.node2loop[block], []).append(block)
    last: dict[Loop[Block], Block] = {}
    for block in orders[loops.root]:
        scope = loops.node2loop[block]
        while scope.parent is not None:
            if scope in cold_loops:
                last[scope] = block
            scope = scope.parent
    after: dict[Block, list[Block]] = {}
    for scope in sorted(cold_loops, key=lambda loop: -loop.depth):
        after.setdefault(last[scope], []).extend(cold_loops[scope])
    return [
        member
        for block in orders[loops.root]
        for member in (block, *after.get(block, ()))
    ]


def _fall(
    falls: dict[tuple[Block, Block], float], source: Block, target: Block
) -> float:
    """The weight with which `source` can fall into `target`."""
    return falls.get((source, target), 0.0)


def _close_ring(
    result: list[Block],
    boundaries: list[int],
    fallthrough_in: dict[Block, list[tuple[Block, float]]],
    loops: LoopInfo[Block],
    scope: Loop[Block],
) -> None:
    """Move the members behind a loop's closing member to a better place.

    Compaction appends the members left over once no member falls into
    another, and the end of a loop's order is where its ring closes: the
    member that falls into the first one, a latch into its header, should
    be last. Members behind it sit between the two, and no rotation lets
    the one fall into the other. Moved as they are to the boundary where
    the cyclic order keeps the most fall-through weight, typically behind
    a member that cannot fall through at all, they let rotation put the
    latch on top. folly's string construction loop had a one-character
    copy arm there, and a loop around a jump table had its cases there,
    each jumping to the latch, which then branched back to the table: a
    taken branch more on every round.

    The members go only where nothing falls through now, and an inner loop
    among them keeps its place: breaking a fall-through to make room, or
    moving a nested loop, trades a layout chosen for its own reasons for
    the latch's one branch, and in folly's gallop search and string
    construction loops that trade cost cycles.
    """
    if len(boundaries) < 3:
        return
    first = result[0]
    falls: dict[tuple[Block, Block], float] = {}
    members = set(result)
    for block in result:
        for source, weight in fallthrough_in.get(block, []):
            if source in members:
                key = (source, block)
                falls[key] = falls.get(key, 0.0) + weight

    # The last member end that falls into the first member.
    closing = None
    for index in range(len(boundaries) - 2, -1, -1):
        if _fall(falls, result[boundaries[index] - 1], first):
            closing = index
            break
    if closing is None:
        return
    end = boundaries[closing]
    latch = result[end - 1]
    segment = result[end:]
    if _fall(falls, latch, segment[0]):
        return
    # An inner loop behind the latch keeps its place, laid out for itself.
    if any(loops.node2loop.get(block) is not scope for block in segment):
        return
    # Taking the segment out lets the latch fall into the first member.
    removed = _fall(falls, latch, first) - _fall(falls, segment[-1], first)
    best: int | None = None
    best_gain = 0.0
    for boundary in boundaries[:closing]:
        before, after = result[boundary - 1], result[boundary]
        if _fall(falls, before, after):
            continue
        gain = (
            removed
            + _fall(falls, before, segment[0])
            + _fall(falls, segment[-1], after)
        )
        if gain > best_gain:
            best, best_gain = boundary, gain
    if best is None:
        return
    lengths = [
        boundary - start
        for start, boundary in zip([0, *boundaries[:-1]], boundaries, strict=True)
    ]
    moved = lengths[closing + 1 :]
    index = boundaries.index(best)
    order = [*lengths[: index + 1], *moved, *lengths[index + 1 : closing + 1]]
    result[:] = [*result[:best], *segment, *result[best:end]]
    total = 0
    for position, length in enumerate(order):
        total += length
        boundaries[position] = total


def layout_blocks(
    function: MIFunction,
    loop_alignment: int = 1,
    recursive_call: Callable[[Operation], bool] | None = None,
    small_loop_alignment: int = 1,
    loop_size: Callable[[Block], tuple[int, int] | None] | None = None,
    ties: LayoutTies = LayoutTies.LADDERS,
    tested_value: Callable[[Block], Value | None] | None = None,
    line_runs: bool = False,
    line_run_rounds: int = _LINE_RUN_ROUNDS,
) -> None:
    """Rewrite forwarding edges and put blocks in emission order in place.

    `loop_alignment` is the target's preferred alignment in bytes for the
    blocks of hot loops that are mostly entered by a jump; 1 aligns nothing.
    `small_loop_alignment` is the one for the first of those blocks where it
    begins an innermost loop of a few instructions, so that the loop stays
    within one line of fetched code; 1 or less than `loop_alignment` keeps
    `loop_alignment`.
    `recursive_call` tells whether an operation calls the function itself;
    loops around such calls are not rotated. `ties` decides which edge of a
    conditional branch wins a frequency tie (`LayoutTies`); `tested_value`
    gives the value a block's branch tests, for `LayoutTies.LADDERS`, which
    without it is `LayoutTies.NOT_TAKEN`. `line_runs` marks hot innermost
    loops for emission to keep within as few fetch lines as their bytes need
    (`MIBlockProperties.line_run`); it needs `loop_alignment` above 1.
    `line_run_rounds` is the rounds such a loop must run per fall-through
    into it.
    """
    assert function.has_property(SCHEDULED)
    assert function.has_property(REGISTERS_ASSIGNED)
    if function.has_property(BLOCKS_LAYOUTED):
        return
    entry = function.entry()
    exit_block = function.exit()
    forward = forwarding_blocks(function)

    loops = compute_loopinfo(entry, predecessor_blocks, successor_blocks)
    estimate_zero_back_edges(loops, forward)
    probabilities = mir_branch_probabilities(loops)
    frequencies = compute_block_frequencies(loops, probabilities)

    order = postorder((entry,), successors=successor_blocks)
    order.reverse()
    position = {block: index for index, block in enumerate(order)}
    blocks = [
        block for block in order if block is not exit_block and block not in forward
    ]

    def successors(block: Block, *, fallthrough_only: bool = False) -> list[Block]:
        result: list[Block] = []
        for index, edge in enumerate(block.outs):
            if fallthrough_only and not _can_fall_through(block, index):
                continue
            target = forward.get(edge.dest, edge.dest)
            if target is not exit_block:
                result.append(target)
        return result

    # Step 2: the edges between placed blocks, with frequencies and penalties.
    edges: list[_Edge] = []
    for block in blocks:
        for index, edge in enumerate(block.outs):
            if not _can_fall_through(block, index):
                continue
            target = forward.get(edge.dest, edge.dest)
            # A self loop can never fall through; the entry has no
            # predecessors, but a forwarded edge must not make one either.
            if target is exit_block or target is block or target is entry:
                continue
            frequency = frequencies.scaled_edge_weight(block, index)
            exit_penalty = 0.0
            source_loop = loops.node2loop[block]
            target_loop = loops.node2loop[target]
            if source_loop.depth > target_loop.depth:
                exit_penalty = -(frequencies.scaled_weight(block) - frequency)
            edges.append(_Edge(block, target, index, frequency, exit_penalty))

    hottest: dict[Block, _Edge] = {}
    for edge in edges:
        # Build loop chains before attaching their preheaders. An entry
        # edge must not steal a header's fall-through from its own latch,
        # even when many heuristic loop exits make the latch look colder.
        if loops.node2loop[edge.source].depth < loops.node2loop[edge.target].depth:
            continue
        best = hottest.get(edge.target)
        if best is None or edge.frequency > best.frequency:
            hottest[edge.target] = edge
    for edge in hottest.values():
        edge.hottest_in = True

    incoming: dict[Block, list[_Edge]] = {}
    outgoing: dict[Block, list[_Edge]] = {}
    for edge in edges:
        incoming.setdefault(edge.target, []).append(edge)
        outgoing.setdefault(edge.source, []).append(edge)
    odds = _join_odds(function, blocks, loops, frequencies, successors)
    preferred, rejected = _diamond_constraints(edges, incoming, loops, odds, ties)
    edges = [
        edge
        for edge in edges
        if (edge.source, edge.target) not in rejected
        and (
            (edge.source, edge.target) in preferred
            or _preserves_join_order(edge, incoming, outgoing, position, loops, odds)
        )
    ]

    # Most frequent first. On a tie, the edge from the earlier block, and of a
    # conditional branch the later edge, which is the one not taken: a branch
    # keeps the sense it was selected with unless frequencies say otherwise.
    # With `LayoutTies.TAKEN` the earlier edge, the IR branch's true target,
    # as LLVM's selectBestSuccessor() keeps the first successor.
    # With `LayoutTies.LADDERS` an edge to a block that only tests the value
    # the source's branch tests, the next step of an else-if ladder, first.
    sense = 1 if ties in (LayoutTies.TAKEN, LayoutTies.TAKEN_DIAMONDS) else -1
    chained: set[tuple[Block, int]] = set()
    if ties is LayoutTies.LADDERS and tested_value is not None:
        tested = {block: tested_value(block) for block in blocks}
        for edge in edges:
            value = tested.get(edge.source)
            if (
                value is not None
                and tested.get(edge.target) is value
                and _only_tests(edge.target)
            ):
                chained.add((edge.source, edge.index))

    def by_frequency(edge: _Edge) -> tuple[float, int, bool, int]:
        return (
            -edge.frequency,
            position[edge.source],
            (edge.source, edge.index) not in chained,
            sense * edge.index,
        )

    edges.sort(key=by_frequency)

    # Step 3: link.
    next_block: dict[Block, Block] = {}
    prev_block: dict[Block, Block] = {}

    def is_free(edge: _Edge) -> bool:
        return edge.source not in next_block and edge.target not in prev_block

    def link(edge: _Edge) -> None:
        next_block[edge.source] = edge.target
        prev_block[edge.target] = edge.source

    # Run 1: jumps, each block's most frequent incoming edge.
    for edge in edges:
        if edge.hottest_in and len(edge.source.outs) == 1 and is_free(edge):
            link(edge)

    # Run 2: loop exits, hottest loop first, one per loop.
    has_exit: set[Loop[Block]] = set()
    # Loops around a call of the function itself keep the greedy cut (step
    # 6), which needs the latch's exit.
    called: set[Loop[Block]] = set()
    if recursive_call is not None:
        for block in blocks:
            if any(recursive_call(operation) for operation in block.operations):
                called.update(_ancestors(loops.node2loop[block]))
    exits = [edge for edge in edges if edge.exit_penalty < 0]
    exits.sort(key=lambda edge: (edge.exit_penalty, *by_frequency(edge)))
    for edge in exits:
        if not is_free(edge):
            continue
        source_loop = loops.node2loop[edge.source]
        if source_loop in has_exit:
            continue
        # A latch the header branches to keeps its slot for the back edge:
        # rotation lets the loop fall out of the latch anyway, by cutting
        # the ring in front of the header, and if the header's other
        # successor is the better fall-through, the latch belongs above the
        # header. Loops that are not rotated keep the exit.
        if source_loop not in called and _latch_wants_top(
            edge.source, source_loop, loops, forward, successors
        ):
            continue
        link(edge)
        # Every loop the edge leaves has its exit now.
        staying = set(_ancestors(loops.node2loop[edge.target]))
        for loop in _ancestors(source_loop):
            if loop in staying:
                break
            has_exit.add(loop)

    # Run 3: everything else. A header's edge that would close its loop
    # into a ring waits while the header has another successor in the loop
    # (`_header_waits()`).
    waiting: list[_Edge] = []
    for edge in edges:
        if not is_free(edge):
            continue
        if _header_waits(edge, next_block, loops, forward, successors):
            waiting.append(edge)
        else:
            link(edge)
    for edge in waiting:
        if is_free(edge):
            link(edge)

    # Step 4: place, following the links from the entry.
    placed: list[Block] = []
    visited: set[Block] = set()
    # Chains some placed block branches to, hottest head first, then in
    # the order they were found.
    worklist: list[tuple[float, int, Block]] = []
    found = 0
    chain_heads: dict[Block, Block] = {}
    block: Block | None = entry
    while block is not None:
        assert block not in visited
        visited.add(block)
        placed.append(block)

        # Remember the chain every successor belongs to, by its first block.
        for successor in successors(block):
            if successor in visited:
                continue
            head = successor
            path: list[Block] = []
            while (
                head in prev_block and head not in visited and head not in chain_heads
            ):
                path.append(head)
                before = prev_block[head]
                if before is successor:
                    # A ring: cut it in front of where the walk entered it.
                    del next_block[before]
                    del prev_block[head]
                    break
                head = before
            head = chain_heads.get(head, head)
            # Once a ring is cut its head stays fixed. The only later links
            # attach a head to a placed block and immediately visit that head,
            # so a cached head then simply tells us the chain is being placed.
            for member in path:
                chain_heads[member] = head
            chain_heads[successor] = head
            if head not in visited:
                found += 1
                heapq.heappush(
                    worklist, (-frequencies.scaled_weight(head), found, head)
                )

        following = next_block.get(block)
        if following is not None:
            block = following
            continue

        # End of a chain: the most frequent successor that starts one, or
        # a loop header behind its own latch (`_latch_yields()`).
        best: Block | None = None
        best_frequency = -1.0
        for successor in successors(block, fallthrough_only=True):
            if successor in visited:
                continue
            if successor in prev_block and not _latch_yields(
                block,
                successor,
                prev_block,
                next_block,
                visited,
                loops,
                forward,
                called,
            ):
                continue
            frequency = frequencies.scaled_weight(successor)
            if frequency > best_frequency:
                best, best_frequency = successor, frequency
        if best is not None:
            latch = prev_block.get(best)
            if latch is not None:
                del next_block[latch]
            next_block[block] = best
            prev_block[best] = block
            block = best
            continue

        block = None
        while worklist:
            candidate = heapq.heappop(worklist)[2]
            if candidate not in visited:
                block = candidate
                break

    assert len(placed) == len(blocks), "placement missed a block"
    recursive = {
        block
        for block in placed
        if recursive_call is not None
        and any(recursive_call(operation) for operation in block.operations)
    }
    placed = _compact_loops(placed, loops, forward, frequencies, recursive)
    _keep_forwarded_probes(forward)
    _rewrite_forwarded_edges(function, forward)
    # Each edge that took over a forwarded block's edge reads ARBITRARY bits
    # of its own (mir/arbitrary.py).
    localize_unallocated_arbitrary(function)
    retained = set(placed) | {exit_block}
    _remove_blocks([block for block in function.blocks if block not in retained])
    function.blocks[:] = [*placed, exit_block]
    _align_loop_blocks(
        placed,
        loops,
        frequencies,
        loop_alignment,
        small_loop_alignment,
        loop_size,
        line_runs,
        line_run_rounds,
    )
    function.add_property(BLOCKS_LAYOUTED)


def _latch_yields(
    block: Block,
    header: Block,
    prev_block: Mapping[Block, Block],
    next_block: Mapping[Block, Block],
    visited: set[Block],
    loops: LoopInfo[Block],
    forward: Mapping[Block, Block],
    called: set[Loop[Block]],
) -> bool:
    """Whether `block`, outside the loop `header` heads, may take the slot
    in front of the header from the latch linked there.

    Linking put a latch above its header, so the header can fall out of the
    loop. Rotation cuts the loop's ring again once compaction has ordered
    its members, and may put the header first; but by then the block in
    front of the loop has fallen into its other successor, and that stays
    between them. The latch gives way while it is not placed yet, and only
    to a branch; loops around a call of the function itself keep the
    greedy cut.
    """
    # Only a branch: a block with the header as its one successor gains
    # nothing over the jump into the rotated loop.
    if len({forward.get(edge.dest, edge.dest) for edge in block.outs}) < 2:
        return False
    loop = loops.node2loop[header]
    first = loop.members[0]
    assert isinstance(first, Block)
    if forward.get(first, first) is not header or loop in called:
        return False
    latch = prev_block[header]
    if latch in visited or loop not in _ancestors(loops.node2loop[latch]):
        return False
    # Only a header linked out of its loop: one linked to another member
    # chose that member over its latch (`_latch_wants_top()`).
    after = next_block.get(header)
    if after is None or loop in _ancestors(loops.node2loop[after]):
        return False
    return loop not in _ancestors(loops.node2loop[block])


def _header_waits(
    edge: _Edge,
    next_block: dict[Block, Block],
    loops: LoopInfo[Block],
    forward: dict[Block, Block],
    successors: Callable[[Block], list[Block]],
) -> bool:
    """Whether `edge` leaves the header of a loop for a latch that would
    rather go above it (`_latch_wants_top()`), and the latch already leads
    back to the header. Linked, the edge closes the ring and takes the
    header's fall-through from the loop's other member; rotation then
    cuts one of the ring's links again, and the other member keeps none."""
    loop = loops.node2loop[edge.target]
    header = loop.members[0]
    assert isinstance(header, Block)
    if forward.get(header, header) is not edge.source:
        return False
    if not _latch_wants_top(edge.target, loop, loops, forward, successors):
        return False
    block: Block | None = edge.target
    while block is not None:
        if block is edge.source:
            return True
        block = next_block.get(block)
    return False


def _latch_wants_top(
    block: Block,
    loop: Loop[Block],
    loops: LoopInfo[Block],
    forward: dict[Block, Block],
    successors: Callable[[Block], list[Block]],
) -> bool:
    """Whether `block` is a latch of `loop` that the header branches to,
    besides another block of the loop: the latch then competes with that
    block for the header's fall-through, and above the header it leaves
    the fall-through to the other block. A loop of one block has no other
    member to put above it."""
    header = loop.members[0]
    assert isinstance(header, Block)
    header = forward.get(header, header)
    if block is header or header not in successors(block):
        return False
    targets = successors(header)
    return block in targets and any(
        target is not block and loop in _ancestors(loops.node2loop[target])
        for target in targets
    )


def _only_tests(block: Block) -> bool:
    """Whether `block` emits nothing but its branch and what decides it."""
    emitted = [op for op in block.operations if not op.has_trait(NO_CODE)]
    return len(emitted) == 2


def _keep_forwarded_probes(forward: dict[Block, Block]) -> None:
    """Hand the pseudo probes of forwarded blocks to a block that runs
    exactly as often, where the jumps alone show one: the one behind, if
    nothing else leads there, or the one in front, if it leads nowhere else.
    The others go with their blocks (doc/pseudo_probes.md)."""
    for block in forward:
        if not block_probes(block):
            continue
        target = block
        while target in forward and len(target.outs[0].dest.ins) == 1:
            target = target.outs[0].dest
        if target in forward:
            target = block
            while (
                target in forward
                and len(target.ins) == 1
                and len(target.ins[0].source.outs) == 1
            ):
                target = target.ins[0].source
        if target not in forward:
            append_block_probes(target, block)


def _rewrite_forwarded_edges(function: MIFunction, forward: dict[Block, Block]) -> None:
    # Resolve argument substitutions once per jump block, from the end of each
    # chain backwards. Each tuple expresses the final target's inputs in terms
    # of this block's arguments or definitions that dominate it.
    values: dict[Block, tuple[Value, ...]] = {}
    for start in forward:
        path: list[Block] = []
        block = start
        while block in forward and block not in values:
            path.append(block)
            block = block.outs[0].dest
        for block in reversed(path):
            outgoing = block.outs[0]
            arguments = tuple(
                forwarded_value(operand.value, block) for operand in outgoing.operands
            )
            if outgoing.dest in values:
                arguments = tuple(
                    arguments[value.number]
                    if isinstance(value.owner, Block) and value.owner is outgoing.dest
                    else value
                    for value in values[outgoing.dest]
                )
            values[block] = arguments
    for block in function.blocks:
        if block in forward:
            continue
        for edge in block.outs:
            dest = edge.dest
            if dest not in forward:
                continue
            arguments = [
                edge.operands[value.number].value
                if isinstance(value.owner, Block) and value.owner is dest
                else value
                for value in values[dest]
            ]
            set_edge_destination(edge, forward[dest], arguments)


def _remove_blocks(blocks: list[Block]) -> None:
    # Disconnect all uses first, including cycles among unreachable blocks.
    for block in blocks:
        for edge in list(block.outs):
            remove_edge(edge)
        for operation in block.operations:
            for operand in operation.operands:
                operand.clear()
    for block in blocks:
        assert not block.ins
        for operation in list(block.operations):
            invalidate_operation(operation)
        for argument in block.arguments:
            assert not argument.uses
        block.arguments.clear()
        block.parent = None
