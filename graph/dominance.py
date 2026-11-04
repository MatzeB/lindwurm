"""
Dominance: a node dominates another when every path from the entry to the other
leads through it. Each reachable node but the entry has an immediate dominator,
the closest of its strict dominators, and these links form the dominator tree.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable, Iterator
from dataclasses import dataclass, field


@dataclass(slots=True)
class DomTreeNode[NodeT]:
    """
    The place of one graph node in the dominator tree.

    `pre` and `last` come from a depth-first walk of the tree: `pre` numbers the
    nodes in the order the walk reaches them, and `last` is the largest `pre`
    below the node. The numbers of a subtree therefore lie within those of its
    root: `a` dominates `b` exactly when `a.pre <= b.pre <= a.last`.
    """

    node: NodeT
    # None for the entry only.
    idom: DomTreeNode[NodeT] | None = field(default=None, repr=False)
    # In the order a depth-first walk of the graph first reaches them.
    children: list[DomTreeNode[NodeT]] = field(default_factory=list, repr=False)
    # Number of strict dominators; 0 for the entry.
    depth: int = 0
    pre: int = 0
    last: int = 0

    __eq__ = object.__eq__
    __hash__ = object.__hash__

    def dominates(self, other: DomTreeNode[NodeT]) -> bool:
        """Every node dominates itself."""
        return self.pre <= other.pre <= self.last


@dataclass(slots=True, frozen=True)
class DominatorTree[NodeT]:
    """
    The dominator tree of the nodes reachable from an entry.

    Nodes the entry does not reach are not part of it, and asking about one
    raises a KeyError: what dominates code that never runs is a matter of
    convention, which is better left to the caller.
    """

    root: DomTreeNode[NodeT]
    nodes: dict[NodeT, DomTreeNode[NodeT]] = field(repr=False)
    # The graph nodes, each after its dominators and before whatever it
    # dominates. Indexed by `DomTreeNode.pre`.
    preorder: list[NodeT] = field(repr=False)

    __eq__ = object.__eq__
    __hash__ = object.__hash__

    def is_reachable(self, node: NodeT) -> bool:
        return node in self.nodes

    def immediate_dominator(self, node: NodeT) -> NodeT | None:
        idom = self.nodes[node].idom
        return None if idom is None else idom.node

    def depth(self, node: NodeT) -> int:
        return self.nodes[node].depth

    def children(self, node: NodeT) -> list[NodeT]:
        return [child.node for child in self.nodes[node].children]

    def dominates(self, dominator: NodeT, node: NodeT) -> bool:
        """Constant time. Every node dominates itself."""
        return self.nodes[dominator].dominates(self.nodes[node])

    def strictly_dominates(self, dominator: NodeT, node: NodeT) -> bool:
        info = self.nodes[dominator]
        other = self.nodes[node]
        return info is not other and info.dominates(other)

    def nearest_common_dominator(self, a: NodeT, b: NodeT) -> NodeT:
        """
        The deepest node that dominates both `a` and `b`: their lowest common
        ancestor in the tree. It is `a` itself when `a` dominates `b`.

        Constant time when one dominates the other, and otherwise as many steps
        as the two lie below the result. Constant time in every case would take
        an Euler tour with range-minimum queries; dominator trees of functions
        are shallow enough for that not to pay.
        """
        info_a = self.nodes[a]
        info_b = self.nodes[b]
        if info_a.dominates(info_b):
            return a
        if info_b.dominates(info_a):
            return b
        # Neither is the entry, which dominates everything, so both have an
        # immediate dominator, and the entry is common to them if nothing
        # below it is.
        while info_a is not info_b:
            if info_a.depth < info_b.depth:
                info_a, info_b = info_b, info_a
            idom = info_a.idom
            assert idom is not None
            info_a = idom
        return info_a.node


def _dfs_tree[NodeT](
    entry: NodeT, successors: Callable[[NodeT], Iterable[NodeT]]
) -> tuple[list[NodeT], dict[NodeT, int], list[int]]:
    """
    Depth-first spanning tree: the nodes in preorder, their preorder numbers,
    and the number of each one's tree parent.
    """
    nodes: list[NodeT] = [entry]
    number: dict[NodeT, int] = {entry: 0}
    parent: list[int] = [0]
    stack: list[tuple[int, Iterator[NodeT]]] = [(0, iter(successors(entry)))]
    while stack:
        index, iterator = stack[-1]
        for successor in iterator:
            if successor not in number:
                successor_index = len(nodes)
                number[successor] = successor_index
                nodes.append(successor)
                parent.append(index)
                stack.append((successor_index, iter(successors(successor))))
                break
        else:
            stack.pop()
    return nodes, number, parent


def _immediate_dominators[NodeT](
    nodes: list[NodeT],
    number: dict[NodeT, int],
    parent: list[int],
    predecessors: Callable[[NodeT], Iterable[NodeT]],
) -> list[int]:
    """
    Lengauer and Tarjan, "A Fast Algorithm for Finding Dominators in a
    Flowgraph", in the simple version with path compression but without
    balancing: O(E log V). All nodes go by their preorder number here.
    """
    count = len(nodes)
    none = -1
    # The semidominator of w: the smallest node with a path to w on which
    # everything in between is larger than w. It is an ancestor of w in the
    # spanning tree, and the immediate dominator lies at or above it.
    semi = list(range(count))
    # A forest within the spanning tree, of the nodes that are done. `label[v]`
    # is the node of smallest semidominator on the compressed part of the path
    # from v to the root of its tree in the forest.
    ancestor = [none] * count
    label = list(range(count))
    idom = [0] * count
    # buckets[v]: nodes whose semidominator is v, until v is linked.
    buckets: list[list[int]] = [[] for _ in range(count)]

    def evaluate(v: int) -> int:
        """The node of smallest semidominator above v in the forest, below the
        root of its tree; v itself if it is such a root."""
        if ancestor[v] == none:
            return v
        # Compress: hang everything on the path directly below the root. From
        # the top down, so that each node finds its ancestor finished.
        path: list[int] = []
        top = v
        while ancestor[ancestor[top]] != none:
            path.append(top)
            top = ancestor[top]
        for node in reversed(path):
            above = ancestor[node]
            if semi[label[above]] < semi[label[node]]:
                label[node] = label[above]
            ancestor[node] = ancestor[above]
        return label[v]

    for w in range(count - 1, 0, -1):
        for predecessor in predecessors(nodes[w]):
            v = number.get(predecessor)
            if v is None:
                # Not reachable from the entry.
                continue
            candidate = semi[evaluate(v)]
            if candidate < semi[w]:
                semi[w] = candidate
        buckets[semi[w]].append(w)

        above = parent[w]
        ancestor[w] = above
        # Whatever has `above` for a semidominator lies in the subtree of w or
        # in one linked earlier, so its path up to `above` is complete now.
        for v in buckets[above]:
            u = evaluate(v)
            # If nothing on the path has a smaller semidominator, the
            # semidominator is the dominator. Otherwise v has the dominator of
            # u, which is not known yet; remember u in its place.
            idom[v] = u if semi[u] < semi[v] else above
        buckets[above].clear()

    for w in range(1, count):
        if idom[w] != semi[w]:
            idom[w] = idom[idom[w]]
    return idom


def compute_dominator_tree[NodeT](
    entry: NodeT,
    predecessors: Callable[[NodeT], Iterable[NodeT]],
    successors: Callable[[NodeT], Iterable[NodeT]],
) -> DominatorTree[NodeT]:
    """
    Compute the dominator tree of the graph reachable from `entry`.

    Nodes must be hashable, and the two graph relations consistent with each
    other and stable during the analysis. Predecessors that the entry does not
    reach are ignored. Nothing here recurses, so deep graphs are fine.
    """
    nodes, number, parent = _dfs_tree(entry, successors)
    idom = _immediate_dominators(nodes, number, parent, predecessors)

    infos = [DomTreeNode(node) for node in nodes]
    # A dominator has the smaller preorder number, so it is finished first.
    for index in range(1, len(infos)):
        info = infos[index]
        dominator = infos[idom[index]]
        info.idom = dominator
        info.depth = dominator.depth + 1
        dominator.children.append(info)

    root = infos[0]
    preorder: list[NodeT] = [root.node]
    stack: list[tuple[DomTreeNode[NodeT], Iterator[DomTreeNode[NodeT]]]] = [
        (root, iter(root.children))
    ]
    while stack:
        info, iterator = stack[-1]
        child = next(iterator, None)
        if child is None:
            info.last = len(preorder) - 1
            stack.pop()
            continue
        child.pre = len(preorder)
        preorder.append(child.node)
        stack.append((child, iter(child.children)))

    return DominatorTree(
        root=root,
        nodes=dict(zip(nodes, infos, strict=True)),
        preorder=preorder,
    )


def dominance_frontiers[NodeT](
    tree: DominatorTree[NodeT],
    predecessors: Callable[[NodeT], Iterable[NodeT]],
) -> dict[NodeT, dict[NodeT, None]]:
    """
    The dominance frontier of each node of `tree`: the nodes where its
    dominance ends, which it does not strictly dominate but one of whose
    predecessors it dominates. Cooper, Harvey and Kennedy's walk: from each
    predecessor of a node up the tree to the node's immediate dominator.

    Frontiers are ordered by when the walk finds them, the nodes in the
    tree's preorder; unreachable predecessors are ignored.
    """
    frontiers: dict[NodeT, dict[NodeT, None]] = {node: {} for node in tree.preorder}
    for join in tree.preorder:
        stop = tree.nodes[join].idom
        for source in predecessors(join):
            if not tree.is_reachable(source):
                continue
            # A node with one predecessor has it for its immediate dominator,
            # so the walk stops at once there.
            runner: DomTreeNode[NodeT] | None = tree.nodes[source]
            while runner is not None and runner is not stop:
                frontiers[runner.node][join] = None
                runner = runner.idom
    return frontiers
