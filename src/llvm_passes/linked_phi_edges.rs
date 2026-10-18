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
/// Unwind and indirect edges are left unchanged for specialized handling.
/// Every requested slot is validated before mutation. Each split is checked
/// transactionally; earlier successful splits survive a later edit failure.
/// All recurrence, loop, candidate and expansion snapshots must be rebuilt.
pub fn prepare_lsr_phi_edges(
    module: &mut Module,
    function: FunctionId,
    slots: &[OperandId],
) -> Result<Vec<BlockId>, IrError> {
    module.verify()?;
    let pending = phi_edges_to_prepare(module, function, slots)?;
    pending
        .into_iter()
        .map(|slot| module.split_phi_incoming_edge(slot, None))
        .collect()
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
        let supported = matches!(terminator.opcode, Opcode::Br | Opcode::Switch) || normal;
        let critical = instruction.operands().len() > 2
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
