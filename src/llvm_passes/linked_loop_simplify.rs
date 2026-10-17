//! Loop preparation through grouped predecessor splitting.
use crate::llvm_ir::{BlockId, IrError, Module, Opcode};

struct SplitGroup {
    destination: BlockId,
    sources: Vec<BlockId>,
    latch: bool,
}

/// Give a reachable natural loop a single-edge preheader, one backedge, and
/// dedicated exits. Returns newly created blocks, or None without mutation if
/// the loop needs unsupported edge/EH handling. An already prepared loop
/// returns an empty list. PHIs are merged through split_predecessors; original
/// block/value identities survive. New blocks have no debug names.
///
/// The complete split plan is checked before mutation. Input and output undergo
/// module verification. Rebuild loop/dominance analyses after successful edits.
pub fn simplify_loop(
    module: &mut Module,
    header: BlockId,
) -> Result<Option<Vec<BlockId>>, IrError> {
    let function = module.block(header)?.parent;
    module.verify()?;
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
    for plan in &plans {
        for &source in &plan.sources {
            let terminator = *module.block(source)?.instructions().last().unwrap();
            if !matches!(
                module.instruction(terminator)?.opcode,
                Opcode::Br | Opcode::Switch
            ) {
                return Ok(None);
            }
        }
        let first = module
            .block(plan.destination)?
            .instructions()
            .iter()
            .copied()
            .find(|&id| module.instruction(id).unwrap().opcode != Opcode::Phi)
            .unwrap();
        if matches!(
            module.instruction(first)?.opcode,
            Opcode::LandingPad | Opcode::CatchPad | Opcode::CleanupPad | Opcode::CatchSwitch
        ) {
            return Ok(None);
        }
    }
    let mut added = Vec::new();
    for plan in plans {
        let split = module.split_predecessors(plan.destination, &plan.sources, None)?;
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
    module.verify()?;
    Ok(Some(added))
}
