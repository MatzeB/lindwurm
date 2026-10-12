"""Bounded placement of a persistent effect before a set of demands.

Build one DemandPlacementIndex for an unchanged CFG, reusing its LoopInfo,
or for one iteration of a loop of it.
Queries contract maximal cyclic SCCs, form the order-convex hull of demands,
and cover its incoming edges with existing, acyclic nodes. The returned sites
cover every demand and no entry path visits two sites. Missing edge sites,
copy limits, or exhausted work budgets return None without a partial plan.

Callers check operand availability and instruction legality, cost the plan,
and apply it. This helper neither mutates the CFG nor reconstructs SSA.
It assumes one entry without predecessors, as compute_loopinfo does.
See doc/demand_placement.md for the model and implementation limits.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
from dataclasses import dataclass, field

from graph.loops import Loop, LoopInfo


@dataclass(slots=True)
class PlacementBudget:
    """Deterministic shared fuel; failed queries also consume their work."""

    remaining: int = 100_000
    per_query: int = 8_192
    max_sites: int = 8


@dataclass(slots=True, frozen=True)
class DemandPlan[NodeT]:
    sites: tuple[NodeT, ...]
    # Nodes inside the hull, including the contents of contracted loops.
    covered: tuple[NodeT, ...]


class _ExhaustedError(Exception):
    pass


@dataclass(slots=True)
class _Query:
    budget: PlacementBudget
    remaining: int

    def charge(self, amount: int = 1) -> None:
        if amount > self.remaining or amount > self.budget.remaining:
            self.budget.remaining -= min(amount, self.budget.remaining)
            raise _ExhaustedError
        self.remaining -= amount
        self.budget.remaining -= amount


@dataclass(slots=True)
class DemandPlacementIndex[NodeT]:
    entry: NodeT
    components: tuple[tuple[NodeT, ...], ...] = field(repr=False)
    component: dict[NodeT, int] = field(repr=False)
    cyclic: frozenset[int]
    successors: dict[NodeT, tuple[NodeT, ...]] = field(repr=False)
    predecessors: dict[NodeT, tuple[NodeT, ...]] = field(repr=False)
    forward: tuple[tuple[int, ...], ...] = field(repr=False)
    backward: tuple[tuple[int, ...], ...] = field(repr=False)

    @classmethod
    def build(
        cls,
        loops: LoopInfo[NodeT],
        successors: Callable[[NodeT], Iterable[NodeT]],
        scope: Loop[NodeT] | None = None,
    ) -> DemandPlacementIndex[NodeT]:
        """O(V + E) time/space in addition to the supplied loop analysis.

        With a `scope` loop, the index covers one iteration of it: the
        scope's nodes, entered at its header, without the back edges to the
        header and the edges leaving the scope. Its inner loops are the
        contracted components. The scope must have no other entry."""
        root = loops.root if scope is None else scope
        components: list[tuple[NodeT, ...]] = []
        component: dict[NodeT, int] = {}
        cyclic: set[int] = set()
        for member in root.members:
            number = len(components)
            if isinstance(member, Loop):
                cyclic.add(number)
            members: list[NodeT] = []
            stack = [member]
            while stack:
                item = stack.pop()
                if isinstance(item, Loop):
                    stack.extend(reversed(item.members))
                else:
                    component[item] = number
                    members.append(item)
            components.append(tuple(members))
        entry = root.members[0]
        assert not isinstance(entry, Loop)
        succs = {
            node: tuple(
                target
                for target in successors(node)
                if target in component and target != entry
            )
            for node in component
        }
        preds: dict[NodeT, list[NodeT]] = {node: [] for node in component}
        forward: list[dict[int, None]] = [{} for _ in components]
        backward: list[dict[int, None]] = [{} for _ in components]
        for node, targets in succs.items():
            source = component[node]
            for target in targets:
                preds[target].append(node)
                dest = component[target]
                if source != dest:
                    forward[source][dest] = None
                    backward[dest][source] = None
        return cls(
            entry,
            tuple(components),
            component,
            frozenset(cyclic),
            succs,
            {node: tuple(inputs) for node, inputs in preds.items()},
            tuple(tuple(edges) for edges in forward),
            tuple(tuple(edges) for edges in backward),
        )

    def plan(
        self, demands: Iterable[NodeT], budget: PlacementBudget
    ) -> DemandPlan[NodeT] | None:
        """Return a complete plan or None; work and static copies are capped.

        The hull is backward(demands) intersect forward(demands), reflexively.
        Traverse forward only inside the backward slice. Each touched node or
        edge is charged, including expansion of loops and site selection.
        """
        query = _Query(budget, budget.per_query)
        try:
            return self._plan(demands, query)
        except _ExhaustedError:
            return None

    def _plan(
        self, demands: Iterable[NodeT], query: _Query
    ) -> DemandPlan[NodeT] | None:
        marked: dict[int, None] = {}
        for node in demands:
            query.charge()
            marked[self.component[node]] = None
        if not marked:
            return None
        backward = set(marked)
        stack = list(marked)
        while stack:
            node = stack.pop()
            query.charge()
            for pred in self.backward[node]:
                query.charge()
                if pred not in backward:
                    backward.add(pred)
                    stack.append(pred)
        hull = dict(marked)
        stack = list(marked)
        while stack:
            node = stack.pop()
            query.charge()
            for succ in self.forward[node]:
                query.charge()
                if succ in backward and succ not in hull:
                    hull[succ] = None
                    stack.append(succ)

        sites: dict[NodeT, None] = {}
        covered: list[NodeT] = []
        for number in hull:
            for node in self.components[number]:
                query.charge()
                covered.append(node)
                inputs = self.predecessors[node]
                boundary: list[NodeT] = []
                for pred in inputs:
                    query.charge()
                    if self.component[pred] not in hull:
                        boundary.append(pred)
                if node == self.entry:
                    sites[node] = None
                elif boundary:
                    if number not in self.cyclic and len(boundary) == len(inputs):
                        sites[node] = None
                    else:
                        for pred in boundary:
                            query.charge()
                            if (
                                self.component[pred] in self.cyclic
                                or len(self.successors[pred]) != 1
                            ):
                                return None
                            sites[pred] = None
                if len(sites) > query.budget.max_sites:
                    return None
        return DemandPlan(tuple(sites), tuple(covered))
