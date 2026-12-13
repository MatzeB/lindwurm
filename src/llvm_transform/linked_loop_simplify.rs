//! Loop preparation through grouped predecessor splitting.
use crate::hash::HashSet;
use crate::llvm_ir::{BlockId, IrError, Module, Opcode, OperandOwner};

struct SplitGroup {
    destination: BlockId,
    sources: Vec<BlockId>,
    latch: bool,
}

enum SplitPlan {
    Ordinary(SplitGroup),
    LandingPad(BlockId),
}

/// Give a reachable natural loop a single-edge preheader, one backedge, and
/// dedicated exits. Returns newly created blocks, or None without mutation if
/// the loop needs unsupported edge/EH handling. An already prepared loop
/// returns an empty list. Ordinary PHIs are merged through split_predecessors;
/// shared landingpad exits use split_landingpad_predecessors for every unwind
/// predecessor, including those outside the loop. Original block/value
/// identities survive. New blocks have no debug names. Funclet pads and other
/// unsupported terminators still decline before any edit.
///
/// The complete split plan is checked before mutation. Input and output undergo
/// module verification. Rebuild loop/dominance analyses after successful edits.
/// A later error can leave earlier verified splits; None guarantees no edits.
pub fn simplify_loop(
    module: &mut Module,
    header: BlockId,
) -> Result<Option<Vec<BlockId>>, IrError> {
    let function = module.block(header)?.parent;
    crate::llvm_transform::verify_between_passes(module)?;
    let loops = module.loop_info(function)?;
    let Some(natural) = loops.loop_for_header(header)? else {
        return Ok(None);
    };
    let blocks = natural.blocks().to_vec();
    let added = simplify_loop_of(module, header, &blocks)?;
    crate::llvm_transform::verify_between_passes(module)?;
    Ok(added)
}

/// The sources of the edges into `block`, one per edge.
fn edge_sources(module: &Module, block: BlockId) -> Result<Vec<BlockId>, IrError> {
    let mut sources = Vec::new();
    for use_ in module.value_uses(module.block(block)?.value)? {
        if let OperandOwner::Instruction(user) = use_.owner {
            let user = module.instruction(user)?;
            if user.opcode.is_terminator() {
                sources.push(user.parent);
            }
        }
    }
    Ok(sources)
}

/// What [`enter_loop`] found or did.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LoopEntry {
    /// There was such a block.
    Present,
    /// A preheader was added, which the caller's loops miss.
    Added,
    /// There has to be one and the edges cannot be moved.
    Closed,
}

/// See that a single edge enters the loop of `header` with these `blocks` from outside, from a block
/// that can compute in front of its terminator what the loop reads (Python's `enter_loop`): a
/// terminator with a result, an invoke, may define some of it. The normal edge of an invoke moves,
/// too.
pub(super) fn enter_loop(
    module: &mut Module,
    header: BlockId,
    blocks: &HashSet<BlockId>,
) -> Result<LoopEntry, IrError> {
    let mut outside = edge_sources(module, header)?;
    outside.retain(|source| !blocks.contains(source));
    let terminator = |source: BlockId| {
        let last = module.block(source)?.instructions().last();
        module.instruction(*last.ok_or(IrError::BrokenLink)?)
    };
    if let [source] = outside[..]
        && terminator(source)?.result.is_none()
    {
        return Ok(LoopEntry::Present);
    }
    for &source in &outside {
        let closed = match terminator(source)?.opcode {
            Opcode::Br | Opcode::Switch => false,
            Opcode::Invoke => module.successors(source)?.get(1) == Some(&header),
            _ => true,
        };
        if closed {
            return Ok(LoopEntry::Closed);
        }
    }
    if outside.is_empty() {
        return Ok(LoopEntry::Closed);
    }
    let mut name = module
        .name(module.block(header)?.value)?
        .unwrap_or_default()
        .to_vec();
    name.extend(b".preheader");
    module.split_predecessors_unverified(header, &outside, Some(name.into()))?;
    Ok(LoopEntry::Added)
}

/// [`simplify_loop`] for the loop of `header` with these `blocks`, in function order. Only they,
/// the exits and the edges into those and the header are looked at: finding the loops of the
/// function again for each would take time quadratic in a function with many loops.
pub(super) fn simplify_loop_of(
    module: &mut Module,
    header: BlockId,
    blocks: &[BlockId],
) -> Result<Option<Vec<BlockId>>, IrError> {
    let members: HashSet<BlockId> = blocks.iter().copied().collect();
    let distinct = |sources: &[BlockId], inside: bool| {
        let mut found = Vec::new();
        for &source in sources {
            if members.contains(&source) == inside && !found.contains(&source) {
                found.push(source);
            }
        }
        found
    };
    let entering = edge_sources(module, header)?;
    let outside = distinct(&entering, false);
    let inside = distinct(&entering, true);
    if outside.is_empty() || inside.is_empty() {
        return Ok(None);
    }
    let has_preheader = match outside[..] {
        [source] => {
            let terminator = *module
                .block(source)?
                .instructions()
                .last()
                .ok_or(IrError::BrokenLink)?;
            module.successors(source)? == [header]
                && matches!(
                    module.instruction(terminator)?.opcode,
                    Opcode::Br | Opcode::Switch | Opcode::IndirectBr
                )
        }
        _ => false,
    };
    let backedges = entering.iter().filter(|&b| members.contains(b)).count();
    let mut exits = Vec::new();
    let mut seen = HashSet::default();
    for &block in blocks {
        for target in module.successors(block)? {
            if !members.contains(&target) && seen.insert(target) {
                exits.push(target);
            }
        }
    }
    let mut plans = Vec::new();
    if !has_preheader {
        plans.push(SplitGroup {
            destination: header,
            sources: outside,
            latch: false,
        });
    }
    if backedges != 1 {
        plans.push(SplitGroup {
            destination: header,
            sources: inside,
            latch: true,
        });
    }
    for exit in exits {
        let predecessors = edge_sources(module, exit)?;
        if predecessors.iter().all(|b| members.contains(b)) {
            continue;
        }
        plans.push(SplitGroup {
            destination: exit,
            sources: distinct(&predecessors, true),
            latch: false,
        });
    }
    let mut checked = Vec::new();
    for plan in plans {
        let first = module
            .block(plan.destination)?
            .instructions()
            .iter()
            .copied()
            .find(|&id| module.instruction(id).unwrap().opcode != Opcode::Phi)
            .unwrap();
        // Python moves only the edges of a `br` or `switch` (`_movable`) and declines, changing
        // nothing, where another terminator (an invoke, say) is among the predecessors to split.
        for &source in &plan.sources {
            let terminator = *module
                .block(source)?
                .instructions()
                .last()
                .ok_or(IrError::BrokenLink)?;
            if !matches!(
                module.instruction(terminator)?.opcode,
                Opcode::Br | Opcode::Switch
            ) {
                return Ok(None);
            }
        }
        match module.instruction(first)?.opcode {
            Opcode::LandingPad => {
                // Only exits can use this repair: replacing an EH loop header
                // is not ordinary preheader/latch preparation. All predecessors
                // are split, so preflight outside sources as well as loop ones.
                if plan.destination == header {
                    return Ok(None);
                }
                for source in edge_sources(module, plan.destination)? {
                    let terminator = *module.block(source)?.instructions().last().unwrap();
                    let successors = module.successors(source)?;
                    if module.instruction(terminator)?.opcode != Opcode::Invoke
                        || successors.get(1) != Some(&plan.destination)
                        || successors.first() == Some(&plan.destination)
                    {
                        return Ok(None);
                    }
                }
                checked.push(SplitPlan::LandingPad(plan.destination));
            }
            Opcode::CatchPad | Opcode::CleanupPad | Opcode::CatchSwitch => return Ok(None),
            _ => {
                for &source in &plan.sources {
                    match module.predecessor_split_slots(source, plan.destination) {
                        Ok(_) => {}
                        Err(IrError::InvalidEdgeSplit) => return Ok(None),
                        Err(error) => return Err(error),
                    }
                }
                checked.push(SplitPlan::Ordinary(plan));
            }
        }
    }
    let mut added = Vec::new();
    for plan in checked {
        let plan = match plan {
            SplitPlan::LandingPad(destination) => {
                added.extend(
                    module
                        .split_landingpad_predecessors(destination)?
                        .into_iter()
                        .map(|split| split.block),
                );
                continue;
            }
            SplitPlan::Ordinary(plan) => plan,
        };
        // Python names them after the loop's header.
        let header_name = module
            .name(module.block(header)?.value)?
            .unwrap_or_default()
            .to_vec();
        let suffix = if plan.latch {
            "backedge"
        } else if plan.destination == header {
            "preheader"
        } else {
            "loopexit"
        };
        let split = module.split_predecessors_unverified(
            plan.destination,
            &plan.sources,
            Some([&header_name[..], b".", suffix.as_bytes()].concat().into()),
        )?;
        if plan.latch {
            // Python places the merged latch after its last original source.
            let order = module.function(module.block(header)?.parent)?.blocks();
            let position = order
                .iter()
                .rposition(|b| plan.sources.contains(b))
                .unwrap()
                + 1;
            match order.get(position).copied() {
                Some(next) => module.move_block_before(split, next)?,
                None => module.move_block_to_end(split)?,
            }
        }
        added.push(split);
    }
    Ok(Some(added))
}
