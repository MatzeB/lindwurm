"""
Loop nesting analysis: Computes nested cyclic strongly connected regions called loops.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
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


def _components[NodeT](
    nodes: list[NodeT],
    predecessors: dict[NodeT, tuple[NodeT, ...]],
    successors: dict[NodeT, tuple[NodeT, ...]],
) -> list[list[NodeT]]:
    """Find induced SCCs with Kosaraju's algorithm, preserving nodes' order."""
    allowed = set(nodes)
    _, postorder = pre_and_postorder(
        nodes, lambda node: (succ for succ in successors[node] if succ in allowed)
    )
    node2component: dict[NodeT, list[NodeT]] = {}
    for node in reversed(postorder):
        if node in node2component:
            continue
        component: list[NodeT] = []
        node2component[node] = component
        worklist = [node]
        while worklist:
            current = worklist.pop()
            for pred in predecessors[current]:
                if pred in allowed and pred not in node2component:
                    node2component[pred] = component
                    worklist.append(pred)

    # Populate the components in the original DFS preorder. The first node of
    # each component is its header; component order is deterministic as well.
    components: list[list[NodeT]] = []
    for node in nodes:
        component = node2component[node]
        if not component:
            components.append(component)
        component.append(node)
    return components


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

    Traversal and decomposition are iterative. Repeated SCC decomposition costs
    O(D * (V + E)) time for maximum nesting depth D (at least one), rather than
    using a more complex near-linear loop recognition algorithm.
    """
    assert not tuple(predecessors(entry)), "Entry must not have predecessors"
    nodes, _ = pre_and_postorder((entry,), successors)
    assert all(not isinstance(node, Loop) for node in nodes), (
        "Graph nodes cannot be Loops"
    )
    preds = {node: tuple(predecessors(node)) for node in nodes}
    succs = {node: tuple(successors(node)) for node in nodes}
    root: Loop[NodeT] = Loop(depth=0)
    result = LoopInfo(root=root)
    worklist = [(root, nodes)]
    while worklist:
        parent, remaining = worklist.pop()
        for component in _components(remaining, preds, succs):
            header = component[0]
            if len(component) == 1 and header not in succs[header]:
                parent.members.append(header)
                result.node2loop[header] = parent
                continue
            loop = Loop(depth=parent.depth + 1, parent=parent, members=[header])
            parent.members.append(loop)
            result.node2loop[header] = loop
            worklist.append((loop, component[1:]))
    return result
