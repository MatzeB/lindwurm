//! Owned facts valid while the emitter inserts instructions without CFG edits.
use super::*;
pub(super) struct LoopPlacement {
    pub members: HashSet<BlockId>,
    /// A unique outside predecessor, which may conditionally skip the loop:
    /// Python's `_preheader`, where counter starts and hoisted values go.
    pub entry: Option<BlockId>,
    pub latch: Option<BlockId>,
    pub predecessors: Vec<BlockId>,
    depth: usize,
    /// Whether the header dominates every block of the loop. Strength reduction also calls a
    /// cycle entered elsewhere a loop (an irreducible region); what goes in front of its
    /// header does not dominate it, so code moves out of no such loop (Python's `_natural`).
    natural: bool,
}
pub(super) struct Placement {
    pub function: FunctionId,
    pub loops: HashMap<BlockId, LoopPlacement>,
    dominance: HashMap<BlockId, (usize, usize)>,
}
impl Placement {
    pub fn strictly_dominates(&self, source: BlockId, target: BlockId) -> bool {
        source != target
            && self.dominance.get(&source).is_some_and(|&(first, last)| {
                self.dominance
                    .get(&target)
                    .is_some_and(|&(position, _)| first <= position && position <= last)
            })
    }
    pub fn loops_at(&self, block: BlockId) -> Vec<BlockId> {
        let mut headers: Vec<_> = self
            .loops
            .iter()
            .filter(|(_, loop_)| loop_.natural && loop_.members.contains(&block))
            .map(|(&header, loop_)| (header, loop_.depth))
            .collect();
        headers.sort_by_key(|&(_, depth)| std::cmp::Reverse(depth));
        headers.into_iter().map(|(header, _)| header).collect()
    }
    pub fn first_insertion(
        &self,
        module: &Module,
        block: BlockId,
    ) -> Result<InstructionId, ExpansionError> {
        module
            .block(block)?
            .instructions()
            .iter()
            .copied()
            .find(|&id| {
                module
                    .instruction(id)
                    .is_ok_and(|i| i.opcode != Opcode::Phi)
            })
            .ok_or_else(|| IrError::BrokenLink.into())
    }
    pub fn new(module: &Module, function: FunctionId) -> Result<Self, ExpansionError> {
        let info = module.loop_info(function)?;
        let dominance: HashMap<BlockId, (usize, usize)> = info
            .dominance_info()
            .dominator_tree()
            .map(|tree| {
                tree.nodes
                    .iter()
                    .map(|(&b, n)| (b, (n.pre, n.last)))
                    .collect()
            })
            .unwrap_or_default();
        let loops = info
            .loops()
            .iter()
            .map(|l| {
                (
                    l.header(),
                    LoopPlacement {
                        members: l.blocks().iter().copied().collect(),
                        entry: l.predecessor(),
                        latch: l.latch(),
                        predecessors: info
                            .control_flow_graph()
                            .predecessors(l.header())
                            .unwrap()
                            .to_vec(),
                        depth: l.depth(),
                        natural: l.blocks().iter().all(|&b| {
                            b == l.header()
                                || match (dominance.get(&l.header()), dominance.get(&b)) {
                                    (Some(&(first, last)), Some(&(position, _))) => {
                                        first <= position && position <= last
                                    }
                                    // An unreachable block does not count.
                                    (_, None) => true,
                                    (None, _) => false,
                                }
                        }),
                    },
                )
            })
            .collect();
        Ok(Self {
            function,
            loops,
            dominance,
        })
    }
    pub fn anchor(
        &self,
        module: &Module,
        before: InstructionId,
        phi: bool,
    ) -> Result<(), ExpansionError> {
        let instruction = module.instruction(before)?;
        if module.block(instruction.parent)?.parent != self.function {
            return Err(IrError::CrossFunction.into());
        }
        if !phi
            && matches!(
                instruction.opcode,
                Opcode::Phi
                    | Opcode::LandingPad
                    | Opcode::CatchPad
                    | Opcode::CleanupPad
                    | Opcode::CatchSwitch
            )
        {
            return Err(ExpansionError::InvalidAnchor(before));
        }
        Ok(())
    }
    pub fn available(
        &self,
        module: &Module,
        value: ValueId,
        before: InstructionId,
    ) -> Result<bool, ExpansionError> {
        let instruction = module.instruction(before)?;
        if module.block(instruction.parent)?.parent != self.function
            || module
                .value_function(value)?
                .is_some_and(|f| f != self.function)
        {
            return Err(IrError::CrossFunction.into());
        }
        let Some(&(position, _)) = self.dominance.get(&instruction.parent) else {
            return Ok(true);
        };
        let ValueKind::Instruction(producer) = module.value(value)?.kind else {
            return Ok(true);
        };
        let source = module.instruction(producer)?;
        if source.opcode == Opcode::Invoke {
            return Ok(module
                .dominance_info(self.function)?
                .value_available_before(value, before)?);
        }
        if source.parent == instruction.parent {
            let list = module.block(source.parent)?.instructions();
            return Ok(list
                .iter()
                .position(|&i| i == producer)
                .ok_or(IrError::BrokenLink)?
                < list
                    .iter()
                    .position(|&i| i == before)
                    .ok_or(IrError::BrokenLink)?);
        }
        Ok(self
            .dominance
            .get(&source.parent)
            .is_some_and(|&(first, last)| first <= position && position <= last))
    }
    pub fn terminator(
        &self,
        module: &Module,
        block: BlockId,
    ) -> Result<InstructionId, ExpansionError> {
        module
            .block(block)?
            .instructions()
            .last()
            .copied()
            .ok_or_else(|| IrError::BrokenLink.into())
    }
    pub fn hoisted(
        &self,
        module: &Module,
        before: InstructionId,
        values: &[ValueId],
    ) -> Result<InstructionId, ExpansionError> {
        let block = module.instruction(before)?.parent;
        let mut loops: Vec<_> = self
            .loops
            .values()
            .filter(|l| l.natural && l.members.contains(&block))
            .collect();
        loops.sort_by_key(|l| std::cmp::Reverse(l.depth));
        let mut result = before;
        'hoist: for loop_ in loops {
            for &value in values {
                if let ValueKind::Instruction(id) = module.value(value)?.kind
                    && loop_.members.contains(&module.instruction(id)?.parent)
                {
                    break 'hoist;
                }
            }
            let Some(preheader) = loop_.entry else {
                break;
            };
            let target = self.terminator(module, preheader)?;
            for &value in values {
                if !self.available(module, value, target)? {
                    break 'hoist;
                }
            }
            match self.anchor(module, target, false) {
                Ok(()) => result = target,
                Err(ExpansionError::InvalidAnchor(_)) => break,
                Err(error) => return Err(error),
            }
        }
        Ok(result)
    }
}
