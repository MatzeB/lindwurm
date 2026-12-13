//! Existing values for the invariant registers of an exit compare.
//!
//! Python (LLVM's `FindValueInExprValueMap`) keeps a program value that already
//! computes a register of a compare that becomes a test against zero, instead of
//! rebuilding it: the rebuilt expression lacks the original's flags, so the scan
//! for an identical instruction misses it. Expressions with a recurrence are
//! always built.
use super::*;
use crate::hash::HashSet;
use crate::llvm_analysis::lsr_registers::Register;
use crate::llvm_analysis::recurrence::{Factor, LoopRecurrences, RecurrenceError, Term};
use crate::llvm_ir::{GepProperties, OperandOwner};

/// The values a form takes as they are, its leaves but constants (Python's `unknown_values`),
/// in the order of Python's walk of the form's node: a stack, so the operands of a sum, product
/// or bound are visited last first; false where it has a recurrence. A value already found keeps
/// its place.
fn linear_leaves(
    analysis: &LoopRecurrences<'_>,
    linear: &crate::llvm_analysis::recurrence::Linear,
    leaves: &mut Vec<ValueId>,
) -> Result<bool, RecurrenceError> {
    // The constant is the last operand of the node, and has no leaves.
    for (term, _) in linear.terms().iter().rev() {
        if !term_leaves(analysis, *term, leaves)? {
            return Ok(false);
        }
    }
    Ok(true)
}

/// [`linear_leaves`] of one term.
fn term_leaves(
    analysis: &LoopRecurrences<'_>,
    term: crate::llvm_analysis::recurrence::TermId,
    leaves: &mut Vec<ValueId>,
) -> Result<bool, RecurrenceError> {
    match analysis.expressions().term(term)? {
        Term::Value(value) => {
            if !leaves.contains(value) {
                leaves.push(*value);
            }
        }
        Term::Recurrence { .. } => return Ok(false),
        Term::MinMax { operands, .. } => {
            for operand in operands.iter().rev() {
                if !linear_leaves(analysis, operand, leaves)? {
                    return Ok(false);
                }
            }
        }
        Term::Quotient {
            numerator: value, ..
        }
        | Term::Extended { value, .. } => return linear_leaves(analysis, value, leaves),
        Term::Product { factors, .. } => {
            for factor in factors.iter().rev() {
                let known = match factor {
                    Factor::Term(term) => term_leaves(analysis, *term, leaves)?,
                    Factor::Sum(sum) => linear_leaves(analysis, sum, leaves)?,
                };
                if !known {
                    return Ok(false);
                }
            }
        }
    }
    Ok(true)
}

/// Whether `value` computes its description from `leaves` without
/// poison-generating flags or `inbounds`; a walk of more than 16 values gives up.
fn flag_free(
    module: &Module,
    value: ValueId,
    leaves: &HashSet<ValueId>,
) -> Result<bool, RecurrenceError> {
    let mut pending = vec![value];
    let mut seen = HashSet::default();
    while let Some(current) = pending.pop() {
        // A function or global is a constant too: the callee of an intrinsic call.
        if seen.contains(&current)
            || leaves.contains(&current)
            || module.value(current)?.constant().is_some()
            || matches!(
                module.value(current)?.kind,
                ValueKind::Constant
                    | ValueKind::Global(_)
                    | ValueKind::Function(_)
                    | ValueKind::IndirectSymbol(_)
            )
        {
            continue;
        }
        seen.insert(current);
        let ValueKind::Instruction(id) = module.value(current)?.kind else {
            return Ok(false);
        };
        if seen.len() > 16 {
            return Ok(false);
        }
        let instruction = module.instruction(id)?;
        if instruction.has_poison_generating_flags()
            || instruction
                .gep_properties()
                .is_some_and(|p: &GepProperties| p.inbounds || p.nusw || p.nuw)
        {
            return Ok(false);
        }
        for &slot in instruction.operands() {
            if let Some(operand) = module.operand(slot)?.value
                && !matches!(module.value(operand)?.kind, ValueKind::Block(_))
            {
                pending.push(operand);
            }
        }
    }
    Ok(true)
}

/// The invariant description of `value` when it is an instruction outside the
/// loop; None for recurrences and loop-variant values.
fn described(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    members: &HashSet<BlockId>,
    value: ValueId,
) -> Result<Option<Register>, RecurrenceError> {
    let ValueKind::Instruction(id) = analysis.module().value(value)?.kind else {
        return Ok(None);
    };
    if members.contains(&analysis.module().instruction(id)?.parent) {
        return Ok(None);
    }
    Ok(analysis
        .describe(header, value)?
        .filter(|expression| expression.has_zero_step()))
}

/// An existing value that computes `register` for the compare `compare`.
pub(super) fn compared_invariant(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    compare: InstructionId,
    register: &Register,
) -> Result<Option<ValueId>, RecurrenceError> {
    if !register.has_zero_step() {
        return Ok(None);
    }
    // The base is the first operand of the start's node, so the walk reaches it last.
    let mut ordered = Vec::new();
    if !linear_leaves(analysis, &register.start, &mut ordered)? {
        return Ok(None);
    }
    if let Some(base) = register.base
        && !ordered.contains(&base)
    {
        ordered.push(base);
    }
    let leaves: HashSet<ValueId> = ordered.iter().copied().collect();
    let Some(natural) = analysis.loop_info().loop_for_header(header)? else {
        return Ok(None);
    };
    let members: HashSet<BlockId> = natural.blocks().iter().copied().collect();
    let function = analysis.function();
    let compare_block = analysis.module().instruction(compare)?.parent;
    let mut found: Vec<ValueId> = Vec::new();
    let mut seen: HashSet<InstructionId> = HashSet::default();
    // In walk order: describing users ranks new terms, and the bound on `seen` decides which
    // are looked at. Describing one takes all it is computed from, a whole function of merges at
    // worst, so the other conditions come first.
    let mut frontier: Vec<ValueId> = ordered;
    for _ in 0..4 {
        let mut upper = Vec::new();
        for &value in &frontier {
            let uses: Vec<_> = analysis.module().uses(value)?.to_vec();
            for slot in uses {
                let OperandOwner::Instruction(user_id) = analysis.module().operand(slot)?.owner
                else {
                    continue;
                };
                if seen.contains(&user_id) {
                    continue;
                }
                if seen.len() >= 64 {
                    break;
                }
                seen.insert(user_id);
                let user_block = analysis.module().instruction(user_id)?.parent;
                if members.contains(&user_block) {
                    continue;
                }
                let Some(result) = analysis.module().instruction(user_id)?.result else {
                    continue;
                };
                upper.push(result);
                let same_type = *analysis.module().value_type(result)? == register.ty;
                if !same_type {
                    continue;
                }
                let dominates = analysis
                    .module()
                    .dominance_info(function)?
                    .dominator_tree()
                    .is_some_and(|tree| tree.dominates(user_block, compare_block));
                if dominates
                    && flag_free(analysis.module(), result, &leaves)?
                    && described(analysis, header, &members, result)?.as_ref() == Some(register)
                {
                    found.push(result);
                }
            }
        }
        frontier = upper;
    }
    if !found.is_empty() {
        let module = analysis.module();
        let layout = module.function(function)?.blocks().to_vec();
        let mut best: Option<((usize, usize, usize), ValueId)> = None;
        for (number, &value) in found.iter().enumerate() {
            let ValueKind::Instruction(id) = module.value(value)?.kind else {
                continue;
            };
            let block = module.instruction(id)?.parent;
            let block_index = layout
                .iter()
                .position(|&b| b == block)
                .unwrap_or(usize::MAX);
            let index = module
                .block(block)?
                .instructions()
                .iter()
                .position(|&i| i == id)
                .unwrap_or(usize::MAX);
            let key = (block_index, index, number);
            if best.as_ref().is_none_or(|(known, _)| key < *known) {
                best = Some((key, value));
            }
        }
        return Ok(best.map(|(_, value)| value));
    }
    // The compare keeps its own operand where that computes the register.
    let operands: Vec<ValueId> = {
        let module = analysis.module();
        module
            .instruction(compare)?
            .operands()
            .iter()
            .filter_map(|&slot| module.operand(slot).ok().and_then(|o| o.value))
            .collect()
    };
    for operand in operands {
        if described(analysis, header, &members, operand)?.as_ref() == Some(register) {
            return Ok(Some(operand));
        }
    }
    Ok(None)
}
