//! Cleanup of explicitly selected temporary PHIs after loop transformations.
use crate::graph::{dfs::postorder, loops::components};
use crate::hash::{HashMap, HashSet};
use crate::llvm_ir::{InstructionId, IrError, Module, Opcode, OperandOwner};
use std::collections::VecDeque;

/// Collapse uniform strongly connected components in dependency order. The
/// induced graph contains selected PHIs only; every other input is a boundary
/// value. Re-read inputs after earlier components fold, so no stale result
/// handles or replacement chains are needed.
fn fold_components(
    module: &mut Module,
    selected: &mut HashSet<InstructionId>,
    ordered: &[InstructionId],
    pending: &mut VecDeque<InstructionId>,
    queued: &mut HashSet<InstructionId>,
) -> Result<usize, IrError> {
    let nodes: Vec<_> = ordered
        .iter()
        .copied()
        .filter(|id| selected.contains(id))
        .collect();
    let values: HashMap<_, _> = nodes
        .iter()
        .map(|&id| {
            Ok((
                module.instruction(id)?.result.ok_or(IrError::InvalidPhi)?,
                id,
            ))
        })
        .collect::<Result<_, IrError>>()?;
    let mut predecessors: HashMap<_, Vec<_>> = nodes.iter().map(|&id| (id, Vec::new())).collect();
    let mut successors = HashMap::default();
    for &id in &nodes {
        let mut inputs = Vec::new();
        for incoming in module
            .instruction(id)?
            .phi_incomings()
            .ok_or(IrError::InvalidPhi)?
        {
            let value = module
                .operand(incoming.value)?
                .value
                .ok_or(IrError::BrokenLink)?;
            if let Some(&source) = values.get(&value) {
                inputs.push(source);
                predecessors.get_mut(&source).unwrap().push(id);
            }
        }
        successors.insert(id, inputs);
    }
    let groups = components(&nodes, &predecessors, &successors);
    let ownership: HashMap<_, _> = groups
        .iter()
        .enumerate()
        .flat_map(|(index, group)| group.iter().map(move |&id| (id, index)))
        .collect();
    let dependencies: Vec<Vec<_>> = groups
        .iter()
        .enumerate()
        .map(|(index, group)| {
            group
                .iter()
                .flat_map(|id| successors[id].iter())
                .map(|source| ownership[source])
                .filter(|&source| source != index)
                .collect()
        })
        .collect();
    let order = postorder(0..groups.len(), |index| dependencies[index].clone());
    let mut removed = 0;
    for index in order {
        let group = &groups[index];
        if group.len() < 2 {
            continue;
        }
        let internal: HashSet<_> = group
            .iter()
            .map(|&id| module.instruction(id).unwrap().result.unwrap())
            .collect();
        let mut replacement = None;
        let mut distinct = false;
        for &id in group {
            for incoming in module
                .instruction(id)?
                .phi_incomings()
                .ok_or(IrError::InvalidPhi)?
            {
                let value = module
                    .operand(incoming.value)?
                    .value
                    .ok_or(IrError::BrokenLink)?;
                if internal.contains(&value) {
                    continue;
                }
                if replacement.is_some_and(|old| old != value) {
                    distinct = true;
                    break;
                }
                replacement = Some(value);
            }
            if distinct {
                break;
            }
        }
        let Some(replacement) = replacement.filter(|_| !distinct) else {
            continue;
        };
        for &id in group {
            let result = module.instruction(id)?.result.unwrap();
            for owner in module.value_users(result)? {
                if let OperandOwner::Instruction(user) = owner
                    && selected.contains(&user)
                    && queued.insert(user)
                {
                    pending.push_back(user);
                }
            }
            module.replace_all_uses(result, replacement)?;
        }
        module.erase_instructions(group)?;
        for id in group {
            selected.remove(id);
            queued.remove(id);
        }
        removed += group.len();
    }
    Ok(removed)
}

/// Python's `remove_trivial_phis`: each of `phis`, in their order, whose inputs other than
/// itself are all one value is replaced by that value. One pass: a phi that becomes
/// trivial through a later one stays, and so does a group of phis that only feed each other.
/// A phi erased before is passed over.
pub(super) fn remove_trivial_phis_in_order(
    module: &mut Module,
    phis: &[InstructionId],
) -> Result<usize, IrError> {
    let mut removed = 0;
    for &id in phis {
        let Ok(instruction) = module.instruction(id) else {
            continue;
        };
        let result = instruction.result.ok_or(IrError::InvalidPhi)?;
        let mut values = Vec::new();
        for incoming in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
            let value = module
                .operand(incoming.value)?
                .value
                .ok_or(IrError::BrokenLink)?;
            if value != result && !values.contains(&value) {
                values.push(value);
            }
        }
        let [value] = values[..] else {
            continue;
        };
        module.replace_all_uses(result, value)?;
        module.erase_instruction(id)?;
        removed += 1;
    }
    Ok(removed)
}

/// Remove selected PHIs whose non-self incoming values are all one value,
/// including mutually dependent PHI components with one external value.
/// Replacement updates every graph use (including metadata/debug operands).
/// Selected PHI users are revisited until stable; PHIs outside the supplied
/// set remain intact. Duplicates are harmless. Collapsing a component as a
/// group requires exactly one distinct external value. Individual trivial
/// PHIs can still simplify within other components; empty/all-self PHIs remain.
/// Use after transformations finish relying on temporary LCSSA boundaries.
///
/// All handles and PHI kinds are checked before mutation, and the module is
/// verified at both pass boundaries. Surviving IDs and CFG links stay stable.
/// Returns the number erased. A no-op leaves use-list hints unchanged.
pub fn remove_trivial_phis(module: &mut Module, phis: &[InstructionId]) -> Result<usize, IrError> {
    let mut selected = HashSet::default();
    let mut ordered = Vec::new();
    let mut pending = VecDeque::new();
    for &id in phis {
        if module.instruction(id)?.opcode != Opcode::Phi {
            return Err(IrError::InvalidPhi);
        }
        if selected.insert(id) {
            ordered.push(id);
            pending.push_back(id);
        }
    }
    crate::llvm_transform::verify_between_passes(module)?;
    let mut queued = selected.clone();
    let mut removed = 0;
    loop {
        while let Some(id) = pending.pop_front() {
            queued.remove(&id);
            if !selected.contains(&id) {
                continue;
            }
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
        if selected.is_empty() {
            break;
        }
        let count = fold_components(module, &mut selected, &ordered, &mut pending, &mut queued)?;
        removed += count;
        if count == 0 {
            break;
        }
    }
    crate::llvm_transform::verify_between_passes(module)?;
    Ok(removed)
}
