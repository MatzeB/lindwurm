"""Disjoint sets of hashable nodes (union-find).

`sets.union(a, b)` puts the sets of `a` and `b` together and `sets.find(a)`
names the set `a` is in: two nodes are in one set where `find()` gives the
same node. A node nothing was joined to is a set of its own. Which member
names a set follows the order of the unions, so iterate the nodes, never the
names, where the order can reach output.
"""

from __future__ import annotations


class DisjointSets[T]:
    __slots__ = ("_parent",)

    def __init__(self) -> None:
        self._parent: dict[T, T] = {}

    def find(self, node: T) -> T:
        root = node
        while (parent := self._parent.get(root, root)) is not root:
            root = parent
        while (parent := self._parent.get(node, node)) is not root:
            self._parent[node] = root
            node = parent
        return root

    def union(self, a: T, b: T) -> None:
        first, second = self.find(a), self.find(b)
        if first is not second:
            self._parent[first] = second
