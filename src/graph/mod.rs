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
pub mod disjoint_sets;
pub mod dominance;
pub mod loops;
pub mod min_cut;

/// A table from nodes to values: a hash map, or for the ids of one function's arena a slot per id
/// ([`crate::ir::IdMap`]).
pub trait NodeTable<N, V>: Default {
    fn get(&self, node: &N) -> Option<&V>;
    fn get_mut(&mut self, node: &N) -> Option<&mut V>;
    fn insert(&mut self, node: N, value: V) -> Option<V>;
    fn len(&self) -> usize;
    fn is_empty(&self) -> bool {
        self.len() == 0
    }
    fn contains_key(&self, node: &N) -> bool {
        self.get(node).is_some()
    }
}

impl<N: Eq + Hash, V> NodeTable<N, V> for crate::hash::HashMap<N, V> {
    fn get(&self, node: &N) -> Option<&V> {
        crate::hash::HashMap::get(self, node)
    }
    fn get_mut(&mut self, node: &N) -> Option<&mut V> {
        crate::hash::HashMap::get_mut(self, node)
    }
    fn insert(&mut self, node: N, value: V) -> Option<V> {
        crate::hash::HashMap::insert(self, node, value)
    }
    fn len(&self) -> usize {
        crate::hash::HashMap::len(self)
    }
}

impl<K: crate::ir::dense::DenseId, V> NodeTable<K, V> for crate::ir::IdMap<K, V> {
    fn get(&self, node: &K) -> Option<&V> {
        crate::ir::IdMap::get(self, node)
    }
    fn get_mut(&mut self, node: &K) -> Option<&mut V> {
        crate::ir::IdMap::get_mut(self, node)
    }
    fn insert(&mut self, node: K, value: V) -> Option<V> {
        crate::ir::IdMap::insert(self, node, value)
    }
    fn len(&self) -> usize {
        crate::ir::IdMap::len(self)
    }
}

/// A node of the graphs the algorithms take, with the table its results are kept in.
pub trait NodeKey: Copy + Eq + Hash + std::fmt::Debug {
    type Table<V: Clone + std::fmt::Debug>: NodeTable<Self, V> + Clone + std::fmt::Debug;
}

/// The ids of a function's arena: a slot per id.
macro_rules! dense_nodes {
    ($($node:ty),*) => {
        $(impl NodeKey for $node {
            type Table<V: Clone + std::fmt::Debug> = crate::ir::IdMap<Self, V>;
        })*
    };
}
dense_nodes!(
    crate::ir::BlockId,
    crate::ir::OperationId,
    crate::ir::ValueId
);

/// Nodes numbered by other means: hash maps.
macro_rules! hashed_nodes {
    ($($node:ty),*) => {
        $(impl NodeKey for $node {
            type Table<V: Clone + std::fmt::Debug> = crate::hash::HashMap<Self, V>;
        })*
    };
}
hashed_nodes!(
    usize,
    u32,
    i64,
    crate::llvm_ir::BlockId,
    crate::llvm_ir::InstructionId,
    crate::llvm_ir::ValueId
);

/// A graph's nodes with one more, `None` (the virtual exit of post-dominance).
impl<N: NodeKey> NodeKey for Option<N> {
    type Table<V: Clone + std::fmt::Debug> = crate::hash::HashMap<Self, V>;
}

/// A directed graph, by the edges of each node. Both directions list an edge once per
/// occurrence (parallel edges repeat) and in the graph's own order, which the algorithms
/// follow: it decides their traversal orders.
pub trait Graph {
    type Node: NodeKey;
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
    N: NodeKey,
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
