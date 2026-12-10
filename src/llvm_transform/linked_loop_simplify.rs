//! Loop preparation through grouped predecessor splitting.
use crate::llvm_ir::{BlockId, IrError, Module, Opcode};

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
    let cfg = loops.control_flow_graph();
    let mut outside = Vec::new();
    let mut inside = Vec::new();
    for &predecessor in natural.outside_predecessors() {
        if !outside.contains(&predecessor) {
            outside.push(predecessor);
        }
    }
    for &predecessor in natural.backedge_sources() {
        if !inside.contains(&predecessor) {
            inside.push(predecessor);
        }
    }
    if outside.is_empty() || inside.is_empty() {
        return Ok(None);
    }
    let mut plans = Vec::new();
    if natural.preheader().is_none() {
        plans.push(SplitGroup {
            destination: header,
            sources: outside,
            latch: false,
        });
    }
    if natural.latch().is_none() {
        plans.push(SplitGroup {
            destination: header,
            sources: inside,
            latch: true,
        });
    }
    for &exit in natural.exit_blocks() {
        let predecessors = cfg.predecessors(exit)?;
        if predecessors.iter().all(|&b| natural.contains(b)) {
            continue;
        }
        let mut sources = Vec::new();
        for &predecessor in predecessors {
            if natural.contains(predecessor) && !sources.contains(&predecessor) {
                sources.push(predecessor);
            }
        }
        plans.push(SplitGroup {
            destination: exit,
            sources,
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
                for &source in cfg.predecessors(plan.destination)? {
                    let terminator = *module.block(source)?.instructions().last().unwrap();
                    let successors = cfg.successors(source)?;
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
            let mut order = module.function(function)?.blocks().to_vec();
            order.retain(|&b| b != split);
            let position = order
                .iter()
                .rposition(|b| plan.sources.contains(b))
                .unwrap()
                + 1;
            order.insert(position, split);
            module.set_block_order(function, &order)?;
        }
        added.push(split);
    }
    crate::llvm_transform::verify_between_passes(module)?;
    Ok(Some(added))
}
