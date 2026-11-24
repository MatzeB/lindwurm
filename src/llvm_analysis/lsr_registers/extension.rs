//! Any-extension preserves low bits, without promising particular high bits.
//! Enclosing recurrence starts/steps use an explicit expression-DAG work stack.
use super::*;
use std::collections::HashMap;

impl Registers<'_, '_> {
    /// Choose a wider integer register that truncates back to this register.
    /// This is not a request for an exact sign or zero extension of the counter.
    pub fn any_extend(
        &mut self,
        value: &Register,
        bits: u32,
    ) -> Result<Option<Register>, RecurrenceError> {
        self.check(value)?;
        self.analysis.expressions_mut().constant(bits, 0)?;
        if bits < value.start.bits() {
            return Err(RecurrenceError::InvalidExtension {
                from: value.start.bits(),
                to: bits,
            });
        }
        if self.is_pointer(value)? {
            return Ok(None);
        }
        if bits == value.start.bits() {
            return Ok(Some(value.clone()));
        }
        let mut known: HashMap<Linear, Linear> = HashMap::new();
        let mut pending = vec![(value.step.clone(), false), (value.start.clone(), false)];
        while let Some((form, finish)) = pending.pop() {
            if known.contains_key(&form) {
                continue;
            }
            let result = if form.is_constant() {
                self.analysis
                    .expressions_mut()
                    .constant(bits, form.constant().to_bigint())?
            } else if form.constant().to_bigint() != BigInt::from(0)
                || form.terms().len() != 1
                || form.terms()[0].1.to_bigint() != BigInt::from(1)
            {
                match self.distribute_extension(&form, bits)? {
                    Some(result) => result,
                    None => self.analysis.expressions_mut().extend(&form, false, bits)?,
                }
            } else {
                let term = form.terms()[0].0;
                match self.analysis.expressions().term(term)?.clone() {
                    Term::Recurrence {
                        header,
                        start,
                        step,
                    } => {
                        if !finish {
                            pending.push((form, true));
                            pending.push((start, false));
                            pending.push((step, false));
                            continue;
                        }
                        self.analysis.expressions_mut().recurrence(
                            header,
                            &known[&start],
                            &known[&step],
                        )?
                    }
                    description if self.analysis.expressions().term_bits(term)? < bits => {
                        match description {
                            Term::Extended {
                                value,
                                signed,
                                plain,
                                ..
                            } => self
                                .analysis
                                .expressions_mut()
                                .extend_as(&value, signed, bits, plain)?,
                            Term::Value(_) => {
                                let own = self.analysis.expressions().term_bits(term)?;
                                let original = self.analysis.expressions_mut().linear(
                                    own,
                                    BigInt::from(0),
                                    [(term, BigInt::from(1))],
                                )?;
                                self.analysis
                                    .expressions_mut()
                                    .extend_plain(&original, false, bits)?
                            }
                            _ => self.analysis.expressions_mut().extend(&form, false, bits)?,
                        }
                    }
                    _ => self.analysis.expressions_mut().linear(
                        bits,
                        BigInt::from(0),
                        [(term, BigInt::from(1))],
                    )?,
                }
            };
            known.insert(form, result);
        }
        Ok(Some(Expression {
            ty: Type::Integer(bits),
            start: known[&value.start].clone(),
            step: known[&value.step].clone(),
            base: None,
        }))
    }
    fn distribute_extension(
        &mut self,
        form: &Linear,
        bits: u32,
    ) -> Result<Option<Linear>, RecurrenceError> {
        let [(term, coefficient)] = form.terms() else {
            return Ok(None);
        };
        let term = *term;
        let coefficient = coefficient.to_bigint();
        let narrow = form.bits();
        for signed in [false, true] {
            if self
                .analysis
                .value_range_without_guards(self.header, form, signed)?
                .is_none()
            {
                continue;
            }
            let extended = match self.analysis.expressions().term(term)?.clone() {
                Term::Extended {
                    value,
                    signed: original_signed,
                    plain,
                    ..
                } => {
                    if value.bits() > narrow || original_signed && !signed {
                        continue;
                    }
                    self.analysis.expressions_mut().extend_as(
                        &value,
                        original_signed,
                        bits,
                        plain,
                    )?
                }
                Term::Value(value)
                    if matches!(
                        self.analysis
                            .module()
                            .resolve_type(&self.analysis.module().value(value)?.ty)?,
                        Type::Integer(_) | Type::Byte(_)
                    ) =>
                {
                    let own = self.analysis.expressions().term_bits(term)?;
                    let original = self.analysis.expressions_mut().linear(
                        own,
                        BigInt::from(0),
                        [(term, BigInt::from(1))],
                    )?;
                    if own <= narrow {
                        self.analysis
                            .expressions_mut()
                            .extend_plain(&original, signed, bits)?
                    } else {
                        if own != bits {
                            continue;
                        }
                        let Some(known) = self.analysis.value_range_without_guards(
                            self.header,
                            &original,
                            signed,
                        )?
                        else {
                            continue;
                        };
                        let (low, high) = if signed {
                            let sign = BigInt::from(1) << (narrow - 1);
                            (-&sign, sign - 1)
                        } else {
                            (BigInt::from(0), (BigInt::from(1) << narrow) - 1)
                        };
                        if known.low < low || known.high > high {
                            continue;
                        }
                        original
                    }
                }
                _ => continue,
            };
            let mask = (BigInt::from(1) << narrow) - 1;
            let constant = form.constant().to_bigint();
            let constant = if signed { constant } else { constant & &mask };
            let factor = if signed {
                coefficient.clone()
            } else {
                &coefficient & &mask
            };
            let scaled = self.analysis.expressions_mut().scale(&extended, factor)?;
            let constant = self.analysis.expressions_mut().constant(bits, constant)?;
            return Ok(Some(
                self.analysis.expressions_mut().add(&scaled, &constant, 1)?,
            ));
        }
        Ok(None)
    }
    /// Truncate integer register components; pointer widths are target facts,
    /// so pointers decline even when a target considers integer truncation free.
    pub fn truncate(
        &mut self,
        value: &Register,
        bits: u32,
    ) -> Result<Option<Register>, RecurrenceError> {
        self.check(value)?;
        self.analysis.expressions_mut().constant(bits, 0)?;
        if bits > value.start.bits() {
            return Err(RecurrenceError::InvalidExtension {
                from: value.start.bits(),
                to: bits,
            });
        }
        if self.is_pointer(value)? {
            return Ok(None);
        }
        Ok(Some(Expression {
            ty: Type::Integer(bits),
            start: self
                .analysis
                .expressions_mut()
                .truncate(&value.start, bits)?,
            step: self
                .analysis
                .expressions_mut()
                .truncate(&value.step, bits)?,
            base: None,
        }))
    }
}
