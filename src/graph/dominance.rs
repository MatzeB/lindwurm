use super::dfs::depth_first;
use super::{FnGraph, Graph, NodeKey, NodeTable};
use crate::hash::HashMap;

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
pub struct DominatorTree<N: NodeKey> {
    pub root: N,
    nodes: N::Table<DomTreeNode<N>>,
    pub preorder: Vec<N>,
}

impl<N: NodeKey> DominatorTree<N> {
    pub fn is_reachable(&self, node: N) -> bool {
        self.nodes.contains_key(&node)
    }
    /// The tree's node for `node`. Panics for unreachable nodes, matching the Python API's
    /// KeyError policy.
    pub fn node(&self, node: N) -> &DomTreeNode<N> {
        self.nodes.get(&node).expect("a reachable node")
    }
    /// The number of reachable nodes.
    pub fn len(&self) -> usize {
        self.nodes.len()
    }
    pub fn is_empty(&self) -> bool {
        self.nodes.is_empty()
    }
    /// The reachable nodes, in the tree's preorder.
    pub fn reachable(&self) -> impl Iterator<Item = N> + '_ {
        self.preorder.iter().copied()
    }
    pub fn immediate_dominator(&self, node: N) -> Option<N> {
        self.node(node).idom
    }
    pub fn depth(&self, node: N) -> usize {
        self.node(node).depth
    }
    pub fn children(&self, node: N) -> &[N] {
        &self.node(node).children
    }
    /// Panics for unreachable nodes, matching the Python API's KeyError policy.
    pub fn dominates(&self, a: N, b: N) -> bool {
        let a = self.node(a);
        let b = self.node(b);
        a.pre <= b.pre && b.pre <= a.last
    }
    pub fn strictly_dominates(&self, a: N, b: N) -> bool {
        a != b && self.dominates(a, b)
    }
    /// The deepest node that dominates both: the first dominator of `a` that dominates `b`,
    /// found walking up from `a` alone. A fold over many nodes that passes its running result as
    /// `a` walks each level once.
    pub fn nearest_common_dominator(&self, mut a: N, b: N) -> N {
        while !self.dominates(a, b) {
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
pub fn compute_dominator_tree<N: NodeKey, I, J>(
    entry: N,
    predecessors: impl Fn(N) -> I,
    successors: impl Fn(N) -> J,
) -> DominatorTree<N>
where
    I: IntoIterator<Item = N>,
    J: IntoIterator<Item = N>,
{
    dominator_tree(&FnGraph::new(predecessors, successors), entry)
}

/// [`compute_dominator_tree`] of a [`Graph`].
pub fn dominator_tree<G: Graph>(graph: &G, entry: G::Node) -> DominatorTree<G::Node> {
    // Preorder numbers and the DFS tree's parents, by number.
    let mut number: <G::Node as NodeKey>::Table<usize> = Default::default();
    number.insert(entry, 0);
    let mut parent = vec![0];
    let order = depth_first(
        [entry],
        |n| graph.successors(n),
        |above, below| {
            let above = number.get(&above).copied().expect("a numbered node");
            number.insert(below, parent.len());
            parent.push(above);
        },
        |_| {},
    );
    let count = order.len();
    let mut semi: Vec<_> = (0..count).collect();
    let mut label = semi.clone();
    let mut ancestor = vec![None; count];
    let mut idom = vec![0; count];
    let mut buckets = vec![Vec::new(); count];
    for w in (1..count).rev() {
        for pred in graph.predecessors(order[w]) {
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
    // The tree by preorder number, then its own preorder with each subtree's last number.
    let mut children: Vec<Vec<usize>> = vec![Vec::new(); count];
    let mut depth = vec![0; count];
    for i in 1..count {
        depth[i] = depth[idom[i]] + 1;
        children[idom[i]].push(i);
    }
    let mut pre = vec![0; count];
    let mut last = vec![0; count];
    let mut preorder = vec![entry];
    let mut stack = vec![(0, 0)];
    while let Some((n, next)) = stack.last_mut() {
        if let Some(&child) = children[*n].get(*next) {
            *next += 1;
            pre[child] = preorder.len();
            preorder.push(order[child]);
            stack.push((child, 0));
        } else {
            last[*n] = preorder.len() - 1;
            stack.pop();
        }
    }
    let mut nodes: <G::Node as NodeKey>::Table<DomTreeNode<G::Node>> = Default::default();
    for i in 0..count {
        nodes.insert(
            order[i],
            DomTreeNode {
                node: order[i],
                idom: (i != 0).then(|| order[idom[i]]),
                children: children[i].iter().map(|&c| order[c]).collect(),
                depth: depth[i],
                pre: pre[i],
                last: last[i],
            },
        );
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
pub fn dominance_frontiers<N: NodeKey, I: IntoIterator<Item = N>>(
    tree: &DominatorTree<N>,
    predecessors: impl Fn(N) -> I,
) -> HashMap<N, Vec<N>> {
    let mut frontiers: HashMap<N, Vec<N>> =
        tree.preorder.iter().map(|&n| (n, Vec::new())).collect();
    for &join in &tree.preorder {
        let stop = tree.node(join).idom;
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
                // The walks of one join follow each other, so only the last can be this one.
                if frontier.last() != Some(&join) {
                    frontier.push(join);
                }
                runner = tree.node(node).idom;
            }
        }
    }
    frontiers
}
