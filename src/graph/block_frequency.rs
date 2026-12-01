//! Expected block visits per function entry under heuristic branch probabilities (Python
//! `analysis/block_frequency.py`).
//!
//! Single-entry loops are summarized inside out, then expanded outside in; a top-level SCC
//! containing irreducible control flow uses a local linear solve instead. The order of every
//! sum follows Python's dict orders, so that the floating-point results are the same.

use super::NodeKey;
use super::loops::{LoopId, LoopInfo, Member};
use crate::hash::{HashMap, HashSet};
use std::collections::VecDeque;
use std::hash::Hash;

/// A reachable CFG snapshot; probabilities correspond to successor slots.
pub struct BranchProbabilityInfo<N> {
    /// The nodes in the order they were put in.
    pub order: Vec<N>,
    pub successors: HashMap<N, Vec<N>>,
    pub probabilities: HashMap<N, Vec<f64>>,
    /// A profile's counts of entries into irreducible loop headers (`!irr_loop`), which the
    /// approximation of large irreducible SCCs holds fixed (`summarize_entered`).
    pub header_weights: HashMap<N, u64>,
}

pub struct BlockFrequencyInfo<N> {
    pub frequencies: HashMap<N, f64>,
    /// The largest finite frequency, by which `scaled_weight` scales.
    pub largest: f64,
}

impl<N: NodeKey> BlockFrequencyInfo<N> {
    pub fn new(frequencies: HashMap<N, f64>) -> Self {
        let largest = frequencies
            .values()
            .copied()
            .filter(|value| value.is_finite())
            .fold(0.0, f64::max);
        BlockFrequencyInfo {
            frequencies,
            largest,
        }
    }

    /// Expected visits; unreachable nodes have zero, closed cycles infinity.
    pub fn frequency(&self, node: N) -> f64 {
        self.frequencies.get(&node).copied().unwrap_or(0.0)
    }

    /// A finite weight for decisions that compare weights with each other, block layout and edge
    /// moves: `maximum` for a closed cycle's infinite visits, and the finite frequencies scaled
    /// down together where the largest exceeds it, so that they keep their ratios. A profile's
    /// counts make a hot loop of `main` run a billion times per entry; clamped, all its blocks
    /// and edges would weigh the same.
    pub fn scaled_weight(&self, node: N, maximum: f64) -> f64 {
        let frequency = self.frequency(node);
        if !frequency.is_finite() {
            return maximum;
        }
        if self.largest > maximum {
            return frequency * (maximum / self.largest);
        }
        frequency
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
            values: HashMap::default(),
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
    exits: Ordered<N>,
}

fn loop_scopes<N: NodeKey>(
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
    let mut scopes: HashMap<LoopId, HashSet<N>> = HashMap::default();
    for &id in loops.iter().rev() {
        let mut scope = HashSet::default();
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

fn owners<N: NodeKey>(
    info: &LoopInfo<N>,
    id: LoopId,
    scopes: &HashMap<LoopId, HashSet<N>>,
    order: &[N],
) -> HashMap<N, Key<N>> {
    let mut result = HashMap::default();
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

fn topological_order<N: NodeKey>(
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

fn summarize<N: NodeKey>(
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
    let mut exits: HashMap<Key<N>, Ordered<N>> = HashMap::default();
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

fn solve_irreducible<N: NodeKey>(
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
            // `index` picks a column of two rows.
            #[allow(clippy::needless_range_loop)]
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
/// Irreducible control flow in a top-level SCC of at most this many blocks is solved exactly; a
/// larger one approximates as LLVM does (`summarize_entered`), since the exact solve takes cubic
/// time.
pub const EXACT_IRREDUCIBLE_LIMIT: usize = 2000;

/// LLVM's bound on the power iteration of an irreducible SCC: a periodic chain never settles, and
/// LLVM found the error the same at 16 iterations as at 1000.
const IRREDUCIBLE_ITERATIONS: usize = 16;

/// The members of `id` with the child loops entered at more than their header replaced by their
/// members, recursively: LLVM's irreducible SCC, in which only natural loops stay packaged.
fn flattened<N: Copy>(info: &LoopInfo<N>, id: LoopId, entered: &HashSet<LoopId>) -> Vec<Key<N>> {
    let key = |m: &Member<N>| match m {
        Member::Node(n) => Key::Node(*n),
        Member::Loop(l) => Key::Loop(*l),
    };
    if !entered.contains(&id) {
        return info.loops[id.0].members.iter().map(key).collect();
    }
    let mut result = Vec::new();
    let mut stack: Vec<Key<N>> = info.loops[id.0].members.iter().rev().map(key).collect();
    while let Some(member) = stack.pop() {
        match member {
            Key::Loop(l) if entered.contains(&l) => {
                stack.extend(info.loops[l.0].members.iter().rev().map(key));
            }
            _ => result.push(member),
        }
    }
    result
}

/// The shares of an irreducible SCC's members when a profile measured some of them (`!irr_loop`),
/// as LLVM's `solveIrreducibleMass()` finds them: those members stay at their counts, and the
/// others settle around them in at most `IRREDUCIBLE_ITERATIONS` steps of the chain (Python
/// `_pinned_shares`).
fn pinned_shares(weights: &[Option<u64>], internal: &[(usize, usize, f64)]) -> Vec<f64> {
    let size = weights.len();
    let mut current: Vec<f64> = weights
        .iter()
        .map(|w| w.map_or(0.0, |w| w as f64))
        .collect();
    let mut total = fsum(current.iter().copied());
    for _ in 0..IRREDUCIBLE_ITERATIONS {
        let mut following = vec![0.0; size];
        for &(source, destination, probability) in internal {
            following[destination] += current[source] * probability;
        }
        for position in 0..size {
            if weights[position].is_some() {
                following[position] = current[position];
            }
        }
        let new_total = fsum(following.iter().copied());
        if new_total <= 0.0 {
            break;
        }
        let ratio = new_total / total;
        let change = fsum(
            following
                .iter()
                .zip(&current)
                .map(|(new, old)| (new - ratio * old).abs()),
        );
        current = following;
        total = new_total;
        if change < new_total * 2f64.powi(-32) {
            break;
        }
    }
    current.iter().map(|share| share / total).collect()
}

/// Summarize `id` and the loops it packages, approximating each irreducible SCC among them as
/// LLVM's `solveIrreducibleMass()` does: power iteration of the chain among its members, from a
/// uniform split towards its dominant eigenvector, at most `IRREDUCIBLE_ITERATIONS` times. The
/// members' visits are their shares of that vector divided by the share that leaves, the SCC's
/// scale (Python `_summarize_entered`).
fn summarize_entered<N: NodeKey>(
    info: &LoopInfo<N>,
    id: LoopId,
    scopes: &HashMap<LoopId, HashSet<N>>,
    summaries: &mut HashMap<LoopId, LoopSummary<N>>,
    branches: &BranchProbabilityInfo<N>,
    entered: &HashSet<LoopId>,
) {
    let members = flattened(info, id, entered);
    for member in &members {
        if let Key::Loop(l) = *member
            && !summaries.contains_key(&l)
        {
            summarize_entered(info, l, scopes, summaries, branches, entered);
        }
    }
    if !entered.contains(&id) {
        let summary = summarize(info, id, scopes, summaries, branches);
        summaries.insert(id, summary);
        return;
    }
    let mut owners: HashMap<N, Key<N>> = HashMap::default();
    for &member in &members {
        match member {
            Key::Loop(l) => owners.extend(scopes[&l].iter().map(|&n| (n, member))),
            Key::Node(n) => {
                owners.insert(n, member);
            }
        }
    }
    let index: HashMap<Key<N>, usize> = members.iter().enumerate().map(|(i, &m)| (m, i)).collect();
    let mut internal: Vec<(usize, usize, f64)> = Vec::new();
    let mut exits: Vec<(usize, N, f64)> = Vec::new();
    for (position, &member) in members.iter().enumerate() {
        let distribution: Vec<(N, f64)> = match member {
            Key::Loop(l) => summaries[&l].exits.items().collect(),
            Key::Node(n) => branches.successors[&n]
                .iter()
                .copied()
                .zip(branches.probabilities[&n].iter().copied())
                .collect(),
        };
        for (target, probability) in distribution {
            match owners.get(&target) {
                Some(owner) => internal.push((position, index[owner], probability)),
                None => exits.push((position, target, probability)),
            }
        }
    }
    let weights: Vec<Option<u64>> = members
        .iter()
        .map(|&member| {
            let node = match member {
                Key::Loop(l) => info.header(l),
                Key::Node(n) => n,
            };
            branches.header_weights.get(&node).copied()
        })
        .collect();
    let size = members.len();
    let mut shares = vec![1.0 / size as f64; size];
    if weights.iter().any(|w| w.is_some_and(|w| w != 0)) {
        shares = pinned_shares(&weights, &internal);
    } else {
        for _ in 0..IRREDUCIBLE_ITERATIONS {
            let mut following = vec![0.0; size];
            for &(source, destination, probability) in &internal {
                following[destination] += shares[source] * probability;
            }
            let total = fsum(following.iter().copied());
            if total <= 0.0 {
                break; // Nothing circulates; keep the uniform split.
            }
            let following: Vec<f64> = following.iter().map(|share| share / total).collect();
            let change = fsum(
                following
                    .iter()
                    .zip(&shares)
                    .map(|(new, old)| (new - old).abs()),
            );
            shares = following;
            if change < 2f64.powi(-32) {
                break;
            }
        }
    }
    let mut exit_mass: Ordered<N> = Ordered::new();
    for &(source, target, probability) in &exits {
        exit_mass.add(target, shares[source] * probability);
    }
    let escape = fsum(exit_mass.items().map(|(_, v)| v));
    assert!(escape > 0.0, "loop exit probability underflowed");
    let mut visits = Ordered::new();
    for (position, &member) in members.iter().enumerate() {
        visits.set(member, shares[position] / escape);
    }
    let mut scaled_exits = Ordered::new();
    for (target, mass) in exit_mass.items() {
        scaled_exits.set(target, mass / escape);
    }
    summaries.insert(
        id,
        LoopSummary {
            visits,
            exits: scaled_exits,
        },
    );
}

pub fn compute_block_frequencies<N: NodeKey>(
    info: &LoopInfo<N>,
    branches: &BranchProbabilityInfo<N>,
) -> BlockFrequencyInfo<N> {
    frequencies_with_limit(info, branches, EXACT_IRREDUCIBLE_LIMIT)
}

/// `compute_block_frequencies` with irreducible regions of more than `exact_limit` blocks
/// approximated.
fn frequencies_with_limit<N: NodeKey>(
    info: &LoopInfo<N>,
    branches: &BranchProbabilityInfo<N>,
    exact_limit: usize,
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

    let mut reducible: HashMap<LoopId, bool> = HashMap::default();
    let mut summaries: HashMap<LoopId, LoopSummary<N>> = HashMap::default();
    let mut closed: HashSet<LoopId> = HashSet::default();
    // Loops entered at a member other than their header.
    let mut entered: HashSet<LoopId> = HashSet::default();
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
        if !all_nodes_closed {
            entered.insert(id);
        }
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
    let mut frequencies: HashMap<N, f64> = HashMap::default();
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
            Key::Loop(l) if !reducible[&l] && nodes.len() <= exact_limit => {
                for (n, v) in solve_irreducible(&nodes, branches, &incoming) {
                    frequencies.insert(n, v);
                }
            }
            Key::Loop(l) => {
                if !reducible[&l] {
                    summarize_entered(info, l, &scopes, &mut summaries, branches, &entered);
                }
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
    BlockFrequencyInfo::new(frequencies)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::graph::loops::compute_loopinfo;

    /// Frequencies with each block's successors equally likely (Python's `_evenly`).
    fn evenly(
        graph: &[(i64, Vec<i64>)],
        entry: i64,
        exact_limit: usize,
    ) -> BlockFrequencyInfo<i64> {
        weighted(graph, entry, exact_limit, &[])
    }

    fn weighted(
        graph: &[(i64, Vec<i64>)],
        entry: i64,
        exact_limit: usize,
        header_weights: &[(i64, u64)],
    ) -> BlockFrequencyInfo<i64> {
        let successors: HashMap<i64, Vec<i64>> = graph.iter().cloned().collect();
        let mut predecessors: HashMap<i64, Vec<i64>> =
            graph.iter().map(|(n, _)| (*n, Vec::new())).collect();
        for (node, targets) in graph {
            for target in targets {
                predecessors.get_mut(target).unwrap().push(*node);
            }
        }
        let loops = compute_loopinfo(
            entry,
            |n| predecessors[&n].clone(),
            |n| successors[&n].clone(),
        );
        let order: Vec<i64> = graph
            .iter()
            .map(|(n, _)| *n)
            .filter(|n| loops.node_to_loop.contains_key(n))
            .collect();
        let branches = BranchProbabilityInfo {
            successors: order.iter().map(|&n| (n, successors[&n].clone())).collect(),
            probabilities: order
                .iter()
                .map(|&n| {
                    let count = successors[&n].len();
                    (n, vec![1.0 / count as f64; count])
                })
                .collect(),
            order,
            header_weights: header_weights.iter().copied().collect(),
        };
        frequencies_with_limit(&loops, &branches, exact_limit)
    }

    fn close(a: f64, b: f64) -> bool {
        (a - b).abs() <= 1e-6 * b.abs().max(1.0)
    }

    #[test]
    fn approximation_of_a_symmetric_irreducible_loop() {
        // Entered at both of its blocks, the loop splits its visits evenly by symmetry, 4 in all
        // with an exit probability of a quarter, as the exact solution does.
        let graph = vec![
            (0, vec![1, 2]),
            (1, vec![2, 2, 2, 3]),
            (2, vec![1, 1, 1, 3]),
            (3, vec![]),
        ];
        let info = evenly(&graph, 0, 0);
        assert!(close(info.frequency(1), 2.0));
        assert!(close(info.frequency(2), 2.0));
        assert!(close(info.frequency(3), 1.0));
        let exact = evenly(&graph, 0, EXACT_IRREDUCIBLE_LIMIT);
        for node in 0..4 {
            assert!(close(info.frequency(node), exact.frequency(node)));
        }
    }

    fn symmetric() -> Vec<(i64, Vec<i64>)> {
        vec![
            (0, vec![1, 2]),
            (1, vec![2, 2, 2, 3]),
            (2, vec![1, 1, 1, 3]),
            (3, vec![]),
        ]
    }

    #[test]
    fn header_weights_fix_their_members() {
        // With a profile's `!irr_loop` counts for both entries the visits divide as the counts do;
        // the exact solve below the limit does not read them.
        let weights = [(1, 100), (2, 300)];
        let info = weighted(&symmetric(), 0, 0, &weights);
        assert!(close(info.frequency(1), 1.0));
        assert!(close(info.frequency(2), 3.0));
        assert!(close(info.frequency(3), 1.0));
        let exact = weighted(&symmetric(), 0, EXACT_IRREDUCIBLE_LIMIT, &weights);
        assert!(close(exact.frequency(1), 2.0));
    }

    #[test]
    fn unweighted_members_settle_around_weighted_ones() {
        // Only 1 has a count: 2 receives what 1 sends it, three quarters of 1's visits.
        let info = weighted(&symmetric(), 0, 0, &[(1, 100)]);
        assert!(close(info.frequency(2), 0.75 * info.frequency(1)));
        assert!(close(info.frequency(3), 1.0));
    }

    #[test]
    fn zero_header_weights_keep_the_uniform_start() {
        let info = weighted(&symmetric(), 0, 0, &[(1, 0), (2, 0)]);
        assert!(close(info.frequency(1), 2.0));
        assert!(close(info.frequency(2), 2.0));
    }

    #[test]
    fn approximation_flattens_nested_irreducible_loops() {
        // One irreducible region as LLVM sees it: every handler gets the same visits, though one
        // leaves through an inner natural loop, which stays packaged.
        let handlers: Vec<i64> = (3..9).collect();
        let mut graph = vec![
            (0, vec![1, 2]),
            (1, handlers.clone()),
            (2, handlers.clone()),
        ];
        for &node in &handlers[..5] {
            graph.push((node, vec![1, 2, -1]));
        }
        graph.push((8, vec![10]));
        graph.push((10, vec![10, 11]));
        graph.push((11, vec![1, 2, -1]));
        graph.push((-1, vec![]));
        let info = evenly(&graph, 0, 0);
        let first = info.frequency(handlers[0]);
        assert!(handlers.iter().all(|&n| close(info.frequency(n), first)));
        assert!(close(info.frequency(-1), 1.0));
    }

    #[test]
    fn large_irreducible_loop() {
        // Two dispatch blocks entered from outside at both jump to every handler, and each handler
        // back to either: beyond the limit the handlers share the visits evenly.
        let count = 3000;
        assert!(count > EXACT_IRREDUCIBLE_LIMIT as i64);
        let handlers: Vec<i64> = (3..count + 3).collect();
        let mut graph = vec![
            (0, vec![1, 2]),
            (1, handlers.clone()),
            (2, handlers.clone()),
        ];
        for &node in &handlers {
            graph.push((node, vec![1, 2, -1]));
        }
        graph.push((-1, vec![]));
        let info = evenly(&graph, 0, EXACT_IRREDUCIBLE_LIMIT);
        assert!(close(info.frequency(-1), 1.0));
        let first = info.frequency(handlers[0]);
        assert!(handlers.iter().all(|&n| close(info.frequency(n), first)));
    }
}
