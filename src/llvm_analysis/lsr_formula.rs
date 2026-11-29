//! Native LSR formulas and their initial match over the typed recurrence graph.
//! Candidate search and detailed target cost modeling are separate consumers.
use super::{
    lsr_fixups::FixupGroup,
    lsr_policy::{AddressMode, StrengthReductionPolicy, am_completely_folded_range},
    lsr_registers::{Register, Registers},
    recurrence::{Expression, LoopRecurrences, RecurrenceError},
};
use crate::hash::HashMap;
use crate::llvm_ir::{BlockId, Type, ValueId, ValueKind};
use num_bigint::BigInt;
use std::num::NonZeroI64;

/// The scale and its register are inseparable; a zero scale has no register.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ScaledRegister {
    pub scale: NonZeroI64,
    pub register: Register,
}
/// `global + base_offset + sum(base_regs) + scale*register + unfolded_offset`.
/// Base-register presence is derived from the operands rather than cached in a
/// flag that can disagree with them. Formulas need canonicalization after edits.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Formula {
    pub base_global: Option<ValueId>,
    pub base_offset: i64,
    pub base_regs: Vec<Register>,
    pub scaled: Option<ScaledRegister>,
    pub unfolded_offset: i64,
}
impl Formula {
    pub fn has_base_reg(&self) -> bool {
        !self.base_regs.is_empty()
    }
    pub fn scale(&self) -> i64 {
        self.scaled.as_ref().map_or(0, |s| s.scale.get())
    }
    pub fn registers(&self) -> impl Iterator<Item = &Register> {
        self.base_regs
            .iter()
            .chain(self.scaled.iter().map(|s| &s.register))
    }
    pub fn num_regs(&self) -> usize {
        self.base_regs.len() + usize::from(self.scaled.is_some())
    }
    pub fn references(&self, value: &Register) -> bool {
        self.registers().any(|r| r == value)
    }
    pub fn register_counts(&self) -> HashMap<Register, usize> {
        let mut counts = HashMap::default();
        for value in self.registers() {
            *counts.entry(value.clone()).or_default() += 1;
        }
        counts
    }
    /// Whether `self` and `other` use the same registers as many times each (Python compares
    /// the sorted register lists). Formulas have few registers: counting by comparison is
    /// cheaper than hashing the expressions into a map.
    pub fn has_same_registers(&self, other: &Formula) -> bool {
        let count = |formula: &Formula, register: &Register| {
            formula.registers().filter(|&r| r == register).count()
        };
        self.num_regs() == other.num_regs()
            && self
                .registers()
                .all(|register| count(self, register) == count(other, register))
    }
    pub fn has_zero_end(&self) -> bool {
        self.base_offset == 0
            && self.unfolded_offset == 0
            && self.base_regs.len() == 1
            && self.scaled.is_none()
    }
    pub fn is_canonical(&self) -> bool {
        let Some(scaled) = &self.scaled else {
            return self.base_regs.len() <= 1;
        };
        if scaled.scale.get() != 1 {
            return true;
        }
        !self.base_regs.is_empty()
            && (!scaled.register.has_zero_step()
                || self.base_regs.iter().all(Register::has_zero_step))
    }
    /// Choose a scaled slot for multiple registers, preferring a recurrence.
    /// This only rearranges operands; it does not discard repeated registers.
    pub fn canonicalize(&mut self) {
        if self.is_canonical() {
            return;
        }
        if self.base_regs.is_empty() {
            let scaled = self
                .scaled
                .take()
                .expect("noncanonical empty-base formula has unit scale");
            self.base_regs.push(scaled.register);
            return;
        }
        if self.scaled.is_none() {
            self.scaled = Some(ScaledRegister {
                scale: NonZeroI64::new(1).unwrap(),
                register: self.base_regs.pop().unwrap(),
            });
        }
        let scaled = self.scaled.as_mut().unwrap();
        if scaled.register.has_zero_step()
            && let Some(value) = self.base_regs.iter_mut().find(|r| !r.has_zero_step())
        {
            std::mem::swap(value, &mut scaled.register);
        }
    }
    pub fn unscale(&mut self) -> bool {
        if self.scale() != 1 {
            return false;
        }
        self.base_regs.push(self.scaled.take().unwrap().register);
        true
    }
    /// Remove a base register using the reference's last-element replacement.
    pub fn delete_base_reg(&mut self, index: usize) -> Option<Register> {
        (index < self.base_regs.len()).then(|| self.base_regs.swap_remove(index))
    }
    fn check(
        &self,
        analysis: &mut LoopRecurrences<'_>,
        header: BlockId,
    ) -> Result<(), RecurrenceError> {
        let registers = Registers::new(analysis, header)?;
        for value in self.registers() {
            registers.check(value)?;
        }
        if let Some(global) = self.base_global {
            analysis.module().global_value_is_dso_local(global)?;
        }
        Ok(())
    }
    /// Target foldability for a group's whole offset interval. Unit-scaled
    /// registers can instead join the base sum, as in reference legal_use.
    pub fn legal_for(
        &self,
        analysis: &mut LoopRecurrences<'_>,
        header: BlockId,
        group: &FixupGroup,
        policy: &impl StrengthReductionPolicy,
    ) -> Result<bool, RecurrenceError> {
        self.check(analysis, header)?;
        Registers::new(analysis, header)?.check(&group.expression)?;
        let mode = AddressMode {
            base_global: self.base_global,
            offset: self.base_offset,
            has_base_reg: self.has_base_reg(),
            scale: self.scale(),
        };
        let folded = |mode| {
            am_completely_folded_range(
                policy,
                analysis.module(),
                group.min_offset..=group.max_offset,
                group.kind,
                group.access.as_ref(),
                mode,
            )
        };
        Ok(folded(mode)?
            || self.scale() == 1
                && folded(AddressMode {
                    has_base_reg: true,
                    scale: 0,
                    ..mode
                })?)
    }
    fn at_width(
        registers: &mut Registers<'_, '_>,
        value: &Register,
        bits: u32,
        explicit_symbol: bool,
    ) -> Result<Option<Register>, RecurrenceError> {
        if registers.is_pointer(value)? {
            if value.start.bits() != bits {
                return Ok(None);
            }
            let mut value = value.clone();
            // An extracted symbol's unbased pointer register supplies a byte
            // offset, without materializing a null pointer.
            if explicit_symbol && value.base.is_none() {
                value.ty = Type::Integer(bits);
            }
            return Ok(Some(value));
        }
        if value.start.bits() > bits {
            registers.truncate(value, bits)
        } else {
            Ok((value.start.bits() == bits).then(|| value.clone()))
        }
    }
    /// Reconstruct the expression without editing IR. Empty/immediate-only
    /// formulas use the caller's result width. Wider integers truncate to this
    /// width; narrower registers and pointer-width changes decline.
    /// A rescaled IcmpZero candidate preserves the zero test after its fixup
    /// offset is added; it need not preserve the original integer expression.
    pub fn reconstruct(
        &self,
        analysis: &mut LoopRecurrences<'_>,
        header: BlockId,
        bits: u32,
    ) -> Result<Option<Register>, RecurrenceError> {
        self.check(analysis, header)?;
        let mut registers = Registers::new(analysis, header)?;
        let mut result =
            registers.constant(bits, BigInt::from(self.base_offset) + self.unfolded_offset)?;
        if let Some(global) = self.base_global {
            let global = registers.from_base(global, bits)?;
            result = registers
                .add(&result, &global, 1)?
                .expect("integer plus pointer base");
        }
        for value in &self.base_regs {
            let Some(value) =
                Self::at_width(&mut registers, value, bits, self.base_global.is_some())?
            else {
                return Ok(None);
            };
            let Some(sum) = registers.add(&result, &value, 1)? else {
                return Ok(None);
            };
            result = sum;
        }
        if let Some(scaled) = &self.scaled {
            let value = if scaled.scale.get() == 1 {
                scaled.register.clone()
            } else {
                let Some(value) = registers.multiply(&scaled.register, scaled.scale.get())? else {
                    return Ok(None);
                };
                value
            };
            let Some(value) =
                Self::at_width(&mut registers, &value, bits, self.base_global.is_some())?
            else {
                return Ok(None);
            };
            let Some(sum) = registers.add(&result, &value, 1)? else {
                return Ok(None);
            };
            result = sum;
        }
        Ok(Some(result))
    }
}

/// Initial matching: put modeled progression and header-dominating terms in
/// one register, opaque loop-local terms in another, then canonicalize.
pub fn initial_formula(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    value: &Register,
) -> Result<Formula, RecurrenceError> {
    Registers::new(analysis, header)?.check(value)?;
    let mut parts = if !analysis.has_variant_terms(header, value)? {
        vec![value.clone()]
    } else {
        let bits = value.start.bits();
        let mut good = Vec::new();
        let mut bad = Vec::new();
        for (term, coefficient) in value.start.terms() {
            let target = if analysis.expressions_mut().invariant_in(*term, header)? {
                &mut good
            } else {
                &mut bad
            };
            target.push((*term, coefficient.to_bigint()));
        }
        let local_base = if let Some(base) = value.base
            && let ValueKind::Instruction(id) = analysis.module().value(base)?.kind
        {
            analysis
                .loop_info()
                .loop_for_header(header)?
                .unwrap()
                .contains(analysis.module().instruction(id)?.parent)
        } else {
            false
        };
        let (good_base, good_type, bad_base, bad_type) = if local_base {
            (None, Type::Integer(bits), value.base, value.ty.clone())
        } else {
            (value.base, value.ty.clone(), None, Type::Integer(bits))
        };
        let good = Expression {
            ty: good_type,
            start: analysis.expressions_mut().linear(
                bits,
                value.start.constant().to_bigint(),
                good,
            )?,
            step: value.step.clone(),
            base: good_base,
        };
        let bad = Expression {
            ty: bad_type,
            start: analysis
                .expressions_mut()
                .linear(bits, BigInt::from(0), bad)?,
            step: analysis.expressions_mut().constant(bits, 0)?,
            base: bad_base,
        };
        vec![good, bad]
    };
    let registers = Registers::new(analysis, header)?;
    let mut base_regs = Vec::new();
    for part in parts.drain(..) {
        if !registers.is_zero(&part)? {
            base_regs.push(part);
        }
    }
    let mut formula = Formula {
        base_regs,
        ..Default::default()
    };
    formula.canonicalize();
    Ok(formula)
}
