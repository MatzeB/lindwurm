//! Rotated-loop exit reads and compare placement, using native SSA/CFG links.
use super::{MaximumBoundRewrite, simplify_lsr_maximum_bounds};
use crate::llvm_analysis::{
    iv_users::{CounterUse, collect_counter_uses},
    lsr_policy::{AddressMode, StrengthReductionPolicy},
    lsr_uses::memory_access,
    recurrence::{LoopRecurrences, RecurrenceError},
};
use crate::llvm_ir::{
    BlockId, BranchOperands, DataLayout, InstructionId, IrError, Module, Opcode, OperandId,
    ValueId, ValueKind,
};
use num_bigint::BigInt;
use num_traits::ToPrimitive;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ExitPreparationError {
    Ir(IrError),
    Recurrence(RecurrenceError),
}
impl From<IrError> for ExitPreparationError {
    fn from(e: IrError) -> Self {
        Self::Ir(e)
    }
}
impl From<RecurrenceError> for ExitPreparationError {
    fn from(e: RecurrenceError) -> Self {
        Self::Recurrence(e)
    }
}
impl std::fmt::Display for ExitPreparationError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for ExitPreparationError {}

/// Owned preparation facts. Rebuild after unrelated graph edits; the pipeline
/// consumes these before formula analysis and retains them only as a report.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ExitConditionPreparation {
    header: BlockId,
    maximum_bounds: Vec<MaximumBoundRewrite>,
    increment_position: Option<InstructionId>,
    post_increment: Vec<(InstructionId, ValueId)>,
    moved: Vec<InstructionId>,
    cloned: Vec<(InstructionId, InstructionId)>,
}
impl ExitConditionPreparation {
    pub fn maximum_bounds(&self) -> &[MaximumBoundRewrite] {
        &self.maximum_bounds
    }
    pub fn header(&self) -> BlockId {
        self.header
    }
    pub fn increment_position(&self) -> Option<InstructionId> {
        self.increment_position
    }
    pub fn post_increment_uses(&self) -> &[(InstructionId, ValueId)] {
        &self.post_increment
    }
    pub fn moved(&self) -> &[InstructionId] {
        &self.moved
    }
    pub fn cloned(&self) -> &[(InstructionId, InstructionId)] {
        &self.cloned
    }
    pub fn changed(&self) -> bool {
        !self.maximum_bounds.is_empty() || !self.moved.is_empty() || !self.cloned.is_empty()
    }
}
enum Placement {
    Keep,
    PlaceCompare,
}
struct Decision {
    condition: InstructionId,
    /// What reads the compare: the branch, or the `or`/`and` joining it with
    /// other exit tests.
    branch: InstructionId,
    condition_slot: OperandId,
    operand: ValueId,
    placement: Placement,
}
fn input(module: &Module, slot: OperandId) -> Result<ValueId, IrError> {
    module.operand(slot)?.value.ok_or(IrError::BrokenLink)
}
fn may_reuse_before(
    analysis: &mut LoopRecurrences<'_>,
    uses: &[CounterUse],
    condition: usize,
    block: BlockId,
    policy: &impl StrengthReductionPolicy,
) -> Result<bool, ExitPreparationError> {
    for (index, use_) in uses.iter().enumerate() {
        if index == condition {
            continue;
        }
        let user_block = analysis.module().instruction(use_.user)?.parent;
        let tree = analysis
            .loop_info()
            .dominance_info()
            .dominator_tree()
            .ok_or(IrError::BrokenLink)?;
        if tree.is_reachable(user_block) && tree.strictly_dominates(user_block, block) {
            continue;
        }
        let (mut a, mut b) = (
            uses[condition].expression.step.clone(),
            use_.expression.step.clone(),
        );
        if a.bits() != b.bits() {
            if !a.is_constant() || !b.is_constant() {
                continue;
            }
            a = analysis
                .expressions_mut()
                .constant(64, a.constant().to_bigint())?;
            b = analysis
                .expressions_mut()
                .constant(64, b.constant().to_bigint())?;
        }
        let Some(quotient) = analysis.expressions().exact_signed_quotient(&b, &a)? else {
            continue;
        };
        let threshold = BigInt::from(1) << 62;
        if quotient == BigInt::from(1)
            || quotient == BigInt::from(-1)
            || quotient >= threshold
            || quotient < -threshold
        {
            return Ok(true);
        }
        let Some(factor) = quotient.to_i64() else {
            return Ok(true);
        };
        for &slot in &use_.slots {
            if let Some(access) = memory_access(analysis.module(), use_.user, slot)? {
                for scale in [factor, factor.wrapping_neg()] {
                    if policy.legal_addressing_mode(
                        analysis.module(),
                        Some(&access),
                        AddressMode {
                            has_base_reg: true,
                            scale,
                            ..Default::default()
                        },
                    )? {
                        return Ok(true);
                    }
                }
            }
        }
    }
    Ok(false)
}

/// The compare of a counter that `condition`, an `or` or `and` of `block` alone,
/// joins with another exit test, as the vectorizer's early exits do, with the
/// operand slot of `condition` that reads it. Only a compare of the incremented
/// counter: one of the header's PHI would start the counter a step early.
fn joined_exit_test(
    module: &Module,
    uses: &[CounterUse],
    condition: InstructionId,
    block: BlockId,
    header: BlockId,
) -> Result<Option<(InstructionId, OperandId)>, IrError> {
    let instruction = module.instruction(condition)?;
    if !matches!(instruction.opcode, Opcode::Or | Opcode::And)
        || instruction.parent != block
        || module
            .value(instruction.result.ok_or(IrError::BrokenLink)?)?
            .uses()
            .len()
            != 1
        || module
            .value(instruction.result.ok_or(IrError::BrokenLink)?)?
            .ty
            != crate::llvm_ir::TypeRef::I1
    {
        return Ok(None);
    }
    let mut compares = vec![];
    for &slot in instruction.operands() {
        let ValueKind::Instruction(compare) = module.value(input(module, slot)?)?.kind else {
            continue;
        };
        let candidate = module.instruction(compare)?;
        if candidate.opcode != Opcode::ICmp || candidate.parent != block {
            continue;
        }
        let mut counted = false;
        for use_ in uses.iter().filter(|u| u.user == compare) {
            let header_phi = match module.value(use_.operand)?.kind {
                ValueKind::Instruction(i) => {
                    let phi = module.instruction(i)?;
                    phi.opcode == Opcode::Phi && phi.parent == header
                }
                _ => false,
            };
            counted |= !header_phi;
        }
        if counted {
            compares.push((compare, slot));
        }
    }
    Ok(match compares[..] {
        [one] => Some(one),
        _ => None,
    })
}

/// Mark eligible exiting counter reads post-increment and put integer compares
/// next to their branches. Shared compares are cloned with typed properties and
/// metadata preserved. Maximum bounds are simplified first and analysis is
/// rebuilt before read/placement decisions. No CFG edges are changed.
/// Source/output are verified. Earlier successful moves/clones survive a later
/// error; each checked movement and operand replacement is individually atomic.
pub fn prepare_lsr_exit_conditions(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
    policy: &impl StrengthReductionPolicy,
) -> Result<ExitConditionPreparation, ExitPreparationError> {
    let maximum_bounds = simplify_lsr_maximum_bounds(module, header, layout)?;
    let function = module.block(header)?.parent;
    let mut analysis = super::loop_analysis::open(module, function, layout)?;
    let raw = collect_counter_uses(&mut analysis, header)?;
    let natural = analysis
        .loop_info()
        .loop_for_header(header)?
        .ok_or(RecurrenceError::InvalidLoop(header))?;
    let latch = natural.latch();
    let exiting: Vec<_> = module
        .function(function)?
        .blocks()
        .iter()
        .copied()
        .filter(|&b| natural.contains(b))
        .filter_map(|b| {
            let successors = analysis.loop_info().control_flow_graph().successors(b);
            match successors {
                Ok(s) if s.iter().any(|&s| !natural.contains(s)) => Some(Ok(b)),
                Ok(_) => None,
                Err(e) => Some(Err(e)),
            }
        })
        .collect::<Result<_, IrError>>()?;
    let mut report = ExitConditionPreparation {
        header,
        maximum_bounds,
        increment_position: None,
        post_increment: vec![],
        moved: vec![],
        cloned: vec![],
    };
    let Some(latch) = latch else {
        return Ok(report);
    };
    let terminator = *module
        .block(latch)?
        .instructions()
        .last()
        .ok_or(IrError::BrokenLink)?;
    report.increment_position = Some(terminator);
    if !exiting.contains(&latch) {
        return Ok(report);
    }
    let mut decisions = vec![];
    for block in exiting {
        let branch = *module
            .block(block)?
            .instructions()
            .last()
            .ok_or(IrError::BrokenLink)?;
        let Some(BranchOperands::Conditional {
            condition: condition_slot,
            ..
        }) = module.instruction(branch)?.branch_operands()
        else {
            continue;
        };
        let ValueKind::Instruction(mut condition) =
            module.value(input(module, condition_slot)?)?.kind
        else {
            continue;
        };
        let (mut reader, mut condition_slot) = (branch, condition_slot);
        if let Some((compare, slot)) =
            joined_exit_test(module, &raw.uses, condition, block, header)?
        {
            (reader, condition_slot, condition) = (condition, slot, compare);
        }
        let Some(index) = raw.uses.iter().position(|u| u.user == condition) else {
            continue;
        };
        let tree = analysis
            .loop_info()
            .dominance_info()
            .dominator_tree()
            .ok_or(IrError::BrokenLink)?;
        if !tree.is_reachable(block) || !tree.dominates(block, latch) {
            continue;
        }
        if crate::llvm_analysis::poison::post_increment_adds_poison(
            analysis.expressions(),
            tree,
            condition,
            &raw.uses[index].expression,
        )? {
            continue;
        }
        if block != latch && may_reuse_before(&mut analysis, &raw.uses, index, block, policy)? {
            continue;
        }
        let placement = if module.instruction(condition)?.opcode != Opcode::ICmp
            || module
                .block(block)?
                .instructions()
                .iter()
                .position(|&i| i == reader)
                .and_then(|p| p.checked_sub(1))
                .map(|p| module.block(block).map(|b| b.instructions()[p]))
                .transpose()?
                == Some(condition)
        {
            Placement::Keep
        } else {
            Placement::PlaceCompare
        };
        decisions.push(Decision {
            condition,
            branch: reader,
            condition_slot,
            operand: raw.uses[index].operand,
            placement,
        });
    }
    drop(analysis);
    for decision in decisions {
        let condition = match decision.placement {
            Placement::Keep => decision.condition,
            Placement::PlaceCompare => {
                let result = module
                    .instruction(decision.condition)?
                    .result
                    .ok_or(IrError::BrokenLink)?;
                if module.value(result)?.uses().len() == 1 {
                    module.move_instruction_before_and_verify_function(
                        decision.condition,
                        decision.branch,
                    )?;
                    report.moved.push(decision.condition);
                    decision.condition
                } else {
                    let termcond = [
                        module
                            .name(module.block(header)?.value)?
                            .unwrap_or_default(),
                        b".termcond",
                    ]
                    .concat();

                    let cloned = module.clone_instruction_before(
                        decision.condition,
                        decision.branch,
                        Some(termcond.into()),
                        &[],
                    )?;
                    let value = module
                        .instruction(cloned)?
                        .result
                        .ok_or(IrError::BrokenLink)?;
                    if let Err(error) = module.set_function_operands_and_verify(
                        function,
                        &[(decision.condition_slot, value)],
                    ) {
                        module.erase_instruction(cloned)?;
                        return Err(error.into());
                    }
                    report.cloned.push((decision.condition, cloned));
                    cloned
                }
            }
        };
        let pair = (condition, decision.operand);
        if !report.post_increment.contains(&pair) {
            report.post_increment.push(pair);
        }
    }
    let dominance = module.dominance_info(function)?;
    let tree = dominance.dominator_tree().ok_or(IrError::BrokenLink)?;
    let mut position = terminator;
    for &(condition, _) in &report.post_increment {
        let a = module.instruction(position)?.parent;
        let b = module.instruction(condition)?.parent;
        position = if a == b {
            let instructions = module.block(a)?.instructions();
            let earlier = instructions
                .iter()
                .position(|&i| i == position)
                .ok_or(IrError::BrokenLink)?
                < instructions
                    .iter()
                    .position(|&i| i == condition)
                    .ok_or(IrError::BrokenLink)?;
            if earlier { position } else { condition }
        } else {
            let common = tree.nearest_common_dominator(a, b);
            if common == a {
                position
            } else if common == b {
                condition
            } else {
                *module
                    .block(common)?
                    .instructions()
                    .last()
                    .ok_or(IrError::BrokenLink)?
            }
        };
    }
    report.increment_position = Some(position);
    crate::llvm_transform::verify_between_passes(module)?;
    Ok(report)
}
