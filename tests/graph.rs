use llparse::graph::{
    demand_placement::{DemandPlacementIndex, PlacementBudget},
    dfs, dominance, loops, min_cut,
};
use std::collections::BTreeSet;

fn predecessors(edges: &[Vec<usize>]) -> Vec<Vec<usize>> {
    let mut preds = vec![Vec::new(); edges.len()];
    for (a, targets) in edges.iter().enumerate() {
        for &b in targets {
            preds[b].push(a);
        }
    }
    preds
}
fn reachable(edges: &[Vec<usize>], without: Option<usize>) -> BTreeSet<usize> {
    let mut seen = BTreeSet::new();
    let mut work = vec![0];
    while let Some(n) = work.pop() {
        if Some(n) != without && seen.insert(n) {
            work.extend(&edges[n]);
        }
    }
    seen
}
#[test]
fn dfs_order_cycles_and_overlapping_roots() {
    let edges = [vec![1, 2], vec![3], vec![3], vec![1], vec![4]];
    let (pre, post) = dfs::pre_and_postorder([0, 1, 4, 4], |n| edges[n].clone());
    assert_eq!(pre, [0, 1, 3, 2, 4]);
    assert_eq!(post, [3, 1, 2, 0, 4]);
}
#[test]
fn dominators_match_vertex_removal_for_every_four_node_graph() {
    let pairs: Vec<_> = (0..4)
        .flat_map(|a| (0..4).filter(move |&b| a != b).map(move |b| (a, b)))
        .collect();
    for bits in 0..1 << pairs.len() {
        let mut edges = vec![Vec::new(); 4];
        for (bit, &(a, b)) in pairs.iter().enumerate() {
            if bits & (1 << bit) != 0 {
                edges[a].push(b);
            }
        }
        let preds = predecessors(&edges);
        let reachable = reachable(&edges, None);
        let dom = dominance::compute_dominator_tree(0, |n| preds[n].clone(), |n| edges[n].clone());
        assert_eq!(
            dom.nodes.keys().copied().collect::<BTreeSet<_>>(),
            reachable
        );
        let dominators: Vec<BTreeSet<_>> = (0..4)
            .map(|n| {
                reachable
                    .iter()
                    .copied()
                    .filter(|&d| !self::reachable(&edges, Some(d)).contains(&n))
                    .collect()
            })
            .collect();
        for &n in &reachable {
            assert_eq!(dom.depth(n), dominators[n].len() - 1);
            for &d in &reachable {
                assert_eq!(
                    dom.dominates(d, n),
                    dominators[n].contains(&d),
                    "graph mask {bits}, {d} -> {n}"
                );
            }
            if n == 0 {
                assert_eq!(dom.immediate_dominator(n), None);
            } else {
                let idom = dom.immediate_dominator(n).unwrap();
                assert_eq!(
                    dominators[idom],
                    dominators[n]
                        .difference(&BTreeSet::from([n]))
                        .copied()
                        .collect()
                );
            }
            for &other in &reachable {
                let common = dom.nearest_common_dominator(n, other);
                assert_eq!(
                    dominators[common],
                    dominators[n]
                        .intersection(&dominators[other])
                        .copied()
                        .collect()
                );
            }
        }
    }
}
#[test]
fn nested_and_irreducible_loops() {
    let edges = vec![vec![1], vec![2, 5], vec![3], vec![2, 4], vec![1], vec![]];
    let preds = predecessors(&edges);
    let info = loops::compute_loopinfo(0, |n| preds[n].clone(), |n| edges[n].clone());
    let outer = info.node_to_loop[&1];
    let inner = info.node_to_loop[&2];
    assert_eq!(info.loops[outer.0].depth, 1);
    assert_eq!(info.loops[inner.0].parent, Some(outer));
    assert_eq!(info.loops[inner.0].depth, 2);
    assert_eq!(info.node_to_loop[&3], inner);
    assert_eq!(info.node_to_loop[&4], outer);
    assert_eq!(
        info.nodes_in(outer).into_iter().collect::<BTreeSet<_>>(),
        BTreeSet::from([1, 2, 3, 4])
    );
    let edges = vec![vec![1, 2], vec![2], vec![1, 2, 3], vec![], vec![4, 2]];
    let preds = predecessors(&edges);
    let info = loops::compute_loopinfo(0, |n| preds[n].clone(), |n| edges[n].clone());
    assert!(!info.node_to_loop.contains_key(&4));
    assert_eq!(info.loops[info.node_to_loop[&1].0].depth, 1);
    assert_eq!(info.loops[info.node_to_loop[&2].0].depth, 2);
}
#[test]
fn deep_graph_algorithms_do_not_recurse() {
    let n = 10_000;
    let mut edges: Vec<_> = (0..n)
        .map(|i| if i + 1 < n { vec![i + 1] } else { vec![1] })
        .collect();
    let preds = predecessors(&edges);
    let info = loops::compute_loopinfo(0, |i| preds[i].clone(), |i| edges[i].clone());
    assert_eq!(info.loops.len(), 2);
    assert_eq!(info.node_to_loop.len(), n);
    let dom = dominance::compute_dominator_tree(0, |i| preds[i].clone(), |i| edges[i].clone());
    assert_eq!(dom.depth(n - 1), n - 1);
    assert_eq!(dom.immediate_dominator(n - 1), Some(n - 2));
    edges[n - 1] = vec![];
    assert_eq!(dfs::postorder([0], |i| edges[i].clone()).len(), n);
}
fn partition_cost(mask: usize, costs: &[(u64, u64)], pairs: &[(usize, usize, u64)]) -> u64 {
    costs
        .iter()
        .enumerate()
        .map(|(i, &(a, b))| if mask & (1 << i) == 0 { a } else { b })
        .sum::<u64>()
        + pairs
            .iter()
            .filter(|&&(a, b, _)| mask & (1 << a) == 0 && mask & (1 << b) != 0)
            .map(|&(_, _, c)| c)
            .sum::<u64>()
}
#[test]
fn minimum_cut_matches_enumeration_including_tie_policy() {
    // Deterministic varied costs; exhaustive partition oracle is independent of flow.
    let mut seed = 7u64;
    for _ in 0..256 {
        let mut next = || {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
            (seed >> 32) % 8
        };
        let costs: Vec<_> = (0..5).map(|_| (next(), next())).collect();
        let pairs: Vec<_> = (0..5)
            .flat_map(|a| (0..5).filter(move |&b| a != b).map(move |b| (a, b)))
            .map(|(a, b)| (a, b, next()))
            .collect();
        let best = (0..32)
            .map(|m| partition_cost(m, &costs, &pairs))
            .min()
            .unwrap();
        let minimal = (0..32)
            .filter(|&m| partition_cost(m, &costs, &pairs) == best)
            .fold(31, |a, b| a & b);
        let actual = min_cut::second_side(&costs, &pairs);
        let mask = actual.iter().fold(0, |m, &i| m | (1 << i));
        assert_eq!(mask, minimal);
    }
    assert!(min_cut::second_side(&[(0, 0), (0, 0)], &[]).is_empty());
    assert_eq!(
        min_cut::second_side(&[(min_cut::INFINITE, 0), (0, min_cut::INFINITE)], &[]),
        BTreeSet::from([0])
    );
}
#[test]
fn demand_hulls_loops_and_budgets() {
    let edges = vec![vec![1, 2, 5], vec![3], vec![4], vec![4], vec![], vec![]];
    let preds = predecessors(&edges);
    let loops = loops::compute_loopinfo(0, |n| preds[n].clone(), |n| edges[n].clone());
    let index = DemandPlacementIndex::build(&loops, |n| edges[n].clone(), None);
    let plan = index.plan([1, 4], &mut PlacementBudget::default()).unwrap();
    assert_eq!(
        plan.covered.into_iter().collect::<BTreeSet<_>>(),
        BTreeSet::from([1, 3, 4])
    );
    assert_eq!(
        plan.sites.into_iter().collect::<BTreeSet<_>>(),
        BTreeSet::from([1, 2])
    );
    let mut budget = PlacementBudget {
        max_sites: 1,
        ..Default::default()
    };
    assert!(index.plan([1, 4], &mut budget).is_none());
    let mut budget = PlacementBudget {
        remaining: 1,
        ..Default::default()
    };
    assert!(index.plan([1, 4], &mut budget).is_none());
    assert_eq!(budget.remaining, 0);
    let edges = vec![
        vec![1],
        vec![2],
        vec![3],
        vec![4],
        vec![3, 5],
        vec![1, 6],
        vec![],
    ];
    let preds = predecessors(&edges);
    let loops = loops::compute_loopinfo(0, |n| preds[n].clone(), |n| edges[n].clone());
    let index =
        DemandPlacementIndex::build(&loops, |n| edges[n].clone(), Some(loops.node_to_loop[&1]));
    assert_eq!(
        index
            .plan([4], &mut PlacementBudget::default())
            .unwrap()
            .sites,
        [2]
    );
    let index = DemandPlacementIndex::build(&loops, |n| edges[n].clone(), None);
    assert_eq!(
        index
            .plan([4], &mut PlacementBudget::default())
            .unwrap()
            .sites,
        [0]
    );
}
