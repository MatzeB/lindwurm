//! Post-increment decisions and operand-role classification for LSR fixups.
use super::{
    iv_users::CounterUse,
    recurrence::{Expression, LoopRecurrences, RecurrenceError},
};
use crate::llvm_ir::{
    BlockId, IcmpPredicate, InstructionOperands, IrError, Module, Opcode, OperandId, OperandOwner,
    Type, ValueId, ValueKind,
};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum UseKind {
    Basic,
    Address,
    IcmpZero,
    Special,
}
impl UseKind {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Basic => "basic",
            Self::Address => "address",
            Self::IcmpZero => "icmp_zero",
            Self::Special => "special",
        }
    }
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PostIncrementDecision {
    Existing,
    InLoop,
    LatchDominatesUser,
    LatchDominatesIncomingEdges,
    NotDominated,
    NoUniqueLatch,
    Unreachable,
}
impl PostIncrementDecision {
    pub const fn is_post_increment(self) -> bool {
        matches!(
            self,
            Self::Existing | Self::LatchDominatesUser | Self::LatchDominatesIncomingEdges
        )
    }
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ClassifiedOperand {
    pub slot: OperandId,
    pub kind: UseKind,
    pub access: Option<Type>,
    /// A PHI operand occurs on its incoming edge, not in the PHI's block.
    pub fully_outside_loop: bool,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ClassifiedCounterUse {
    pub header: BlockId,
    /// Original expression and native operand identities; the post flag is
    /// updated on this owned copy. The caller's records remain unchanged.
    pub counter_use: CounterUse,
    pub decision: PostIncrementDecision,
    /// Post-increment-normalized expression, or invariant-bound minus that
    /// expression for a comparison that can be expressed against zero.
    pub expression: Expression,
    pub operands: Vec<ClassifiedOperand>,
}

/// Classify snapshots against the current immutable graph. Existing post marks
/// are retained. A loop without one latch gets no inferred post marks; an
/// dominance lookup on an unreachable block is conservatively declined. Every recorded slot
/// must still belong to this user and read this value, and the snapshot must
/// include all repeated occurrences of its source value.
pub fn classify_counter_uses(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    uses: &[CounterUse],
) -> Result<Vec<ClassifiedCounterUse>, RecurrenceError> {
    let module = analysis.module();
    let natural = analysis
        .loop_info()
        .loop_for_header(header)?
        .ok_or(RecurrenceError::InvalidLoop(header))?;
    let members: std::collections::HashSet<_> = natural.blocks().iter().copied().collect();
    let mut result = Vec::with_capacity(uses.len());
    for use_ in uses {
        validate_snapshot(analysis, header, use_)?;
        let decision = post_increment_decision(analysis, header, use_)?;
        let mut expression = use_.expression.clone();
        if decision.is_post_increment() {
            expression.start =
                analysis
                    .expressions_mut()
                    .add(&expression.start, &expression.step, -1)?;
        }
        let user = module.instruction(use_.user)?;
        let mut zero_compare = false;
        if matches!(
            user.icmp_predicate(),
            Some(IcmpPredicate::Eq | IcmpPredicate::Ne)
        ) {
            let [lhs, rhs] = user.operands() else {
                return Err(IrError::InvalidOperandCount.into());
            };
            let lhs = input(module, *lhs)?;
            let rhs = input(module, *rhs)?;
            let other = if rhs == use_.operand { lhs } else { rhs };
            if other != use_.operand
                && let Some(bound) = analysis.describe(header, other)?
                && bound.has_zero_step()
                && let Some(difference) = compare_difference(analysis, &bound, &expression)?
            {
                expression = difference;
                zero_compare = true;
            }
        }
        let mut operands = Vec::with_capacity(use_.slots.len());
        for &slot in &use_.slots {
            let access = memory_access(module, use_.user, slot)?;
            let kind = if access.is_some() {
                UseKind::Address
            } else if zero_compare {
                UseKind::IcmpZero
            } else {
                UseKind::Basic
            };
            let block = operand_block(module, use_, slot)?;
            operands.push(ClassifiedOperand {
                slot,
                kind,
                access,
                fully_outside_loop: !members.contains(&block),
            });
        }
        let mut counter_use = use_.clone();
        counter_use.post_increment = decision.is_post_increment();
        result.push(ClassifiedCounterUse {
            header,
            counter_use,
            decision,
            expression,
            operands,
        });
    }
    Ok(result)
}
pub(super) fn validate_snapshot(
    analysis: &LoopRecurrences<'_>,
    header: BlockId,
    use_: &CounterUse,
) -> Result<(), RecurrenceError> {
    let module = analysis.module();
    let user = module.instruction(use_.user)?;
    let source = module.value(use_.operand)?;
    if !matches!(source.kind, ValueKind::Instruction(_)) {
        return Err(IrError::InvalidSsaDefinition.into());
    }
    if module.block(user.parent)?.parent != analysis.function()
        || module.value_function(use_.operand)? != Some(analysis.function())
    {
        return Err(IrError::CrossFunction.into());
    }
    analysis.has_variant_terms(header, &use_.expression)?; // Validate both roots' ownership and scope.
    if module.resolve_type(&source.ty)? != module.resolve_type(&use_.expression.ty)?
        || analysis.expressions().value_bits(use_.operand)? != Some(use_.expression.start.bits())
        || use_.expression.start.bits() != use_.expression.step.bits()
    {
        return Err(IrError::TypeMismatch.into());
    }
    let mut slots = Vec::new();
    for &slot in user.operands() {
        if module.operand(slot)?.value == Some(use_.operand) {
            slots.push(slot);
        }
    }
    if slots.is_empty() || slots != use_.slots {
        return Err(IrError::BrokenLink.into());
    }
    for &slot in &use_.slots {
        if module.operand(slot)?.owner != OperandOwner::Instruction(use_.user) {
            return Err(IrError::BrokenLink.into());
        }
    }
    Ok(())
}
fn post_increment_decision(
    analysis: &LoopRecurrences<'_>,
    header: BlockId,
    use_: &CounterUse,
) -> Result<PostIncrementDecision, RecurrenceError> {
    use PostIncrementDecision::*;
    if use_.post_increment {
        return Ok(Existing);
    }
    let module = analysis.module();
    let natural = analysis.loop_info().loop_for_header(header)?.unwrap();
    let user = module.instruction(use_.user)?;
    if natural.contains(user.parent) {
        return Ok(InLoop);
    }
    let Some(latch) = natural.latch() else {
        return Ok(NoUniqueLatch);
    };
    let Some(tree) = analysis.loop_info().dominance_info().dominator_tree() else {
        return Ok(Unreachable);
    };
    if !tree.is_reachable(user.parent) {
        return Ok(Unreachable);
    }
    if tree.dominates(latch, user.parent) {
        return Ok(LatchDominatesUser);
    }
    if user.opcode != Opcode::Phi {
        return Ok(NotDominated);
    }
    for &slot in &use_.slots {
        let block = operand_block(module, use_, slot)?;
        if !tree.is_reachable(block) {
            return Ok(Unreachable);
        }
        if !tree.dominates(latch, block) {
            return Ok(NotDominated);
        }
    }
    Ok(LatchDominatesIncomingEdges)
}
fn input(module: &Module, slot: OperandId) -> Result<ValueId, RecurrenceError> {
    Ok(module.operand(slot)?.value.ok_or(IrError::BrokenLink)?)
}
fn operand_block(
    module: &Module,
    use_: &CounterUse,
    slot: OperandId,
) -> Result<BlockId, RecurrenceError> {
    let instruction = module.instruction(use_.user)?;
    if instruction.opcode != Opcode::Phi {
        return Ok(instruction.parent);
    }
    for incoming in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
        if incoming.value != slot {
            continue;
        }
        let ValueKind::Block(block) = module.value(input(module, incoming.predecessor)?)?.kind
        else {
            return Err(IrError::InvalidPhi.into());
        };
        return Ok(block);
    }
    Err(IrError::InvalidPhi.into())
}
pub(crate) fn memory_access(
    module: &Module,
    user: crate::llvm_ir::InstructionId,
    slot: OperandId,
) -> Result<Option<Type>, RecurrenceError> {
    let instruction = module.instruction(user)?;
    Ok(match instruction.operand_roles() {
        Some(
            InstructionOperands::Load { address } | InstructionOperands::AtomicRmw { address, .. },
        ) if address == slot => Some(
            module
                .value(instruction.result.ok_or(IrError::BrokenLink)?)?
                .ty
                .clone(),
        ),
        Some(InstructionOperands::Store { value, address }) if address == slot => {
            Some(module.value(input(module, value)?)?.ty.clone())
        }
        Some(InstructionOperands::CmpXchg {
            address, expected, ..
        }) if address == slot => Some(module.value(input(module, expected)?)?.ty.clone()),
        _ => None,
    })
}
fn compare_difference(
    analysis: &mut LoopRecurrences<'_>,
    bound: &Expression,
    value: &Expression,
) -> Result<Option<Expression>, RecurrenceError> {
    if bound.start.bits() != value.start.bits() {
        return Ok(None);
    }
    let module = analysis.module();
    let pointer = |ty: &Type| -> Result<bool, RecurrenceError> {
        Ok(matches!(
            module.resolve_type(ty)?,
            Type::Pointer { .. } | Type::TypedPointer { .. }
        ))
    };
    if pointer(&bound.ty)? != pointer(&value.ty)? || bound.base != value.base {
        return Ok(None);
    }
    let start = analysis
        .expressions_mut()
        .add(&bound.start, &value.start, -1)?;
    let step = analysis
        .expressions_mut()
        .add(&bound.step, &value.step, -1)?;
    Ok(Some(Expression {
        ty: Type::Integer(start.bits()),
        start,
        step,
        base: None,
    }))
}
