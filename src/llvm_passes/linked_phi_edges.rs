//! Expansion points for selected PHI value operands, before analysis capture.
use crate::llvm_ir::{BlockId, FunctionId, IrError, Module, Opcode, OperandId, OperandOwner};
use std::collections::HashSet;

/// Prepare incoming edges used by a selected LSR solution. Ordinary instruction
/// slots are ignored; PHI slots must be value slots in this function. Split
/// non-header critical edges and result-producing invoke/callbr normal edges,
/// including single-input PHIs. The latter makes terminator results available
/// to expansion. Normal edges are prepared conservatively even when a selected
/// formula ultimately needs no instruction reading the terminator result.
///
/// Invoke unwind edges into landing blocks stay unsplit, as in Python: the
/// value is expanded in front of the invoke. Windows funclet and indirect edges
/// remain unchanged. Existing PHI slot identities survive splitting.
/// Every requested slot is validated before mutation. Each split is checked
/// transactionally; earlier successful splits survive a later edit failure.
/// All recurrence, loop, candidate and expansion snapshots must be rebuilt.
pub fn prepare_lsr_phi_edges(
    module: &mut Module,
    function: FunctionId,
    slots: &[OperandId],
) -> Result<Vec<BlockId>, IrError> {
    crate::llvm_passes::verify_between_passes(module)?;
    let pending = phi_edges_to_prepare(module, function, slots)?;
    let mut added = Vec::new();
    for slot in pending {
        let edge = module.phi_incoming_edge(slot)?;
        let target = edge.destination;
        let name = |block| -> Result<String, IrError> {
            Ok(module
                .name(module.block(block)?.value)?
                .unwrap_or_default()
                .to_string())
        };
        let wanted = format!("{}.{}_crit_edge", name(edge.source)?, name(target)?);
        // A name of the function's own is made unique as Python's `Namer` does.
        let taken: HashSet<String> = module
            .function(function)?
            .blocks()
            .iter()
            .filter_map(|&b| name(b).ok())
            .collect();
        let mut split_name = wanted.clone();
        let mut serial = 0;
        while taken.contains(&split_name) {
            serial += 1;
            split_name = format!("{wanted}{serial}");
        }
        let block =
            module.split_phi_incoming_edge_and_verify_function(slot, Some(split_name.into()))?;
        // Python inserts the split block in front of its target.
        module.move_block_before(block, target)?;
        added.push(block);
    }
    Ok(added)
}

pub(super) fn phi_edges_to_prepare(
    module: &Module,
    function: FunctionId,
    slots: &[OperandId],
) -> Result<Vec<OperandId>, IrError> {
    let loops = module.loop_info(function)?;
    let mut seen = HashSet::new();
    let mut pending = Vec::new();
    for &slot in slots {
        let operand = module.operand(slot)?;
        let OperandOwner::Instruction(user) = operand.owner else {
            return Err(IrError::InvalidPhi);
        };
        let instruction = module.instruction(user)?;
        if module.block(instruction.parent)?.parent != function {
            return Err(IrError::CrossFunction);
        }
        if instruction.opcode != Opcode::Phi {
            continue;
        }
        let edge = module.phi_incoming_edge(slot)?;
        let terminator = module.instruction(
            *module
                .block(edge.source)?
                .instructions()
                .last()
                .ok_or(IrError::BrokenLink)?,
        )?;
        let normal = matches!(terminator.opcode, Opcode::Invoke | Opcode::CallBr)
            && edge.successor_index == 0;
        // Python expands in front of the invoke and leaves its unwind edge
        // alone, as a landing block must remain the destination of invokes.
        let supported = matches!(terminator.opcode, Opcode::Br | Opcode::Switch) || normal;
        let critical = instruction.operands().len() > 2
            && !is_landing_block(module, edge.destination)?
            && loops.loop_for_header(edge.destination)?.is_none()
            && module
                .successors(edge.source)?
                .iter()
                .copied()
                .collect::<HashSet<_>>()
                .len()
                > 1;
        if supported
            && (critical || (normal && terminator.result.is_some()))
            && seen.insert((edge.source, edge.successor_index))
        {
            pending.push(slot);
        }
    }
    Ok(pending)
}

/// Whether `block` is an unwind destination: its first non-PHI is a landing pad.
fn is_landing_block(module: &Module, block: BlockId) -> Result<bool, IrError> {
    for &id in module.block(block)?.instructions() {
        let opcode = module.instruction(id)?.opcode;
        if opcode != Opcode::Phi {
            return Ok(opcode == Opcode::LandingPad);
        }
    }
    Ok(false)
}
