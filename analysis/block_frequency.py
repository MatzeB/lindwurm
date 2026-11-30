"""Expected block visits per function entry under heuristic branch probabilities.

The caller supplies a loop tree. Single-entry loops are summarized inside out,
then expanded outside in; a top-level SCC containing irreducible control flow
uses a local linear solve instead, or, above `EXACT_IRREDUCIBLE_LIMIT` blocks,
LLVM's approximation of its irreducible SCCs. Neither path assumes the tree's
chosen header dominates its members. See README.md for the equations and
limitations.
"""

from __future__ import annotations

from collections import deque
from collections.abc import Callable, Iterable
from dataclasses import dataclass, field
from math import fsum, inf, isfinite

from graph.loops import Loop, LoopInfo

DEFAULT_MAX_FREQUENCY = 1_000_000.0


@dataclass(slots=True, frozen=True)
class BranchProbabilityInfo[NodeT]:
    """A reachable CFG snapshot; probabilities correspond to successor slots."""

    successors: dict[NodeT, tuple[NodeT, ...]]
    probabilities: dict[NodeT, tuple[float, ...]]
    # A profile's counts of entries into irreducible loop headers
    # (`!irr_loop`), which the approximation of large irreducible SCCs
    # holds fixed (`_summarize_entered()`).
    header_weights: dict[NodeT, int] = field(default_factory=dict)


@dataclass(slots=True, frozen=True)
class BlockFrequencyInfo[NodeT]:
    branches: BranchProbabilityInfo[NodeT]
    frequencies: dict[NodeT, float]
    # The largest finite frequency, by which `scaled_weight()` scales.
    largest: float = field(init=False, repr=False)

    def __post_init__(self) -> None:
        largest = max(
            (value for value in self.frequencies.values() if isfinite(value)),
            default=0.0,
        )
        object.__setattr__(self, "largest", largest)

    def frequency(self, node: NodeT) -> float:
        """Expected visits; unreachable nodes have zero, closed cycles infinity."""
        return self.frequencies.get(node, 0.0)

    def edge_frequency(self, node: NodeT, successor_index: int) -> float:
        probability = self.branches.probabilities[node][successor_index]
        return self.frequency(node) * probability if probability else 0.0

    def bounded_weight(
        self, node: NodeT, maximum: float = DEFAULT_MAX_FREQUENCY
    ) -> float:
        """A finite heuristic weight, including for nonterminating functions:
        the frequency clamped to `maximum`. Register allocation, frame and
        cost decisions use it; their constants are tuned to clamped weights."""
        if not isfinite(maximum) or maximum <= 0:
            raise ValueError("maximum frequency must be finite and positive")
        return min(self.frequency(node), maximum)

    def scaled_weight(
        self, node: NodeT, maximum: float = DEFAULT_MAX_FREQUENCY
    ) -> float:
        """A finite weight for decisions that compare weights with each
        other, block layout and edge moves: `maximum` for a closed cycle's
        infinite visits, and the finite frequencies scaled down together
        where the largest exceeds it, so that they keep their ratios. A
        profile's counts make a hot loop of `main` run a billion times per
        entry; clamped, all its blocks and edges would weigh the same."""
        if not isfinite(maximum) or maximum <= 0:
            raise ValueError("maximum frequency must be finite and positive")
        frequency = self.frequency(node)
        if not isfinite(frequency):
            return maximum
        if self.largest > maximum:
            return frequency * (maximum / self.largest)
        return frequency

    def scaled_edge_weight(
        self, node: NodeT, successor_index: int, maximum: float = DEFAULT_MAX_FREQUENCY
    ) -> float:
        """The share of `scaled_weight()` that takes the edge."""
        probability = self.branches.probabilities[node][successor_index]
        return self.scaled_weight(node, maximum) * probability if probability else 0.0


def compute_branch_probabilities[NodeT](
    loop_info: LoopInfo[NodeT],
    successors: Callable[[NodeT], Iterable[NodeT]],
    *,
    loop_exit_weight: float = 0.1,
    target_weight: Callable[[NodeT], float] | None = None,
) -> BranchProbabilityInfo[NodeT]:
    """Normalize ordinary weight 1 and loop-exit weight 0.1 at each node.
    `target_weight` scales the weight of the edges into a node, for edges
    that are rarely taken whatever else holds, such as those into landing
    pads.

    An edge is an exit if its destination is outside the source's innermost
    loop (including that loop's descendants). Leaving several loops incurs
    one penalty. Parallel edges retain separate slots. All weights are positive,
    so the loop tree and the probability graph have the same reachability.
    """
    if not isfinite(loop_exit_weight) or loop_exit_weight <= 0:
        raise ValueError("loop exit weight must be finite and positive")
    edges = {node: tuple(successors(node)) for node in loop_info.node2loop}
    probabilities: dict[NodeT, tuple[float, ...]] = {}
    for node, targets in edges.items():
        source_loop = loop_info.node2loop[node]
        weights = []
        for target in targets:
            target_loop = loop_info.node2loop[target]
            while target_loop.depth > source_loop.depth:
                assert target_loop.parent is not None
                target_loop = target_loop.parent
            exits = source_loop.depth > 0 and target_loop is not source_loop
            weight = loop_exit_weight if exits else 1.0
            if target_weight is not None:
                weight *= target_weight(target)
            weights.append(weight)
        total = fsum(weights)
        probabilities[node] = tuple(weight / total for weight in weights)
    return BranchProbabilityInfo(edges, probabilities)


@dataclass(slots=True)
class _LoopSummary[NodeT]:
    # Visits to direct nodes, or entries into child loops, per entry at header.
    visits: dict[NodeT | Loop[NodeT], float]
    # Eventual exit probabilities, indexed by the original destination node.
    exits: dict[NodeT, float]


def _loop_scopes[NodeT](
    root: Loop[NodeT],
) -> tuple[list[Loop[NodeT]], dict[Loop[NodeT], set[NodeT]]]:
    loops = []
    worklist = [root]
    while worklist:
        loop = worklist.pop()
        loops.append(loop)
        worklist.extend(member for member in loop.members if isinstance(member, Loop))
    scopes: dict[Loop[NodeT], set[NodeT]] = {}
    for loop in reversed(loops):
        scope: set[NodeT] = set()
        for member in loop.members:
            if isinstance(member, Loop):
                scope.update(scopes[member])
            else:
                scope.add(member)
        scopes[loop] = scope
    return loops, scopes


def _owners[NodeT](
    loop: Loop[NodeT], scopes: dict[Loop[NodeT], set[NodeT]]
) -> dict[NodeT, NodeT | Loop[NodeT]]:
    result: dict[NodeT, NodeT | Loop[NodeT]] = {}
    for member in loop.members:
        if isinstance(member, Loop):
            result.update((node, member) for node in scopes[member])
        else:
            result[member] = member
    return result


def _topological_order[NodeT](
    edges: dict[NodeT, dict[NodeT, float]],
) -> list[NodeT]:
    indegree = dict.fromkeys(edges, 0)
    for targets in edges.values():
        for target in targets:
            indegree[target] += 1
    ready = deque(node for node, degree in indegree.items() if degree == 0)
    order = []
    while ready:
        node = ready.popleft()
        order.append(node)
        for target in edges[node]:
            indegree[target] -= 1
            if indegree[target] == 0:
                ready.append(target)
    assert len(order) == len(edges), "expected an acyclic layer of the loop tree"
    return order


def _summarize[NodeT](
    loop: Loop[NodeT],
    scopes: dict[Loop[NodeT], set[NodeT]],
    summaries: dict[Loop[NodeT], _LoopSummary[NodeT]],
    branches: BranchProbabilityInfo[NodeT],
) -> _LoopSummary[NodeT]:
    header = loop.members[0]
    assert not isinstance(header, Loop)
    owners = _owners(loop, scopes)
    edges: dict[NodeT | Loop[NodeT], dict[NodeT | Loop[NodeT], float]] = {
        member: {} for member in loop.members
    }
    exits: dict[NodeT | Loop[NodeT], dict[NodeT, float]] = {}
    for member in loop.members:
        distribution = (
            summaries[member].exits.items()
            if isinstance(member, Loop)
            else zip(
                branches.successors[member], branches.probabilities[member], strict=True
            )
        )
        exits[member] = {}
        for target, probability in distribution:
            if target == header:
                continue  # Collect repeated iterations through the scale below.
            if target in owners:
                destination = owners[target]
                edges[member][destination] = (
                    edges[member].get(destination, 0.0) + probability
                )
            else:
                exits[member][target] = exits[member].get(target, 0.0) + probability
    visits: dict[NodeT | Loop[NodeT], float] = dict.fromkeys(loop.members, 0.0)
    visits[header] = 1.0
    exit_mass: dict[NodeT, float] = {}
    for member in _topological_order(edges):
        mass = visits[member]
        for destination, probability in edges[member].items():
            visits[destination] += mass * probability
        for target, probability in exits[member].items():
            exit_mass[target] = exit_mass.get(target, 0.0) + mass * probability
    # Exit mass equals 1 - backedge mass. Sum exits directly to avoid cancellation
    # for long-running loops. Closed top-level SCCs are handled separately.
    escape = fsum(exit_mass.values())
    if escape <= 0:
        raise ArithmeticError("loop exit probability underflowed")
    return _LoopSummary(
        {member: mass / escape for member, mass in visits.items()},
        {target: mass / escape for target, mass in exit_mass.items()},
    )


def _solve_irreducible[NodeT](
    nodes: list[NodeT],
    branches: BranchProbabilityInfo[NodeT],
    incoming: dict[NodeT, float],
) -> dict[NodeT, float]:
    """Solve (I - P.T) f = incoming in one transient, top-level SCC.

    Dense Gaussian elimination with partial pivoting is deliberately confined to
    irreducible regions. The usual reducible path needs no matrix. A closed SCC
    has a singular system and is recognized before calling this function.
    """
    indices = {node: index for index, node in enumerate(nodes)}
    size = len(nodes)
    matrix = [[0.0] * (size + 1) for _ in nodes]
    for node, column in indices.items():
        matrix[column][-1] = incoming[node]
        for target, probability in zip(
            branches.successors[node], branches.probabilities[node], strict=True
        ):
            if target == node:
                continue
            # Sum non-self probabilities instead of subtracting p(self) from 1.
            matrix[column][column] += probability
            if target in indices:
                matrix[indices[target]][column] -= probability
    for column in range(size):
        pivot = max(range(column, size), key=lambda row: abs(matrix[row][column]))
        matrix[column], matrix[pivot] = matrix[pivot], matrix[column]
        divisor = matrix[column][column]
        if divisor == 0:
            raise ArithmeticError("singular frequency system for a loop with exits")
        for row in range(column + 1, size):
            factor = matrix[row][column] / divisor
            if factor == 0:
                continue
            matrix[row][column] = 0.0
            for index in range(column + 1, size + 1):
                matrix[row][index] -= factor * matrix[column][index]
    result = [0.0] * size
    for row in reversed(range(size)):
        remainder = fsum(
            matrix[row][column] * result[column] for column in range(row + 1, size)
        )
        result[row] = max(0.0, (matrix[row][-1] - remainder) / matrix[row][row])
    return dict(zip(nodes, result, strict=True))


# Irreducible control flow in a top-level SCC of at most this many blocks is
# solved exactly; a larger one approximates as LLVM does
# (`_summarize_entered()`), since the exact solve takes cubic time.
EXACT_IRREDUCIBLE_LIMIT = 2000

# LLVM's bound on the power iteration of an irreducible SCC: a periodic
# chain never settles, and LLVM found the error the same at 16 iterations
# as at 1000.
IRREDUCIBLE_ITERATIONS = 16


def _flattened[NodeT](
    loop: Loop[NodeT], entered: set[Loop[NodeT]]
) -> list[NodeT | Loop[NodeT]]:
    """The members of `loop` with the child loops entered at more than
    their header replaced by their members, recursively: LLVM's
    irreducible SCC, in which only natural loops stay packaged."""
    if loop not in entered:
        return list(loop.members)
    result: list[NodeT | Loop[NodeT]] = []
    stack: list[NodeT | Loop[NodeT]] = list(reversed(loop.members))
    while stack:
        member = stack.pop()
        if isinstance(member, Loop) and member in entered:
            stack.extend(reversed(member.members))
        else:
            result.append(member)
    return result


def _pinned_shares(
    weights: list[int | None], internal: list[tuple[int, int, float]]
) -> list[float]:
    """The shares of an irreducible SCC's members when a profile measured
    some of them (`!irr_loop`), as LLVM's solveIrreducibleMass() finds
    them: those members stay at their counts, and the others settle around
    them in at most `IRREDUCIBLE_ITERATIONS` steps of the chain."""
    size = len(weights)
    pinned = [weight is not None for weight in weights]
    current = [float(weight) if weight is not None else 0.0 for weight in weights]
    total = fsum(current)
    for _ in range(IRREDUCIBLE_ITERATIONS):
        following = [0.0] * size
        for source, destination, probability in internal:
            following[destination] += current[source] * probability
        for position in range(size):
            if pinned[position]:
                following[position] = current[position]
        new_total = fsum(following)
        if new_total <= 0:
            break
        ratio = new_total / total
        change = fsum(
            abs(new - ratio * old) for new, old in zip(following, current, strict=True)
        )
        current = following
        total = new_total
        if change < new_total * 2.0**-32:
            break
    return [share / total for share in current]


def _summarize_entered[NodeT](
    loop: Loop[NodeT],
    scopes: dict[Loop[NodeT], set[NodeT]],
    summaries: dict[Loop[NodeT], _LoopSummary[NodeT]],
    branches: BranchProbabilityInfo[NodeT],
    entered: set[Loop[NodeT]],
) -> None:
    """Summarize `loop` and the loops it packages, approximating each
    irreducible SCC among them as LLVM's solveIrreducibleMass() does: power
    iteration of the chain among its members, from a uniform split towards
    its dominant eigenvector, at most `IRREDUCIBLE_ITERATIONS` times, or
    around the members whose header weights a profile gives
    (`_pinned_shares()`). The members' visits are their shares of that
    vector divided by the share that leaves, the SCC's scale."""
    members = _flattened(loop, entered)
    for member in members:
        if isinstance(member, Loop) and member not in summaries:
            _summarize_entered(member, scopes, summaries, branches, entered)
    if loop not in entered:
        summaries[loop] = _summarize(loop, scopes, summaries, branches)
        return
    owners: dict[NodeT, NodeT | Loop[NodeT]] = {}
    for member in members:
        if isinstance(member, Loop):
            owners.update((node, member) for node in scopes[member])
        else:
            owners[member] = member
    index = {member: position for position, member in enumerate(members)}
    internal: list[tuple[int, int, float]] = []
    exits: list[tuple[int, NodeT, float]] = []
    for position, member in enumerate(members):
        distribution = (
            summaries[member].exits.items()
            if isinstance(member, Loop)
            else zip(
                branches.successors[member], branches.probabilities[member], strict=True
            )
        )
        for target, probability in distribution:
            if target in owners:
                internal.append((position, index[owners[target]], probability))
            else:
                exits.append((position, target, probability))
    weights = [
        branches.header_weights.get(
            member.members[0] if isinstance(member, Loop) else member
        )
        for member in members
    ]
    if any(weight for weight in weights):
        shares = _pinned_shares(weights, internal)
    else:
        size = len(members)
        shares = [1.0 / size] * size
        for _ in range(IRREDUCIBLE_ITERATIONS):
            following = [0.0] * size
            for source, destination, probability in internal:
                following[destination] += shares[source] * probability
            total = fsum(following)
            if total <= 0:
                break  # Nothing circulates; keep the uniform split.
            following = [share / total for share in following]
            change = fsum(
                abs(new - old) for new, old in zip(following, shares, strict=True)
            )
            shares = following
            if change < 2.0**-32:
                break
    exit_mass: dict[NodeT, float] = {}
    for source, target, probability in exits:
        exit_mass[target] = exit_mass.get(target, 0.0) + shares[source] * probability
    escape = fsum(exit_mass.values())
    if escape <= 0:
        raise ArithmeticError("loop exit probability underflowed")
    summaries[loop] = _LoopSummary(
        {member: shares[position] / escape for member, position in index.items()},
        {target: mass / escape for target, mass in exit_mass.items()},
    )


def compute_block_frequencies[NodeT](
    loop_info: LoopInfo[NodeT], branches: BranchProbabilityInfo[NodeT]
) -> BlockFrequencyInfo[NodeT]:
    """Compute visits with entry frequency 1 using the unchanged CFG snapshot.

    Closed reachable SCCs have infinite frequencies and do not send flow onward.
    Use bounded_weight() when finite scores are needed. This analysis describes
    the supplied branch model, not measured execution counts.
    """
    root = loop_info.root
    entry = root.members[0]
    assert not isinstance(entry, Loop)
    assert branches.successors.keys() == loop_info.node2loop.keys()
    loops, scopes = _loop_scopes(root)
    predecessors: dict[NodeT, list[NodeT]] = {node: [] for node in branches.successors}
    for node, targets in branches.successors.items():
        for target in targets:
            predecessors[target].append(node)

    reducible: dict[Loop[NodeT], bool] = {}
    summaries: dict[Loop[NodeT], _LoopSummary[NodeT]] = {}
    closed: set[Loop[NodeT]] = set()
    # Loops entered at a member other than their header.
    entered: set[Loop[NodeT]] = set()
    for loop in reversed(loops[1:]):
        scope = scopes[loop]
        if not all(
            node == loop.members[0] or all(pred in scope for pred in predecessors[node])
            for node in scope
        ):
            entered.add(loop)
        reducible[loop] = loop not in entered and all(
            reducible[member] for member in loop.members if isinstance(member, Loop)
        )
        if not any(
            target not in scope
            for node in scope
            for target in branches.successors[node]
        ):
            closed.add(loop)
        elif reducible[loop]:
            summaries[loop] = _summarize(loop, scopes, summaries, branches)

    owners = _owners(root, scopes)
    edges: dict[NodeT | Loop[NodeT], dict[NodeT | Loop[NodeT], float]] = {
        member: {} for member in root.members
    }
    for node, targets in branches.successors.items():
        source = owners[node]
        for target in targets:
            destination = owners[target]
            if destination != source:
                edges[source][destination] = 1.0
    incoming = dict.fromkeys(branches.successors, 0.0)
    incoming[entry] = 1.0
    frequencies: dict[NodeT, float] = {}
    # Original node order makes the fallback's pivot ties deterministic.
    component_nodes: dict[NodeT | Loop[NodeT], list[NodeT]] = {
        member: [] for member in root.members
    }
    for node in branches.successors:
        component_nodes[owners[node]].append(node)
    for member in _topological_order(edges):
        nodes = component_nodes[member]
        if not isinstance(member, Loop):
            frequencies[member] = incoming[member]
        elif member in closed:
            visits = inf if any(incoming[node] > 0 for node in nodes) else 0.0
            frequencies.update((node, visits) for node in nodes)
        elif not reducible[member] and len(nodes) <= EXACT_IRREDUCIBLE_LIMIT:
            frequencies.update(_solve_irreducible(nodes, branches, incoming))
        else:
            if not reducible[member]:
                _summarize_entered(member, scopes, summaries, branches, entered)
            worklist = [(member, fsum(incoming[node] for node in nodes))]
            while worklist:
                loop, count = worklist.pop()
                for child, local_visits in summaries[loop].visits.items():
                    visits = count * local_visits if count else 0.0
                    if isinstance(child, Loop):
                        worklist.append((child, visits))
                    else:
                        frequencies[child] = visits
        for node in nodes:
            for target, probability in zip(
                branches.successors[node], branches.probabilities[node], strict=True
            ):
                if owners[target] != member:
                    incoming[target] += frequencies[node] * probability
    return BlockFrequencyInfo(branches, frequencies)
