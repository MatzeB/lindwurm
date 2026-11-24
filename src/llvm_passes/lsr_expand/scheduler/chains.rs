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
        let mut claimed = HashSet::new();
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
            let ty = module.value(source)?.ty.clone();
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
                    operand_type: module.value(use_.operand)?.ty.clone(),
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
            let ty = self.emitter.module.value(source)?.ty.clone();
            let pointer = self.emitter.pointer(&ty)?.is_some();
            let start = if pointer {
                delta.start.clone()
            } else {
                let value = algebra
                    .unknown(source)?
                    .ok_or_else(|| ExpansionError::UnsupportedType(ty.clone()))?;
                algebra.add(&value, &delta.start, 1)?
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
    /// `rewritten` holds what the solution's fixups put in place of an operand of an
    /// instruction: as in LLVM and Python (`expanded_operands`), the links go from the head's
    /// operand as rewriting left it, the same value from the registers the solution chose,
    /// where the original operand would keep its own counter live.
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
            let source = rewritten
                .get(&(chain.head, chain.source))
                .copied()
                .unwrap_or(chain.source);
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
                    self.expand(
                        delta,
                        plan.header,
                        step.before,
                        &ExpansionOptions::default(),
                    )?;
                    self.chain_add(base, delta, plan.header, step.before)?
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
            let (assignments, _) = self.materialize_chains(plan, &HashMap::new())?;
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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::llvm_analysis::{
        iv_users::collect_counter_uses, lsr_chains::collect_chains,
        lsr_policy::X86StrengthReductionPolicy,
    };
    #[test]
    fn failure_after_an_emitted_link_rolls_back_and_allows_a_fresh_application() {
        let mut module = crate::llvm_parse::parse_module(include_str!(
            "../../../../tests/fixtures/lsr_chain_uses.ll"
        ))
        .unwrap();
        let f = module
            .functions()
            .find(|(_, f)| module.name(f.value).unwrap() == Some("linear"))
            .unwrap()
            .0;
        let entry = *module
            .block(module.function(f).unwrap().blocks()[0])
            .unwrap()
            .instructions()
            .last()
            .unwrap();
        let layout = crate::llvm_passes::x86_default_data_layout();
        let mut analysis = LoopRecurrences::new(&module, f, layout).unwrap();
        let header = analysis.loop_info().loops()[0].header();
        let counter = collect_counter_uses(&mut analysis, header).unwrap();
        let chains = collect_chains(&mut analysis, header, &counter.processed)
            .unwrap()
            .unwrap();
        let mut plan = ChainExpansionPlan::prepare(
            &mut analysis,
            &chains,
            &X86StrengthReductionPolicy::default(),
        )
        .unwrap();
        let original_anchor = plan.chains[0].steps[2].before;
        // The first link reuses the existing add, the second emits a new add.
        // Make the third link unavailable after that successful materialization.
        plan.chains[0].steps[2].before = entry;
        // Force an ordinary formula to emit a widened counter before the
        // deliberately broken chain fails. Both stages must roll back together.
        let head = &chains.chains[0].increments[0].use_;
        let register = Registers::new(&mut analysis, header)
            .unwrap()
            .any_extend(&head.expression, 64)
            .unwrap()
            .unwrap();
        let group = crate::llvm_analysis::lsr_fixups::FixupGroup {
            expression: head.expression.clone(),
            kind: UseKind::Basic,
            access: None,
            min_offset: 0,
            max_offset: 0,
            all_fixups_outside_loop: false,
            fixups: head
                .slots
                .iter()
                .map(|&slot| crate::llvm_analysis::lsr_fixups::Fixup {
                    user: head.user,
                    operand: head.operand,
                    slot,
                    slots: vec![slot],
                    post_increment: false,
                    offset: 0,
                    fully_outside_loop: false,
                })
                .collect(),
        };
        let formula = crate::llvm_analysis::lsr_formula::Formula {
            base_regs: vec![register],
            ..Default::default()
        };
        let ordinary = ApplicationPlan::prepare(
            &mut analysis,
            header,
            &[(group, formula)],
            &X86StrengthReductionPolicy::default(),
        )
        .unwrap();
        let inputs = ExpansionInputs::capture(analysis).unwrap();
        let before = crate::llvm_print::print_module(&module).unwrap();
        let original: Vec<_> = module
            .function(f)
            .unwrap()
            .blocks()
            .iter()
            .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
            .collect();
        let error = ExpressionExpander::new(&mut module, f, layout, &inputs)
            .unwrap()
            .apply_chains(&plan)
            .unwrap_err();
        assert!(matches!(
            error,
            ChainExpansionError::Expansion(ExpansionError::UnavailableValue { .. })
        ));
        module.verify().unwrap();
        assert_eq!(crate::llvm_print::print_module(&module).unwrap(), before);
        assert_eq!(
            module
                .function(f)
                .unwrap()
                .blocks()
                .iter()
                .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
                .collect::<Vec<_>>(),
            original
        );
        let error = ExpressionExpander::new(&mut module, f, layout, &inputs)
            .unwrap()
            .apply_with_chains(&ordinary, &plan)
            .unwrap_err();
        assert!(matches!(
            error,
            ApplicationError::Chain(ChainExpansionError::Expansion(
                ExpansionError::UnavailableValue { .. }
            ))
        ));
        module.verify().unwrap();
        assert_eq!(crate::llvm_print::print_module(&module).unwrap(), before);
        plan.chains[0].steps[2].before = original_anchor;
        let report = ExpressionExpander::new(&mut module, f, layout, &inputs)
            .unwrap()
            .apply_with_chains(&ordinary, &plan)
            .unwrap();
        assert!(report.rewritten_slots > 0);
        module.verify().unwrap();
    }
}
