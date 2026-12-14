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
use super::loops::{LoopId, LoopInfo, Member, compute_loopinfo};
use crate::hash::{HashMap, HashSet};
use std::rc::Rc;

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

/// The nodes of a loop in loop order, and as a set.
type LoopNodes<N> = (Vec<N>, HashSet<N>);

struct Estimate<N: NodeKey> {
    loops: LoopInfo<N>,
    predecessors: HashMap<N, Vec<N>>,
    successors: HashMap<N, Vec<N>>,
    dominators: DominatorTree<N>,
    post_dominators: DominatorTree<Option<N>>,
    block_weights: HashMap<N, u64>,
    loop_weights: HashMap<LoopId, u64>,
    /// The nodes of each loop, nested loops included, in loop order.
    scopes: HashMap<LoopId, Rc<LoopNodes<N>>>,
    /// The targets of the exiting edges of the loops asked about.
    exits: HashMap<LoopId, Rc<Vec<N>>>,
}

impl<N: NodeKey> Estimate<N> {
    fn cycle(&self, node: N) -> Option<LoopId> {
        let id = self.loops.node_to_loop[&node];
        (self.loops.loops[id.0].depth > 0).then_some(id)
    }

    fn scope(&mut self, id: LoopId) -> Rc<(Vec<N>, HashSet<N>)> {
        if let Some(scope) = self.scopes.get(&id) {
            return scope.clone();
        }
        let mut nodes = Vec::new();
        let mut worklist = vec![id];
        while let Some(loop_id) = worklist.pop() {
            for member in &self.loops.loops[loop_id.0].members {
                match *member {
                    Member::Loop(inner) => worklist.push(inner),
                    Member::Node(node) => nodes.push(node),
                }
            }
        }
        let set = nodes.iter().copied().collect();
        let scope = Rc::new((nodes, set));
        self.scopes.insert(id, scope.clone());
        scope
    }

    fn contains(&self, outer: LoopId, inner: LoopId) -> bool {
        let outer_depth = self.loops.loops[outer.0].depth;
        let mut current = Some(inner);
        while let Some(id) = current {
            if self.loops.loops[id.0].depth < outer_depth {
                break;
            }
            if id == outer {
                return true;
            }
            current = self.loops.loops[id.0].parent;
        }
        false
    }

    fn is_entering(&self, source: N, dest: N) -> bool {
        let Some(dest_cycle) = self.cycle(dest) else {
            return false;
        };
        match self.cycle(source) {
            None => true,
            Some(source_cycle) => !self.contains(dest_cycle, source_cycle),
        }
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
    fn max_edge_weight(&self, source: N, dests: &[N]) -> Option<u64> {
        let mut result: Option<u64> = None;
        for &dest in dests {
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

    /// Asked for once per exiting edge until the loop has a weight, so kept.
    fn loop_exits(&mut self, id: LoopId) -> Rc<Vec<N>> {
        if let Some(exits) = self.exits.get(&id) {
            return exits.clone();
        }
        let scope = self.scope(id);
        let mut seen = HashSet::default();
        let mut exits = Vec::new();
        for &node in &scope.0 {
            for &successor in &self.successors[&node] {
                if !scope.1.contains(&successor) && seen.insert(successor) {
                    exits.push(successor);
                }
            }
        }
        let exits = Rc::new(exits);
        self.exits.insert(id, exits.clone());
        exits
    }

    /// The predecessors of the loop of `node` from outside it.
    fn entering_blocks(&mut self, node: N) -> Vec<N> {
        let cycle = self.cycle(node).expect("node is in a loop");
        let scope = self.scope(cycle);
        let mut result = Vec::new();
        for &member in &scope.0 {
            for &predecessor in &self.predecessors[&member] {
                if !scope.1.contains(&predecessor) {
                    result.push(predecessor);
                }
            }
        }
        result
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
                let exits = self.loop_exits(cycle);
                if let Some(weight) = self.max_edge_weight(node, &exits) {
                    // A loop that is never left is entered at most once.
                    self.loop_weights
                        .insert(cycle, weight.max(WEIGHT_LOWEST_NON_ZERO));
                    let entering = self.entering_blocks(node);
                    blocks.extend(entering);
                }
            }
            while let Some(node) = blocks.pop() {
                if self.block_weights.contains_key(&node) {
                    continue;
                }
                // The weight of the hottest path on.
                let successors = self.successors[&node].clone();
                if let Some(weight) = self.max_edge_weight(node, &successors) {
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
            let scope = self.scope(cycle);
            unlikely = facts.unlikely_successors(node, &|n| scope.1.contains(&n));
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
    let mut estimate = Estimate {
        loops,
        predecessors: preds,
        successors: succs.clone(),
        dominators,
        post_dominators: post,
        block_weights: HashMap::default(),
        loop_weights: HashMap::default(),
        scopes: HashMap::default(),
        exits: HashMap::default(),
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
