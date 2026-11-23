//! Expected block visits per function entry under heuristic branch probabilities (Python
//! `analysis/block_frequency.py`).
//!
//! Single-entry loops are summarized inside out, then expanded outside in; a top-level SCC
//! containing irreducible control flow uses a local linear solve instead. The order of every
//! sum follows Python's dict orders, so that the floating-point results are the same.

use super::loops::{LoopId, LoopInfo, Member};
use std::collections::{HashMap, HashSet, VecDeque};
use std::hash::Hash;

/// A reachable CFG snapshot; probabilities correspond to successor slots.
pub struct BranchProbabilityInfo<N> {
    /// The nodes in the order they were put in.
    pub order: Vec<N>,
    pub successors: HashMap<N, Vec<N>>,
    pub probabilities: HashMap<N, Vec<f64>>,
}

pub struct BlockFrequencyInfo<N> {
    pub frequencies: HashMap<N, f64>,
}

impl<N: Copy + Eq + Hash> BlockFrequencyInfo<N> {
    /// Expected visits; unreachable nodes have zero, closed cycles infinity.
    pub fn frequency(&self, node: N) -> f64 {
        self.frequencies.get(&node).copied().unwrap_or(0.0)
    }
}

/// CPython's `sum()` of floats (compensated since 3.12): what a port of a Python `sum(...)` over
/// weights or frequencies has to use, since the plain sum rounds differently and comparisons of
/// such sums decide between alternatives.
pub fn py_sum(values: impl IntoIterator<Item = f64>) -> f64 {
    let (mut result, mut compensation) = (0.0f64, 0.0f64);
    for x in values {
        let t = result + x;
        if result.abs() >= x.abs() {
            compensation += (result - t) + x;
        } else {
            compensation += (x - t) + result;
        }
        result = t;
    }
    if compensation != 0.0 && compensation.is_finite() {
        result += compensation;
    }
    result
}

/// Python's `math.fsum`: the correctly rounded sum (Shewchuk's algorithm).
pub fn fsum(values: impl IntoIterator<Item = f64>) -> f64 {
    let mut partials: Vec<f64> = Vec::new();
    let (mut special, mut inf_sum) = (false, 0.0f64);
    for mut x in values {
        if !x.is_finite() {
            special = true;
            inf_sum += x;
            continue;
        }
        let mut kept = 0;
        for i in 0..partials.len() {
            let mut y = partials[i];
            if x.abs() < y.abs() {
                std::mem::swap(&mut x, &mut y);
            }
            let high = x + y;
            let low = y - (high - x);
            if low != 0.0 {
                partials[kept] = low;
                kept += 1;
            }
            x = high;
        }
        partials.truncate(kept);
        partials.push(x);
    }
    if special {
        return inf_sum;
    }
    let mut n = partials.len();
    let mut high = 0.0;
    if n > 0 {
        n -= 1;
        high = partials[n];
        let mut low = 0.0;
        while n > 0 {
            let x = high;
            n -= 1;
            let y = partials[n];
            high = x + y;
            let yr = high - x;
            low = y - yr;
            if low != 0.0 {
                break;
            }
        }
        // Round half to even when the partials below are exactly half an ulp.
        if n > 0 && ((low < 0.0 && partials[n - 1] < 0.0) || (low > 0.0 && partials[n - 1] > 0.0)) {
            let y = low * 2.0;
            let x = high + y;
            let yr = x - high;
            if y == yr {
                high = x;
            }
        }
    }
    high
}

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
enum Key<N> {
    Node(N),
    Loop(LoopId),
}

/// Insertion-ordered float map, as Python's dict.
struct Ordered<K> {
    keys: Vec<K>,
    values: HashMap<K, f64>,
}

impl<K: Copy + Eq + Hash> Ordered<K> {
    fn new() -> Self {
        Self {
            keys: Vec::new(),
            values: HashMap::new(),
        }
    }
    fn add(&mut self, key: K, value: f64) {
        match self.values.get_mut(&key) {
            Some(v) => *v += value,
            None => {
                self.keys.push(key);
                self.values.insert(key, value);
            }
        }
    }
    fn set(&mut self, key: K, value: f64) {
        if self.values.insert(key, value).is_none() {
            self.keys.push(key);
        }
    }
    fn get(&self, key: K) -> f64 {
        self.values.get(&key).copied().unwrap_or(0.0)
    }
    fn items(&self) -> impl Iterator<Item = (K, f64)> + '_ {
        self.keys.iter().map(|&k| (k, self.values[&k]))
    }
}

struct LoopSummary<N> {
    visits: Ordered<Key<N>>,
    #[allow(dead_code)]
    exits: Ordered<N>,
}

fn loop_scopes<N: Copy + Eq + Hash>(
    info: &LoopInfo<N>,
    root: LoopId,
) -> (Vec<LoopId>, HashMap<LoopId, HashSet<N>>) {
    let mut loops = Vec::new();
    let mut work = vec![root];
    while let Some(id) = work.pop() {
        loops.push(id);
        for member in &info.loops[id.0].members {
            if let Member::Loop(inner) = member {
                work.push(*inner);
            }
        }
    }
    let mut scopes: HashMap<LoopId, HashSet<N>> = HashMap::new();
    for &id in loops.iter().rev() {
        let mut scope = HashSet::new();
        for member in &info.loops[id.0].members {
            match member {
                Member::Loop(inner) => scope.extend(scopes[inner].iter().copied()),
                Member::Node(n) => {
                    scope.insert(*n);
                }
            }
        }
        scopes.insert(id, scope);
    }
    (loops, scopes)
}

fn owners<N: Copy + Eq + Hash>(
    info: &LoopInfo<N>,
    id: LoopId,
    scopes: &HashMap<LoopId, HashSet<N>>,
    order: &[N],
) -> HashMap<N, Key<N>> {
    let mut result = HashMap::new();
    for member in &info.loops[id.0].members {
        match member {
            Member::Loop(inner) => {
                for &n in order {
                    if scopes[inner].contains(&n) {
                        result.insert(n, Key::Loop(*inner));
                    }
                }
            }
            Member::Node(n) => {
                result.insert(*n, Key::Node(*n));
            }
        }
    }
    result
}

fn topological_order<N: Copy + Eq + Hash>(
    members: &[Key<N>],
    edges: &HashMap<Key<N>, Ordered<Key<N>>>,
) -> Vec<Key<N>> {
    let mut indegree: HashMap<Key<N>, usize> = members.iter().map(|&m| (m, 0)).collect();
    for member in members {
        for target in &edges[member].keys {
            *indegree.get_mut(target).expect("a member") += 1;
        }
    }
    let mut ready: VecDeque<Key<N>> = members
        .iter()
        .copied()
        .filter(|m| indegree[m] == 0)
        .collect();
    let mut order = Vec::new();
    while let Some(node) = ready.pop_front() {
        order.push(node);
        for target in &edges[&node].keys {
            let degree = indegree.get_mut(target).expect("a member");
            *degree -= 1;
            if *degree == 0 {
                ready.push_back(*target);
            }
        }
    }
    assert_eq!(
        order.len(),
        members.len(),
        "expected an acyclic layer of the loop tree"
    );
    order
}

fn summarize<N: Copy + Eq + Hash>(
    info: &LoopInfo<N>,
    id: LoopId,
    scopes: &HashMap<LoopId, HashSet<N>>,
    summaries: &HashMap<LoopId, LoopSummary<N>>,
    branches: &BranchProbabilityInfo<N>,
) -> LoopSummary<N> {
    let members: Vec<Key<N>> = info.loops[id.0]
        .members
        .iter()
        .map(|m| match m {
            Member::Node(n) => Key::Node(*n),
            Member::Loop(l) => Key::Loop(*l),
        })
        .collect();
    let Key::Node(header) = members[0] else {
        unreachable!()
    };
    let owners = owners(info, id, scopes, &branches.order);
    let mut edges: HashMap<Key<N>, Ordered<Key<N>>> =
        members.iter().map(|&m| (m, Ordered::new())).collect();
    let mut exits: HashMap<Key<N>, Ordered<N>> = HashMap::new();
    for &member in &members {
        let distribution: Vec<(N, f64)> = match member {
            Key::Loop(l) => summaries[&l].exits.items().collect(),
            Key::Node(n) => branches.successors[&n]
                .iter()
                .copied()
                .zip(branches.probabilities[&n].iter().copied())
                .collect(),
        };
        let mut member_exits = Ordered::new();
        for (target, probability) in distribution {
            if target == header {
                continue; // Collect repeated iterations through the scale below.
            }
            if let Some(&destination) = owners.get(&target) {
                edges
                    .get_mut(&member)
                    .expect("a member")
                    .add(destination, probability);
            } else {
                member_exits.add(target, probability);
            }
        }
        exits.insert(member, member_exits);
    }
    let mut visits: Ordered<Key<N>> = Ordered::new();
    for &m in &members {
        visits.set(m, 0.0);
    }
    visits.set(Key::Node(header), 1.0);
    let mut exit_mass: Ordered<N> = Ordered::new();
    for member in topological_order(&members, &edges) {
        let mass = visits.get(member);
        for (destination, probability) in edges[&member].items().collect::<Vec<_>>() {
            visits.add(destination, mass * probability);
        }
        for (target, probability) in exits[&member].items().collect::<Vec<_>>() {
            exit_mass.add(target, mass * probability);
        }
    }
    // Exit mass equals 1 - backedge mass. Sum exits directly to avoid cancellation for
    // long-running loops.
    let escape = fsum(exit_mass.items().map(|(_, v)| v));
    assert!(escape > 0.0, "loop exit probability underflowed");
    let mut scaled_visits = Ordered::new();
    for (member, mass) in visits.items() {
        scaled_visits.set(member, mass / escape);
    }
    let mut scaled_exits = Ordered::new();
    for (target, mass) in exit_mass.items() {
        scaled_exits.set(target, mass / escape);
    }
    LoopSummary {
        visits: scaled_visits,
        exits: scaled_exits,
    }
}

fn solve_irreducible<N: Copy + Eq + Hash>(
    nodes: &[N],
    branches: &BranchProbabilityInfo<N>,
    incoming: &HashMap<N, f64>,
) -> Vec<(N, f64)> {
    let indices: HashMap<N, usize> = nodes.iter().enumerate().map(|(i, &n)| (n, i)).collect();
    let size = nodes.len();
    let mut matrix = vec![vec![0.0f64; size + 1]; size];
    for (&node, &column) in &indices {
        matrix[column][size] = incoming[&node];
        for (&target, &probability) in branches.successors[&node]
            .iter()
            .zip(&branches.probabilities[&node])
        {
            if target == node {
                continue;
            }
            // Sum non-self probabilities instead of subtracting p(self) from 1.
            matrix[column][column] += probability;
            if let Some(&row) = indices.get(&target) {
                matrix[row][column] -= probability;
            }
        }
    }
    for column in 0..size {
        let mut pivot = column;
        for row in column..size {
            if matrix[row][column].abs() > matrix[pivot][column].abs() {
                pivot = row;
            }
        }
        matrix.swap(column, pivot);
        let divisor = matrix[column][column];
        assert!(
            divisor != 0.0,
            "singular frequency system for a loop with exits"
        );
        for row in column + 1..size {
            let factor = matrix[row][column] / divisor;
            if factor == 0.0 {
                continue;
            }
            matrix[row][column] = 0.0;
            for index in column + 1..=size {
                let subtract = factor * matrix[column][index];
                matrix[row][index] -= subtract;
            }
        }
    }
    let mut result = vec![0.0f64; size];
    for row in (0..size).rev() {
        let remainder = fsum((row + 1..size).map(|column| matrix[row][column] * result[column]));
        result[row] = ((matrix[row][size] - remainder) / matrix[row][row]).max(0.0);
    }
    nodes.iter().copied().zip(result).collect()
}

/// Compute visits with entry frequency 1 using the unchanged CFG snapshot. Closed reachable
/// SCCs have infinite frequencies and do not send flow onward.
pub fn compute_block_frequencies<N: Copy + Eq + Hash>(
    info: &LoopInfo<N>,
    branches: &BranchProbabilityInfo<N>,
) -> BlockFrequencyInfo<N> {
    let root = info.root;
    let Member::Node(entry) = info.loops[root.0].members[0] else {
        unreachable!()
    };
    let (loops, scopes) = loop_scopes(info, root);
    let mut predecessors: HashMap<N, Vec<N>> =
        branches.order.iter().map(|&n| (n, Vec::new())).collect();
    for &node in &branches.order {
        for &target in &branches.successors[&node] {
            predecessors.get_mut(&target).expect("a node").push(node);
        }
    }

    let mut reducible: HashMap<LoopId, bool> = HashMap::new();
    let mut summaries: HashMap<LoopId, LoopSummary<N>> = HashMap::new();
    let mut closed: HashSet<LoopId> = HashSet::new();
    for &id in loops[1..].iter().rev() {
        let scope = &scopes[&id];
        let header = info.header(id);
        let all_nodes_closed = scope
            .iter()
            .all(|&node| node == header || predecessors[&node].iter().all(|p| scope.contains(p)));
        let inner_reducible = info.loops[id.0].members.iter().all(|m| {
            if let Member::Loop(l) = m {
                reducible[l]
            } else {
                true
            }
        });
        reducible.insert(id, all_nodes_closed && inner_reducible);
        let leaves = scope
            .iter()
            .any(|node| branches.successors[node].iter().any(|t| !scope.contains(t)));
        if !leaves {
            closed.insert(id);
        } else if reducible[&id] {
            let summary = summarize(info, id, &scopes, &summaries, branches);
            summaries.insert(id, summary);
        }
    }

    let owner = owners(info, root, &scopes, &branches.order);
    let members: Vec<Key<N>> = info.loops[root.0]
        .members
        .iter()
        .map(|m| match m {
            Member::Node(n) => Key::Node(*n),
            Member::Loop(l) => Key::Loop(*l),
        })
        .collect();
    let mut edges: HashMap<Key<N>, Ordered<Key<N>>> =
        members.iter().map(|&m| (m, Ordered::new())).collect();
    for &node in &branches.order {
        let source = owner[&node];
        for &target in &branches.successors[&node] {
            let destination = owner[&target];
            if destination != source {
                edges
                    .get_mut(&source)
                    .expect("a member")
                    .set(destination, 1.0);
            }
        }
    }
    let mut incoming: HashMap<N, f64> = branches.order.iter().map(|&n| (n, 0.0)).collect();
    incoming.insert(entry, 1.0);
    let mut frequencies: HashMap<N, f64> = HashMap::new();
    // Original node order makes the fallback's pivot ties deterministic.
    let mut component_nodes: HashMap<Key<N>, Vec<N>> =
        members.iter().map(|&m| (m, Vec::new())).collect();
    for &node in &branches.order {
        component_nodes
            .get_mut(&owner[&node])
            .expect("a member")
            .push(node);
    }
    for member in topological_order(&members, &edges) {
        let nodes = component_nodes[&member].clone();
        match member {
            Key::Node(n) => {
                frequencies.insert(n, incoming[&n]);
            }
            Key::Loop(l) if closed.contains(&l) => {
                let visits = if nodes.iter().any(|n| incoming[n] > 0.0) {
                    f64::INFINITY
                } else {
                    0.0
                };
                for n in &nodes {
                    frequencies.insert(*n, visits);
                }
            }
            Key::Loop(l) if !reducible[&l] => {
                for (n, v) in solve_irreducible(&nodes, branches, &incoming) {
                    frequencies.insert(n, v);
                }
            }
            Key::Loop(l) => {
                let mut worklist = vec![(l, fsum(nodes.iter().map(|n| incoming[n])))];
                while let Some((id, count)) = worklist.pop() {
                    for (child, local_visits) in summaries[&id].visits.items() {
                        let visits = if count != 0.0 {
                            count * local_visits
                        } else {
                            0.0
                        };
                        match child {
                            Key::Loop(inner) => worklist.push((inner, visits)),
                            Key::Node(n) => {
                                frequencies.insert(n, visits);
                            }
                        }
                    }
                }
            }
        }
        for node in &nodes {
            for (&target, &probability) in branches.successors[node]
                .iter()
                .zip(&branches.probabilities[node])
            {
                if owner[&target] != member {
                    let add = frequencies[node] * probability;
                    *incoming.get_mut(&target).expect("a node") += add;
                }
            }
        }
    }
    BlockFrequencyInfo { frequencies }
}
