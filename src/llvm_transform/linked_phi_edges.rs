//! Expansion points for selected PHI value operands, before analysis capture.
use crate::hash::HashSet;
use crate::llvm_ir::{
    BlockId, FunctionId, IrError, Module, Opcode, OperandId, OperandOwner, ValueId, ValueKind,
};

/// Prepare incoming edges used by a selected LSR solution. Ordinary instruction
/// slots are ignored; PHI slots must be value slots in this function. Split
/// non-header critical edges. An invoke's edge is split only where the slot's
/// formula reads the invoke's result ([`prepare_lsr_phi_edges_reading`]), as in
/// Python's `_rewrite_phi`; otherwise the value is expanded in front of it.
///
/// Invoke unwind edges into landing blocks stay unsplit, as in Python: the
/// value is expanded in front of the invoke. Windows funclet and indirect edges
/// remain unchanged.
///
/// As in Python (`_split_edge`, `_redirect_incoming`), all the edges from a block to the same
/// target get ONE block: every destination of the terminator that is the target goes to the new
/// block, and each PHI of the target keeps one entry for it. PHI slots of the removed entries
/// retire, and the entries behind them move.
/// Every requested slot is validated before mutation. Earlier successful splits survive a later
/// edit failure. All recurrence, loop, candidate and expansion snapshots must be rebuilt.
pub fn prepare_lsr_phi_edges(
    module: &mut Module,
    function: FunctionId,
    slots: &[OperandId],
) -> Result<Vec<BlockId>, IrError> {
    prepare_lsr_phi_edges_reading(module, function, slots, &HashSet::default())
}

/// [`prepare_lsr_phi_edges`] where the formulas of `reads_invoke`'s slots read the result of
/// the invoke that ends their incoming block: those normal edges are split too.
pub fn prepare_lsr_phi_edges_reading(
    module: &mut Module,
    function: FunctionId,
    slots: &[OperandId],
    reads_invoke: &HashSet<OperandId>,
) -> Result<Vec<BlockId>, IrError> {
    crate::llvm_transform::verify_between_passes(module)?;
    // A merge of parallel edges rebuilds the entries of the target's PHIs, and their slots with
    // them: each pending edge is held as its PHI and source block, and its slot found again.
    let pending = phi_edges_to_prepare(module, function, slots, reads_invoke)?
        .into_iter()
        .map(|slot| {
            let OperandOwner::Instruction(phi) = module.operand(slot)?.owner else {
                return Err(IrError::InvalidPhi);
            };
            Ok((phi, module.phi_incoming_edge(slot)?.source))
        })
        .collect::<Result<Vec<_>, IrError>>()?;
    if pending.is_empty() {
        return Ok(Vec::new());
    }
    super::loop_analysis::graph_changed();
    // One preparation call is one batch. Other LSR edits can intervene
    // between calls, so each checks its input independently. On failure,
    // roll back and replay checked edits for the first error and the same
    // successfully committed prefix as a series of single splits.
    if !cfg!(debug_assertions)
        && !crate::driver::verify_between_passes()
        && let Ok(added) = prepare_batch(module, function, &pending)
    {
        return Ok(added);
    }
    split_edges(module, function, &pending, true)
}

type Pending = (crate::llvm_ir::InstructionId, BlockId);

fn prepare_batch(
    module: &mut Module,
    function: FunctionId,
    pending: &[Pending],
) -> Result<Vec<BlockId>, IrError> {
    module.verify_function(function)?;
    let edges = pending
        .iter()
        .map(|&(phi, source)| module.phi_incoming_edge(first_incoming_from(module, phi, source)?))
        .collect::<Result<Vec<_>, _>>()?;
    module.phi_edges_transaction(&edges, |module| {
        let added = split_edges(module, function, pending, false)?;
        module.verify_function(function)?;
        Ok(added)
    })
}

fn split_edges(
    module: &mut Module,
    function: FunctionId,
    pending: &[Pending],
    check_each: bool,
) -> Result<Vec<BlockId>, IrError> {
    let mut added = Vec::new();
    for &(phi, source) in pending {
        // The first entry from the source is the one that stays, in its place.
        let slot = first_incoming_from(module, phi, source)?;
        let edge = module.phi_incoming_edge(slot)?;
        let target = edge.destination;
        let name = |block| -> Result<Vec<u8>, IrError> {
            Ok(module
                .name(module.block(block)?.value)?
                .unwrap_or_default()
                .to_vec())
        };
        let wanted = [&name(edge.source)?[..], b".", &name(target)?, b"_crit_edge"].concat();
        // A name of the function's own is made unique as Python's `Namer` does.
        let mut taken: HashSet<Vec<u8>> = HashSet::default();
        for value in module.local_values(function)? {
            taken.extend(module.name(value)?.map(<[u8]>::to_vec));
        }
        let mut split_name = wanted.clone();
        let mut serial = 0;
        while taken.contains(&split_name) {
            serial += 1;
            split_name = [&wanted[..], serial.to_string().as_bytes()].concat();
        }
        let block = if check_each {
            module.split_phi_incoming_edge_and_verify_function(slot, Some(split_name.into()))?
        } else {
            module.split_edge(edge.source, edge.successor_index, Some(split_name.into()))?
        };
        // Python inserts the split block in front of its target.
        module.move_block_before(block, target)?;
        module.forget_graph();
        if merge_parallel_edges(module, edge.source, target, block)? && check_each {
            module.verify_function(function)?;
        }
        added.push(block);
    }
    Ok(added)
}

/// The value slot of the first entry of `phi` that comes from `source`.
fn first_incoming_from(
    module: &Module,
    phi: crate::llvm_ir::InstructionId,
    source: BlockId,
) -> Result<OperandId, IrError> {
    let source = module.block(source)?.value;
    for pair in module
        .instruction(phi)?
        .phi_incomings()
        .ok_or(IrError::InvalidPhi)?
    {
        if module.operand(pair.predecessor)?.value == Some(source) {
            return Ok(pair.value);
        }
    }
    Err(IrError::InvalidPhi)
}

/// After one edge from `source` to `target` went through `block`: send the further edges
/// between the two through `block` as well. Each PHI of `target` then has one entry too many
/// for each of them, which is removed the way `PHINode::removeIncomingValue()` does it, by
/// moving the last entry into its place (Python's `_redirect_incoming`).
fn merge_parallel_edges(
    module: &mut Module,
    source: BlockId,
    target: BlockId,
    block: BlockId,
) -> Result<bool, IrError> {
    let terminator = *module
        .block(source)?
        .instructions()
        .last()
        .ok_or(IrError::BrokenLink)?;
    // Only a branch or switch has several destinations that can be the same block here; the
    // other operands of a terminator are not block labels of this kind.
    if !matches!(
        module.instruction(terminator)?.opcode,
        Opcode::Br | Opcode::Switch
    ) {
        return Ok(false);
    }
    let (source_value, target_value, block_value) = (
        module.block(source)?.value,
        module.block(target)?.value,
        module.block(block)?.value,
    );
    let labels: Vec<(OperandId, ValueId)> = module
        .instruction(terminator)?
        .operands()
        .iter()
        .copied()
        .filter(|&slot| {
            module
                .operand(slot)
                .is_ok_and(|operand| operand.value == Some(target_value))
        })
        .map(|slot| (slot, block_value))
        .collect();
    if labels.is_empty() {
        return Ok(false);
    }
    let phis: Vec<_> = module
        .block(target)?
        .instructions()
        .iter()
        .copied()
        .take_while(|&id| {
            module
                .instruction(id)
                .is_ok_and(|i| i.opcode == Opcode::Phi)
        })
        .collect();
    for phi in phis {
        let mut pairs = Vec::new();
        for pair in module
            .instruction(phi)?
            .phi_incomings()
            .ok_or(IrError::InvalidPhi)?
        {
            let value = module
                .operand(pair.value)?
                .value
                .ok_or(IrError::BrokenLink)?;
            let predecessor = module
                .operand(pair.predecessor)?
                .value
                .ok_or(IrError::BrokenLink)?;
            pairs.push((value, predecessor));
        }
        while let Some(position) = pairs.iter().position(|&(_, from)| from == source_value) {
            pairs.swap_remove(position);
        }
        let incoming = pairs
            .into_iter()
            .map(|(value, from)| match module.value(from)?.kind {
                ValueKind::Block(from) => Ok((value, from)),
                _ => Err(IrError::InvalidPhi),
            })
            .collect::<Result<Vec<_>, IrError>>()?;
        module.set_phi_incomings(phi, &incoming)?;
    }
    module.set_operands(&labels)?;
    module.forget_graph();
    Ok(true)
}

/// `reads_invoke` holds the phi slots whose formula reads the result of the invoke that ends
/// the incoming block: Python splits that edge as well (`_rewrite_phi`).
pub(super) fn phi_edges_to_prepare(
    module: &Module,
    function: FunctionId,
    slots: &[OperandId],
    reads_invoke: &HashSet<OperandId>,
) -> Result<Vec<OperandId>, IrError> {
    let loops = module.loop_info(function)?;
    let mut seen = HashSet::default();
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
        let reads = terminator.opcode == Opcode::Invoke && reads_invoke.contains(&slot);
        if ((supported && critical) || reads) && seen.insert((edge.source, edge.destination)) {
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn failed_batch_restores_parallel_phi_slots_before_checked_replay() {
        let mut module = crate::llvm_parse::parse_module(
            r#"define i32 @batch(i32 %tag, i32 %x) {
entry:
  switch i32 %tag, label %join [i32 0, label %join i32 1, label %other]
other:
  br label %join
join:
  %p = phi i32 [%x, %entry], [%x, %entry], [0, %other]
  ret i32 %p
}"#,
        )
        .unwrap();
        let (function, data) = module.functions().next().unwrap();
        let source = data.blocks()[0];
        let phi = module.block(data.blocks()[2]).unwrap().instructions()[0];
        let slots = module.instruction(phi).unwrap().operands().to_vec();
        // A deliberately repeated request fails only after the first split
        // retires two slots and moves the last incoming into their place.
        let pending = [(phi, source); 2];
        let before = module.state_text();
        assert_eq!(
            prepare_batch(&mut module, function, &pending),
            Err(IrError::InvalidPhi)
        );
        assert_eq!(module.state_text(), before);
        module.verify().unwrap();
        assert_eq!(
            split_edges(&mut module, function, &pending, true),
            Err(IrError::InvalidPhi)
        );
        assert_eq!(module.instruction(phi).unwrap().operands(), &slots[..4]);
        module.verify().unwrap();
    }
}
