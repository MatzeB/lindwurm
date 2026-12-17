//! Static branch probabilities: a port of LLVM's BranchProbabilityInfo (Python's
//! `analysis/branch_probability.py`).
//!
//! `compute_successor_probabilities` gives every node with two or more successors one
//! probability per successor slot, as a numerator over `DENOMINATOR` (2^31) like LLVM's
//! `BranchProbability`. The heuristics are LLVM's, tried in its order, and the first that
//! applies decides: branch weights from metadata; estimated block weights (`unreachable`,
//! `noreturn` calls, exception pads, `cold` calls, propagated through the graph, with loop
//! exits scaled by the loop branch heuristic's trip count); comparisons of the branch
//! condition; otherwise every successor equally. What the IR says about a node comes from a
//! `BranchFacts` adapter.
use super::NodeKey;
use super::dfs::pre_and_postorder;
use super::dominance::{DominatorTree, compute_dominator_tree};
use super::loops::{
    LoopId, LoopInfo, LoopRegion, LoopRegions, Member, compute_loopinfo, loop_regions_by,
};
use crate::hash::{HashMap, HashSet};
use std::cell::OnceCell;

/// The probability 1; numerators are out of it.
pub const DENOMINATOR: u64 = 1 << 31;
pub const UINT32_MAX: u64 = (1 << 32) - 1;

/// Loop branch heuristic: a back edge against an exit, so a loop runs about 31 times.
pub const LBH_TAKEN_WEIGHT: u64 = 124;
pub const LBH_NONTAKEN_WEIGHT: u64 = 4;
/// Pointer, zero and floating point heuristics: the likely side 20 to 12.
pub const PH_TAKEN_WEIGHT: u64 = 20;
pub const PH_NONTAKEN_WEIGHT: u64 = 12;
pub const ZH_TAKEN_WEIGHT: u64 = 20;
pub const ZH_NONTAKEN_WEIGHT: u64 = 12;
pub const FPH_TAKEN_WEIGHT: u64 = 20;
pub const FPH_NONTAKEN_WEIGHT: u64 = 12;
/// An ordered comparison (neither operand NaN) against an unordered one.
pub const FPH_ORD_WEIGHT: u64 = 1024 * 1024 - 1;
pub const FPH_UNO_WEIGHT: u64 = 1;
/// The probability of an edge into a block that ends in `unreachable`, when metadata says
/// otherwise: as unlikely as can be expressed.
pub const UR_TAKEN_PROBABILITY: u64 = 1;

/// LLVM's BlockExecWeight: how often a block runs, relative to the others.
pub const WEIGHT_ZERO: u64 = 0;
pub const WEIGHT_LOWEST_NON_ZERO: u64 = 1;
/// Ends in `unreachable`.
pub const WEIGHT_UNREACHABLE: u64 = WEIGHT_ZERO;
/// Ends in `unreachable` after a call that does not return.
pub const WEIGHT_NORETURN: u64 = WEIGHT_LOWEST_NON_ZERO;
/// Where an invoke unwinds to.
pub const WEIGHT_UNWIND: u64 = WEIGHT_LOWEST_NON_ZERO;
/// Calls a function marked `cold`.
pub const WEIGHT_COLD: u64 = 0xFFFF;
/// What every block without one of the weights above counts as.
pub const WEIGHT_DEFAULT: u64 = 0xFFFFF;

/// `BranchProbability(numerator, denominator)`: rounded to nearest.
pub fn probability(numerator: u64, denominator: u64) -> u64 {
    assert!(denominator > 0 && numerator <= denominator);
    if denominator == DENOMINATOR {
        return numerator;
    }
    (numerator * DENOMINATOR + denominator / 2) / denominator
}

/// `getEdgeProbabilitiesFromWeights()`: normalize 32-bit weights, all equal when they are
/// all zero.
pub fn probabilities_from_weights(weights: &[u64]) -> Vec<u64> {
    let mut weights = weights.to_vec();
    let mut total: u64 = weights.iter().sum();
    if total > UINT32_MAX {
        let scale = total / UINT32_MAX + 1;
        weights.iter_mut().for_each(|w| *w /= scale);
        total = weights.iter().sum();
    }
    if total == 0 {
        weights = vec![1; weights.len()];
        total = weights.len() as u64;
    }
    weights.iter().map(|&w| probability(w, total)).collect()
}

/// Above this a branch edge is hot: more than 80% (LLVM's `isEdgeHot`).
pub const HOT_PROBABILITY: u64 = (4 * DENOMINATOR + 2) / 5;

/// Numerators for the shares of nonnegative masses, such as a sum of probabilities on each side
/// of a new branch; all equal when the masses are all zero. (Python's `round` goes to even.)
pub fn probabilities_from_masses(masses: &[f64]) -> Vec<u64> {
    let total = super::block_frequency::py_sum(masses.iter().copied());
    if total.partial_cmp(&0.0) != Some(std::cmp::Ordering::Greater) {
        return uniform_probabilities(masses.len());
    }
    masses
        .iter()
        .map(|mass| (mass / total * DENOMINATOR as f64).round_ties_even() as u64)
        .collect()
}

/// What LLVM assumes for a node without probabilities: 1/n each.
pub fn uniform_probabilities(count: usize) -> Vec<u64> {
    vec![probability(1, count as u64); count]
}

/// The two-way split of a heuristic that predicts the first successor, from its weights.
pub fn taken_probabilities(taken: u64, not_taken: u64) -> [u64; 2] {
    let total = taken + not_taken;
    [probability(taken, total), probability(not_taken, total)]
}

/// What the IR says about nodes. Every answer defaults to nothing known.
pub trait BranchFacts<N> {
    /// `getInitialEstimatedBlockWeight()`: one of the `WEIGHT_*` constants for a node that
    /// ends in `unreachable`, is an exception pad or calls a cold function.
    fn block_weight(&self, _node: N) -> Option<u64> {
        None
    }
    /// Branch weights of the node's terminator, one per successor.
    fn metadata_weights(&self, _node: N) -> Option<Vec<u64>> {
        None
    }
    /// The pointer, zero and floating point heuristics, in that order, for the condition of
    /// the node's branch.
    fn condition_probabilities(&self, _node: N) -> Option<Vec<u64>> {
        None
    }
    /// `computeUnlikelySuccessors()`: successors of a branch within a loop that set up its
    /// condition to go the other way next time.
    fn unlikely_successors(&self, _node: N, _in_loop: &dyn Fn(N) -> bool) -> Vec<N> {
        Vec::new()
    }
}

/// Minimum and maximum adjacent positions over ranges of the shared loop
/// order. A range whose neighbors all lie inside the loop can be skipped.
struct BoundaryEdges {
    size: usize,
    bounds: Vec<(usize, usize)>,
}

impl BoundaryEdges {
    fn new<N: NodeKey>(root: &LoopRegion<N>, adjacent: &HashMap<N, Vec<N>>) -> Self {
        let size = root.blocks().len().next_power_of_two();
        // Half-open bounds. Empty adjacency lists fit inside every scope.
        let mut bounds = vec![(size, 0); 2 * size];
        for (index, block) in root.iter().enumerate() {
            let (low, high) = &mut bounds[size + index];
            for target in &adjacent[&block] {
                let pos = root.position(target).expect("reachable neighbor");
                *low = (*low).min(pos);
                *high = (*high).max(pos + 1);
            }
        }
        for index in (1..size).rev() {
            let left = bounds[2 * index];
            let right = bounds[2 * index + 1];
            bounds[index] = (left.0.min(right.0), left.1.max(right.1));
        }
        Self { size, bounds }
    }

    fn outside<'a, N: NodeKey>(
        &'a self,
        scope: &'a LoopRegion<N>,
        adjacent: &'a HashMap<N, Vec<N>>,
    ) -> impl Iterator<Item = N> + 'a {
        let first = scope.start();
        let end = first + scope.blocks().len();
        let mut pending = vec![(1, 0, self.size)];
        std::iter::from_fn(move || {
            while let Some((index, start, stop)) = pending.pop() {
                let (low, high) = self.bounds[index];
                if stop <= first || start >= end || (first <= low && high <= end) {
                    continue;
                }
                if start + 1 == stop {
                    return Some(scope.block_at(start));
                }
                let middle = (start + stop) / 2;
                pending.push((2 * index + 1, middle, stop));
                pending.push((2 * index, start, middle));
            }
            None
        })
        .flat_map(|node| adjacent[&node].iter().copied())
        .filter(|n| !scope.contains(n))
    }
}

struct Estimate<N: NodeKey> {
    loops: LoopInfo<N>,
    predecessors: HashMap<N, Vec<N>>,
    successors: HashMap<N, Vec<N>>,
    dominators: DominatorTree<N>,
    post_dominators: DominatorTree<Option<N>>,
    block_weights: HashMap<N, u64>,
    loop_weights: HashMap<LoopId, u64>,
    regions: LoopRegions<N>,
    incoming: OnceCell<BoundaryEdges>,
    outgoing: OnceCell<BoundaryEdges>,
}

impl<N: NodeKey> Estimate<N> {
    fn cycle(&self, node: N) -> Option<LoopId> {
        let id = self.loops.node_to_loop[&node];
        (self.loops.loops[id.0].depth > 0).then_some(id)
    }

    fn is_entering(&self, source: N, dest: N) -> bool {
        self.cycle(dest)
            .is_some_and(|id| !self.regions[&id].contains(&source))
    }

    fn is_exiting(&self, source: N, dest: N) -> bool {
        self.is_entering(dest, source)
    }

    /// For an edge into a loop, the loop's weight rather than the block's.
    fn edge_weight(&self, source: N, dest: N) -> Option<u64> {
        if self.is_entering(source, dest) {
            let cycle = self.cycle(dest).expect("entering edge has a loop");
            return self.loop_weights.get(&cycle).copied();
        }
        self.block_weights.get(&dest).copied()
    }

    /// None as soon as one edge has no estimate.
    fn max_edge_weight(&self, source: N, dests: impl Iterator<Item = N>) -> Option<u64> {
        let mut result: Option<u64> = None;
        for dest in dests {
            let weight = self.edge_weight(source, dest)?;
            result = Some(result.map_or(weight, |r| r.max(weight)));
        }
        result
    }

    /// Set a weight the node does not have yet and queue what may be estimated from it; the
    /// first weight set wins.
    fn update(&mut self, node: N, weight: u64, blocks: &mut Vec<N>, loops: &mut Vec<N>) -> bool {
        if self.block_weights.contains_key(&node) {
            return false;
        }
        self.block_weights.insert(node, weight);
        for &predecessor in &self.predecessors[&node] {
            if self.is_exiting(predecessor, node) {
                let cycle = self.cycle(predecessor).expect("exiting edge has a loop");
                if !self.loop_weights.contains_key(&cycle) {
                    loops.push(predecessor);
                }
            } else if !self.block_weights.contains_key(&predecessor) {
                blocks.push(predecessor);
            }
        }
        true
    }

    fn post_dominates(&self, node: N, other: N) -> bool {
        if node == other {
            return true;
        }
        let tree = &self.post_dominators;
        tree.is_reachable(Some(node))
            && tree.is_reachable(Some(other))
            && tree.dominates(Some(node), Some(other))
    }

    /// Give the weight to the dominators the node post-dominates: they run exactly as often.
    /// Loops stop it, since their blocks would have to be scaled by the trip count.
    fn propagate(&mut self, node: N, weight: u64, blocks: &mut Vec<N>, loops: &mut Vec<N>) {
        let mut dominator = Some(node);
        while let Some(current) = dominator {
            if !self.post_dominates(node, current) {
                break;
            }
            if !(self.is_entering(current, node) || self.is_exiting(current, node)) {
                if !self.update(current, weight, blocks, loops) {
                    break;
                }
            } else if self.is_exiting(current, node) {
                loops.push(current);
            }
            dominator = self.dominators.immediate_dominator(current);
        }
    }

    fn loop_exits(&self, id: LoopId) -> impl Iterator<Item = N> + '_ {
        let index = self
            .outgoing
            .get_or_init(|| BoundaryEdges::new(&self.regions[&self.loops.root], &self.successors));
        let mut seen = HashSet::default();
        index
            .outside(&self.regions[&id], &self.successors)
            .filter(move |n| seen.insert(*n))
    }

    // Keep parallel edges. The last predecessor queued can be the first
    // to propagate a weight to a common dominator.
    fn entering_blocks(&self, id: LoopId) -> impl Iterator<Item = N> + '_ {
        let index = self.incoming.get_or_init(|| {
            BoundaryEdges::new(&self.regions[&self.loops.root], &self.predecessors)
        });
        index.outside(&self.regions[&id], &self.predecessors)
    }

    /// `estimateBlockWeights()`, visiting `order` (reverse postorder).
    fn estimate(&mut self, order: &[N], facts: &dyn BranchFacts<N>) {
        let mut blocks = Vec::new();
        let mut loops = Vec::new();
        for &node in order {
            if let Some(weight) = facts.block_weight(node) {
                self.propagate(node, weight, &mut blocks, &mut loops);
            }
        }
        while !blocks.is_empty() || !loops.is_empty() {
            while let Some(node) = loops.pop() {
                let Some(cycle) = self.cycle(node) else {
                    continue;
                };
                if self.loop_weights.contains_key(&cycle) {
                    continue;
                }
                if let Some(weight) = self.max_edge_weight(node, self.loop_exits(cycle)) {
                    // A loop that is never left is entered at most once.
                    self.loop_weights
                        .insert(cycle, weight.max(WEIGHT_LOWEST_NON_ZERO));
                    blocks.extend(self.entering_blocks(cycle));
                }
            }
            while let Some(node) = blocks.pop() {
                if self.block_weights.contains_key(&node) {
                    continue;
                }
                // The weight of the hottest path on.
                let successors = self.successors[&node].iter().copied();
                if let Some(weight) = self.max_edge_weight(node, successors) {
                    self.propagate(node, weight, &mut blocks, &mut loops);
                }
            }
        }
    }

    /// `calcEstimatedHeuristics()`.
    fn estimated_probabilities(&mut self, node: N, facts: &dyn BranchFacts<N>) -> Option<Vec<u64>> {
        let cycle = self.cycle(node);
        let mut unlikely = Vec::new();
        if let Some(cycle) = cycle {
            let scope = &self.regions[&cycle];
            unlikely = facts.unlikely_successors(node, &|n| scope.contains(&n));
        }
        let trip_count = LBH_TAKEN_WEIGHT / LBH_NONTAKEN_WEIGHT;
        let mut found = false;
        let mut weights = Vec::new();
        for &successor in &self.successors[&node] {
            let mut weight = self.edge_weight(node, successor);
            if self.is_exiting(node, successor) && weight != Some(WEIGHT_ZERO) {
                weight =
                    Some(WEIGHT_LOWEST_NON_ZERO.max(weight.unwrap_or(WEIGHT_DEFAULT) / trip_count));
            }
            if cycle.is_some() && unlikely.contains(&successor) && weight != Some(WEIGHT_ZERO) {
                weight = Some(WEIGHT_LOWEST_NON_ZERO.max(weight.unwrap_or(WEIGHT_DEFAULT) / 2));
            }
            found |= weight.is_some();
            weights.push(weight.unwrap_or(WEIGHT_DEFAULT));
        }
        let mut total: u64 = weights.iter().sum();
        if !found || total == 0 {
            return None;
        }
        if total > UINT32_MAX {
            let scale = total / UINT32_MAX + 1;
            weights
                .iter_mut()
                .for_each(|w| *w = WEIGHT_LOWEST_NON_ZERO.max(*w / scale));
            total = weights.iter().sum();
        }
        Some(weights.iter().map(|&w| probability(w, total)).collect())
    }

    /// `calcMetadataWeights()`: the weights, except that an edge into a block estimated
    /// never to run gets no more than `UR_TAKEN_PROBABILITY`.
    fn metadata_probabilities(&self, node: N, weights: &[u64]) -> Vec<u64> {
        let successors = &self.successors[&node];
        assert_eq!(weights.len(), successors.len());
        let (mut unreachable, mut reachable) = (Vec::new(), Vec::new());
        for (index, &successor) in successors.iter().enumerate() {
            // Python's comparison, although no weight is below `WEIGHT_UNREACHABLE` (zero).
            #[allow(clippy::absurd_extreme_comparisons)]
            match self.edge_weight(node, successor) {
                Some(estimate) if estimate <= WEIGHT_UNREACHABLE => unreachable.push(index),
                _ => reachable.push(index),
            }
        }
        let weights = if reachable.is_empty() {
            vec![1; weights.len()]
        } else {
            weights.to_vec()
        };
        let mut result = probabilities_from_weights(&weights);
        if unreachable.is_empty() || reachable.is_empty() {
            return result;
        }
        for &index in &unreachable {
            result[index] = result[index].min(UR_TAKEN_PROBABILITY);
        }
        let unreachable_sum: u64 = unreachable.iter().map(|&i| result[i]).sum();
        let new_reachable = DENOMINATOR - DENOMINATOR.min(unreachable_sum);
        let reachable_sum: u64 = reachable.iter().map(|&i| result[i]).sum();
        let old_reachable = DENOMINATOR.min(reachable_sum);
        if old_reachable != new_reachable {
            // Python's branches: an even split where nothing was reachable.
            #[allow(clippy::manual_checked_ops)]
            if old_reachable == 0 {
                for &index in &reachable {
                    result[index] = new_reachable / reachable.len() as u64;
                }
            } else {
                for &index in &reachable {
                    let product = new_reachable * result[index];
                    result[index] = (product + old_reachable / 2) / old_reachable;
                }
            }
        }
        result
    }
}

/// Post-dominators, below a virtual exit (`None`) that every node without successors leads
/// to. Nodes that reach no such node are not in the tree.
fn post_dominators<N: NodeKey>(
    successors: &HashMap<N, Vec<N>>,
    order: &[N],
) -> DominatorTree<Option<N>> {
    let mut reverse_successors: HashMap<Option<N>, Vec<Option<N>>> = HashMap::default();
    let mut reverse_predecessors: HashMap<Option<N>, Vec<Option<N>>> = HashMap::default();
    reverse_successors.insert(None, Vec::new());
    for &node in order {
        let targets = &successors[&node];
        let predecessors = reverse_predecessors.entry(Some(node)).or_default();
        predecessors.extend(targets.iter().map(|&t| Some(t)));
        if targets.is_empty() {
            reverse_successors.get_mut(&None).unwrap().push(Some(node));
            predecessors.push(None);
        }
        for &target in targets {
            reverse_successors
                .entry(Some(target))
                .or_default()
                .push(Some(node));
        }
    }
    compute_dominator_tree(
        None,
        |node| reverse_predecessors.get(&node).cloned().unwrap_or_default(),
        |node| reverse_successors.get(&node).cloned().unwrap_or_default(),
    )
}

/// Probabilities of every reachable node with several successors, one numerator over
/// `DENOMINATOR` per successor slot, in postorder. `weighted`, if given, receives the nodes whose
/// probabilities are their metadata weights rather than the estimate.
pub fn compute_successor_probabilities<N: NodeKey, I, J>(
    entry: N,
    predecessors: impl Fn(N) -> I,
    successors: impl Fn(N) -> J,
    facts: &dyn BranchFacts<N>,
    mut weighted: Option<&mut HashSet<N>>,
) -> Vec<(N, Vec<u64>)>
where
    I: IntoIterator<Item = N>,
    J: IntoIterator<Item = N>,
{
    let (_, postorder) = pre_and_postorder([entry], &successors);
    let succs: HashMap<N, Vec<N>> = postorder
        .iter()
        .map(|&n| (n, successors(n).into_iter().collect()))
        .collect();
    let reached: HashSet<N> = postorder.iter().copied().collect();
    let preds: HashMap<N, Vec<N>> = postorder
        .iter()
        .map(|&n| {
            let list = predecessors(n)
                .into_iter()
                .filter(|p| reached.contains(p))
                .collect();
            (n, list)
        })
        .collect();
    let loops = compute_loopinfo(
        entry,
        |n| preds[&n].iter().copied(),
        |n| succs[&n].iter().copied(),
    );
    let dominators = compute_dominator_tree(
        entry,
        |n| preds[&n].iter().copied(),
        |n| succs[&n].iter().copied(),
    );
    let post = post_dominators(&succs, &postorder);
    let regions = if loops.loops.len() == 1 {
        LoopRegions::default()
    } else {
        // As in a stack walk, direct nodes first, then children last first.
        loop_regions_by(&loops, |members| {
            members
                .iter()
                .filter(|m| matches!(m, Member::Node(_)))
                .chain(
                    members
                        .iter()
                        .rev()
                        .filter(|m| matches!(m, Member::Loop(_))),
                )
        })
    };
    let mut estimate = Estimate {
        loops,
        predecessors: preds,
        successors: succs.clone(),
        dominators,
        post_dominators: post,
        block_weights: HashMap::default(),
        loop_weights: HashMap::default(),
        regions,
        incoming: OnceCell::new(),
        outgoing: OnceCell::new(),
    };
    let reverse: Vec<N> = postorder.iter().rev().copied().collect();
    estimate.estimate(&reverse, facts);
    let mut result = Vec::new();
    for &node in &postorder {
        let count = succs[&node].len();
        if count < 2 {
            continue;
        }
        let measured = facts
            .metadata_weights(node)
            .filter(|weights| weights.len() == count)
            .map(|weights| estimate.metadata_probabilities(node, &weights));
        if measured.is_some()
            && let Some(weighted) = weighted.as_deref_mut()
        {
            weighted.insert(node);
        }
        let probabilities = measured
            .or_else(|| estimate.estimated_probabilities(node, facts))
            .or_else(|| facts.condition_probabilities(node))
            .unwrap_or_else(|| uniform_probabilities(count));
        assert_eq!(probabilities.len(), count);
        result.push((node, probabilities));
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn loop_entry_order_can_change_the_first_propagated_weight() {
        struct Facts;
        impl BranchFacts<usize> for Facts {
            fn block_weight(&self, node: usize) -> Option<u64> {
                match node {
                    1 | 8 => Some(1),
                    5 | 6 => Some(WEIGHT_COLD),
                    _ => None,
                }
            }
        }
        let graph: [&[usize]; 9] = [
            &[1],       // entry
            &[2],       // outer
            &[3, 1],    // probe
            &[4, 5, 6], // first
            &[4, 1],    // inner
            &[7],       // cold_a
            &[7],       // cold_b
            &[4, 8],    // second
            &[],        // done
        ];
        let probe = |order: [usize; 9]| {
            let mut preds = vec![Vec::new(); graph.len()];
            for node in order {
                for &dest in graph[node] {
                    preds[dest].push(node);
                }
            }
            compute_successor_probabilities(
                0,
                |n| preds[n].iter().copied(),
                |n| graph[n].iter().copied(),
                &Facts,
                None,
            )
            .into_iter()
            .find(|(n, _)| *n == 2)
            .unwrap()
            .1
        };
        // Either entry predecessor can propagate to probe. The last queued wins.
        assert_eq!(probe([0, 1, 2, 3, 4, 5, 6, 7, 8]), [DENOMINATOR / 2; 2]);
        assert_eq!(
            probe([0, 1, 2, 4, 5, 6, 7, 8, 3]),
            probabilities_from_weights(&[WEIGHT_COLD, 1])
        );
    }
}
