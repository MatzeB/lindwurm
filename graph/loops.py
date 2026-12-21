"""
Loop nesting analysis: Computes nested cyclic strongly connected regions called loops.
"""

from __future__ import annotations

from bisect import bisect_left
from collections import defaultdict
from collections.abc import Callable, Iterable, Iterator
from dataclasses import dataclass, field

from graph.dfs import pre_and_postorder


@dataclass(slots=True, frozen=True)
class Loop[NodeT]:
    """
    A node in the loop tree.
    Contains list of members as nodes that are not part of inner loops
    and the inner loops.

    Loop Tree Invariants:
    - For dedicated root node R: R.depth == 0; R.parent is None
    - For Loop N, for all loops S in N.members:
      S.depth = N.depth + 1; S.parent = N
    - members[0] is a graph node: the entry for the root, or the loop's header.
    - For Loop N with depth > 0: the nodes in members, including those collected
      recursively from member loops, induce a strongly connected subgraph with
      at least one internal edge, using the graph relations given at construction.
      A single-node loop therefore requires a self-edge; exit edges are allowed.
    - For root "loop" with depth == 0: represents the enclosing scope.
      members[0] is a NodeT entry node without predecessors. The recursively
      collected nodes are exactly those reachable from this entry, including
      the entry itself. They do not induce a cyclic strongly connected subgraph
      because the entry has no predecessors.
    - Each NodeT node is in exactly one Loop members list.
    - No duplicates in members list of a Loop.
    """

    depth: int
    parent: Loop[NodeT] | None = None
    members: list[NodeT | Loop[NodeT]] = field(default_factory=list)

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True, frozen=True)
class LoopInfo[NodeT]:
    root: Loop[NodeT]
    # Maps every reachable node to the loop of which it is a direct member.
    # Nodes outside any cycle belong to root.
    node2loop: dict[NodeT, Loop[NodeT]] = field(default_factory=dict)

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class LoopRegion[NodeT]:
    """A loop's interval in the shared block order of the loop tree."""

    blocks: list[NodeT] = field(repr=False)
    positions: dict[NodeT, int] = field(repr=False)
    start: int
    stop: int

    def __contains__(self, block: NodeT) -> bool:
        return self.start <= self.positions.get(block, -1) < self.stop

    def __iter__(self) -> Iterator[NodeT]:
        for index in range(self.start, self.stop):
            yield self.blocks[index]

    def has_occurrence(self, positions: list[int]) -> bool:
        index = bisect_left(positions, self.start)
        return index < len(positions) and positions[index] < self.stop


def loop_regions[NodeT](
    root: Loop[NodeT],
    *,
    member_order: Callable[
        [list[NodeT | Loop[NodeT]]], Iterator[NodeT | Loop[NodeT]]
    ] = iter,
) -> dict[Loop[NodeT], LoopRegion[NodeT]]:
    """Flatten the tree once, returning its intervals in loop postorder.

    A caller that needs a different walk may reorder each loop's direct
    members and children. Every child still occupies a contiguous interval.
    """
    blocks: list[NodeT] = []
    positions: dict[NodeT, int] = {}
    regions: dict[Loop[NodeT], LoopRegion[NodeT]] = {}
    pending: list[tuple[Loop[NodeT], int, Iterator[NodeT | Loop[NodeT]]]] = [
        (root, 0, member_order(root.members))
    ]
    while pending:
        loop, start, members = pending[-1]
        try:
            member = next(members)
        except StopIteration:
            regions[loop] = LoopRegion(blocks, positions, start, len(blocks))
            pending.pop()
            continue
        if isinstance(member, Loop):
            pending.append((member, len(blocks), member_order(member.members)))
        else:
            positions[member] = len(blocks)
            blocks.append(member)
    return regions


def outermost_loops[NodeT](root: Loop[NodeT]) -> dict[Loop[NodeT], Loop[NodeT]]:
    """The outermost loop around each loop of the tree: the ancestor right
    below the root, which is the loop itself if it is not nested. The root
    maps to itself. Filled from the root down, in one pass over the tree."""
    result = {root: root}
    worklist = [root]
    while worklist:
        loop = worklist.pop()
        for member in loop.members:
            if isinstance(member, Loop):
                result[member] = member if loop is root else result[loop]
                worklist.append(member)
    return result


def loops_with_boundary_edges[NodeT](
    regions: dict[Loop[NodeT], LoopRegion[NodeT]],
    adjacent: Callable[[NodeT], Iterable[NodeT]],
    *,
    exclude_header: bool = False,
) -> Iterator[Loop[NodeT]]:
    """Loops with an edge between their members and the outside.

    With exclude_header, ignore edges incident to the loop's own header.
    Extremal adjacent positions suffice to test each interval. A child
    contributes all its nodes, even its header.
    """
    bounds: dict[Loop[NodeT], tuple[int, int]] = {}
    for loop, region in regions.items():
        low, high = len(region.blocks), -1
        header = loop.members[0]
        assert not isinstance(header, Loop)
        for member in loop.members[1:] if exclude_header else loop.members:
            if isinstance(member, Loop):
                start, end = bounds.pop(member)
                low, high = min(low, start), max(high, end)
            else:
                for node in adjacent(member):
                    index = region.positions.get(node, -1)
                    low, high = min(low, index), max(high, index)
        if low < region.start or high >= region.stop:
            yield loop
        if exclude_header:
            for node in adjacent(header):
                index = region.positions.get(node, -1)
                low, high = min(low, index), max(high, index)
        bounds[loop] = low, high


def _tree_paths(postorder: list[int]) -> tuple[list[int], list[int]]:
    """Parents and heavy-path heads for a DFS tree, in preorder."""
    parents = [-1] * len(postorder)
    stack = [0]
    for node in range(1, len(postorder)):
        while postorder[stack[-1]] < postorder[node]:
            stack.pop()
        parents[node] = stack[-1]
        stack.append(node)

    largest = [-1] * len(postorder)
    sizes = [1] * len(postorder)
    for node in reversed(range(1, len(postorder))):
        parent = parents[node]
        sizes[parent] += sizes[node]
        child = largest[parent]
        if child < 0 or sizes[child] < sizes[node]:
            largest[parent] = node
    heads = list(range(len(postorder)))
    for node in range(1, len(postorder)):
        parent = parents[node]
        if largest[parent] == node:
            heads[node] = heads[parent]
    return parents, heads


def _common_ancestor(a: int, b: int, parents: list[int], heads: list[int]) -> int:
    while heads[a] != heads[b]:
        # The later head in preorder cannot be an ancestor of the earlier.
        if heads[a] > heads[b]:
            a = parents[heads[a]]
        else:
            b = parents[heads[b]]
    return min(a, b)


def _component(representative: list[int], node: int) -> int:
    while (parent := representative[node]) != node:
        representative[node] = representative[parent]
        node = parent
    return node


def _loop_headers(
    successors: list[list[int]], postorder: list[int]
) -> tuple[list[int], list[bool]]:
    """Find each node's enclosing header and mark the cyclic components."""
    parents, heads = _tree_paths(postorder)
    edges: list[list[tuple[int, int]]] = [[] for _ in successors]
    is_header = [False] * len(successors)
    for source, targets in enumerate(successors):
        for dest in targets:
            if source == dest:
                is_header[source] = True
            else:
                ancestor = _common_ancestor(source, dest, parents, heads)
                edges[ancestor].append((source, dest))

    enclosing = [-1] * len(successors)
    representative = list(range(len(successors)))
    incoming: list[list[int]] = [[] for _ in successors]
    for header in reversed(range(len(successors))):
        # The DFS subtree becomes available together at its root. Edges
        # between different child subtrees first become internal here.
        for source, dest in edges[header]:
            incoming[_component(representative, dest)].append(source)

        # Tree edges already reach every descendant from the header. A
        # reverse walk therefore finds exactly its SCC. Once a component
        # joins it, all its active incoming edges are consumed here. Edges
        # from outside this subtree will be added by a later ancestor.
        pending = incoming[header]
        while pending:
            source = _component(representative, pending.pop())
            if source == header:
                continue
            is_header[header] = True
            enclosing[source] = header
            representative[source] = header
            pending.extend(incoming[source])
            incoming[source].clear()
    return enclosing, is_header


def verify_loop_tree[NodeT](
    root: Loop[NodeT],
    predecessors: Callable[[NodeT], Iterable[NodeT]] | None = None,
    successors: Callable[[NodeT], Iterable[NodeT]] | None = None,
) -> None:
    """Verify the tree, raising AssertionError on an invariant violation.

    Supply both graph relations to also check reachability and cyclic strong
    connectivity. Graph nodes must be hashable and must not themselves be Loops.
    """
    assert (predecessors is None) == (successors is None), "Supply both graph relations"
    assert root.depth == 0, "Root depth must be zero"
    assert root.parent is None, "Root must not have a parent"
    seen_loops: set[Loop[NodeT]] = set()
    seen_nodes: set[NodeT] = set()
    loops: list[Loop[NodeT]] = []
    scopes: dict[Loop[NodeT], set[NodeT]] = {}
    worklist = [root]
    while worklist:
        loop = worklist.pop()
        assert loop not in seen_loops, "Repeated loop or cycle in loop tree"
        seen_loops.add(loop)
        loops.append(loop)
        assert loop.members, "Loop must have members"
        assert not isinstance(loop.members[0], Loop), (
            "First member must be a graph node"
        )
        direct_nodes: set[NodeT] = set()
        for member in loop.members:
            if isinstance(member, Loop):
                assert member.parent is loop, "Incorrect parent link"
                assert member.depth == loop.depth + 1, "Incorrect loop depth"
                worklist.append(member)
            else:
                assert member not in seen_nodes, "Graph node occurs more than once"
                seen_nodes.add(member)
                direct_nodes.add(member)
        scopes[loop] = direct_nodes

    if predecessors is None or successors is None:
        return

    entry = root.members[0]
    assert not isinstance(entry, Loop)
    assert not tuple(predecessors(entry)), "Entry must not have predecessors"
    reachable, _ = pre_and_postorder((entry,), successors)
    assert set(reachable) == seen_nodes, "Tree must cover exactly the reachable graph"
    succs = {node: set(successors(node)) for node in reachable}
    preds = {node: set(predecessors(node)) for node in reachable}
    for node in reachable:
        assert all(node in preds[succ] for succ in succs[node]), "Missing predecessor"
        assert all(node in succs[pred] for pred in preds[node] if pred in seen_nodes), (
            "Missing successor"
        )

    for loop in reversed(loops):
        scope = scopes[loop]
        for member in loop.members:
            if isinstance(member, Loop):
                scope.update(scopes.pop(member))
        if loop is root:
            continue
        header = loop.members[0]
        assert not isinstance(header, Loop)
        forward, _ = pre_and_postorder(
            (header,), lambda node, scope=scope: succs[node] & scope
        )
        backward, _ = pre_and_postorder(
            (header,), lambda node, scope=scope: preds[node] & scope
        )
        assert set(forward) == scope and set(backward) == scope, (
            "Loop must induce a strongly connected subgraph"
        )
        assert any(succs[node] & scope for node in scope), (
            "Loop must have an internal edge"
        )


def compute_loopinfo[NodeT](
    entry: NodeT,
    predecessors: Callable[[NodeT], Iterable[NodeT]],
    successors: Callable[[NodeT], Iterable[NodeT]],
) -> LoopInfo[NodeT]:
    """
    Compute a loop tree for the graph reachable from entry.

    Nodes must be hashable and must not themselves be Loops. The dedicated entry
    must have no predecessors, and the two graph relations must be consistent
    and stable during the analysis. Unreachable predecessors are ignored.

    Top-level loops are cyclic SCCs. Each loop's header is its first node in a
    DFS from entry. Removing that header and finding cyclic SCCs in the induced
    subgraph defines its children recursively. This also handles irreducible
    cycles; their nesting can depend on successor iteration order. Each loop's
    first member is its header, and other members follow DFS preorder.

    A DFS subtree contains everything its root can reach after removing
    earlier nodes. Process subtrees from the leaves up and merge the
    components that can reach the root. Assigning edges to their nearest
    common ancestor keeps each reverse walk from revisiting edges consumed
    by an inner component. Heavy paths find that ancestor in O(log V) time,
    and the component lookups compress their paths. Space is O(V + E).
    """
    assert not tuple(predecessors(entry)), "Entry must not have predecessors"
    nodes, postorder = pre_and_postorder((entry,), successors)
    assert all(not isinstance(node, Loop) for node in nodes), (
        "Graph nodes cannot be Loops"
    )
    number = {node: index for index, node in enumerate(nodes)}
    targets = [[number[succ] for succ in successors(node)] for node in nodes]
    post = [0] * len(nodes)
    for index, node in enumerate(postorder):
        post[number[node]] = index
    root: Loop[NodeT] = Loop(depth=0)
    if all(
        post[dest] < post[src] for src, edges in enumerate(targets) for dest in edges
    ):
        # In a DAG the DFS postorder is already a reverse topological order.
        root.members.extend(nodes)
        return LoopInfo(root, dict.fromkeys(nodes, root))

    enclosing, is_header = _loop_headers(targets, post)
    members: dict[int, list[int]] = defaultdict(list)
    for node, parent in enumerate(enclosing):
        members[parent].append(node)

    # Build direct members in DFS order. Visit nested scopes from last to
    # first, preserving the insertion order of the node-to-loop map too.
    result = LoopInfo(root=root)
    worklist = [(root, -1)]
    while worklist:
        parent, header = worklist.pop()
        for index in members.get(header, ()):
            node = nodes[index]
            loop = parent
            if is_header[index]:
                loop = Loop(depth=parent.depth + 1, parent=parent, members=[node])
                parent.members.append(loop)
                worklist.append((loop, index))
            else:
                parent.members.append(node)
            result.node2loop[node] = loop
    return result
