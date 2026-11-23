use super::dfs::pre_and_postorder;
use std::collections::HashMap;
use std::hash::Hash;

#[derive(Clone, Debug)]
pub struct DomTreeNode<N> {
    pub node: N,
    pub idom: Option<N>,
    pub children: Vec<N>,
    pub depth: usize,
    pub pre: usize,
    pub last: usize,
}

#[derive(Clone, Debug)]
pub struct DominatorTree<N> {
    pub root: N,
    pub nodes: HashMap<N, DomTreeNode<N>>,
    pub preorder: Vec<N>,
}

impl<N: Copy + Eq + Hash> DominatorTree<N> {
    pub fn is_reachable(&self, node: N) -> bool {
        self.nodes.contains_key(&node)
    }
    pub fn immediate_dominator(&self, node: N) -> Option<N> {
        self.nodes[&node].idom
    }
    pub fn depth(&self, node: N) -> usize {
        self.nodes[&node].depth
    }
    pub fn children(&self, node: N) -> &[N] {
        &self.nodes[&node].children
    }
    /// Panics for unreachable nodes, matching the Python API's KeyError policy.
    pub fn dominates(&self, a: N, b: N) -> bool {
        let a = &self.nodes[&a];
        let b = &self.nodes[&b];
        a.pre <= b.pre && b.pre <= a.last
    }
    pub fn strictly_dominates(&self, a: N, b: N) -> bool {
        a != b && self.dominates(a, b)
    }
    pub fn nearest_common_dominator(&self, mut a: N, mut b: N) -> N {
        while a != b {
            if self.depth(a) < self.depth(b) {
                std::mem::swap(&mut a, &mut b);
            }
            a = self.immediate_dominator(a).unwrap();
        }
        a
    }
}

fn evaluate(
    v: usize,
    ancestor: &mut [Option<usize>],
    label: &mut [usize],
    semi: &[usize],
) -> usize {
    if ancestor[v].is_none() {
        return v;
    }
    let mut path = Vec::new();
    let mut top = v;
    while let Some(above) = ancestor[top] {
        if ancestor[above].is_none() {
            break;
        }
        path.push(top);
        top = above;
    }
    for node in path.into_iter().rev() {
        let above = ancestor[node].unwrap();
        if semi[label[above]] < semi[label[node]] {
            label[node] = label[above];
        }
        ancestor[node] = ancestor[above];
    }
    label[v]
}

/// Lengauer–Tarjan with path compression (O(E log V)); no recursive traversals.
pub fn compute_dominator_tree<N: Copy + Eq + Hash>(
    entry: N,
    predecessors: impl Fn(N) -> Vec<N>,
    successors: impl Fn(N) -> Vec<N>,
) -> DominatorTree<N> {
    let (order, _) = pre_and_postorder([entry], &successors);
    let count = order.len();
    let number: HashMap<_, _> = order.iter().enumerate().map(|(i, &n)| (n, i)).collect();
    // Reconstruct DFS parents in the same traversal order.
    let mut parent = vec![0; count];
    let mut visited = vec![false; count];
    visited[0] = true;
    let mut stack = vec![(0, successors(entry).into_iter())];
    while let Some((p, iter)) = stack.last_mut() {
        if let Some(n) = iter.next() {
            let i = number[&n];
            if !visited[i] {
                visited[i] = true;
                parent[i] = *p;
                stack.push((i, successors(n).into_iter()));
            }
        } else {
            stack.pop();
        }
    }
    let mut semi: Vec<_> = (0..count).collect();
    let mut label = semi.clone();
    let mut ancestor = vec![None; count];
    let mut idom = vec![0; count];
    let mut buckets = vec![Vec::new(); count];
    for w in (1..count).rev() {
        for pred in predecessors(order[w]) {
            if let Some(&v) = number.get(&pred) {
                let candidate = semi[evaluate(v, &mut ancestor, &mut label, &semi)];
                semi[w] = semi[w].min(candidate);
            }
        }
        buckets[semi[w]].push(w);
        let above = parent[w];
        ancestor[w] = Some(above);
        for v in std::mem::take(&mut buckets[above]) {
            let u = evaluate(v, &mut ancestor, &mut label, &semi);
            idom[v] = if semi[u] < semi[v] { u } else { above };
        }
    }
    for w in 1..count {
        if idom[w] != semi[w] {
            idom[w] = idom[idom[w]];
        }
    }
    let mut nodes: HashMap<_, _> = order
        .iter()
        .map(|&node| {
            (
                node,
                DomTreeNode {
                    node,
                    idom: None,
                    children: Vec::new(),
                    depth: 0,
                    pre: 0,
                    last: 0,
                },
            )
        })
        .collect();
    for i in 1..count {
        let p = order[idom[i]];
        let depth = nodes[&p].depth + 1;
        let info = nodes.get_mut(&order[i]).unwrap();
        info.idom = Some(p);
        info.depth = depth;
        nodes.get_mut(&p).unwrap().children.push(order[i]);
    }
    let mut preorder = vec![entry];
    let mut stack = vec![(entry, nodes[&entry].children.clone().into_iter())];
    while let Some((n, iter)) = stack.last_mut() {
        if let Some(child) = iter.next() {
            nodes.get_mut(&child).unwrap().pre = preorder.len();
            preorder.push(child);
            stack.push((child, nodes[&child].children.clone().into_iter()));
        } else {
            nodes.get_mut(n).unwrap().last = preorder.len() - 1;
            stack.pop();
        }
    }
    DominatorTree {
        root: entry,
        nodes,
        preorder,
    }
}

/// The dominance frontier of each node of `tree`: the nodes where its dominance ends, which it
/// does not strictly dominate but one of whose predecessors it dominates (Python
/// `dominance_frontiers`). Cooper, Harvey and Kennedy's walk: from each predecessor of a node up
/// the tree to the node's immediate dominator. Frontiers are ordered by when the walk finds them,
/// the nodes in the tree's preorder; unreachable predecessors are ignored.
pub fn dominance_frontiers<N: Copy + Eq + Hash>(
    tree: &DominatorTree<N>,
    predecessors: impl Fn(N) -> Vec<N>,
) -> HashMap<N, Vec<N>> {
    let mut frontiers: HashMap<N, Vec<N>> =
        tree.preorder.iter().map(|&n| (n, Vec::new())).collect();
    for &join in &tree.preorder {
        let stop = tree.nodes[&join].idom;
        for source in predecessors(join) {
            if !tree.is_reachable(source) {
                continue;
            }
            let mut runner = Some(source);
            while let Some(node) = runner {
                if Some(node) == stop {
                    break;
                }
                let frontier = frontiers.get_mut(&node).expect("a node of the tree");
                if !frontier.contains(&join) {
                    frontier.push(join);
                }
                runner = tree.nodes[&node].idom;
            }
        }
    }
    frontiers
}
