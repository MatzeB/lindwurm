//! Cleanup of explicitly selected temporary PHIs after loop transformations.
use crate::llvm_ir::{InstructionId, IrError, Module, Opcode, OperandOwner};
use std::collections::{HashSet, VecDeque};

/// Remove selected PHIs whose non-self incoming values are all one value.
/// Replacement updates every graph use (including metadata/debug operands).
/// Selected PHI users are revisited until stable; PHIs outside the supplied
/// set remain intact. Duplicates are harmless. Empty/all-self PHIs remain.
/// Use after transformations finish relying on temporary LCSSA boundaries.
///
/// All handles and PHI kinds are checked before mutation, and the module is
/// verified at both pass boundaries. Surviving IDs and CFG links stay stable.
/// Returns the number erased. A no-op leaves use-list hints unchanged.
pub fn remove_trivial_phis(module: &mut Module, phis: &[InstructionId]) -> Result<usize, IrError> {
    let mut selected = HashSet::new();
    let mut pending = VecDeque::new();
    for &id in phis {
        if module.instruction(id)?.opcode != Opcode::Phi {
            return Err(IrError::InvalidPhi);
        }
        if selected.insert(id) {
            pending.push_back(id);
        }
    }
    module.verify()?;
    let mut queued = selected.clone();
    let mut removed = 0;
    while let Some(id) = pending.pop_front() {
        queued.remove(&id);
        let instruction = module.instruction(id)?;
        let result = instruction.result.ok_or(IrError::InvalidPhi)?;
        let mut replacement = None;
        let mut distinct = false;
        for incoming in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
            let value = module
                .operand(incoming.value)?
                .value
                .ok_or(IrError::BrokenLink)?;
            if value == result {
                continue;
            }
            if replacement.is_some_and(|old| old != value) {
                distinct = true;
                break;
            }
            replacement = Some(value);
        }
        let Some(replacement) = replacement.filter(|_| !distinct) else {
            continue;
        };
        for owner in module.value_users(result)? {
            if let OperandOwner::Instruction(user) = owner
                && user != id
                && selected.contains(&user)
                && queued.insert(user)
            {
                pending.push_back(user);
            }
        }
        module.replace_all_uses(result, replacement)?;
        module.erase_instruction(id)?;
        selected.remove(&id);
        removed += 1;
    }
    module.verify()?;
    Ok(removed)
}
