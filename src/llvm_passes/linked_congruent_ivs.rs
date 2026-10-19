//! Share congruent native header PHIs and their available increments.
use super::lsr_expand::{ExpansionError, ExpansionInputs};
use crate::llvm_analysis::recurrence::{LoopRecurrences, RecurrenceError};
use crate::llvm_ir::{
    BlockId, Constant, DataLayout, InstructionId, IrError, Module, Opcode, OperandOwner, Type,
    ValueId, ValueKind,
};

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum CongruentIvError {
    Ir(IrError),
    Recurrence(RecurrenceError),
    Expansion(ExpansionError),
}
impl From<IrError> for CongruentIvError {
    fn from(e: IrError) -> Self {
        Self::Ir(e)
    }
}
impl From<RecurrenceError> for CongruentIvError {
    fn from(e: RecurrenceError) -> Self {
        Self::Recurrence(e)
    }
}
impl From<ExpansionError> for CongruentIvError {
    fn from(e: ExpansionError) -> Self {
        Self::Expansion(e)
    }
}
impl std::fmt::Display for CongruentIvError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for CongruentIvError {}
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct CongruentIvReport {
    pub constant_phis: usize,
    pub merged_phis: usize,
    /// Includes updates replaced by an equal-phase header PHI.
    pub merged_increments: usize,
    pub moved_increments: usize,
}
impl CongruentIvReport {
    pub fn changed(&self) -> bool {
        self.constant_phis + self.merged_phis + self.merged_increments + self.moved_increments != 0
    }
}
fn result(module: &Module, id: InstructionId) -> Result<ValueId, IrError> {
    module.instruction(id)?.result.ok_or(IrError::BrokenLink)
}
fn replace(module: &mut Module, from: ValueId, to: ValueId) -> Result<bool, IrError> {
    if from == to {
        return Ok(false);
    }
    let assignments: Vec<_> = module
        .value(from)?
        .uses()
        .iter()
        .map(|&slot| (slot, to))
        .collect();
    if assignments.is_empty() {
        return Ok(false);
    }
    module.set_operands_and_verify(&assignments)?;
    Ok(true)
}
fn dominates_uses(
    module: &Module,
    value: ValueId,
    other: ValueId,
    function: crate::llvm_ir::FunctionId,
) -> Result<bool, IrError> {
    let dominance = module.dominance_info(function)?;
    for &slot in module.value(other)?.uses() {
        if matches!(module.operand(slot)?.owner, OperandOwner::Instruction(_))
            && !dominance.value_dominates_use(value, slot)?
        {
            return Ok(false);
        }
    }
    Ok(true)
}
fn merge_increment(
    module: &mut Module,
    header: BlockId,
    source_phi: ValueId,
    source: ValueId,
    target: ValueId,
) -> Result<(bool, bool), CongruentIvError> {
    if source == target || module.value(target)?.uses().is_empty() {
        return Ok((false, false));
    }
    let (ValueKind::Instruction(source_id), ValueKind::Instruction(target_id)) =
        (module.value(source)?.kind, module.value(target)?.kind)
    else {
        return Ok((false, false));
    };
    let function = module.block(header)?.parent;
    let mut moved = false;
    if !dominates_uses(module, source, target, function)? {
        let instruction = module.instruction(source_id)?;
        if !matches!(
            instruction.opcode,
            Opcode::Add | Opcode::Sub | Opcode::GetElementPtr
        ) || instruction.operands().len() != 2
            || module.operand(instruction.operands()[0])?.value != Some(source_phi)
            || module.instruction(target_id)?.opcode == Opcode::Phi
        {
            return Ok((false, false));
        }
        let step = module
            .operand(instruction.operands()[1])?
            .value
            .ok_or(IrError::BrokenLink)?;
        if !module
            .dominance_info(function)?
            .value_available_before(step, target_id)?
        {
            return Ok((false, false));
        }
        // Pure integer/GEP motion can at most speculate poison, not a trap.
        // Checked movement rejects any source user that would lose dominance.
        if module
            .move_instruction_before_and_verify(source_id, target_id)
            .is_err()
        {
            return Ok((false, false));
        }
        moved = true;
    }
    if !dominates_uses(module, source, target, function)? {
        return Ok((false, moved));
    }
    Ok((replace(module, target, source)?, moved))
}

/// Fold constant header PHIs and share equal native recurrences/increments.
/// Increment-only counters may use an already-live safe PHI in the same phase;
/// current-value users and dead source counter chains block that rewrite.
/// Conversely, a shifted current PHI may use a live literal-step integer
/// increment when it dominates every use, without moving either computation.
/// A representative must preserve phase-specific canonical definedness, or
/// have exactly congruent cyclic SSA including its promises/opaque inputs.
/// Equal algebra alone never permits introducing a stronger poison source.
/// Non-integral pointer congruence is outside the modeled address domain.
///
/// Replacement and movement verify the complete module transactionally. Pure
/// direct updates may move before redundant increments when all SSA uses and
/// dependencies permit it. Results/operand identities of surviving nodes and
/// CFG stay unchanged; debug users participate in replacements. Ordinary DCE
/// belongs to the caller. Earlier verified edits survive a later error.
pub fn replace_congruent_ivs(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
) -> Result<CongruentIvReport, CongruentIvError> {
    module.verify()?;
    let function = module.block(header)?.parent;
    let mut analysis = LoopRecurrences::new(module, function, layout)?;
    analysis
        .loop_info()
        .loop_for_header(header)?
        .ok_or(RecurrenceError::InvalidLoop(header))?;
    let phis: Vec<_> = module
        .block(header)?
        .instructions()
        .iter()
        .copied()
        .take_while(|&i| {
            module
                .instruction(i)
                .is_ok_and(|data| data.opcode == Opcode::Phi)
        })
        .collect();
    let mut constants = vec![];
    for phi in phis {
        let value = result(module, phi)?;
        if module.value(value)?.uses().is_empty() {
            continue;
        }
        let Some(expression) = analysis.describe(header, value)? else {
            continue;
        };
        let ty = module
            .resolve_type(&module.value(value)?.ty)
            .map_err(|_| IrError::InvalidType)?;
        if expression.is_constant()
            && matches!(
                ty,
                crate::llvm_ir::Type::Integer(_) | crate::llvm_ir::Type::Byte(_)
            )
        {
            constants.push((value, expression.start.constant().to_bigint()));
        }
    }
    let inputs = ExpansionInputs::capture_congruence(analysis, header)?;
    let groups = inputs.congruent_groups(module, function, layout)?;
    let mut report = CongruentIvReport::default();
    for (value, constant) in constants {
        let constant = module.add_integer_constant(module.value(value)?.ty.clone(), constant)?;
        if replace(module, value, constant)? {
            report.constant_phis += 1;
        }
    }
    for (source, targets) in groups {
        for target in targets {
            if module.value(source.phi)?.ty != module.value(target.phi)?.ty {
                continue;
            }
            if replace(module, target.phi, source.phi)? {
                report.merged_phis += 1;
            }
            if target.increment == target.phi {
                continue;
            }
            let mut analysis = LoopRecurrences::new(module, function, layout)?;
            let source_expression = analysis.describe(header, source.increment)?;
            let target_expression = analysis.describe(header, target.increment)?;
            let equal = source_expression.is_some() && source_expression == target_expression;
            drop(analysis);
            if !equal {
                continue;
            }
            let (merged, moved) = merge_increment(
                module,
                header,
                source.phi,
                source.increment,
                target.increment,
            )?;
            report.merged_increments += usize::from(merged);
            report.moved_increments += usize::from(moved);
        }
    }
    // A shifted PHI can equal another counter's increment even when their
    // current PHIs differ. Recompute after the edits above, then use only
    // canonical-safe representatives; equality alone cannot justify reusing
    // a stronger poison-producing source.
    let live = super::dce::live_instructions(module, function)?;
    let mut analysis = LoopRecurrences::new(module, function, layout)?;
    let mut updates = Vec::new();
    for &phi in module.block(header)?.instructions() {
        let instruction = module.instruction(phi)?;
        if instruction.opcode != Opcode::Phi {
            break;
        }
        let phi_value = result(module, phi)?;
        for pair in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
            let value = module
                .operand(pair.value)?
                .value
                .ok_or(IrError::BrokenLink)?;
            let ValueKind::Instruction(id) = module.value(value)?.kind else {
                continue;
            };
            let update = module.instruction(id)?;
            if !matches!(
                update.opcode,
                Opcode::Add | Opcode::Sub | Opcode::GetElementPtr
            ) || update.operands().len() != 2
                || module.operand(update.operands()[0])?.value != Some(phi_value)
                || !live.contains(&id)
            {
                continue;
            }
            // Only eliminate an increment-only source counter. Otherwise
            // replacing a self update with another PHI can revive a delayed
            // counter chain that ordinary DCE would have removed.
            let mut increment_only = true;
            for slot in module.ordinary_uses(phi_value)? {
                let OperandOwner::Instruction(user) = module.operand(slot)?.owner else {
                    increment_only = false;
                    break;
                };
                if user != id && live.contains(&user) {
                    increment_only = false;
                    break;
                }
            }
            if !increment_only {
                continue;
            }
            if let Some(expression) = analysis.describe(header, value)? {
                updates.push((value, expression));
            }
        }
    }
    let inputs = ExpansionInputs::capture_congruence(analysis, header)?;
    for (source, target) in
        inputs.congruent_updates(module, function, layout, header, &updates, &live)?
    {
        if dominates_uses(module, source, target, function)? && replace(module, target, source)? {
            report.merged_increments += 1;
        }
    }
    report.merged_phis += reuse_increment_for_current(module, header, layout)?;
    module.verify()?;
    Ok(report)
}

/// A shifted current value can be supplied by a live counter's available
/// update. Rebuild the proof after each edit: a replacement can retire an
/// entire counter cycle or change another candidate's dependencies.
pub(super) fn reuse_increment_for_current(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
) -> Result<usize, CongruentIvError> {
    let function = module.block(header)?.parent;
    let mut merged = 0;
    loop {
        let live = super::dce::live_instructions(module, function)?;
        let mut analysis = LoopRecurrences::new(module, function, layout)?;
        let mut updates = Vec::new();
        for &phi in module.block(header)?.instructions() {
            let instruction = module.instruction(phi)?;
            if instruction.opcode != Opcode::Phi {
                break;
            }
            let phi_value = result(module, phi)?;
            if !matches!(
                module
                    .resolve_type(&module.value(phi_value)?.ty)
                    .map_err(|_| IrError::InvalidType)?,
                Type::Integer(_)
            ) {
                continue;
            }
            for pair in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
                let value = module
                    .operand(pair.value)?
                    .value
                    .ok_or(IrError::BrokenLink)?;
                let ValueKind::Instruction(id) = module.value(value)?.kind else {
                    continue;
                };
                let update = module.instruction(id)?;
                if !matches!(update.opcode, Opcode::Add | Opcode::Sub)
                    || update.operands().len() != 2
                    || module.operand(update.operands()[0])?.value != Some(phi_value)
                    || !live.contains(&id)
                {
                    continue;
                }
                let step = module
                    .operand(update.operands()[1])?
                    .value
                    .ok_or(IrError::BrokenLink)?;
                if !matches!(
                    module.value(step)?.constant,
                    Some(Constant::Integer(_) | Constant::Bool(_))
                ) {
                    continue;
                }
                if let Some(expression) = analysis.describe(header, value)? {
                    updates.push((value, expression));
                }
            }
        }
        let inputs = ExpansionInputs::capture_congruence(analysis, header)?;
        let mut changed = false;
        for (source, target) in
            inputs.congruent_current_reads(module, function, layout, header, &updates, &live)?
        {
            if dominates_uses(module, source, target, function)? && replace(module, target, source)?
            {
                merged += 1;
                changed = true;
                break;
            }
        }
        if !changed {
            return Ok(merged);
        }
    }
}
