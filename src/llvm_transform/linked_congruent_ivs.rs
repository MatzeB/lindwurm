//! Share congruent native header PHIs and their available increments.
use super::lsr_expand::{ExpansionError, ExpansionInputs};
use crate::llvm_analysis::recurrence::RecurrenceError;
use crate::llvm_ir::{
    BlockId, Constant, DataLayout, InstructionId, IrError, Module, Opcode, OperandOwner, ValueId,
    ValueKind,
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
    // The replaced value is an instruction's: its uses are in its function.
    match module.value_function(from)? {
        Some(function) => module.set_function_operands_and_verify(function, &assignments)?,
        None => module.set_operands_and_verify(&assignments)?,
    }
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
            .move_instruction_before_and_verify_function(source_id, target_id)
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
/// increment when it dominates every use. A plain update may move to the
/// header's first ordinary insertion point to provide that dominance.
/// A representative must preserve phase-specific canonical definedness, or
/// have exactly congruent cyclic SSA including its promises/opaque inputs.
/// Equal algebra alone never permits introducing a stronger poison source.
/// Non-integral pointer congruence is outside the modeled address domain.
/// Plain integer cycles whose uses reach only plain truncations may share
/// congruent low bits when their stable strict seed dependencies also agree.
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
    crate::llvm_transform::verify_between_passes(module)?;
    let function = module.block(header)?.parent;
    let mut analysis = super::loop_analysis::open(module, function, layout)?;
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
    let inputs = ExpansionInputs::capture_congruence(analysis.into_inner(), header)?;
    let groups = inputs.congruent_groups(module, function, layout)?;
    // Python deletes the dead phi cycles of the rewrite (`_delete_dead_phis`) before it
    // looks for congruent phis; here dead code elimination comes later, so a counter that
    // is dead by now takes no part: merging its increment would move the live one to it.
    let mut dead = std::collections::HashSet::new();
    {
        let live = super::dce::live_instructions(module, function)?;
        for (_, targets) in &groups {
            for target in targets {
                if let ValueKind::Instruction(id) = module.value(target.phi)?.kind
                    && !live.contains(module, &id)?
                {
                    dead.insert(target.phi);
                }
            }
        }
    }
    let mut report = CongruentIvReport::default();
    for (value, constant) in constants {
        let constant = module.add_integer_constant(module.value(value)?.ty.clone(), constant)?;
        if replace(module, value, constant)? {
            report.constant_phis += 1;
        }
    }
    for (source, targets) in groups {
        for target in targets {
            if dead.contains(&target.phi)
                || module.value(source.phi)?.ty != module.value(target.phi)?.ty
            {
                continue;
            }
            if replace(module, target.phi, source.phi)? {
                report.merged_phis += 1;
            }
            if target.increment == target.phi {
                continue;
            }
            let mut analysis = super::loop_analysis::open(module, function, layout)?;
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
    crate::llvm_transform::verify_between_passes(module)?;
    Ok(report)
}

/// Whether `other` adds to `phi` what `first` does, in one step.
fn same_increment(
    module: &Module,
    phi: ValueId,
    first: ValueId,
    other: ValueId,
) -> Result<bool, IrError> {
    let (ValueKind::Instruction(first_id), ValueKind::Instruction(other_id)) =
        (module.value(first)?.kind, module.value(other)?.kind)
    else {
        return Ok(false);
    };
    let (a, b) = (module.instruction(first_id)?, module.instruction(other_id)?);
    if !matches!(a.opcode, Opcode::Add | Opcode::Sub | Opcode::GetElementPtr)
        || a.opcode != b.opcode
        || a.operands().len() != 2
        || b.operands().len() != 2
    {
        return Ok(false);
    }
    let operand = |instruction: &crate::llvm_ir::Instruction, index: usize| {
        module
            .operand(instruction.operands()[index])
            .map(|operand| operand.value)
    };
    if operand(a, 0)? != Some(phi) || operand(b, 0)? != Some(phi) {
        return Ok(false);
    }
    let (Some(step), Some(other_step)) = (operand(a, 1)?, operand(b, 1)?) else {
        return Ok(false);
    };
    if step == other_step {
        return Ok(true);
    }
    let (x, y) = (module.value(step)?, module.value(other_step)?);
    Ok(x.ty == y.ty
        && matches!(
            (&x.constant, &y.constant),
            (Some(Constant::Integer(m)), Some(Constant::Integer(n))) if m == n
        ))
}

/// Python's `Expander.sink_joined_increments()`, after dead code is gone. Uses
/// of a reused counter plus its step read a branch's increment that dominates
/// them; if only the join then reads the branches' equal increments, they
/// become one sum at the join, as InstCombine's `foldPHIArgBinOpIntoPHI` does.
pub(super) fn sink_joined_increments(
    module: &mut Module,
    joins: &[(ValueId, ValueId)],
) -> Result<usize, IrError> {
    let mut sunk = 0;
    for &(phi, join) in joins {
        let ValueKind::Instruction(join_id) = module.value(join)?.kind else {
            continue;
        };
        if module.instruction(join_id).is_err() {
            continue;
        }
        let mut incomings = Vec::<ValueId>::new();
        for edge in module
            .instruction(join_id)?
            .phi_incomings()
            .ok_or(IrError::InvalidPhi)?
        {
            let value = module
                .operand(edge.value)?
                .value
                .ok_or(IrError::BrokenLink)?;
            if !incomings.contains(&value) {
                incomings.push(value);
            }
        }
        let mut same = true;
        for &incoming in &incomings {
            same &= same_increment(module, phi, incomings[0], incoming)?;
        }
        if !same {
            continue;
        }
        let function = module.block(module.instruction(join_id)?.parent)?.parent;
        for &increment in &incomings {
            // Uses of sums like this increment that it dominates read it.
            let copies: Vec<_> = module
                .value(phi)?
                .uses()
                .iter()
                .filter_map(|&slot| match module.operand(slot).ok()?.owner {
                    OperandOwner::Instruction(user) => Some(user),
                    _ => None,
                })
                .collect();
            for copy in copies {
                let Ok(data) = module.instruction(copy) else {
                    continue;
                };
                let Some(copy_value) = data.result else {
                    continue;
                };
                if copy_value != increment
                    && same_increment(module, phi, increment, copy_value)?
                    && dominates_uses(module, increment, copy_value, function)?
                {
                    replace(module, copy_value, increment)?;
                    module.erase_instruction(copy)?;
                }
            }
        }
        let only_join = incomings.iter().all(|&increment| {
            module.value(increment).is_ok_and(|v| {
                v.uses().iter().all(|&slot| {
                    module
                        .operand(slot)
                        .is_ok_and(|o| o.owner == OperandOwner::Instruction(join_id))
                })
            })
        });
        if !only_join {
            continue;
        }
        let ValueKind::Instruction(first) = module.value(incomings[0])?.kind else {
            continue;
        };
        let block = module.instruction(join_id)?.parent;
        let mut target = None;
        for &id in module.block(block)?.instructions() {
            if module.instruction(id)?.opcode != Opcode::Phi {
                target = Some(id);
                break;
            }
        }
        let target = target.ok_or(IrError::BrokenLink)?;
        // The edges' incoming values stop dominating until the join is gone.
        module.move_instruction_before(first, target)?;
        let assignments: Vec<_> = module
            .value(join)?
            .uses()
            .iter()
            .map(|&slot| (slot, incomings[0]))
            .collect();
        module.set_operands(&assignments)?;
        module.erase_instruction(join_id)?;
        for &other in &incomings[1..] {
            if let ValueKind::Instruction(id) = module.value(other)?.kind {
                module.erase_instruction(id)?;
            }
        }
        crate::llvm_transform::verify_between_passes(module)?;
        sunk += 1;
    }
    Ok(sunk)
}

/// The end of Python's `_generate_chain` for a chain whose last link is the latch PHI: every
/// header PHI of the type of `source`, the chain's last value, whose value from the latch is
/// another instruction that describes the same as `source` gets `source` from the latch. It
/// runs once the fixups are rewritten, so it also reaches the PHIs strength reduction made.
/// What the PHIs read before is left to dead code elimination. Returns the PHIs changed.
pub(super) fn share_chain_tails(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
    tails: &[ValueId],
) -> Result<usize, RecurrenceError> {
    let function = module.block(header)?.parent;
    let mut changed = 0;
    for &source in tails {
        let Some(latch) = module
            .loop_info(function)?
            .loop_for_header(header)?
            .and_then(|natural| natural.latch())
        else {
            return Ok(changed);
        };
        let mut analysis = super::loop_analysis::open(module, function, layout)?;
        let described = analysis.describe(header, source)?;
        let ty = module.value(source)?.ty.clone();
        let mut assignments = Vec::new();
        for &phi in module.block(header)?.instructions() {
            let instruction = module.instruction(phi)?;
            if instruction.opcode != Opcode::Phi {
                break;
            }
            if module.value(result(module, phi)?)?.ty != ty {
                continue;
            }
            for pair in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
                if module.phi_incoming_edge(pair.value)?.source != latch {
                    continue;
                }
                let post = module
                    .operand(pair.value)?
                    .value
                    .ok_or(IrError::BrokenLink)?;
                if post == source || !matches!(module.value(post)?.kind, ValueKind::Instruction(_))
                {
                    continue;
                }
                if analysis.describe(header, post)? == described {
                    assignments.push((pair.value, source));
                }
            }
        }
        drop(analysis);
        changed += assignments.len();
        module.set_operands(&assignments)?;
    }
    Ok(changed)
}
