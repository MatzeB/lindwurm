//! Prepared IV-chain expansion with one verified operand transaction.
use super::*;
use crate::llvm_analysis::{
    lsr_chains::{ChainCollection, ChainUse, ChainUseKind, wide_operand},
    lsr_policy::{StrengthReductionPolicy, always_foldable},
    lsr_registers::Registers,
    lsr_uses::{UseKind, memory_access},
    recurrence::{LoopRecurrences, RecurrenceError},
};
use crate::llvm_ir::{OperandId, OperandOwner};
use num_traits::ToPrimitive;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ChainExpansionError {
    Expansion(ExpansionError),
    InvalidChain,
    ConflictingFixups,
}
impl From<ExpansionError> for ChainExpansionError {
    fn from(e: ExpansionError) -> Self {
        Self::Expansion(e)
    }
}
impl From<IrError> for ChainExpansionError {
    fn from(e: IrError) -> Self {
        ExpansionError::from(e).into()
    }
}
impl From<RecurrenceError> for ChainExpansionError {
    fn from(e: RecurrenceError) -> Self {
        ExpansionError::from(e).into()
    }
}
impl std::fmt::Display for ChainExpansionError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for ChainExpansionError {}
#[derive(Clone, Copy)]
enum Base {
    Source,
    Step(usize),
}
struct Step {
    base: Base,
    delta: Option<Expression>,
    before: InstructionId,
    slots: Vec<OperandId>,
    operand_type: Type,
}
struct PreparedChain {
    /// The instruction of the chain's first link, whose operand `source` is.
    head: InstructionId,
    source: ValueId,
    ty: Type,
    steps: Vec<Step>,
    /// For a chain whose last link is the latch PHI: the base its links go on from at the
    /// end, which Python's `_generate_chain` gives the other PHIs of the same recurrence.
    tail: Option<Base>,
    /// The values an expansion of the source's description reads (Python's
    /// `expression_values`), for `_source_adds_poison` when the chain is generated.
    source_inputs: Vec<crate::llvm_analysis::poison::PoisonInput>,
    /// The operands the links after the head replace.
    link_operands: Vec<ValueId>,
}
pub struct ChainExpansionPlan {
    pub(super) function: FunctionId,
    pub(super) header: BlockId,
    chains: Vec<PreparedChain>,
    pub(super) expected: Vec<(OperandId, ValueId)>,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ChainExpansionReport {
    pub chains: usize,
    pub rewritten_slots: usize,
    pub inserted: Vec<InstructionId>,
}
impl ChainExpansionPlan {
    pub fn chain_count(&self) -> usize {
        self.chains.len()
    }
    pub fn slots(&self) -> impl Iterator<Item = OperandId> + '_ {
        self.expected.iter().map(|&(slot, _)| slot)
    }
    /// Prepare profitable chains from this analysis against current native
    /// operands and recurrence descriptions. Algebra and folding decisions are
    /// completed before mutation. Capture ExpansionInputs from this same arena
    /// after preparation. Source definitions and non-head slots must retain
    /// their meaning until application; no DCE may erase captured sources.
    ///
    /// Expands chain links only. Other congruent PHIs remain for the separately
    /// checked congruent-IV cleanup. This plan does not suppress formula fixups
    /// or integrate chain registers into formula selection.
    pub fn prepare(
        analysis: &mut LoopRecurrences<'_>,
        collection: &ChainCollection,
        policy: &impl StrengthReductionPolicy,
    ) -> Result<Self, ChainExpansionError> {
        let module = analysis.module();
        let header = collection.header;
        let natural = analysis
            .loop_info()
            .loop_for_header(header)?
            .ok_or(RecurrenceError::InvalidLoop(header))?;
        if natural.latch() != Some(collection.latch) {
            return Err(ChainExpansionError::InvalidChain);
        }
        let before_phi = *module
            .block(collection.latch)?
            .instructions()
            .last()
            .ok_or(IrError::BrokenLink)?;
        let mut plan = Self {
            function: analysis.function(),
            header,
            chains: Vec::new(),
            expected: Vec::new(),
        };
        let mut claimed = HashSet::default();
        for chain in collection.chains.iter().filter(|c| c.profitable) {
            let Some(source) = chain.source else {
                continue;
            };
            if chain.increments.len() < 2 {
                return Err(ChainExpansionError::InvalidChain);
            }
            for link in &chain.increments {
                Registers::new(analysis, header)?.check(&link.increment)?;
                Registers::new(analysis, header)?.check(&link.use_.expression)?;
            }
            let ty = module.value_type(source)?.clone();
            let bits = analysis
                .expressions()
                .value_bits(source)?
                .ok_or_else(|| ExpansionError::UnsupportedType(ty.clone()))?;
            if analysis.describe(header, source)?.as_ref() != Some(&chain.increments[0].increment) {
                return Err(ChainExpansionError::InvalidChain);
            }
            let mut accumulated = Registers::new(analysis, header)?.constant(bits, 0)?;
            let mut left_over: Option<Expression> = None;
            let mut bases = vec![(accumulated.clone(), Base::Source)];
            let mut current = Base::Source;
            let mut prepared = PreparedChain {
                head: chain.increments[0].use_.user,
                source,
                ty,
                steps: Vec::new(),
                tail: None,
                source_inputs: crate::llvm_analysis::poison::expression_values(
                    analysis.expressions(),
                    &chain.increments[0].increment,
                )?,
                link_operands: chain.increments[1..]
                    .iter()
                    .map(|link| link.use_.operand)
                    .collect(),
            };
            for (index, link) in chain.increments.iter().enumerate() {
                let use_ = &link.use_;
                if wide_operand(module, use_.operand)? != use_.wide_operand {
                    return Err(ChainExpansionError::InvalidChain);
                }
                if analysis.describe(header, use_.wide_operand)?.as_ref() != Some(&use_.expression)
                {
                    return Err(ChainExpansionError::InvalidChain);
                }
                if index == 0 {
                    if link.increment != use_.expression {
                        return Err(ChainExpansionError::InvalidChain);
                    }
                    continue;
                }
                let difference = Registers::new(analysis, header)?.add(
                    &use_.expression,
                    &chain.increments[index - 1].use_.expression,
                    -1,
                )?;
                if difference.as_ref() != Some(&link.increment)
                    || !analysis.is_loop_invariant(header, &link.increment)?
                {
                    return Err(ChainExpansionError::InvalidChain);
                }
                let user = module.instruction(use_.user)?;
                let before = match (use_.kind, user.opcode) {
                    (ChainUseKind::LatchPhi, Opcode::Phi) => before_phi,
                    (ChainUseKind::Body, opcode) if opcode != Opcode::Phi => use_.user,
                    _ => return Err(ChainExpansionError::InvalidChain),
                };
                if module.block(user.parent)?.parent != plan.function {
                    return Err(IrError::CrossFunction.into());
                }
                if use_.slots.is_empty() {
                    return Err(ChainExpansionError::InvalidChain);
                }
                for &slot in &use_.slots {
                    let operand = module.operand(slot)?;
                    if operand.owner != OperandOwner::Instruction(use_.user)
                        || operand.value != Some(use_.operand)
                    {
                        return Err(ChainExpansionError::InvalidChain);
                    }
                    if use_.kind == ChainUseKind::LatchPhi
                        && module.phi_incoming_edge(slot)?.source != collection.latch
                    {
                        return Err(ChainExpansionError::InvalidChain);
                    }
                    if !claimed.insert(slot) {
                        return Err(ChainExpansionError::ConflictingFixups);
                    }
                    plan.expected.push((slot, use_.operand));
                }
                let increment = if link.increment.start.bits() == bits {
                    link.increment.clone()
                } else {
                    let constant = Registers::new(analysis, header)?
                        .constant_value(&link.increment)?
                        .ok_or(ChainExpansionError::InvalidChain)?;
                    Registers::new(analysis, header)?.constant(bits, constant)?
                };
                if !Registers::new(analysis, header)?.is_zero(&increment)? {
                    accumulated = add(analysis, header, &accumulated, &increment, 1)?;
                    left_over = Some(if let Some(old) = left_over {
                        add(analysis, header, &old, &increment, 1)?
                    } else {
                        increment
                    });
                }
                let mut selected = None;
                for (offset, base) in bases.iter().rev() {
                    let remainder = add(analysis, header, &accumulated, offset, -1)?;
                    if foldable(analysis, header, &remainder, use_, policy)? {
                        let zero = Registers::new(analysis, header)?.is_zero(&remainder)?;
                        selected = Some((*base, (!zero).then_some(remainder)));
                        break;
                    }
                }
                let (base, delta) = if let Some(selected) = selected {
                    selected
                } else if let Some(left) = &left_over {
                    if Registers::new(analysis, header)?.is_zero(left)? {
                        (current, None)
                    } else {
                        let base = current;
                        let delta = left.clone();
                        if !foldable(analysis, header, left, use_, policy)? {
                            current = Base::Step(prepared.steps.len());
                            bases.push((accumulated.clone(), current));
                            left_over = None;
                        }
                        (base, Some(delta))
                    }
                } else {
                    (current, None)
                };
                prepared.steps.push(Step {
                    base,
                    delta,
                    before,
                    slots: use_.slots.clone(),
                    operand_type: module.value_type(use_.operand)?.clone(),
                });
            }
            if chain
                .increments
                .last()
                .is_some_and(|link| link.use_.kind == ChainUseKind::LatchPhi)
            {
                prepared.tail = Some(current);
            }
            plan.chains.push(prepared);
        }
        Ok(plan)
    }
}
fn add(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    a: &Expression,
    b: &Expression,
    factor: i64,
) -> Result<Expression, ChainExpansionError> {
    Registers::new(analysis, header)?
        .add(a, b, factor)?
        .ok_or(ChainExpansionError::InvalidChain)
}
fn foldable(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    expression: &Expression,
    use_: &ChainUse,
    policy: &impl StrengthReductionPolicy,
) -> Result<bool, ChainExpansionError> {
    let Some(value) = Registers::new(analysis, header)?
        .constant_value(expression)?
        .and_then(|v| v.to_i64())
    else {
        return Ok(false);
    };
    for &slot in &use_.slots {
        if let Some(access) = memory_access(analysis.module(), use_.user, slot)? {
            return Ok(always_foldable(
                policy,
                analysis.module(),
                UseKind::Address,
                Some(&access),
                None,
                value,
                false,
            )?);
        }
    }
    Ok(false)
}
impl ExpressionExpander<'_, '_, '_> {
    /// `x` for `x + 0`: the head of a chain is the counter, not a copy of it.
    fn without_zero_add(&self, value: ValueId) -> Result<ValueId, ExpansionError> {
        let module = &*self.emitter.module;
        if let ValueKind::Instruction(id) = module.value(value)?.kind {
            let instruction = module.instruction(id)?;
            if instruction.opcode == Opcode::Add
                && let [lhs, rhs] = instruction.operands()
                && let (Some(lhs), Some(rhs)) =
                    (module.operand(*lhs)?.value, module.operand(*rhs)?.value)
                && self.emitter.integer(rhs)? == Some(num_bigint::BigInt::from(0))
            {
                return Ok(lhs);
            }
        }
        Ok(value)
    }
    fn chain_add(
        &mut self,
        source: ValueId,
        step_value: ValueId,
        delta: &Expression,
        header: BlockId,
        before: InstructionId,
    ) -> Result<ValueId, ExpansionError> {
        let data = match std::mem::replace(&mut self.data, Cow::Borrowed(self.source_data)) {
            Cow::Borrowed(data) => data.clone(),
            Cow::Owned(data) => data,
        };
        let mut algebra =
            RecurrenceExpressions::for_expansion(self.emitter.module, self.emitter.layout, data);
        let result = (|| {
            let ty = self.emitter.module.value_type(source)?.clone();
            let pointer = self.emitter.pointer(&ty)?.is_some();
            let step_type = self.emitter.module.value_type(step_value)?.clone();
            let step = algebra
                .unknown(step_value)?
                .ok_or(ExpansionError::UnsupportedType(step_type))?;
            let start = if pointer {
                step
            } else {
                let value = algebra
                    .unknown(source)?
                    .ok_or_else(|| ExpansionError::UnsupportedType(ty.clone()))?;
                algebra.add(&value, &step, 1)?
            };
            Ok::<_, ExpansionError>(Expression {
                ty,
                start,
                step: delta.step.clone(),
                base: pointer.then_some(source),
            })
        })();
        self.data = Cow::Owned(algebra.into_data());
        // Python adds a link's step right before the use that reads it.
        let result = result?;
        self.emitter.no_hoist = true;
        let value = self.expand(&result, header, before, &ExpansionOptions::default());
        self.emitter.no_hoist = false;
        value
    }
    /// Python's `_source_adds_poison`, when the chain is generated: whether links computed from
    /// the program's `source` may be poison where the values they replace are not. `mul nsw
    /// i32 %i, 2` is poison where it wraps, and links computed from it as head + 4 would be
    /// poison there. The updates of reused counters count without the wrap flags Python has
    /// dropped by then.
    fn source_adds_poison(
        &self,
        chain: &PreparedChain,
        header: BlockId,
    ) -> Result<bool, ChainExpansionError> {
        use crate::llvm_analysis::poison::{self, PoisonInput};
        let module: &crate::llvm_ir::Module = self.emitter.module;
        let mut inputs = chain.source_inputs.clone();
        // What code before the loop makes undefined behaviour cannot be poison either.
        let preheader = self
            .emitter
            .placement
            .loops
            .get(&header)
            .and_then(|l| l.entry)
            .ok_or(ExpansionError::NonCanonicalLoop(header))?;
        let dominance = module.dominance_info(self.emitter.function())?;
        let tree = dominance.dominator_tree().ok_or(IrError::BrokenLink)?;
        for value in poison::assumed_not_poison(
            module,
            tree,
            preheader,
            &mut crate::hash::HashMap::default(),
        )? {
            if !inputs.contains(&PoisonInput::Value(value)) {
                inputs.push(PoisonInput::Value(value));
            }
        }
        let plain = self.emitter.plain_soon.borrow();
        let added: Vec<ValueId> =
            poison::poison_sources_with(module, chain.source, &inputs, &plain)?
                .into_iter()
                .filter(|&value| !inputs.contains(&PoisonInput::Value(value)))
                .collect();
        if added.is_empty() {
            return Ok(false);
        }
        // Unless the values the links replace are poison there too (`add nsw i32 %i, 1` for
        // a source %i whose own increment has `nsw`).
        for &operand in &chain.link_operands {
            let replaced = poison::poison_sources_with(module, operand, &inputs, &plain)?;
            if added.iter().any(|value| !replaced.contains(value)) {
                return Ok(true);
            }
        }
        Ok(false)
    }
    /// `rewritten` holds what the solution's fixups put in place of an operand of an
    /// instruction: as in LLVM and Python (`expanded_operands`), the links go from the head's
    /// operand as rewriting left it, the same value from the registers the solution chose,
    /// where the original operand would keep its own counter live.
    // Python's tuple.
    #[allow(clippy::type_complexity)]
    pub(super) fn materialize_chains(
        &mut self,
        plan: &ChainExpansionPlan,
        rewritten: &HashMap<(InstructionId, ValueId), ValueId>,
    ) -> Result<(Vec<(OperandId, ValueId)>, Vec<ValueId>), ChainExpansionError> {
        if plan.function != self.emitter.function() {
            return Err(IrError::CrossFunction.into());
        }
        for &(slot, value) in &plan.expected {
            if self.emitter.module.operand(slot)?.value != Some(value) {
                return Err(ChainExpansionError::InvalidChain);
            }
        }
        let mut assignments = Vec::new();
        let mut tails = Vec::new();
        for chain in &plan.chains {
            let source = match rewritten.get(&(chain.head, chain.source)) {
                Some(&expanded) => expanded,
                // The links would read a value that flags make poison where the values they
                // replace are not; they keep their operands (Python's `_generate_chain`).
                None if self.source_adds_poison(chain, plan.header)? => continue,
                None => chain.source,
            };
            let mut values = Vec::new();
            for step in &chain.steps {
                let base = match step.base {
                    Base::Source => self.without_zero_add(source)?,
                    Base::Step(index) => {
                        *values.get(index).ok_or(ChainExpansionError::InvalidChain)?
                    }
                };
                // A link that adds nothing is its base.
                let delta = step.delta.as_ref().filter(|delta| {
                    !(delta.start.is_constant()
                        && delta.start.constant().to_bigint() == num_bigint::BigInt::from(0)
                        && delta.step.is_constant()
                        && delta.step.constant().to_bigint() == num_bigint::BigInt::from(0))
                });
                // Python adds the step without asking whether it may be poison: the link read
                // the same sum before.
                let value = if let Some(delta) = delta {
                    // As Python: the step is expanded on its own, and the link adds that value.
                    let step_value = self.expand(
                        delta,
                        plan.header,
                        step.before,
                        &ExpansionOptions::default(),
                    )?;
                    self.chain_add(base, step_value, delta, plan.header, step.before)?
                } else {
                    self.emitter.available(base, step.before)?;
                    base
                };
                let value = self.emitter.convert(value, chain.ty.clone(), step.before)?;
                values.push(value);
                let converted =
                    self.emitter
                        .convert(value, step.operand_type.clone(), step.before)?;
                assignments.extend(step.slots.iter().map(|&slot| (slot, converted)));
            }
            match chain.tail {
                Some(Base::Source) => tails.push(source),
                Some(Base::Step(index)) => {
                    tails.push(*values.get(index).ok_or(ChainExpansionError::InvalidChain)?)
                }
                None => {}
            }
        }
        Ok((assignments, tails))
    }
    /// Consume the session, expand retained chains and replace all non-head
    /// slots in one verified transaction. Failure restores source operands and
    /// removes this call's emitted instructions. Prior successful roots remain.
    /// Does not erase old values or rewrite additional congruent header PHIs.
    pub fn apply_chains(
        mut self,
        plan: &ChainExpansionPlan,
    ) -> Result<ChainExpansionReport, ChainExpansionError> {
        let mark = self.emitter.inserted.len();
        let result = (|| {
            let (assignments, _) = self.materialize_chains(plan, &HashMap::default())?;
            let rewritten_slots = assignments
                .iter()
                .filter(|&&(slot, value)| {
                    self.emitter
                        .module
                        .operand(slot)
                        .is_ok_and(|o| o.value != Some(value))
                })
                .count();
            self.emitter
                .module
                .set_function_operands_and_verify(plan.function, &assignments)?;
            Ok(rewritten_slots)
        })();
        match result {
            Ok(rewritten_slots) => Ok(ChainExpansionReport {
                chains: plan.chains.len(),
                rewritten_slots,
                inserted: self.emitter.into_inserted(),
            }),
            Err(error) => {
                self.emitter.rollback(mark)?;
                Err(error)
            }
        }
    }
}
