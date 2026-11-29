//! Graph algorithms independent of the IR, following the Python `graph/` package.
//!
//! The algorithms see a graph through [`Graph`]: the successors and predecessors of a node as
//! iterators, so that an IR answers from its own edges without building lists. [`FnGraph`]
//! makes a graph of two functions, for graphs that a pass filters or builds itself.
use std::hash::Hash;
use std::marker::PhantomData;

pub mod block_frequency;
pub mod branch_probability;
pub mod demand_placement;
pub mod dfs;
pub mod dominance;
pub mod loops;
pub mod min_cut;

/// A directed graph, by the edges of each node. Both directions list an edge once per
/// occurrence (parallel edges repeat) and in the graph's own order, which the algorithms
/// follow: it decides their traversal orders.
pub trait Graph {
    type Node: Copy + Eq + Hash;
    fn successors(&self, node: Self::Node) -> impl Iterator<Item = Self::Node>;
    fn predecessors(&self, node: Self::Node) -> impl Iterator<Item = Self::Node>;
}

impl<G: Graph> Graph for &G {
    type Node = G::Node;
    fn successors(&self, node: Self::Node) -> impl Iterator<Item = Self::Node> {
        (**self).successors(node)
    }
    fn predecessors(&self, node: Self::Node) -> impl Iterator<Item = Self::Node> {
        (**self).predecessors(node)
    }
}

/// The graph whose edges two functions give (Python's `predecessors`/`successors` callables).
pub struct FnGraph<N, P, S> {
    predecessors: P,
    successors: S,
    node: PhantomData<fn(N)>,
}

impl<N, P, S> FnGraph<N, P, S> {
    pub fn new(predecessors: P, successors: S) -> Self {
        Self {
            predecessors,
            successors,
            node: PhantomData,
        }
    }
}

impl<N, P, S, I, J> Graph for FnGraph<N, P, S>
where
    N: Copy + Eq + Hash,
    P: Fn(N) -> I,
    I: IntoIterator<Item = N>,
    S: Fn(N) -> J,
    J: IntoIterator<Item = N>,
{
    type Node = N;
    fn successors(&self, node: N) -> impl Iterator<Item = N> {
        (self.successors)(node).into_iter()
    }
    fn predecessors(&self, node: N) -> impl Iterator<Item = N> {
        (self.predecessors)(node).into_iter()
    }
}
