use super::dfs::pre_and_postorder;
use super::{NodeKey, NodeTable};
use crate::hash::{HashMap, HashSet};
use std::hash::Hash;
use std::rc::Rc;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct LoopId(pub usize);
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Member<N> {
    Node(N),
    Loop(LoopId),
}
#[derive(Debug)]
#[cfg_attr(test, derive(PartialEq))]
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

/// The ancestor immediately below the root for every loop. The root maps
/// to itself. Fill parents before children without recursing on loop depth.
pub fn outermost_loops<N>(info: &LoopInfo<N>) -> Vec<LoopId> {
    let mut result = vec![info.root; info.loops.len()];
    let mut worklist = vec![info.root];
    while let Some(parent) = worklist.pop() {
        for member in &info.loops[parent.0].members {
            if let Member::Loop(child) = *member {
                result[child.0] = if parent == info.root {
                    child
                } else {
                    result[parent.0]
                };
                worklist.push(child);
            }
        }
    }
    result
}

struct LoopOrder<N: NodeKey> {
    blocks: Vec<N>,
    positions: N::Table<usize>,
}

/// All loops share one block order. Copying a region shares the underlying blocks.
#[derive(Clone)]
pub struct LoopRegion<N: NodeKey> {
    order: Rc<LoopOrder<N>>,
    range: std::ops::Range<usize>,
}

impl<N: NodeKey> LoopRegion<N> {
    pub fn start(&self) -> usize {
        self.range.start
    }

    pub fn position(&self, block: &N) -> Option<usize> {
        self.order
            .positions
            .get(block)
            .copied()
            .filter(|pos| self.range.contains(pos))
    }

    pub fn contains(&self, block: &N) -> bool {
        self.position(block).is_some()
    }

    pub fn blocks(&self) -> &[N] {
        &self.order.blocks[self.range.clone()]
    }

    pub fn iter(&self) -> impl Iterator<Item = N> + '_ {
        self.blocks().iter().copied()
    }

    pub fn occurrences<'a>(&self, sites: &'a [usize]) -> &'a [usize] {
        let start = sites.partition_point(|&pos| pos < self.range.start);
        let rest = &sites[start..];
        &rest[..rest.partition_point(|&pos| pos < self.range.end)]
    }

    pub fn block_at(&self, index: usize) -> N {
        debug_assert!(self.range.contains(&index));
        self.order.blocks[index]
    }

    pub fn has_occurrence(&self, sites: &[usize]) -> bool {
        let start = sites.partition_point(|&pos| pos < self.range.start);
        sites.get(start).is_some_and(|&pos| pos < self.range.end)
    }
}

/// Flatten the loop tree once. Close regions in postorder so that child summaries
/// are ready when the parent is visited, including siblings in their original order.
pub fn loop_regions<N: NodeKey>(info: &LoopInfo<N>) -> LoopRegions<N> {
    loop_regions_by(info, |members| members.iter())
}

/// Reorder the direct members while keeping each child in one interval.
pub(super) fn loop_regions_by<'a, N: NodeKey, I: Iterator<Item = &'a Member<N>>>(
    info: &'a LoopInfo<N>,
    member_order: impl Fn(&'a [Member<N>]) -> I,
) -> LoopRegions<N> {
    let mut blocks = Vec::with_capacity(info.order.len());
    let mut positions = N::Table::default();
    let mut intervals = vec![0..0; info.loops.len()];
    let mut postorder = Vec::with_capacity(info.loops.len());
    let mut stack = vec![(info.root, 0, member_order(&info.loops[info.root.0].members))];
    while let Some((id, start, members)) = stack.last_mut() {
        match members.next() {
            Some(Member::Node(block)) => {
                positions.insert(*block, blocks.len());
                blocks.push(*block);
            }
            Some(Member::Loop(child)) => {
                stack.push((
                    *child,
                    blocks.len(),
                    member_order(&info.loops[child.0].members),
                ));
            }
            None => {
                intervals[id.0] = *start..blocks.len();
                postorder.push(*id);
                stack.pop();
            }
        }
    }
    let order = Rc::new(LoopOrder { blocks, positions });
    let regions = intervals
        .into_iter()
        .map(|range| LoopRegion {
            order: Rc::clone(&order),
            range,
        })
        .collect();
    LoopRegions { regions, postorder }
}

/// Intervals indexed by loop id, visited in postorder (root last).
#[derive(Clone)]
pub struct LoopRegions<N: NodeKey> {
    regions: Vec<LoopRegion<N>>,
    pub postorder: Vec<LoopId>,
}

impl<N: NodeKey> Default for LoopRegions<N> {
    fn default() -> Self {
        Self {
            regions: Vec::new(),
            postorder: Vec::new(),
        }
    }
}

impl<N: NodeKey> std::ops::Index<&LoopId> for LoopRegions<N> {
    type Output = LoopRegion<N>;
    fn index(&self, id: &LoopId) -> &Self::Output {
        &self.regions[id.0]
    }
}

/// An interval has a boundary edge if an adjacent position falls outside it.
/// When ignoring edges at the header, still include them in the parent's bounds.
pub fn loops_with_boundary_edges<N: NodeKey, I: IntoIterator<Item = N>>(
    info: &LoopInfo<N>,
    regions: &LoopRegions<N>,
    adjacent: impl Fn(N) -> I,
    exclude_header: bool,
) -> HashSet<LoopId> {
    let mut bounds = vec![(usize::MAX, 0); info.loops.len()];
    let mut result = HashSet::default();
    for &id in &regions.postorder {
        let region = &regions[&id];
        let mut low = usize::MAX;
        let mut high = 0;
        let include = |node, low: &mut usize, high: &mut usize| {
            for neighbor in adjacent(node) {
                // An unreachable predecessor is outside every interval.
                let index = region
                    .order
                    .positions
                    .get(&neighbor)
                    .copied()
                    .unwrap_or(usize::MAX);
                *low = (*low).min(index);
                *high = (*high).max(index);
            }
        };
        for member in &info.loops[id.0].members[usize::from(exclude_header)..] {
            match *member {
                Member::Loop(child) => {
                    let (start, end) = bounds[child.0];
                    low = low.min(start);
                    high = high.max(end);
                }
                Member::Node(node) => include(node, &mut low, &mut high),
            }
        }
        if low < region.range.start || high >= region.range.end {
            result.insert(id);
        }
        if exclude_header {
            include(info.header(id), &mut low, &mut high);
        }
        bounds[id.0] = (low, high);
    }
    result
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

/// DFS parents and heavy-path heads indexed by preorder.
fn tree_paths(post: &[usize]) -> (Vec<usize>, Vec<usize>) {
    let n = post.len();
    let mut parents = vec![0; n];
    let mut stack = vec![0];
    for node in 1..n {
        while post[*stack.last().unwrap()] < post[node] {
            stack.pop();
        }
        parents[node] = *stack.last().unwrap();
        stack.push(node);
    }

    let mut largest = vec![0; n];
    let mut sizes = vec![1usize; n];
    for node in (1..n).rev() {
        let parent = parents[node];
        sizes[parent] += sizes[node];
        let child = largest[parent];
        if child == 0 || sizes[child] < sizes[node] {
            largest[parent] = node;
        }
    }
    let mut heads: Vec<_> = (0..n).collect();
    for node in 1..n {
        let parent = parents[node];
        if largest[parent] == node {
            heads[node] = heads[parent];
        }
    }
    (parents, heads)
}

fn common_ancestor(mut a: usize, mut b: usize, parents: &[usize], heads: &[usize]) -> usize {
    while heads[a] != heads[b] {
        // The later path head in preorder cannot be an ancestor of the earlier one.
        if heads[a] > heads[b] {
            a = parents[heads[a]];
        } else {
            b = parents[heads[b]];
        }
    }
    a.min(b)
}

fn component(representative: &mut [usize], mut node: usize) -> usize {
    while representative[node] != node {
        let parent = representative[node];
        representative[node] = representative[parent];
        node = parent;
    }
    node
}

/// The synthetic root has index n. Each cyclic component is represented by its header.
fn loop_headers(targets: &[Vec<usize>], post: &[usize]) -> (Vec<usize>, Vec<bool>) {
    let n = post.len();
    let (parents, heads) = tree_paths(post);
    let mut edges = vec![Vec::new(); n];
    let mut is_header = vec![false; n];
    for (source, destinations) in targets.iter().enumerate() {
        for &dest in destinations {
            if source == dest {
                is_header[source] = true;
            } else {
                edges[common_ancestor(source, dest, &parents, &heads)].push((source, dest));
            }
        }
    }
    let mut enclosing = vec![n; n];
    let mut representative: Vec<_> = (0..n).collect();
    let mut incoming = vec![Vec::new(); n];
    let mut pending = Vec::new();
    for header in (0..n).rev() {
        // An edge becomes internal to the DFS subtree at its endpoints' common ancestor.
        for &(source, dest) in &edges[header] {
            incoming[component(&mut representative, dest)].push(source);
        }
        // Tree edges reach all descendants. A reverse walk finds exactly those that
        // reach the header too. Each active edge is consumed by just one such walk.
        pending.append(&mut incoming[header]);
        while let Some(node) = pending.pop() {
            let source = component(&mut representative, node);
            if source != header {
                is_header[header] = true;
                enclosing[source] = header;
                representative[source] = header;
                pending.append(&mut incoming[source]);
            }
        }
    }
    (enclosing, is_header)
}

/// Nested cyclic SCCs, including irreducible loops, in DFS header-removal order.
/// Heavy paths locate common ancestors in O(log V) time. Space is O(V + E).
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
    let (nodes, postorder) = pre_and_postorder([entry], &successors);
    let n = nodes.len();
    let number: HashMap<_, _> = nodes
        .iter()
        .enumerate()
        .map(|(i, &node)| (node, i))
        .collect();
    let targets: Vec<Vec<_>> = nodes
        .iter()
        .map(|&node| {
            successors(node)
                .into_iter()
                .map(|dest| number[&dest])
                .collect()
        })
        .collect();
    let mut post = vec![0; n];
    for (index, node) in postorder.into_iter().enumerate() {
        post[number[&node]] = index;
    }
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
    if targets
        .iter()
        .enumerate()
        .all(|(src, edges)| edges.iter().all(|&dest| post[dest] < post[src]))
    {
        info.loops[root.0]
            .members
            .extend(nodes.iter().copied().map(Member::Node));
        info.node_to_loop
            .extend(nodes.iter().map(|&node| (node, root)));
        info.order = nodes;
        return info;
    }

    let (enclosing, is_header) = loop_headers(&targets, &post);
    let mut members = vec![Vec::new(); n + 1];
    for (node, parent) in enclosing.into_iter().enumerate() {
        members[parent].push(node);
    }
    // Direct members follow preorder. Visit sibling scopes last to first to preserve
    // loop numbering and the insertion order of the node-to-loop map.
    let mut work = vec![(root, n)];
    while let Some((parent, header)) = work.pop() {
        for &index in &members[header] {
            let node = nodes[index];
            let id = if is_header[index] {
                let id = LoopId(info.loops.len());
                info.loops.push(Loop {
                    depth: info.loops[parent.0].depth + 1,
                    parent: Some(parent),
                    members: vec![Member::Node(node)],
                });
                info.loops[parent.0].members.push(Member::Loop(id));
                work.push((id, index));
                id
            } else {
                info.loops[parent.0].members.push(Member::Node(node));
                parent
            };
            info.node_to_loop.insert(node, id);
            info.order.push(node);
        }
    }
    info
}

#[cfg(test)]
mod tests {
    use super::*;

    // Original repeated SCC decomposition, independent of heavy paths and contraction.
    fn reference<N: NodeKey, I, J>(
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
    fn check(graph: &[Vec<usize>]) -> LoopInfo<usize> {
        let mut preds = vec![Vec::new(); graph.len()];
        for (src, edges) in graph.iter().enumerate() {
            for &dest in edges {
                preds[dest].push(src);
            }
        }
        let successors = |n: usize| graph[n].iter().copied();
        let predecessors = |n: usize| preds[n].iter().copied();
        let expected = reference(0, predecessors, successors);
        let actual = compute_loopinfo(0, predecessors, successors);
        assert_eq!(actual.root, expected.root);
        assert_eq!(actual.loops, expected.loops, "{graph:?}");
        assert_eq!(actual.node_to_loop, expected.node_to_loop);
        assert_eq!(actual.order, expected.order);
        let regions = loop_regions(&actual);
        assert_eq!(regions.postorder.last(), Some(&actual.root));
        let open = loops_with_boundary_edges(&actual, &regions, successors, false);
        let entered = loops_with_boundary_edges(&actual, &regions, predecessors, true);
        let mut seen = HashSet::default();
        for &id in &regions.postorder {
            let nodes = expected.nodes_in(id);
            assert_eq!(regions[&id].blocks(), nodes);
            assert!(actual.loops[id.0].members.iter().all(|m| match m {
                Member::Loop(child) => seen.contains(child),
                Member::Node(_) => true,
            }));
            assert!(seen.insert(id));
            assert_eq!(
                open.contains(&id),
                nodes
                    .iter()
                    .any(|&n| successors(n).any(|t| !nodes.contains(&t)))
            );
            assert_eq!(
                entered.contains(&id),
                nodes[1..]
                    .iter()
                    .any(|&n| predecessors(n).any(|t| !nodes.contains(&t)))
            );
        }
        assert_eq!(seen.len(), actual.loops.len());
        actual
    }

    #[test]
    fn nested_irreducible_components_follow_dfs_order() {
        let size = 128;
        let mut graph = vec![Vec::new(); size + 1];
        graph[0].extend(1..=size);
        for node in 1..size {
            graph[node].push(node + 1);
            graph[node + 1].push(node);
        }
        let info = check(&graph);
        assert_eq!(info.order, (0..=size).collect::<Vec<_>>());
        for node in 1..size {
            let id = info.node_to_loop[&node];
            assert_eq!(info.loops[id.0].depth, node);
            assert_eq!(info.header(id), node);
        }
        assert_eq!(info.node_to_loop[&size], info.node_to_loop[&(size - 1)]);
    }

    #[test]
    fn outermost_loops_of_siblings_and_a_nest() {
        let info = check(&[
            vec![1],
            vec![2],
            vec![3],
            vec![3, 4],
            vec![4, 5],
            vec![2, 6],
            vec![1, 7],
            vec![7, 8],
            vec![],
        ]);
        let loops = &info.node_to_loop;
        let depths: Vec<_> = (0..9).map(|n| info.loops[loops[&n].0].depth).collect();
        assert_eq!(depths, [0, 1, 2, 3, 3, 2, 1, 1, 0]);
        let outer = outermost_loops(&info);
        assert_eq!(outer.len(), info.loops.len());
        assert_eq!(outer[info.root.0], info.root);
        assert!((1..7).all(|n| outer[loops[&n].0] == loops[&1]));
        assert_eq!(outer[loops[&7].0], loops[&7]);
    }

    #[test]
    fn random_loop_forests_match_header_removal() {
        let mut seed = 123456789u32;
        let mut pick = |limit: usize| {
            seed ^= seed << 13;
            seed ^= seed >> 17;
            seed ^= seed << 5;
            seed as usize % limit
        };
        check(&[vec![]]);
        check(&[vec![1, 1], vec![1, 1]]);
        for round in 0..5000 {
            let n = 1 + pick(32);
            let mut graph = vec![Vec::new(); n + 1];
            for (node, edges) in graph.iter_mut().enumerate() {
                if round % 2 == 0 {
                    // A chain with random backedges has only single-entry loops.
                    if node < n {
                        edges.push(node + 1);
                    }
                    if node > 0 && pick(3) != 0 {
                        edges.push(1 + pick(node));
                    }
                } else {
                    for _ in 0..pick(7) {
                        edges.push(1 + pick(n));
                    }
                }
            }
            check(&graph);
        }
    }
}
