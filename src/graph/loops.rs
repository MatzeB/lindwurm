use super::NodeKey;
use super::dfs::pre_and_postorder;
use crate::hash::{HashMap, HashSet};
use std::hash::Hash;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct LoopId(pub usize);
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Member<N> {
    Node(N),
    Loop(LoopId),
}
#[derive(Debug)]
pub struct Loop<N> {
    pub depth: usize,
    pub parent: Option<LoopId>,
    pub members: Vec<Member<N>>,
}
#[derive(Debug)]
pub struct LoopInfo<N> {
    pub root: LoopId,
    pub loops: Vec<Loop<N>>,
    pub node_to_loop: HashMap<N, LoopId>,
    /// The nodes in the order they were put into `node_to_loop` (Python's dict order).
    pub order: Vec<N>,
}
impl<N: Copy> LoopInfo<N> {
    pub fn header(&self, id: LoopId) -> N {
        match self.loops[id.0].members[0] {
            Member::Node(n) => n,
            _ => unreachable!(),
        }
    }
    pub fn nodes_in(&self, id: LoopId) -> Vec<N> {
        let mut out = Vec::new();
        let mut work = self.loops[id.0].members.clone();
        work.reverse();
        while let Some(m) = work.pop() {
            match m {
                Member::Node(n) => out.push(n),
                Member::Loop(l) => work.extend(self.loops[l.0].members.iter().rev().copied()),
            }
        }
        out
    }
}

/// Kosaraju on an induced subgraph, returning components and members in DFS order.
pub(crate) fn components<N: NodeKey>(
    nodes: &[N],
    preds: &HashMap<N, Vec<N>>,
    succs: &HashMap<N, Vec<N>>,
) -> Vec<Vec<N>> {
    let allowed: HashSet<_> = nodes.iter().copied().collect();
    let (_, post) = pre_and_postorder(nodes.iter().copied(), |n| {
        succs[&n].iter().copied().filter(|s| allowed.contains(s))
    });
    let mut mapping = HashMap::default();
    let mut next = 0;
    for node in post.into_iter().rev() {
        if mapping.contains_key(&node) {
            continue;
        }
        mapping.insert(node, next);
        let mut work = vec![node];
        while let Some(n) = work.pop() {
            for &p in &preds[&n] {
                if allowed.contains(&p) && !mapping.contains_key(&p) {
                    mapping.insert(p, next);
                    work.push(p);
                }
            }
        }
        next += 1;
    }
    let mut result: Vec<Vec<N>> = Vec::new();
    let mut renumber = HashMap::default();
    for &node in nodes {
        let i = *renumber.entry(mapping[&node]).or_insert_with(|| {
            result.push(Vec::new());
            result.len() - 1
        });
        result[i].push(node);
    }
    result
}

/// Nested cyclic SCCs, including irreducible loops, using the Python header-removal model.
/// Requires a dedicated entry without predecessors. O(D * (V + E)), iterative.
pub fn compute_loopinfo<N: NodeKey, I, J>(
    entry: N,
    predecessors: impl Fn(N) -> I,
    successors: impl Fn(N) -> J,
) -> LoopInfo<N>
where
    I: IntoIterator<Item = N>,
    J: IntoIterator<Item = N>,
{
    assert!(
        predecessors(entry).into_iter().next().is_none(),
        "loop entry must have no predecessors"
    );
    let (nodes, _) = pre_and_postorder([entry], &successors);
    let preds = nodes
        .iter()
        .map(|&n| (n, predecessors(n).into_iter().collect()))
        .collect();
    let succs: HashMap<_, Vec<_>> = nodes
        .iter()
        .map(|&n| (n, successors(n).into_iter().collect()))
        .collect();
    let root = LoopId(0);
    let mut info = LoopInfo {
        root,
        loops: vec![Loop {
            depth: 0,
            parent: None,
            members: Vec::new(),
        }],
        node_to_loop: HashMap::default(),
        order: Vec::new(),
    };
    let mut work = vec![(root, nodes)];
    while let Some((parent, remaining)) = work.pop() {
        for mut component in components(&remaining, &preds, &succs) {
            let header = component[0];
            if component.len() == 1 && !succs[&header].contains(&header) {
                info.loops[parent.0].members.push(Member::Node(header));
                info.node_to_loop.insert(header, parent);
                info.order.push(header);
            } else {
                let id = LoopId(info.loops.len());
                info.loops.push(Loop {
                    depth: info.loops[parent.0].depth + 1,
                    parent: Some(parent),
                    members: vec![Member::Node(header)],
                });
                info.loops[parent.0].members.push(Member::Loop(id));
                info.node_to_loop.insert(header, id);
                info.order.push(header);
                component.remove(0);
                work.push((id, component));
            }
        }
    }
    info
}
