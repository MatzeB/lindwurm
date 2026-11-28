//! Reachable cycle forests, including irreducible regions, using LLVM's DFS model.
use super::*;
use crate::graph::dfs::pre_and_postorder;

/// A cyclic region in a DFS-based cycle forest. Unlike a natural loop, a cycle
/// may have several entries. An irreducible cycle's chosen header depends on
/// DFS successor order and need not dominate its blocks.
#[derive(Debug)]
pub struct Cycle {
    header: BlockId,
    blocks: Vec<BlockId>,
    members: HashSet<BlockId>,
    entries: Vec<BlockId>,
    parent: Option<BlockId>,
    children: Vec<BlockId>,
    depth: usize,
}

impl Cycle {
    pub fn header(&self) -> BlockId {
        self.header
    }
    /// All blocks including nested cycles, in function layout order.
    pub fn blocks(&self) -> &[BlockId] {
        &self.blocks
    }
    pub fn contains(&self, block: BlockId) -> bool {
        self.members.contains(&block)
    }
    /// Header first, followed by other entries in layout order. Parallel edges
    /// do not duplicate entries. Unreachable incoming predecessors still count
    /// as external entries, matching LLVM's cycle construction.
    pub fn entries(&self) -> &[BlockId] {
        &self.entries
    }
    pub fn is_reducible(&self) -> bool {
        self.entries.len() == 1
    }
    pub fn parent(&self) -> Option<BlockId> {
        self.parent
    }
    /// Child cycle headers in layout order.
    pub fn children(&self) -> &[BlockId] {
        &self.children
    }
    pub fn depth(&self) -> usize {
        self.depth
    }
}

/// Immutable module-borrowed cycle forest. Only entry-reachable blocks are
/// analyzed. Uses LLVM CycleInfo's reverse-successor DFS and bottom-up cycle
/// discovery, not the natural-loop dominance-backedge definition.
/// Header handles identify cycles within this view; rebuild after CFG edits.
#[derive(Debug)]
pub struct CycleInfo<'a> {
    cfg: ControlFlowGraph<'a>,
    cycles: Vec<Cycle>,
    headers: HashMap<BlockId, usize>,
    innermost: HashMap<BlockId, BlockId>,
    roots: Vec<BlockId>,
}

impl CycleInfo<'_> {
    pub fn function(&self) -> FunctionId {
        self.cfg.function()
    }
    pub fn control_flow_graph(&self) -> &ControlFlowGraph<'_> {
        &self.cfg
    }
    /// All cycles in header layout order. Depth describes their nesting.
    pub fn cycles(&self) -> &[Cycle] {
        &self.cycles
    }
    pub fn roots(&self) -> &[BlockId] {
        &self.roots
    }
    fn check_block(&self, block: BlockId) -> Result<(), IrError> {
        if self.cfg.module.block(block)?.parent != self.function() {
            return Err(IrError::CrossFunction);
        }
        Ok(())
    }
    pub fn cycle_for_header(&self, header: BlockId) -> Result<Option<&Cycle>, IrError> {
        self.check_block(header)?;
        Ok(self.headers.get(&header).map(|&i| &self.cycles[i]))
    }
    pub fn innermost_cycle(&self, block: BlockId) -> Result<Option<&Cycle>, IrError> {
        self.check_block(block)?;
        Ok(self
            .innermost
            .get(&block)
            .map(|h| &self.cycles[self.headers[h]]))
    }
}

struct BuildingCycle {
    header: BlockId,
    blocks: Vec<BlockId>,
    entries: Vec<BlockId>,
    parent: Option<usize>,
    depth: usize,
}

impl Module {
    /// Build a borrowed cycle forest even for functions containing irreducible
    /// control flow. Linked CFG terminators suffice; other instructions may be
    /// under construction. Declarations have an empty forest.
    pub fn cycle_info(&self, function: FunctionId) -> Result<CycleInfo<'_>, IrError> {
        let cfg = self.control_flow_graph(function)?;
        if let Some(entry) = cfg.entry()
            && !cfg.predecessors(entry)?.is_empty()
        {
            return Err(IrError::InvalidEntryBlock);
        }
        let mut building: Vec<BuildingCycle> = Vec::new();
        let mut innermost: HashMap<BlockId, usize> = HashMap::default();
        let mut outermost: HashMap<BlockId, usize> = HashMap::default();
        let (pre, post) = pre_and_postorder(cfg.entry(), |b| {
            // LLVM CycleInfo's traversal uses a stack populated in successor
            // order, so it visits the last successor first.
            cfg.successors(b).unwrap().iter().rev().copied().collect()
        });
        let starts: HashMap<_, _> = pre.iter().enumerate().map(|(i, &b)| (b, i)).collect();
        let ends: HashMap<_, _> = post.iter().enumerate().map(|(i, &b)| (b, i)).collect();
        let descendant = |header, block| {
            starts
                .get(&block)
                .is_some_and(|&start| starts[&header] <= start && ends[&block] <= ends[&header])
        };
        for &header in pre.iter().rev() {
            let mut pending: Vec<_> = cfg
                .predecessors(header)?
                .iter()
                .copied()
                .filter(|&b| descendant(header, b))
                .collect();
            if pending.is_empty() {
                continue;
            }
            let index = building.len();
            building.push(BuildingCycle {
                header,
                blocks: vec![header],
                entries: vec![header],
                parent: None,
                depth: 0,
            });
            innermost.entry(header).or_insert(index);
            outermost.insert(header, index);
            while let Some(block) = pending.pop() {
                if block == header {
                    continue;
                }
                let entries = if let Some(&top) = outermost.get(&block) {
                    if top == index {
                        continue;
                    }
                    building[top].parent = Some(index);
                    let child_blocks = building[top].blocks.clone();
                    for &member in &child_blocks {
                        outermost.insert(member, index);
                    }
                    building[index].blocks.extend(child_blocks);
                    building[top].entries.clone()
                } else {
                    innermost.insert(block, index);
                    outermost.insert(block, index);
                    building[index].blocks.push(block);
                    vec![block]
                };
                for entry in entries {
                    let mut outside = false;
                    for &pred in cfg.predecessors(entry)? {
                        if descendant(header, pred) {
                            pending.push(pred);
                        } else {
                            outside = true;
                        }
                    }
                    if outside && !building[index].entries.contains(&entry) {
                        building[index].entries.push(entry);
                    }
                }
            }
        }
        // Parents are discovered after their children, so reverse discovery
        // order computes every depth without recursion.
        for i in (0..building.len()).rev() {
            building[i].depth = building[i].parent.map_or(1, |p| building[p].depth + 1);
        }
        let positions: HashMap<_, _> = cfg
            .blocks()
            .iter()
            .enumerate()
            .map(|(i, &b)| (b, i))
            .collect();
        let innermost = innermost
            .into_iter()
            .map(|(b, i)| (b, building[i].header))
            .collect();
        let mut children: HashMap<_, Vec<_>> = HashMap::default();
        for cycle in &building {
            if let Some(parent) = cycle.parent {
                children
                    .entry(building[parent].header)
                    .or_default()
                    .push(cycle.header);
            }
        }
        let mut cycles: Vec<_> = building
            .iter()
            .map(|cycle| {
                let mut blocks = cycle.blocks.clone();
                blocks.sort_by_key(|b| positions[b]);
                let mut entries = cycle.entries.clone();
                entries[1..].sort_by_key(|b| positions[b]);
                let mut children = children.remove(&cycle.header).unwrap_or_default();
                children.sort_by_key(|b| positions[b]);
                Cycle {
                    header: cycle.header,
                    members: blocks.iter().copied().collect(),
                    blocks,
                    entries,
                    parent: cycle.parent.map(|p| building[p].header),
                    children,
                    depth: cycle.depth,
                }
            })
            .collect();
        cycles.sort_by_key(|cycle| positions[&cycle.header]);
        let headers = cycles
            .iter()
            .enumerate()
            .map(|(i, c)| (c.header, i))
            .collect();
        let roots = cycles
            .iter()
            .filter(|c| c.parent.is_none())
            .map(|c| c.header)
            .collect();
        Ok(CycleInfo {
            cfg,
            cycles,
            headers,
            innermost,
            roots,
        })
    }
}
