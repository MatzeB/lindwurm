//! Post-dominance including virtual exits and reverse-unreachable regions.
use super::{BlockId, ControlFlowGraph, FunctionId, IrError, Module};
use crate::graph::dominance::{DominatorTree, compute_dominator_tree};
use crate::hash::{HashMap, HashSet};

/// Immutable function-local post-dominance analysis, rebuilt after CFG edits.
/// Includes every block, even entry-unreachable regions. Exitless regions use
/// LLVM's deterministic reverse-DFS roots; this is not a termination proof.
#[derive(Debug)]
pub struct PostDominanceInfo<'a> {
    module: &'a Module,
    function: FunctionId,
    // None is the synthetic exit, never a manufactured IR block/value.
    tree: DominatorTree<Option<BlockId>>,
    roots: Vec<BlockId>,
    virtual_children: Vec<BlockId>,
    successors: HashMap<BlockId, Vec<BlockId>>,
}

// Find a covering set of reverse-DFS roots as in GenericDomTreeConstruction.
// A forward LIFO DFS, ordered by function layout, chooses an exitless region's
// furthest node. Reverse traversal then covers its predecessors. Candidate roots
// that can reach another root are removed, using LLVM's swap-removal order.
fn find_roots(
    blocks: &[BlockId],
    successors: &HashMap<BlockId, Vec<BlockId>>,
    predecessors: &HashMap<BlockId, Vec<BlockId>>,
) -> Vec<BlockId> {
    let mut roots = vec![];
    let mut covered = HashSet::default();
    let cover = |root, covered: &mut HashSet<BlockId>| {
        let mut pending = vec![root];
        while let Some(block) = pending.pop() {
            if covered.insert(block) {
                pending.extend_from_slice(&predecessors[&block]);
            }
        }
    };
    for &block in blocks {
        if successors[&block].is_empty() {
            roots.push(block);
            cover(block, &mut covered);
        }
    }
    let order: HashMap<_, _> = blocks.iter().enumerate().map(|(i, &b)| (b, i)).collect();
    for &block in blocks {
        if covered.contains(&block) {
            continue;
        }
        let mut visited = HashSet::default();
        let mut pending = vec![block];
        let mut furthest = block;
        while let Some(block) = pending.pop() {
            if covered.contains(&block) || !visited.insert(block) {
                continue;
            }
            furthest = block;
            let mut children = successors[&block].clone();
            children.sort_unstable_by_key(|b| order[b]);
            pending.extend(children);
        }
        roots.push(furthest);
        cover(furthest, &mut covered);
    }
    let mut index = 0;
    while index < roots.len() {
        let root = roots[index];
        if successors[&root].is_empty() {
            index += 1;
            continue;
        }
        let mut visited = HashSet::from_iter([root]);
        let mut pending = successors[&root].clone();
        let mut redundant = false;
        while let Some(block) = pending.pop() {
            if !visited.insert(block) {
                continue;
            }
            if roots.contains(&block) {
                redundant = true;
                break;
            }
            pending.extend_from_slice(&successors[&block]);
        }
        if redundant {
            roots.swap_remove(index);
        } else {
            index += 1;
        }
    }
    roots
}

impl<'a> ControlFlowGraph<'a> {
    /// Compute post-dominance over all blocks and a synthetic exit. Parallel
    /// edges are preserved; declarations have only the synthetic exit.
    pub fn post_dominance_info(&self) -> Result<PostDominanceInfo<'a>, IrError> {
        let successors: HashMap<_, _> = self
            .blocks()
            .iter()
            .map(|&b| Ok((b, self.successors(b)?.to_vec())))
            .collect::<Result<_, IrError>>()?;
        let predecessors: HashMap<_, _> = self
            .blocks()
            .iter()
            .map(|&b| Ok((b, self.predecessors(b)?.to_vec())))
            .collect::<Result<_, IrError>>()?;
        let roots = find_roots(self.blocks(), &successors, &predecessors);
        let root_set: HashSet<_> = roots.iter().copied().collect();
        let tree = compute_dominator_tree(
            None,
            |node| match node {
                None => vec![],
                Some(block) => successors[&block]
                    .iter()
                    .copied()
                    .map(Some)
                    .chain(root_set.contains(&block).then_some(None))
                    .collect(),
            },
            |node| match node {
                None => roots.iter().copied().map(Some).collect::<Vec<_>>(),
                Some(block) => predecessors[&block].iter().copied().map(Some).collect(),
            },
        );
        debug_assert_eq!(tree.nodes.len(), self.blocks().len() + 1);
        let virtual_children = self
            .blocks()
            .iter()
            .copied()
            .filter(|&b| tree.immediate_dominator(Some(b)) == Some(None))
            .collect();
        Ok(PostDominanceInfo {
            module: self.module,
            function: self.function(),
            tree,
            roots,
            virtual_children,
            successors,
        })
    }
}

impl Module {
    pub fn post_dominance_info(
        &self,
        function: FunctionId,
    ) -> Result<PostDominanceInfo<'_>, IrError> {
        self.control_flow_graph(function)?.post_dominance_info()
    }
}

impl PostDominanceInfo<'_> {
    pub fn function(&self) -> FunctionId {
        self.function
    }

    /// Reverse-DFS roots: real exits plus selected representatives of exitless
    /// regions. These need not include all children of the synthetic exit.
    pub fn roots(&self) -> &[BlockId] {
        &self.roots
    }

    /// Real blocks immediately below the synthetic exit, in function layout
    /// order. This may include branch points as well as selected roots.
    pub fn virtual_exit_children(&self) -> &[BlockId] {
        &self.virtual_children
    }

    fn check_block(&self, block: BlockId) -> Result<(), IrError> {
        if self.module.block(block)?.parent != self.function {
            return Err(IrError::CrossFunction);
        }
        Ok(())
    }

    /// None means the immediate post-dominator is the synthetic exit.
    pub fn immediate_post_dominator(&self, block: BlockId) -> Result<Option<BlockId>, IrError> {
        self.check_block(block)?;
        Ok(self.tree.immediate_dominator(Some(block)).flatten())
    }

    /// Includes reflexive post-dominance. In infinite regions the relation uses
    /// LLVM's selected-root convention, not quantification over infinite paths.
    pub fn post_dominates(&self, dominator: BlockId, block: BlockId) -> Result<bool, IrError> {
        self.check_block(dominator)?;
        self.check_block(block)?;
        Ok(self.tree.dominates(Some(dominator), Some(block)))
    }

    pub fn strictly_post_dominates(
        &self,
        dominator: BlockId,
        block: BlockId,
    ) -> Result<bool, IrError> {
        Ok(self.post_dominates(dominator, block)? && dominator != block)
    }

    /// None means the nearest common post-dominator is the synthetic exit.
    pub fn nearest_common_post_dominator(
        &self,
        a: BlockId,
        b: BlockId,
    ) -> Result<Option<BlockId>, IrError> {
        self.check_block(a)?;
        self.check_block(b)?;
        Ok(self.tree.nearest_common_dominator(Some(a), Some(b)))
    }

    /// Blocks with a successor post-dominated by `block` which are not strictly
    /// post-dominated by it. Unique results follow function layout order. This
    /// describes CFG control dependence, not implicit call/unwind effects.
    pub fn post_dominance_frontier(&self, block: BlockId) -> Result<Vec<BlockId>, IrError> {
        self.check_block(block)?;
        Ok(self
            .module
            .function(self.function)?
            .blocks()
            .iter()
            .copied()
            .filter(|&candidate| {
                !self.tree.strictly_dominates(Some(block), Some(candidate))
                    && self.successors[&candidate]
                        .iter()
                        .any(|&successor| self.tree.dominates(Some(block), Some(successor)))
            })
            .collect())
    }
}
