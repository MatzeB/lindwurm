//! Register-expression operations over the shared native recurrence arena.
use super::recurrence::{Expression, Linear, LoopRecurrences, RecurrenceError, Term, TermId};
use crate::llvm_ir::{BlockId, IrError, Type, ValueId, ValueKind};
use num_bigint::BigInt;
use num_traits::ToPrimitive;
pub type Register = Expression;
mod compare;
mod decomposition;
mod division;
mod extension;
mod setup;

pub struct Registers<'a, 'm> {
    analysis: &'a mut LoopRecurrences<'m>,
    header: BlockId,
}
impl<'a, 'm> Registers<'a, 'm> {
    pub fn new(
        analysis: &'a mut LoopRecurrences<'m>,
        header: BlockId,
    ) -> Result<Self, RecurrenceError> {
        if analysis.loop_info().loop_for_header(header)?.is_none() {
            return Err(RecurrenceError::InvalidLoop(header));
        }
        Ok(Self { analysis, header })
    }
    /// That `value` is a register of this analysis, of one width throughout. Every register
    /// operation checks its operands: their parts belong to this analysis and function. Dev
    /// builds also walk their terms (`has_variant_terms`); Python's `Registers` checks nothing.
    pub fn check(&self, value: &Register) -> Result<(), RecurrenceError> {
        if cfg!(debug_assertions) {
            self.analysis.has_variant_terms(self.header, value)?;
        } else {
            self.analysis.check_expression(self.header, value)?;
        }
        if self.analysis.expressions().type_bits(&value.ty)? != Some(value.start.bits())
            || value.step.bits() != value.start.bits()
        {
            return Err(IrError::TypeMismatch.into());
        }
        // A base need not come with a pointer type: Python's `_register_operands` gives the
        // start of an outer loop's recurrence in a pointer register an integer type and keeps
        // the base (`Expression(IntegerType(bits), term.start, zero, register.base)`).
        if let Some(base) = value.base
            && (!matches!(
                self.analysis
                    .module()
                    .resolve_type(self.analysis.module().value_type(base)?)?,
                Type::Pointer { .. } | Type::TypedPointer { .. }
            ) || self.analysis.expressions().value_bits(base)? != Some(value.start.bits()))
        {
            return Err(IrError::TypeMismatch.into());
        }
        Ok(())
    }
    pub fn is_pointer(&self, value: &Register) -> Result<bool, RecurrenceError> {
        Ok(matches!(
            self.analysis.module().resolve_type(&value.ty)?,
            Type::Pointer { .. } | Type::TypedPointer { .. }
        ))
    }
    pub fn constant(
        &mut self,
        bits: u32,
        value: impl Into<BigInt>,
    ) -> Result<Register, RecurrenceError> {
        Ok(Expression {
            ty: Type::Integer(bits),
            start: self.analysis.expressions_mut().constant(bits, value)?,
            step: self.analysis.expressions_mut().constant(bits, 0)?,
            base: None,
        })
    }
    pub fn add(
        &mut self,
        a: &Register,
        b: &Register,
        factor: i64,
    ) -> Result<Option<Register>, RecurrenceError> {
        self.check(a)?;
        self.check(b)?;
        if a.start.bits() != b.start.bits() {
            return Ok(None);
        }
        let ap = self.is_pointer(a)?;
        let bp = self.is_pointer(b)?;
        let ty = if ap && bp {
            if factor != -1 || a.base != b.base {
                return Ok(None);
            }
            Type::Integer(a.start.bits())
        } else if bp {
            if factor != 1 {
                return Ok(None);
            }
            b.ty.clone()
        } else {
            a.ty.clone()
        };
        let mut base = a.base;
        if let Some(other) = b.base {
            if factor == -1 && base == Some(other) {
                base = None;
            } else if factor != 1 || base.is_some() {
                return Ok(None);
            } else {
                base = Some(other);
            }
        }
        Ok(Some(Expression {
            ty,
            start: self
                .analysis
                .expressions_mut()
                .add(&a.start, &b.start, factor)?,
            step: self
                .analysis
                .expressions_mut()
                .add(&a.step, &b.step, factor)?,
            base,
        }))
    }
    pub fn add_constant(
        &mut self,
        value: &Register,
        offset: impl Into<BigInt>,
    ) -> Result<Register, RecurrenceError> {
        self.check(value)?;
        let constant = self.constant(value.start.bits(), offset)?;
        Ok(self
            .add(value, &constant, 1)?
            .expect("integer offset preserves a register"))
    }
    pub fn multiply(
        &mut self,
        value: &Register,
        factor: impl Into<BigInt>,
    ) -> Result<Option<Register>, RecurrenceError> {
        self.check(value)?;
        if self.is_pointer(value)? {
            return Ok(None);
        }
        let factor = factor.into();
        Ok(Some(Expression {
            ty: Type::Integer(value.start.bits()),
            start: self
                .analysis
                .expressions_mut()
                .scale(&value.start, factor.clone())?,
            step: self.analysis.expressions_mut().scale(&value.step, factor)?,
            base: None,
        }))
    }
    pub fn unknown_value(&self, value: &Register) -> Result<Option<ValueId>, RecurrenceError> {
        self.check(value)?;
        if !value.has_zero_step() {
            return Ok(None);
        }
        if let Some(base) = value.base {
            return Ok(value.start.is_zero().then_some(base));
        }
        if value.start.constant().to_bigint() != BigInt::from(0) {
            return Ok(None);
        }
        if let [(term, coefficient)] = value.start.terms()
            && coefficient.to_bigint() == BigInt::from(1)
            && let Term::Value(value) = self.analysis.expressions().term(*term)?
        {
            return Ok(Some(*value));
        }
        Ok(None)
    }
    /// An i64 target immediate and a register that reconstructs the original
    /// modulo its own width when that immediate is added. Wider high bits stay
    /// in the remainder. Recurrence starts are traversed/rebuilt iteratively.
    pub fn extract_immediate(
        &mut self,
        value: &Register,
    ) -> Result<(i64, Register), RecurrenceError> {
        self.check(value)?;
        let mut current = value.start.clone();
        let mut path: Vec<(Linear, TermId, BlockId, Linear)> = Vec::new();
        let (offset, mut rest) = loop {
            let constant = current.constant().to_bigint();
            if constant != BigInt::from(0) {
                let unsigned: BigInt = &constant & ((BigInt::from(1) << 64) - BigInt::from(1));
                let offset = unsigned.to_u64().unwrap() as i64;
                if offset == 0 {
                    return Ok((0, value.clone()));
                }
                let terms: Vec<_> = current
                    .terms()
                    .iter()
                    .map(|(term, coefficient)| (*term, coefficient.to_bigint()))
                    .collect();
                let rest = self.analysis.expressions_mut().linear(
                    current.bits(),
                    constant - offset,
                    terms,
                )?;
                break (offset, rest);
            }
            let mut recurrence = None;
            let mut simpler = false;
            for &(term, ref coefficient) in current.terms() {
                if coefficient.to_bigint() != BigInt::from(1)
                    || matches!(
                        self.analysis.expressions().term(term)?,
                        Term::Extended { .. }
                    )
                {
                    simpler = true;
                }
                if coefficient.to_bigint() == BigInt::from(1)
                    && let Term::Recurrence {
                        header,
                        start,
                        step,
                    } = self.analysis.expressions().term(term)?
                {
                    if recurrence.is_some() {
                        simpler = true;
                    }
                    recurrence = Some((term, *header, start.clone(), step.clone()));
                }
            }
            if simpler {
                return Ok((0, value.clone()));
            }
            let Some((term, header, start, step)) = recurrence else {
                return Ok((0, value.clone()));
            };
            path.push((current, term, header, step));
            current = start;
        };
        while let Some((parent, removed, header, step)) = path.pop() {
            let inner = self
                .analysis
                .expressions_mut()
                .recurrence(header, &rest, &step)?;
            let terms: Vec<_> = parent
                .terms()
                .iter()
                .filter(|(term, _)| *term != removed)
                .map(|(term, coefficient)| (*term, coefficient.to_bigint()))
                .chain(
                    inner
                        .terms()
                        .iter()
                        .map(|(term, coefficient)| (*term, coefficient.to_bigint())),
                )
                .collect();
            rest = self.analysis.expressions_mut().linear(
                parent.bits(),
                inner.constant().to_bigint(),
                terms,
            )?;
        }
        Ok((
            offset,
            Expression {
                start: rest,
                ..value.clone()
            },
        ))
    }
    pub fn extract_symbol(
        &self,
        value: &Register,
    ) -> Result<(Option<ValueId>, Register), RecurrenceError> {
        self.check(value)?;
        let Some(base) = value.base else {
            return Ok((None, value.clone()));
        };
        if !matches!(
            self.analysis.module().value(base)?.kind,
            ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_)
        ) {
            return Ok((None, value.clone()));
        }
        Ok((
            Some(base),
            Expression {
                base: None,
                ..value.clone()
            },
        ))
    }
}
