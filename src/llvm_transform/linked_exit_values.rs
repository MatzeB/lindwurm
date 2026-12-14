//! Closed-form exit values for otherwise unused affine induction variables.
use super::lsr_expand::{ExpansionError, ExpansionInputs, ExpansionOptions, ExpressionExpander};
use crate::hash::HashSet;
use crate::llvm_analysis::recurrence::{
    Expression, Linear, LoopRecurrences, RecurrenceError, Term,
};
use crate::llvm_ir::{
    BlockId, BranchOperands, DataLayout, IcmpPredicate, InstructionId, IrError, Module, Opcode,
    OperandId, OperandOwner, ValueId, ValueKind,
};
use num_bigint::BigInt;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ExitValueError {
    Ir(IrError),
    Recurrence(RecurrenceError),
    Expansion(ExpansionError),
}
impl From<IrError> for ExitValueError {
    fn from(e: IrError) -> Self {
        Self::Ir(e)
    }
}
impl From<RecurrenceError> for ExitValueError {
    fn from(e: RecurrenceError) -> Self {
        Self::Recurrence(e)
    }
}
impl From<ExpansionError> for ExitValueError {
    fn from(e: ExpansionError) -> Self {
        Self::Expansion(e)
    }
}
impl std::fmt::Display for ExitValueError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for ExitValueError {}

/// Counts operand replacements and emitted instructions, before ordinary DCE.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct ExitValueReport {
    pub rewritten_slots: usize,
    pub emitted_instructions: usize,
}
impl ExitValueReport {
    pub fn changed(&self) -> bool {
        self.rewritten_slots != 0 || self.emitted_instructions != 0
    }
}
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
struct Counter {
    phi: InstructionId,
    update: InstructionId,
}
struct Fixup {
    slot: OperandId,
    before: InstructionId,
    expression: Expression,
}
fn input(module: &Module, slot: OperandId) -> Result<ValueId, IrError> {
    module.operand(slot)?.value.ok_or(IrError::BrokenLink)
}
fn block(module: &Module, slot: OperandId) -> Result<BlockId, IrError> {
    match module.value(input(module, slot)?)?.kind {
        ValueKind::Block(b) => Ok(b),
        _ => Err(IrError::BrokenLink),
    }
}
fn instruction(module: &Module, value: ValueId) -> Result<Option<InstructionId>, IrError> {
    Ok(match module.value(value)?.kind {
        ValueKind::Instruction(i) => Some(i),
        _ => None,
    })
}
fn result(module: &Module, id: InstructionId) -> Result<ValueId, IrError> {
    module.instruction(id)?.result.ok_or(IrError::BrokenLink)
}
fn counter(
    module: &Module,
    value: ValueId,
    header: BlockId,
    latch: BlockId,
) -> Result<Option<Counter>, IrError> {
    let Some(id) = instruction(module, value)? else {
        return Ok(None);
    };
    let phi = if module.instruction(id)?.opcode == Opcode::Phi
        && module.instruction(id)?.parent == header
    {
        id
    } else {
        let mut phis = HashSet::default();
        for slot in module.ordinary_uses(value)? {
            if let OperandOwner::Instruction(user) = module.operand(slot)?.owner {
                let data = module.instruction(user)?;
                if data.opcode == Opcode::Phi && data.parent == header {
                    phis.insert(user);
                }
            }
        }
        if phis.len() != 1 {
            return Ok(None);
        }
        *phis.iter().next().unwrap()
    };
    let mut updates = HashSet::default();
    for pair in module
        .instruction(phi)?
        .phi_incomings()
        .ok_or(IrError::InvalidPhi)?
    {
        if block(module, pair.predecessor)? == latch {
            updates.insert(input(module, pair.value)?);
        }
    }
    if updates.len() != 1 {
        return Ok(None);
    }
    let Some(update) = instruction(module, *updates.iter().next().unwrap())? else {
        return Ok(None);
    };
    let update_data = module.instruction(update)?;
    if !matches!(
        update_data.opcode,
        Opcode::Add | Opcode::Sub | Opcode::GetElementPtr
    ) {
        return Ok(None);
    }
    let phi_value = result(module, phi)?;
    let Some(&first) = update_data.operands().first() else {
        return Ok(None);
    };
    if input(module, first)? != phi_value
        && !(update_data.opcode == Opcode::Add
            && update_data.operands().get(1).is_some_and(|&slot| {
                module
                    .operand(slot)
                    .is_ok_and(|op| op.value == Some(phi_value))
            }))
    {
        return Ok(None);
    }
    Ok(Some(Counter { phi, update }))
}
/// All live ordinary uses must die with this pair, or be exit-PHI values that the
/// group will replace. Debug references do not make a recurrence live in-loop.
fn exit_slots(
    module: &Module,
    counter: Counter,
    exit: BlockId,
    live: &crate::llvm_transform::dce::LiveInstructions,
) -> Result<Option<Vec<OperandId>>, IrError> {
    let mut slots = vec![];
    for (value, other) in [
        (result(module, counter.phi)?, counter.update),
        (result(module, counter.update)?, counter.phi),
    ] {
        for slot in module.ordinary_uses(value)? {
            let OperandOwner::Instruction(user) = module.operand(slot)?.owner else {
                return Ok(None);
            };
            if user == other || !live.contains(module, &user)? {
                continue;
            }
            let data = module.instruction(user)?;
            if data.opcode != Opcode::Phi || data.parent != exit {
                return Ok(None);
            }
            slots.push(slot);
        }
    }
    Ok(Some(slots))
}
/// The residue of the backedge count at this observed equality exit. Unit
/// strides are their own inverses modulo 2^bits; wraps/missed earlier tests
/// therefore do not invalidate a same-width modular affine exit value.
fn exit_count(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    exiting: BlockId,
    layout: &DataLayout,
) -> Result<Option<Linear>, ExitValueError> {
    let module = analysis.module();
    let natural = analysis
        .loop_info()
        .loop_for_header(header)?
        .ok_or(RecurrenceError::InvalidLoop(header))?;
    if !natural.contains(exiting) {
        return Ok(None);
    }
    let &branch = module
        .block(exiting)?
        .instructions()
        .last()
        .ok_or(IrError::BrokenLink)?;
    let Some(BranchOperands::Conditional {
        condition,
        true_destination,
        false_destination,
    }) = module.instruction(branch)?.branch_operands()
    else {
        return Ok(None);
    };
    let Some(compare) = instruction(module, input(module, condition)?)? else {
        return Ok(None);
    };
    let compare = module.instruction(compare)?;
    let Some(predicate @ (IcmpPredicate::Eq | IcmpPredicate::Ne)) = compare.icmp_predicate() else {
        return Ok(None);
    };
    let equal = block(
        module,
        if predicate == IcmpPredicate::Eq {
            true_destination
        } else {
            false_destination
        },
    )?;
    let unequal = block(
        module,
        if predicate == IcmpPredicate::Eq {
            false_destination
        } else {
            true_destination
        },
    )?;
    if natural.contains(equal) || !natural.contains(unequal) {
        return Ok(None);
    }
    let [left, right] = compare.operands() else {
        return Err(IrError::InvalidOperandCount.into());
    };
    let compared_type = module
        .resolve_type(module.value_type(input(module, *left)?)?)
        .map_err(|_| IrError::InvalidType)?;
    if layout.is_non_integral_pointer_type(compared_type) {
        return Ok(None);
    }
    let (Some(mut counter), Some(mut bound)) = (
        analysis.describe(header, input(module, *left)?)?,
        analysis.describe(header, input(module, *right)?)?,
    ) else {
        return Ok(None);
    };
    if analysis.is_loop_invariant(header, &counter)? {
        std::mem::swap(&mut counter, &mut bound)
    }
    if counter.has_zero_step()
        || !analysis.is_loop_invariant(header, &bound)?
        || !counter.step.is_constant()
        || counter.base != bound.base
    {
        return Ok(None);
    }
    let step = counter.step.constant().to_bigint();
    if step != BigInt::from(1) && step != BigInt::from(-1) {
        return Ok(None);
    }
    let distance = analysis
        .expressions_mut()
        .add(&bound.start, &counter.start, -1)?;
    Ok(Some(analysis.expressions_mut().scale(&distance, step)?))
}
fn cheap(analysis: &LoopRecurrences<'_>, expression: &Expression) -> Result<bool, RecurrenceError> {
    let mut cost = usize::from(!expression.start.constant().is_zero());
    for (term, factor) in expression.start.terms() {
        cost += 1 + usize::from(factor.to_bigint() != BigInt::from(1));
        cost += match analysis.expressions().term(*term)? {
            Term::Quotient { .. } | Term::Recurrence { .. } => 2,
            Term::Product { factors, .. } => factors.len().saturating_sub(1),
            // A compare and a select for each operand after the first.
            Term::MinMax { operands, .. } => 2 * operands.len().saturating_sub(1),
            _ => 0,
        };
        if cost > 5 {
            return Ok(false);
        }
    }
    Ok(cost.saturating_sub(1) <= 4)
}
fn group(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    exit: BlockId,
    counter: Counter,
    live: &crate::llvm_transform::dce::LiveInstructions,
    layout: &DataLayout,
) -> Result<Vec<Fixup>, ExitValueError> {
    let module = analysis.module();
    let Some(slots) = exit_slots(module, counter, exit, live)? else {
        return Ok(vec![]);
    };
    let mut plans = vec![];
    for slot in slots {
        let OperandOwner::Instruction(phi) = module.operand(slot)?.owner else {
            return Err(IrError::InvalidPhi.into());
        };
        let pair = module
            .instruction(phi)?
            .phi_incomings()
            .ok_or(IrError::InvalidPhi)?
            .find(|pair| pair.value == slot)
            .ok_or(IrError::InvalidPhi)?;
        let exiting = block(module, pair.predecessor)?;
        let Some(count) = exit_count(analysis, header, exiting, layout)? else {
            return Ok(vec![]);
        };
        let Some(expression) = analysis.describe(header, input(module, slot)?)? else {
            return Ok(vec![]);
        };
        if expression.has_zero_step()
            || !expression.step.is_constant()
            || count.bits() != expression.start.bits()
        {
            return Ok(vec![]);
        }
        let final_value = analysis.expressions_mut().add(
            &expression.start,
            &count,
            expression.step.constant().to_bigint(),
        )?;
        let step = analysis.expressions_mut().constant(final_value.bits(), 0)?;
        let expression = Expression {
            start: final_value,
            step,
            ..expression
        };
        if !analysis.is_loop_invariant(header, &expression)? || !cheap(analysis, &expression)? {
            return Ok(vec![]);
        }
        let before = *module
            .block(exiting)?
            .instructions()
            .last()
            .ok_or(IrError::BrokenLink)?;
        plans.push(Fixup {
            slot,
            before,
            expression,
        });
    }
    Ok(plans)
}

/// Rewrite a dead counter pair's complete exit-PHI uses using equality-count
/// residues. All live ordinary in-loop users must be its own update/PHI. Multiple
/// live exit PHIs and predecessor edges are planned together; no partial group
/// is committed. At present this requires a preheader, one loop exit block, constant target
/// strides, unit-stride equality tests and matching arithmetic widths/bases.
/// Non-integral pointer counters/results are outside this modular address model.
///
/// The helper preserves CFG/PHI/result/operand identities and leaves DCE to its
/// caller. Analysis is immutable until emission. Every assignment is verified
/// as one transaction; on failure emitted instructions are removed, although
/// newly interned constants may remain. Earlier pipeline stages are retained.
pub fn rewrite_lsr_exit_values(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
) -> Result<ExitValueReport, ExitValueError> {
    crate::llvm_transform::verify_between_passes(module)?;
    let function = module.block(header)?.parent;
    let live = super::dce::live_instructions(module, function)?;
    let mut analysis = super::loop_analysis::open(module, function, layout)?;
    let natural = analysis
        .loop_info()
        .loop_for_header(header)?
        .ok_or(RecurrenceError::InvalidLoop(header))?;
    let (Some(_), Some(latch)) = (natural.preheader(), natural.latch()) else {
        return Ok(ExitValueReport::default());
    };
    let exits = natural.exit_blocks();
    if exits.len() != 1 {
        return Ok(ExitValueReport::default());
    }
    let exit = exits[0];
    let mut pairs = vec![];
    for &phi in module.block(exit)?.instructions() {
        let data = module.instruction(phi)?;
        if data.opcode != Opcode::Phi {
            break;
        }
        let value = result(module, phi)?;
        let ty = module
            .resolve_type(module.value_type(value)?)
            .map_err(|_| IrError::InvalidType)?;
        if layout.is_non_integral_pointer_type(ty) {
            continue;
        }
        if !live.contains(module, &phi)?
            || module.ordinary_uses(value)?.is_empty()
            || analysis
                .expressions()
                .type_bits(module.value_type(value)?)?
                .is_none()
        {
            continue;
        }
        for incoming in data.phi_incomings().ok_or(IrError::InvalidPhi)? {
            if !natural.contains(block(module, incoming.predecessor)?) {
                continue;
            }
            if let Some(pair) = counter(module, input(module, incoming.value)?, header, latch)?
                && !pairs.contains(&pair)
            {
                pairs.push(pair);
            }
        }
    }
    let mut plans = vec![];
    for pair in pairs {
        plans.extend(group(&mut analysis, header, exit, pair, &live, layout)?);
    }
    if plans.is_empty() {
        return Ok(ExitValueReport::default());
    }
    let inputs = ExpansionInputs::capture_for_loop(analysis.into_inner(), header)?;
    let mut expander = ExpressionExpander::new(module, function, layout, &inputs)?;
    expander.reuse_flagged_counters();
    let expanded = (|| -> Result<Vec<_>, ExpansionError> {
        let mut assignments = vec![];
        for plan in &plans {
            assignments.push((
                plan.slot,
                expander.expand(
                    &plan.expression,
                    header,
                    plan.before,
                    &ExpansionOptions::default(),
                )?,
            ));
        }
        // The value may start from the counter of a loop around this one.
        expander.drop_reused_wrap_flags()?;
        Ok(assignments)
    })();
    let inserted = expander.into_inserted();
    let result = expanded
        .map_err(ExitValueError::from)
        .and_then(|assignments| {
            module
                .set_function_operands_and_verify(function, &assignments)
                .map_err(ExitValueError::from)
        });
    if let Err(error) = result {
        module.erase_instructions(&inserted)?;
        return Err(error);
    }
    Ok(ExitValueReport {
        rewritten_slots: plans.len(),
        emitted_instructions: inserted.len(),
    })
}
