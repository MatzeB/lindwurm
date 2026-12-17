"""Static branch probabilities: a port of LLVM's BranchProbabilityInfo.

`compute_successor_probabilities()` gives every node with two or more
successors one probability per successor slot, as a numerator over
`DENOMINATOR` (2^31) like LLVM's `BranchProbability`. The heuristics are
LLVM's, tried in its order, and the first that applies decides:

1. branch weights from profile metadata or `llvm.expect`;
2. estimated block weights: `unreachable`, `noreturn` calls, exception
   pads and `cold` calls, propagated through the graph, and loop exits
   scaled down by the loop branch heuristic's trip count;
3. comparisons of the branch condition (pointers, zero, floating point);
4. otherwise every successor equally.

What the IR says about a node comes from a `BranchFacts` adapter; the
graph, its loop tree and the arithmetic are generic. The numbers follow
LLVM's integer arithmetic exactly, so results can be compared with
`opt -passes='print<branch-prob>'`. doc/branch_probability.md has the
reasoning and what is left out.
"""

from __future__ import annotations

from collections.abc import Callable, Collection, Iterable, Iterator, Sequence
from dataclasses import dataclass, field

from graph.dfs import pre_and_postorder
from graph.dominance import DominatorTree, compute_dominator_tree
from graph.loops import Loop, LoopInfo, LoopRegion, compute_loopinfo, loop_regions

# The probability 1, numerators are out of it.
DENOMINATOR = 1 << 31
UINT32_MAX = (1 << 32) - 1

# Loop branch heuristic: a back edge against an exit, so a loop runs about
# LBH_TAKEN_WEIGHT / LBH_NONTAKEN_WEIGHT = 31 times.
LBH_TAKEN_WEIGHT = 124
LBH_NONTAKEN_WEIGHT = 4
# Pointer, zero and floating point heuristics: the likely side 20 to 12.
PH_TAKEN_WEIGHT = 20
PH_NONTAKEN_WEIGHT = 12
ZH_TAKEN_WEIGHT = 20
ZH_NONTAKEN_WEIGHT = 12
FPH_TAKEN_WEIGHT = 20
FPH_NONTAKEN_WEIGHT = 12
# An ordered comparison (neither operand NaN) against an unordered one.
FPH_ORD_WEIGHT = 1024 * 1024 - 1
FPH_UNO_WEIGHT = 1
# The probability of an edge into a block that ends in `unreachable`, when
# metadata says otherwise: as unlikely as can be expressed.
UR_TAKEN_PROBABILITY = 1

# `isEdgeHot()` without profile data: more likely than 4/5.
HOT_PROBABILITY = (4 * DENOMINATOR + 2) // 5

# LLVM's BlockExecWeight: how often a block runs, relative to the others.
WEIGHT_ZERO = 0
WEIGHT_LOWEST_NON_ZERO = 1
# Ends in `unreachable`.
WEIGHT_UNREACHABLE = WEIGHT_ZERO
# Ends in `unreachable` after a call that does not return.
WEIGHT_NORETURN = WEIGHT_LOWEST_NON_ZERO
# Where an invoke unwinds to.
WEIGHT_UNWIND = WEIGHT_LOWEST_NON_ZERO
# Calls a function marked `cold`.
WEIGHT_COLD = 0xFFFF
# What every block without one of the weights above counts as.
WEIGHT_DEFAULT = 0xFFFFF


def probability(numerator: int, denominator: int) -> int:
    """`BranchProbability(numerator, denominator)`: rounded to nearest."""
    assert denominator > 0 and 0 <= numerator <= denominator
    if denominator == DENOMINATOR:
        return numerator
    return (numerator * DENOMINATOR + denominator // 2) // denominator


def probabilities_from_weights(weights: Sequence[int]) -> tuple[int, ...]:
    """`getEdgeProbabilitiesFromWeights()`: normalize 32-bit weights, all
    equal when they are all zero."""
    total = sum(weights)
    if total > UINT32_MAX:
        scale = total // UINT32_MAX + 1
        weights = [weight // scale for weight in weights]
        total = sum(weights)
    if total == 0:
        weights = [1] * len(weights)
        total = len(weights)
    return tuple(probability(weight, total) for weight in weights)


def probabilities_from_masses(masses: Sequence[float]) -> tuple[int, ...]:
    """Numerators for the shares of nonnegative masses, such as a sum of
    probabilities on each side of a new branch; all equal when the masses
    are all zero."""
    total = sum(masses)
    if not total > 0:
        return uniform_probabilities(len(masses))
    return tuple(round(mass / total * DENOMINATOR) for mass in masses)


def uniform_probabilities(count: int) -> tuple[int, ...]:
    """What LLVM assumes for a block without probabilities: 1/n each."""
    return (probability(1, count),) * count


def taken_probabilities(taken: int, not_taken: int) -> tuple[int, int]:
    """The two-way split of a heuristic that predicts the first successor,
    from its weights."""
    total = taken + not_taken
    return probability(taken, total), probability(not_taken, total)


class BranchFacts[NodeT]:
    """What the IR says about nodes. Every answer defaults to nothing known."""

    def block_weight(self, node: NodeT) -> int | None:
        """`getInitialEstimatedBlockWeight()`: one of the WEIGHT_* constants
        for a node that ends in `unreachable`, is an exception pad or calls
        a cold function."""
        return None

    def metadata_weights(self, node: NodeT) -> Sequence[int] | None:
        """Branch weights of the node's terminator, one per successor."""
        return None

    def condition_probabilities(self, node: NodeT) -> tuple[int, ...] | None:
        """The pointer, zero and floating point heuristics, in that order,
        for the condition of the node's branch."""
        return None

    def unlikely_successors(
        self, node: NodeT, in_loop: Callable[[NodeT], bool]
    ) -> Collection[NodeT]:
        """`computeUnlikelySuccessors()`: successors of a branch within a
        loop that set up its condition to go the other way next time."""
        return ()


def _scope_members[NodeT](
    members: list[NodeT | Loop[NodeT]],
) -> Iterator[NodeT | Loop[NodeT]]:
    """The estimator's scope order: direct blocks, then children last first."""
    for member in members:
        if not isinstance(member, Loop):
            yield member
    for member in reversed(members):
        if isinstance(member, Loop):
            yield member


class _BoundaryEdges[NodeT]:
    """Report crossing edges by their inside block and adjacency slot.

    The minimum and maximum adjacent positions in each range let a query
    skip ranges with no crossing edge. The index is shared by all loops.
    """

    def __init__(
        self,
        root: LoopRegion[NodeT],
        adjacent: dict[NodeT, tuple[NodeT, ...]],
    ) -> None:
        count = len(root.blocks)
        self.size = 1 << (count - 1).bit_length()
        self.adjacent = adjacent
        self.bounds = [(count, -1)] * (2 * self.size)
        for index, block in enumerate(root.blocks, self.size):
            low, high = count, -1
            for target in adjacent[block]:
                position = root.positions[target]
                low, high = min(low, position), max(high, position)
            self.bounds[index] = low, high
        for index in reversed(range(1, self.size)):
            left = self.bounds[2 * index]
            right = self.bounds[2 * index + 1]
            self.bounds[index] = min(left[0], right[0]), max(left[1], right[1])

    def outside(self, scope: LoopRegion[NodeT]) -> Iterator[NodeT]:
        pending = [(1, 0, self.size)]
        while pending:
            index, start, stop = pending.pop()
            low, high = self.bounds[index]
            if (
                stop <= scope.start
                or start >= scope.stop
                or (scope.start <= low and high < scope.stop)
            ):
                continue
            if start + 1 == stop:
                for other in self.adjacent[scope.blocks[start]]:
                    if other not in scope:
                        yield other
            else:
                middle = (start + stop) // 2
                pending.append((2 * index + 1, middle, stop))
                pending.append((2 * index, start, middle))


@dataclass(slots=True)
class _Estimate[NodeT]:
    """LLVM's BPIConstruction: the estimated weights of blocks and loops."""

    loops: LoopInfo[NodeT]
    predecessors: dict[NodeT, tuple[NodeT, ...]]
    successors: dict[NodeT, tuple[NodeT, ...]]
    dominators: DominatorTree[NodeT]
    post_dominators: DominatorTree[NodeT | None]
    block_weights: dict[NodeT, int] = field(default_factory=dict)
    loop_weights: dict[Loop[NodeT], int] = field(default_factory=dict)
    regions: dict[Loop[NodeT], LoopRegion[NodeT]] = field(init=False, repr=False)
    incoming: _BoundaryEdges[NodeT] | None = field(default=None, init=False)
    outgoing: _BoundaryEdges[NodeT] | None = field(default=None, init=False)

    def __post_init__(self) -> None:
        root = self.loops.root
        self.regions = (
            loop_regions(root, member_order=_scope_members)
            if any(isinstance(member, Loop) for member in root.members)
            else {}
        )

    def cycle(self, node: NodeT) -> Loop[NodeT] | None:
        loop = self.loops.node2loop[node]
        return loop if loop.depth > 0 else None

    def is_entering(self, source: NodeT, dest: NodeT) -> bool:
        dest_cycle = self.cycle(dest)
        return dest_cycle is not None and source not in self.regions[dest_cycle]

    def is_exiting(self, source: NodeT, dest: NodeT) -> bool:
        return self.is_entering(dest, source)

    def edge_weight(self, source: NodeT, dest: NodeT) -> int | None:
        """For an edge into a loop, the loop's weight rather than the
        block's."""
        if self.is_entering(source, dest):
            cycle = self.cycle(dest)
            assert cycle is not None
            return self.loop_weights.get(cycle)
        return self.block_weights.get(dest)

    def max_edge_weight(self, source: NodeT, dests: Iterable[NodeT]) -> int | None:
        """None as soon as one edge has no estimate."""
        result: int | None = None
        for dest in dests:
            weight = self.edge_weight(source, dest)
            if weight is None:
                return None
            if result is None or result < weight:
                result = weight
        return result

    def update(
        self,
        node: NodeT,
        weight: int,
        blocks: list[NodeT],
        loops: list[NodeT],
    ) -> bool:
        """Set a weight the node does not have yet and queue what may be
        estimated from it; the first weight set wins."""
        if node in self.block_weights:
            return False
        self.block_weights[node] = weight
        for predecessor in self.predecessors[node]:
            if self.is_exiting(predecessor, node):
                cycle = self.cycle(predecessor)
                assert cycle is not None
                if cycle not in self.loop_weights:
                    loops.append(predecessor)
            elif predecessor not in self.block_weights:
                blocks.append(predecessor)
        return True

    def post_dominates(self, node: NodeT, other: NodeT) -> bool:
        if node is other:
            return True
        tree = self.post_dominators
        return (
            tree.is_reachable(node)
            and tree.is_reachable(other)
            and tree.dominates(node, other)
        )

    def propagate(
        self,
        node: NodeT,
        weight: int,
        blocks: list[NodeT],
        loops: list[NodeT],
    ) -> None:
        """Give the weight to the dominators the node post-dominates: they
        run exactly as often. Loops stop it, since their blocks would have
        to be scaled by the trip count."""
        dominator: NodeT | None = node
        while dominator is not None:
            if not self.post_dominates(node, dominator):
                break
            if not (
                self.is_entering(dominator, node) or self.is_exiting(dominator, node)
            ):
                if not self.update(dominator, weight, blocks, loops):
                    break
            elif self.is_exiting(dominator, node):
                loops.append(dominator)
            dominator = self.dominators.immediate_dominator(dominator)

    def loop_exits(self, loop: Loop[NodeT]) -> Iterator[NodeT]:
        """Distinct exit targets in scope order, evaluated lazily."""
        if self.outgoing is None:
            self.outgoing = _BoundaryEdges(
                self.regions[self.loops.root], self.successors
            )
        seen: set[NodeT] = set()
        for target in self.outgoing.outside(self.regions[loop]):
            if target not in seen:
                seen.add(target)
                yield target

    def entering_blocks(self, cycle: Loop[NodeT]) -> Iterator[NodeT]:
        """External predecessors in scope order, preserving parallel edges.

        These edges feed a LIFO worklist whose first estimate wins. If two
        predecessors propagate different weights to a common dominator, the
        first one popped can decide that dominator's branch probabilities.
        """
        if self.incoming is None:
            self.incoming = _BoundaryEdges(
                self.regions[self.loops.root], self.predecessors
            )
        return self.incoming.outside(self.regions[cycle])

    def estimate(self, order: Iterable[NodeT], facts: BranchFacts[NodeT]) -> None:
        """`estimateBlockWeights()`, visiting `order` (reverse postorder)."""
        blocks: list[NodeT] = []
        loops: list[NodeT] = []
        for node in order:
            weight = facts.block_weight(node)
            if weight is not None:
                self.propagate(node, weight, blocks, loops)
        while blocks or loops:
            while loops:
                node = loops.pop()
                cycle = self.cycle(node)
                if cycle is None or cycle in self.loop_weights:
                    continue
                weight = self.max_edge_weight(node, self.loop_exits(cycle))
                if weight is not None:
                    # A loop that is never left is entered at most once.
                    self.loop_weights[cycle] = max(weight, WEIGHT_LOWEST_NON_ZERO)
                    blocks.extend(self.entering_blocks(cycle))
            while blocks:
                node = blocks.pop()
                if node in self.block_weights:
                    continue
                # The weight of the hottest path on.
                weight = self.max_edge_weight(node, self.successors[node])
                if weight is not None:
                    self.propagate(node, weight, blocks, loops)

    def estimated_probabilities(
        self, node: NodeT, facts: BranchFacts[NodeT]
    ) -> tuple[int, ...] | None:
        """`calcEstimatedHeuristics()`."""
        cycle = self.cycle(node)
        unlikely: Collection[NodeT] = ()
        if cycle is not None:
            scope = self.regions[cycle]
            unlikely = facts.unlikely_successors(node, scope.__contains__)
        trip_count = LBH_TAKEN_WEIGHT // LBH_NONTAKEN_WEIGHT
        found = False
        weights: list[int] = []
        for successor in self.successors[node]:
            weight = self.edge_weight(node, successor)
            if self.is_exiting(node, successor) and weight != WEIGHT_ZERO:
                weight = max(
                    WEIGHT_LOWEST_NON_ZERO,
                    (WEIGHT_DEFAULT if weight is None else weight) // trip_count,
                )
            if cycle is not None and successor in unlikely and weight != WEIGHT_ZERO:
                weight = max(
                    WEIGHT_LOWEST_NON_ZERO,
                    (WEIGHT_DEFAULT if weight is None else weight) // 2,
                )
            if weight is not None:
                found = True
            weights.append(WEIGHT_DEFAULT if weight is None else weight)
        total = sum(weights)
        if not found or total == 0:
            return None
        if total > UINT32_MAX:
            scale = total // UINT32_MAX + 1
            weights = [
                max(WEIGHT_LOWEST_NON_ZERO, weight // scale) for weight in weights
            ]
            total = sum(weights)
        return tuple(probability(weight, total) for weight in weights)

    def metadata_probabilities(
        self, node: NodeT, weights: Sequence[int]
    ) -> tuple[int, ...]:
        """`calcMetadataWeights()`: the weights, except that an edge into
        a block estimated never to run gets no more than
        UR_TAKEN_PROBABILITY."""
        successors = self.successors[node]
        assert len(weights) == len(successors)
        unreachable: list[int] = []
        reachable: list[int] = []
        for index, successor in enumerate(successors):
            estimate = self.edge_weight(node, successor)
            if estimate is not None and estimate <= WEIGHT_UNREACHABLE:
                unreachable.append(index)
            else:
                reachable.append(index)
        if not reachable:
            weights = [1] * len(weights)
        result = list(probabilities_from_weights(weights))
        if not unreachable or not reachable:
            return tuple(result)
        for index in unreachable:
            result[index] = min(result[index], UR_TAKEN_PROBABILITY)
        new_reachable = DENOMINATOR - min(
            DENOMINATOR, sum(result[index] for index in unreachable)
        )
        old_reachable = min(DENOMINATOR, sum(result[index] for index in reachable))
        if old_reachable != new_reachable:
            if old_reachable == 0:
                for index in reachable:
                    result[index] = new_reachable // len(reachable)
            else:
                for index in reachable:
                    product = new_reachable * result[index]
                    result[index] = (product + old_reachable // 2) // old_reachable
        return tuple(result)


def _post_dominators[NodeT](
    successors: dict[NodeT, tuple[NodeT, ...]],
) -> DominatorTree[NodeT | None]:
    """Post-dominators, below a virtual exit (None) that every node
    without successors leads to. Nodes that reach no such node are not in
    the tree."""
    # The reversed graph: its successors are the predecessors and back.
    reverse_successors: dict[NodeT | None, list[NodeT | None]] = {None: []}
    reverse_predecessors: dict[NodeT | None, list[NodeT | None]] = {}
    for node, targets in successors.items():
        reverse_predecessors[node] = list(targets)
        if not targets:
            reverse_successors[None].append(node)
            reverse_predecessors[node].append(None)
        for target in targets:
            reverse_successors.setdefault(target, []).append(node)
    return compute_dominator_tree(
        None,
        lambda node: reverse_predecessors.get(node, ()),
        lambda node: reverse_successors.get(node, ()),
    )


def compute_successor_probabilities[NodeT](
    entry: NodeT,
    predecessors: Callable[[NodeT], Iterable[NodeT]],
    successors: Callable[[NodeT], Iterable[NodeT]],
    facts: BranchFacts[NodeT],
    loop_info: LoopInfo[NodeT] | None = None,
    weighted: set[NodeT] | None = None,
) -> dict[NodeT, tuple[int, ...]]:
    """Probabilities of every reachable node with several successors, one
    numerator over DENOMINATOR per successor slot. `loop_info` must
    describe the same graph; it is computed when not given. `weighted`, if
    given, receives the nodes whose probabilities are their metadata
    weights rather than the estimate."""
    _, postorder = pre_and_postorder((entry,), successors)
    succs = {node: tuple(successors(node)) for node in postorder}
    reached = set(postorder)
    preds = {
        node: tuple(pred for pred in predecessors(node) if pred in reached)
        for node in postorder
    }
    if loop_info is None:
        loop_info = compute_loopinfo(entry, preds.__getitem__, succs.__getitem__)
    estimate = _Estimate(
        loop_info,
        preds,
        succs,
        compute_dominator_tree(entry, preds.__getitem__, succs.__getitem__),
        _post_dominators(succs),
    )
    estimate.estimate(reversed(postorder), facts)
    result: dict[NodeT, tuple[int, ...]] = {}
    for node in postorder:
        count = len(succs[node])
        if count < 2:
            continue
        weights = facts.metadata_weights(node)
        probabilities = (
            estimate.metadata_probabilities(node, weights)
            if weights is not None and len(weights) == count
            else None
        )
        if probabilities is not None and weighted is not None:
            weighted.add(node)
        if probabilities is None:
            probabilities = estimate.estimated_probabilities(node, facts)
        if probabilities is None:
            probabilities = facts.condition_probabilities(node)
        if probabilities is None:
            probabilities = uniform_probabilities(count)
        assert len(probabilities) == count
        result[node] = probabilities
    return result
