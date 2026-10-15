"""Two-way partition of least cost, by a minimum s-t cut.

`second_side(costs, pairs)` puts each node `i` on one of two sides:
`costs[i] = (first, second)` is what the node costs on the first or the
second side, and a pair `(i, j, cost)` costs that much where `i` ends up
on the first side and `j` on the second. It returns the nodes on the
second side of a partition of least total cost; nodes free to go either
way go to the first. Costs are nonnegative integers; `INFINITE` keeps a
node off a side.

The partition is the minimum cut between a source standing for the first
side and a sink standing for the second (Kolmogorov and Zabih, "What
energy functions can be minimized via graph cuts?"): a node on the second
side cuts its edge from the source, one on the first its edge to the sink,
and a pair on the first and the second side the edge from the one to the
other. The maximum flow is found by Edmonds and Karp's shortest augmenting
paths. The second side is then what can still reach the sink, the
smallest second side of all partitions of least cost.
"""

from __future__ import annotations

from collections import deque

INFINITE = 1 << 60


def _add(capacity: list[dict[int, int]], source: int, dest: int, amount: int) -> None:
    capacity[source][dest] = capacity[source].get(dest, 0) + amount
    capacity[dest].setdefault(source, 0)


def _augmenting_path(
    capacity: list[dict[int, int]], source: int, sink: int
) -> dict[int, int] | None:
    """The predecessor of each node on a shortest path with capacity left
    from `source` to `sink`, None where there is none."""
    parent = {source: source}
    queue = deque([source])
    while queue:
        node = queue.popleft()
        for successor, left in capacity[node].items():
            if left > 0 and successor not in parent:
                parent[successor] = node
                if successor == sink:
                    return parent
                queue.append(successor)
    return None


def second_side(
    costs: list[tuple[int, int]], pairs: list[tuple[int, int, int]]
) -> set[int]:
    count = len(costs)
    source, sink = count, count + 1
    capacity: list[dict[int, int]] = [{} for _ in range(count + 2)]
    for node, (first, second) in enumerate(costs):
        if second:
            _add(capacity, source, node, second)
        if first:
            _add(capacity, node, sink, first)
    for a, b, cost in pairs:
        if cost:
            _add(capacity, a, b, cost)
    while (parent := _augmenting_path(capacity, source, sink)) is not None:
        flow = INFINITE
        node = sink
        while node != source:
            flow = min(flow, capacity[parent[node]][node])
            node = parent[node]
        node = sink
        while node != source:
            capacity[parent[node]][node] -= flow
            capacity[node][parent[node]] += flow
            node = parent[node]
    reaching = {sink}
    stack = [sink]
    while stack:
        node = stack.pop()
        for predecessor in capacity[node]:
            if predecessor not in reaching and capacity[predecessor][node] > 0:
                reaching.add(predecessor)
                stack.append(predecessor)
    return {node for node in range(count) if node in reaching}
