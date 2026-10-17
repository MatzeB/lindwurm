//! Loop preparation through grouped predecessor splitting.
use crate::graph::loops::{LoopId, compute_loopinfo};
use crate::llvm_ir::{BlockId, IrError, Module, Opcode};
use std::collections::HashSet;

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
    let cfg = module.control_flow_graph(function)?;
    let Some(entry) = cfg.entry() else {
        return Ok(None);
    };
    let loops = compute_loopinfo(
        entry,
        |b| cfg.predecessors(b).unwrap().to_vec(),
        |b| cfg.successors(b).unwrap().to_vec(),
    );
    let Some(id) = (1..loops.loops.len())
        .map(LoopId)
        .find(|&id| loops.header(id) == header)
    else {
        return Ok(None);
    };
    let members: HashSet<_> = loops.nodes_in(id).into_iter().collect();
    let tree = cfg.dominator_tree().unwrap();
    if members.iter().any(|&b| !tree.dominates(header, b)) {
        return Ok(None);
    }
    let mut outside = Vec::new();
    let mut inside = Vec::new();
    let mut inside_edges = 0;
    for &predecessor in cfg.predecessors(header)? {
        let group = if members.contains(&predecessor) {
            inside_edges += 1;
            &mut inside
        } else {
            &mut outside
        };
        if !group.contains(&predecessor) {
            group.push(predecessor);
        }
    }
    if outside.is_empty() || inside.is_empty() {
        return Ok(None);
    }
    let mut plans = Vec::new();
    let outside_terminator = *module.block(outside[0])?.instructions().last().unwrap();
    let ordinary_preheader = matches!(
        module.instruction(outside_terminator)?.opcode,
        Opcode::Br | Opcode::Switch | Opcode::IndirectBr
    );
    if outside.len() != 1 || cfg.successors(outside[0])? != [header] || !ordinary_preheader {
        plans.push(SplitGroup {
            destination: header,
            sources: outside,
            latch: false,
        });
    }
    if inside_edges > 1 {
        plans.push(SplitGroup {
            destination: header,
            sources: inside,
            latch: true,
        });
    }
    let mut exits = Vec::new();
    for &block in cfg.blocks() {
        if !members.contains(&block) {
            continue;
        }
        for &successor in cfg.successors(block)? {
            if !members.contains(&successor) && !exits.contains(&successor) {
                exits.push(successor);
            }
        }
    }
    for exit in exits {
        let predecessors = cfg.predecessors(exit)?;
        if predecessors.iter().all(|b| members.contains(b)) {
            continue;
        }
        let mut sources = Vec::new();
        for &predecessor in predecessors {
            if members.contains(&predecessor) && !sources.contains(&predecessor) {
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
