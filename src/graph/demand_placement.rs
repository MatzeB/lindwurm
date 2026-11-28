use super::loops::{LoopId, LoopInfo, Member};
use crate::hash::{HashMap, HashSet};
use std::hash::Hash;

#[derive(Debug)]
pub struct PlacementBudget {
    pub remaining: usize,
    pub per_query: usize,
    pub max_sites: usize,
}
impl Default for PlacementBudget {
    fn default() -> Self {
        Self {
            remaining: 100_000,
            per_query: 8192,
            max_sites: 8,
        }
    }
}
#[derive(Debug, PartialEq, Eq)]
pub struct DemandPlan<N> {
    pub sites: Vec<N>,
    pub covered: Vec<N>,
}
/// Cached condensation graph. Rebuild after any CFG mutation.
pub struct DemandPlacementIndex<N> {
    entry: N,
    components: Vec<Vec<N>>,
    component: HashMap<N, usize>,
    cyclic: HashSet<usize>,
    successors: HashMap<N, Vec<N>>,
    predecessors: HashMap<N, Vec<N>>,
    forward: Vec<Vec<usize>>,
    backward: Vec<Vec<usize>>,
}
fn charge(budget: &mut PlacementBudget, local: &mut usize) -> Option<()> {
    if *local == 0 || budget.remaining == 0 {
        budget.remaining = budget.remaining.saturating_sub(1);
        return None;
    }
    *local -= 1;
    budget.remaining -= 1;
    Some(())
}
fn push_unique<N: Eq + Copy>(items: &mut Vec<N>, n: N) {
    if !items.contains(&n) {
        items.push(n);
    }
}
impl<N: Copy + Eq + Hash> DemandPlacementIndex<N> {
    /// Whether `n` lies in a loop (or is not covered by the index).
    pub fn in_cycle(&self, n: N) -> bool {
        self.component
            .get(&n)
            .is_none_or(|c| self.cyclic.contains(c))
    }

    /// With a scope, covers one iteration: back edges to its header and exits are omitted.
    /// The scope must have no other entry.
    pub fn build(
        loops: &LoopInfo<N>,
        successors: impl Fn(N) -> Vec<N>,
        scope: Option<LoopId>,
    ) -> Self {
        let root = scope.unwrap_or(loops.root);
        let entry = loops.header(root);
        let mut components = Vec::new();
        let mut component = HashMap::default();
        let mut cyclic = HashSet::default();
        for member in &loops.loops[root.0].members {
            let number = components.len();
            let members = match *member {
                Member::Node(n) => vec![n],
                Member::Loop(l) => {
                    cyclic.insert(number);
                    loops.nodes_in(l)
                }
            };
            for &n in &members {
                component.insert(n, number);
            }
            components.push(members);
        }
        let nodes: Vec<_> = components.iter().flatten().copied().collect();
        let successors: HashMap<_, Vec<_>> = nodes
            .iter()
            .map(|&n| {
                (
                    n,
                    successors(n)
                        .into_iter()
                        .filter(|s| component.contains_key(s) && *s != entry)
                        .collect(),
                )
            })
            .collect();
        let mut predecessors: HashMap<_, Vec<_>> = nodes.iter().map(|&n| (n, Vec::new())).collect();
        let mut forward = vec![Vec::new(); components.len()];
        let mut backward = forward.clone();
        for n in nodes {
            for &s in &successors[&n] {
                predecessors.get_mut(&s).unwrap().push(n);
                let (a, b) = (component[&n], component[&s]);
                if a != b {
                    push_unique(&mut forward[a], b);
                    push_unique(&mut backward[b], a);
                }
            }
        }
        Self {
            entry,
            components,
            component,
            cyclic,
            successors,
            predecessors,
            forward,
            backward,
        }
    }
    /// Complete plan or None for empty demands, out-of-scope nodes, unavailable sites, or fuel/copy limits.
    pub fn plan(
        &self,
        demands: impl IntoIterator<Item = N>,
        budget: &mut PlacementBudget,
    ) -> Option<DemandPlan<N>> {
        let mut local = budget.per_query;
        let mut marked = Vec::new();
        for n in demands {
            charge(budget, &mut local)?;
            push_unique(&mut marked, *self.component.get(&n)?);
        }
        if marked.is_empty() {
            return None;
        }
        let mut backward: HashSet<_> = marked.iter().copied().collect();
        let mut stack = marked.clone();
        while let Some(n) = stack.pop() {
            charge(budget, &mut local)?;
            for &p in &self.backward[n] {
                charge(budget, &mut local)?;
                if backward.insert(p) {
                    stack.push(p);
                }
            }
        }
        let mut hull = marked.clone();
        let mut in_hull: HashSet<_> = marked.iter().copied().collect();
        let mut stack = marked;
        while let Some(n) = stack.pop() {
            charge(budget, &mut local)?;
            for &s in &self.forward[n] {
                charge(budget, &mut local)?;
                if backward.contains(&s) && in_hull.insert(s) {
                    hull.push(s);
                    stack.push(s);
                }
            }
        }
        let mut sites = Vec::new();
        let mut covered = Vec::new();
        for c in hull {
            for &n in &self.components[c] {
                charge(budget, &mut local)?;
                covered.push(n);
                let inputs = &self.predecessors[&n];
                let mut boundary = Vec::new();
                for &p in inputs {
                    charge(budget, &mut local)?;
                    if !in_hull.contains(&self.component[&p]) {
                        boundary.push(p);
                    }
                }
                if n == self.entry {
                    push_unique(&mut sites, n);
                } else if !boundary.is_empty() {
                    if !self.cyclic.contains(&c) && boundary.len() == inputs.len() {
                        push_unique(&mut sites, n);
                    } else {
                        for p in boundary {
                            charge(budget, &mut local)?;
                            if self.cyclic.contains(&self.component[&p])
                                || self.successors[&p].len() != 1
                            {
                                return None;
                            }
                            push_unique(&mut sites, p);
                        }
                    }
                }
                if sites.len() > budget.max_sites {
                    return None;
                }
            }
        }
        Some(DemandPlan { sites, covered })
    }
}
