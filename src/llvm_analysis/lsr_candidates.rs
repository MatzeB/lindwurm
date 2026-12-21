//! Local formula reuse candidates. These are the reassociation, combination,
//! symbol/constant-offset and exact-stride-scale stages of the reference pass.
//! Widening and cross-use offset reuse follow these stages. Compare rescaling
//! proves equivalence of the complete zero comparison before scaling its parts.
use super::{
    lsr_fixups::{FixupGroup, FixupGroups},
    lsr_formula::{Formula, ScaledRegister, initial_formula},
    lsr_policy::{AddressMode, StrengthReductionPolicy, am_completely_folded_range},
    lsr_registers::{Register, Registers},
    lsr_uses::{ClassifiedCounterUse, UseKind, validate_snapshot},
    recurrence::{Linear, LoopRecurrences, RecurrenceError},
};
use crate::hash::{HashMap, HashSet};
use crate::llvm_ir::{BlockId, IcmpPredicate, IrError, OperandOwner};
use num_bigint::BigInt;
use num_traits::ToPrimitive;
use std::{collections::BTreeSet, num::NonZeroI64};
mod cross_use;
mod generation;
mod invariant;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum GenerationError {
    Recurrence(RecurrenceError),
    NonCanonicalFormula,
    IllegalFormula,
    InvalidOffsets,
    CollectionAfterGeneration,
}
impl From<RecurrenceError> for GenerationError {
    fn from(error: RecurrenceError) -> Self {
        Self::Recurrence(error)
    }
}
impl std::fmt::Display for GenerationError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for GenerationError {}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct CandidateInputs {
    /// Ordered, unique candidate scale factors derived from counter strides.
    pub factors: Vec<i64>,
    /// Multiple interesting source widths; a lone width needs no widening reuse.
    pub types: Vec<u32>,
}
fn push_unique<T: PartialEq>(values: &mut Vec<T>, value: T) {
    if !values.contains(&value) {
        values.push(value);
    }
}
impl CandidateInputs {
    pub fn collect(
        analysis: &mut LoopRecurrences<'_>,
        header: BlockId,
        uses: &[ClassifiedCounterUse],
    ) -> Result<Self, RecurrenceError> {
        Self::collect_unchained(analysis, header, uses, |_| false)
    }
    /// `collect` with the uses that are links of a chain named. Their types and strides
    /// count as those of the others (Python's `_collect_interesting_types_and_factors`),
    /// but an equality compare among them makes no negated factor: Python finds those
    /// where it makes the fixups (`_collect_fixups_and_initial_formulae`), which a chained
    /// use never reaches.
    pub fn collect_unchained(
        analysis: &mut LoopRecurrences<'_>,
        header: BlockId,
        uses: &[ClassifiedCounterUse],
        chained: impl Fn(&ClassifiedCounterUse) -> bool,
    ) -> Result<Self, RecurrenceError> {
        Registers::new(analysis, header)?;
        let mut result = Self::default();
        let mut strides: Vec<Linear> = Vec::new();
        for use_ in uses {
            if use_.header != header {
                return Err(RecurrenceError::InvalidLoop(use_.header));
            }
            validate_snapshot(analysis, header, &use_.counter_use)?;
            Registers::new(analysis, header)?.check(&use_.expression)?;
            let expression = &use_.counter_use.expression;
            push_unique(&mut result.types, expression.start.bits());
            if !expression.step.is_zero() {
                push_unique(&mut strides, expression.step.clone());
            }
        }
        for (i, old) in strides.iter().enumerate() {
            for new in &strides[i + 1..] {
                let (old, new) = if old.bits() != new.bits() {
                    if !old.is_constant() || !new.is_constant() {
                        continue;
                    }
                    (
                        analysis
                            .expressions_mut()
                            .constant(64, old.constant().to_bigint())?,
                        analysis
                            .expressions_mut()
                            .constant(64, new.constant().to_bigint())?,
                    )
                } else {
                    (old.clone(), new.clone())
                };
                let mut factor = analysis.expressions().exact_signed_quotient(&new, &old)?;
                if factor.is_none() {
                    factor = analysis.expressions().exact_signed_quotient(&old, &new)?;
                }
                if let Some(factor) = factor.and_then(|f| f.to_i64()).filter(|f| *f != 0) {
                    push_unique(&mut result.factors, factor);
                }
            }
        }
        if result.types.len() == 1 {
            result.types.clear();
        }
        for use_ in uses {
            if chained(use_) {
                continue;
            }
            if matches!(
                analysis
                    .module()
                    .instruction(use_.counter_use.user)
                    .map_err(RecurrenceError::from)?
                    .icmp_predicate(),
                Some(IcmpPredicate::Eq | IcmpPredicate::Ne)
            ) {
                for factor in result.factors.clone() {
                    if factor != -1 {
                        push_unique(&mut result.factors, factor.wrapping_neg());
                    }
                }
                push_unique(&mut result.factors, -1);
            }
        }
        Ok(result)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GenerationStage {
    Reassociate,
    Combine,
    SymbolicOffset,
    ConstantOffset,
    CompareScale,
    Scale,
    Widen,
    CrossUseOffset,
}
impl GenerationStage {
    pub const ORDER: [Self; 8] = [
        Self::Reassociate,
        Self::Combine,
        Self::SymbolicOffset,
        Self::ConstantOffset,
        Self::CompareScale,
        Self::Scale,
        Self::Widen,
        Self::CrossUseOffset,
    ];
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Reassociate => "reassociate",
            Self::Combine => "combine",
            Self::SymbolicOffset => "symbolic_offset",
            Self::ConstantOffset => "constant_offset",
            Self::CompareScale => "compare_scale",
            Self::Scale => "scale",
            Self::Widen => "widen",
            Self::CrossUseOffset => "cross_use_offset",
        }
    }
}
#[derive(Clone, Copy, Debug)]
pub struct GenerationOptions {
    /// May be disabled to replay the earlier seven-stage reference inventory.
    /// Normal generation includes zero-preserving compare rescaling.
    pub compare_scales: bool,
}
impl Default for GenerationOptions {
    fn default() -> Self {
        Self {
            compare_scales: true,
        }
    }
}
#[derive(Clone, Debug)]
pub struct UseCandidates {
    pub group: FixupGroup,
    formulas: Vec<Formula>,
    registers: Vec<Register>,
    register_ids: HashMap<Register, usize>,
    seen: HashSet<Vec<(usize, usize)>>,
}
impl UseCandidates {
    pub fn formulas(&self) -> &[Formula] {
        &self.formulas
    }
    pub fn registers(&self) -> &[Register] {
        &self.registers
    }
    fn remember(&mut self, formula: Formula) -> bool {
        let mut counts: HashMap<usize, usize> = HashMap::default();
        for register in formula.registers() {
            let id = *self
                .register_ids
                .entry(register.clone())
                .or_insert_with(|| {
                    let id = self.registers.len();
                    self.registers.push(register.clone());
                    id
                });
            *counts.entry(id).or_default() += 1;
        }
        let mut key: Vec<_> = counts.into_iter().collect();
        key.sort_unstable();
        if !self.seen.insert(key) {
            return false;
        }
        self.formulas.push(formula);
        true
    }
}
/// First-seen register order and the candidate uses that refer to each one.
/// Use indices stay stable because plans expose their use lists immutably.
#[derive(Clone, Debug, Default)]
pub struct RegisterUses {
    ordered: Vec<Register>,
    indices: HashMap<Register, BTreeSet<usize>>,
}
impl RegisterUses {
    pub fn registers(&self) -> &[Register] {
        &self.ordered
    }
    pub fn indices(&self, register: &Register) -> Option<&BTreeSet<usize>> {
        self.indices.get(register)
    }
    pub fn used_by_others(&self, register: &Register, index: usize) -> bool {
        self.indices
            .get(register)
            .is_some_and(|indices| indices.iter().any(|other| *other != index))
    }
    fn count(&mut self, register: &Register, index: usize) {
        self.indices
            .entry(register.clone())
            .or_insert_with(|| {
                self.ordered.push(register.clone());
                BTreeSet::new()
            })
            .insert(index);
    }
}
#[derive(Clone, Debug)]
pub struct CandidatePlan {
    header: BlockId,
    inputs: CandidateInputs,
    uses: Vec<UseCandidates>,
    register_uses: RegisterUses,
    // Register validation visits these in table order and can fail.
    chain_registers: crate::hash::PreviousSet<Register>,
    /// The recurrences an `nsw` address computation vouches for, found on first use (Python's
    /// `_nsw`, kept by its instance).
    no_signed_wrap: Option<std::rc::Rc<HashSet<Register>>>,
    next_stage: usize,
    options: GenerationOptions,
}
impl CandidatePlan {
    pub fn header(&self) -> BlockId {
        self.header
    }
    /// Registers whose source values retained chains already require. Set
    /// before generation; their marginal register cost is zero and widening
    /// may reuse them even when no other ordinary fixup needs them.
    pub fn set_chain_registers(
        &mut self,
        analysis: &mut LoopRecurrences<'_>,
        registers: &[Register],
    ) -> Result<(), GenerationError> {
        if self.next_stage != 0 {
            return Err(GenerationError::CollectionAfterGeneration);
        }
        Registers::new(analysis, self.header)?;
        for use_ in &self.uses {
            Registers::new(analysis, self.header)?.check(&use_.group.expression)?;
        }
        for register in self.chain_registers.iter().chain(registers) {
            Registers::new(analysis, self.header)?.check(register)?;
        }
        self.chain_registers = registers.iter().cloned().collect();
        Ok(())
    }
    pub fn chain_registers(&self) -> &crate::hash::PreviousSet<Register> {
        &self.chain_registers
    }
    pub fn inputs(&self) -> &CandidateInputs {
        &self.inputs
    }
    pub fn uses(&self) -> &[UseCandidates] {
        &self.uses
    }
    pub fn register_uses(&self) -> &RegisterUses {
        &self.register_uses
    }
    pub fn new(
        analysis: &mut LoopRecurrences<'_>,
        groups: &FixupGroups,
        inputs: CandidateInputs,
        policy: &impl StrengthReductionPolicy,
    ) -> Result<Self, GenerationError> {
        Self::new_with_options(
            analysis,
            groups,
            inputs,
            policy,
            GenerationOptions::default(),
        )
    }
    pub fn new_with_options(
        analysis: &mut LoopRecurrences<'_>,
        groups: &FixupGroups,
        inputs: CandidateInputs,
        policy: &impl StrengthReductionPolicy,
        options: GenerationOptions,
    ) -> Result<Self, GenerationError> {
        Registers::new(analysis, groups.header)?;
        let mut uses = Vec::new();
        let mut register_uses = RegisterUses::default();
        for group in &groups.groups {
            Registers::new(analysis, groups.header)?.check(&group.expression)?;
            if group.min_offset > group.max_offset {
                return Err(GenerationError::InvalidOffsets);
            }
            for fixup in &group.fixups {
                let module = analysis.module();
                let slot = module.operand(fixup.slot).map_err(RecurrenceError::from)?;
                if slot.owner != OperandOwner::Instruction(fixup.user)
                    || slot.value != Some(fixup.operand)
                {
                    return Err(RecurrenceError::Ir(IrError::BrokenLink).into());
                }
                if module
                    .block(
                        module
                            .instruction(fixup.user)
                            .map_err(RecurrenceError::from)?
                            .parent,
                    )
                    .map_err(RecurrenceError::from)?
                    .parent
                    != analysis.function()
                {
                    return Err(RecurrenceError::Ir(IrError::CrossFunction).into());
                }
                if !(group.min_offset..=group.max_offset).contains(&fixup.offset) {
                    return Err(GenerationError::InvalidOffsets);
                }
            }
            let formula = initial_formula(analysis, groups.header, &group.expression)?;
            if !formula.legal_for(analysis, groups.header, group, policy)? {
                return Err(GenerationError::IllegalFormula);
            }
            let mut use_ = UseCandidates {
                group: group.clone(),
                formulas: Vec::new(),
                registers: Vec::new(),
                register_ids: HashMap::default(),
                seen: HashSet::default(),
            };
            use_.remember(formula);
            for register in use_.formulas[0].registers() {
                register_uses.count(register, uses.len());
            }
            uses.push(use_);
        }
        Ok(Self {
            header: groups.header,
            inputs,
            uses,
            register_uses,
            chain_registers: Default::default(),
            no_signed_wrap: None,
            next_stage: 0,
            options,
        })
    }
    /// Generate each implemented local stage once in reference order. The plan
    /// is tied to its analysis arena; graph edits require rebuilding snapshots.
    pub fn generate_next(
        &mut self,
        analysis: &mut LoopRecurrences<'_>,
        policy: &impl StrengthReductionPolicy,
    ) -> Result<Option<GenerationStage>, GenerationError> {
        // Revalidate even a completed/empty plan before the early return.
        Registers::new(analysis, self.header)?;
        for use_ in &self.uses {
            Registers::new(analysis, self.header)?.check(&use_.group.expression)?;
        }
        if !self.options.compare_scales
            && GenerationStage::ORDER.get(self.next_stage) == Some(&GenerationStage::CompareScale)
        {
            self.next_stage += 1;
        }
        let Some(stage) = GenerationStage::ORDER.get(self.next_stage).copied() else {
            return Ok(None);
        };
        if stage == GenerationStage::CrossUseOffset {
            self.cross_use_offsets(analysis, policy)?;
            self.next_stage += 1;
            return Ok(Some(stage));
        }
        for index in 0..self.uses.len() {
            self.generate_stage_for_use(analysis, policy, stage, index)?;
        }
        self.next_stage += 1;
        Ok(Some(stage))
    }
    /// Generate all formulas in Python's order (`_generate_all_reuse_formulae`, as LLVM): use
    /// by use the reassociations and combinations, then use by use the offsets and scales, then
    /// the truncations, then the offsets across uses. The formulas of a use are those of
    /// [`Self::generate_next`] called to the end; the order the registers are first seen in,
    /// which narrowing breaks ties by, is this one. Call it on a plan nothing was generated for.
    pub fn generate_all(
        &mut self,
        analysis: &mut LoopRecurrences<'_>,
        policy: &impl StrengthReductionPolicy,
    ) -> Result<(), GenerationError> {
        analysis.memoize_additions(|analysis| self.generate_reuse_formulas(analysis, policy))
    }

    fn generate_reuse_formulas(
        &mut self,
        analysis: &mut LoopRecurrences<'_>,
        policy: &impl StrengthReductionPolicy,
    ) -> Result<(), GenerationError> {
        Registers::new(analysis, self.header)?;
        for use_ in &self.uses {
            Registers::new(analysis, self.header)?.check(&use_.group.expression)?;
        }
        assert_eq!(self.next_stage, 0, "generation has begun stage by stage");
        const GROUPS: [&[GenerationStage]; 3] = [
            &[GenerationStage::Reassociate, GenerationStage::Combine],
            &[
                GenerationStage::SymbolicOffset,
                GenerationStage::ConstantOffset,
                GenerationStage::CompareScale,
                GenerationStage::Scale,
            ],
            &[GenerationStage::Widen],
        ];
        for group in GROUPS {
            for index in 0..self.uses.len() {
                for &stage in group {
                    if stage == GenerationStage::CompareScale && !self.options.compare_scales {
                        continue;
                    }
                    self.generate_stage_for_use(analysis, policy, stage, index)?;
                }
            }
        }
        self.cross_use_offsets(analysis, policy)?;
        self.next_stage = GenerationStage::ORDER.len();
        Ok(())
    }
    /// One local stage for the use `index`, from the formulas it has now.
    fn generate_stage_for_use(
        &mut self,
        analysis: &mut LoopRecurrences<'_>,
        policy: &impl StrengthReductionPolicy,
        stage: GenerationStage,
        index: usize,
    ) -> Result<(), GenerationError> {
        {
            let use_ = &mut self.uses[index];
            let shared: HashSet<_> = if stage == GenerationStage::Widen {
                self.register_uses
                    .registers()
                    .iter()
                    .filter(|r| self.register_uses.used_by_others(r, index))
                    .chain(self.chain_registers.iter())
                    .cloned()
                    .collect()
            } else {
                HashSet::default()
            };
            let count = use_.formulas.len();
            let mut generator = Generator {
                analysis,
                header: self.header,
                policy,
                use_,
                use_index: index,
                register_uses: &mut self.register_uses,
                no_signed_wrap: &mut self.no_signed_wrap,
            };
            for position in 0..count {
                let base = generator.use_.formulas[position].clone();
                match stage {
                    GenerationStage::Reassociate => generator.reassociate(&base, 0)?,
                    GenerationStage::Combine => generator.combine(&base)?,
                    GenerationStage::SymbolicOffset => generator.symbolic_offsets(&base)?,
                    GenerationStage::ConstantOffset => generator.constant_offsets(&base)?,
                    GenerationStage::CompareScale => {
                        generator.compare_scales(&base, &self.inputs.factors)?
                    }
                    GenerationStage::Scale => generator.scales(&base, &self.inputs.factors)?,
                    GenerationStage::Widen => {
                        generator.widen(&base, &self.inputs.types, &shared)?;
                    }
                    GenerationStage::CrossUseOffset => {
                        unreachable!("cross-use stage is handled above")
                    }
                }
            }
        }
        Ok(())
    }
}
struct Generator<'a, 'm, P> {
    analysis: &'a mut LoopRecurrences<'m>,
    header: BlockId,
    policy: &'a P,
    use_: &'a mut UseCandidates,
    use_index: usize,
    register_uses: &'a mut RegisterUses,
    no_signed_wrap: &'a mut Option<std::rc::Rc<HashSet<Register>>>,
}
