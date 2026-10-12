from __future__ import annotations

from itertools import combinations

from graph.demand_placement import DemandPlacementIndex, PlacementBudget
from graph.loops import compute_loopinfo


def _index(edges: dict[int, tuple[int, ...]]) -> DemandPlacementIndex[int]:
    predecessors = {node: [] for node in edges}
    for node, targets in edges.items():
        for target in targets:
            predecessors[target].append(node)
    loops = compute_loopinfo(0, predecessors.__getitem__, edges.__getitem__)
    return DemandPlacementIndex.build(loops, edges.__getitem__)


def test_convex_hull_includes_paths_between_demands() -> None:
    # Demand 1 can reach demand 4 through 3. Putting a copy at each demand
    # would execute twice; the alternative entry at 2 needs its own copy.
    index = _index({0: (1, 2, 5), 1: (3,), 2: (4,), 3: (4,), 4: (), 5: ()})
    plan = index.plan([1, 4], PlacementBudget())
    assert plan is not None
    assert set(plan.covered) == {1, 3, 4}
    assert set(plan.sites) == {1, 2}


def test_loop_entries_and_irreducible_regions() -> None:
    index = _index({0: (1, 2, 5), 1: (3,), 2: (4,), 3: (4,), 4: (3, 5), 5: ()})
    plan = index.plan([4], PlacementBudget())
    assert plan is not None
    assert set(plan.covered) == {3, 4}
    assert set(plan.sites) == {1, 2}


def test_loop_scope_is_one_iteration() -> None:
    # Outer loop 1..5 with the inner loop 3..4, entered through 2. In one
    # iteration of the outer loop, the inner loop is a contracted component
    # entered from 2; the back edge 5->1 and the exit to 6 are left out.
    edges = {0: (1,), 1: (2,), 2: (3,), 3: (4,), 4: (3, 5), 5: (1, 6), 6: ()}
    predecessors: dict[int, list[int]] = {node: [] for node in edges}
    for node, targets in edges.items():
        for target in targets:
            predecessors[target].append(node)
    loops = compute_loopinfo(0, predecessors.__getitem__, edges.__getitem__)
    outer = loops.node2loop[1]
    index = DemandPlacementIndex.build(loops, edges.__getitem__, outer)
    assert index.entry == 1 and 0 not in index.component
    assert index.successors[5] == ()
    plan = index.plan([4], PlacementBudget())
    assert plan is not None
    assert set(plan.covered) == {3, 4}
    assert plan.sites == (2,)
    # Across the whole function the outer loop is one component.
    plan = DemandPlacementIndex.build(loops, edges.__getitem__).plan(
        [4], PlacementBudget()
    )
    assert plan is not None and plan.sites == (0,)


def test_parallel_edges_and_entry_demand() -> None:
    index = _index({0: (1, 1, 2), 1: (), 2: ()})
    plan = index.plan([1], PlacementBudget())
    assert plan is not None and plan.sites == (1,)
    plan = index.plan([0, 1], PlacementBudget())
    assert plan is not None and plan.sites == (0,)


def test_missing_critical_edge_site_declines() -> None:
    index = _index({0: (1, 2), 1: (3,), 2: (3, 4), 3: (), 4: ()})
    assert index.plan([1, 3], PlacementBudget()) is None


def test_limits_and_shared_fuel() -> None:
    index = _index({0: (1, 2, 3), 1: (), 2: (), 3: ()})
    assert index.plan([1, 2], PlacementBudget(max_sites=1)) is None
    assert index.plan([1, 2], PlacementBudget(per_query=1)) is None
    budget = PlacementBudget(remaining=100)
    assert index.plan([1, 2], budget) is not None
    assert 0 < budget.remaining < 100
    budget.remaining = 1
    assert index.plan([1, 2], budget) is None
    assert budget.remaining == 0


def test_all_small_dags_against_path_oracle() -> None:
    # Exhaust all four-node DAGs and demand subsets. Split every edge, so
    # every exact boundary has an existing insertion site. Enumerate all paths
    # to check demand coverage, no double execution, and the optimal event:
    # a path executes iff it visits the convex hull (computed independently
    # by enumerating paths between marked nodes).
    possible = list(combinations(range(4), 2))
    for mask in range(1 << len(possible)):
        edges: dict[int, tuple[int, ...]] = dict.fromkeys(range(4), ())
        for bit, (source, target) in enumerate(possible):
            if mask & (1 << bit):
                middle = 4 + bit
                edges[source] += (middle,)
                edges[middle] = (target,)
        index = _index(edges)
        paths: list[list[int]] = []
        stack = [[0]]
        while stack:
            path = stack.pop()
            if not edges[path[-1]]:
                paths.append(path)
            else:
                stack.extend([*path, succ] for succ in edges[path[-1]])
        for bits in range(1, 16):
            demands = {node for node in range(4) if bits & (1 << node)}
            if not demands <= index.component.keys():
                continue
            hull = set(demands)
            for path in paths:
                positions = [i for i, node in enumerate(path) if node in demands]
                if positions:
                    hull.update(path[positions[0] : positions[-1] + 1])
            plan = index.plan(sorted(demands), PlacementBudget())
            assert plan is not None
            assert set(plan.covered) == hull
            for path in paths:
                executions = 0
                for node in path:
                    executions += node in plan.sites
                    assert executions <= 1
                    if node in demands:
                        assert executions == 1
                assert bool(executions) == bool(hull.intersection(path))
