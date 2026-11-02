//! Add operands in the reference SCEV complexity order. Splitting enclosing
//! recurrence starts is deliberately bounded to three levels, like llparse.
use super::*;

impl Registers<'_, '_> {
    pub fn is_zero(&self, value: &Register) -> Result<bool, RecurrenceError> {
        self.check(value)?;
        Ok(value.base.is_none() && value.start.is_zero() && value.step.is_zero())
    }
    pub fn constant_value(&self, value: &Register) -> Result<Option<BigInt>, RecurrenceError> {
        self.check(value)?;
        Ok(
            (value.base.is_none() && value.has_zero_step() && value.start.is_constant())
                .then(|| value.start.constant().to_bigint()),
        )
    }
    /// The single enclosing recurrence, with any pointer base still carried
    /// separately by the register. The returned ID belongs to this arena.
    pub fn outer_recurrence(&self, value: &Register) -> Result<Option<TermId>, RecurrenceError> {
        self.check(value)?;
        if value.has_zero_step()
            && value.start.constant().to_bigint() == BigInt::from(0)
            && let [(term, coefficient)] = value.start.terms()
            && coefficient.to_bigint() == BigInt::from(1)
            && matches!(
                self.analysis.expressions().term(*term)?,
                Term::Recurrence { .. }
            )
        {
            return Ok(Some(*term));
        }
        Ok(None)
    }
    pub fn from_base(&mut self, base: ValueId, bits: u32) -> Result<Register, RecurrenceError> {
        let zero = self.analysis.expressions_mut().constant(bits, 0)?;
        let result = Expression {
            ty: self.analysis.module().value(base)?.ty.clone(),
            start: zero.clone(),
            step: zero,
            base: Some(base),
        };
        self.check(&result)?;
        Ok(result)
    }
    pub fn sum<'r>(
        &mut self,
        values: impl IntoIterator<Item = &'r Register>,
    ) -> Result<Option<Register>, RecurrenceError> {
        let mut result = None;
        for value in values {
            self.check(value)?;
            result = match result {
                None => Some(value.clone()),
                Some(previous) => self.add(&previous, value, 1)?,
            };
            if result.is_none() {
                return Ok(None);
            }
        }
        Ok(result)
    }
    /// Add operands of a register. A progressing register splits into its
    /// start operands followed by its zero-start recurrence. Enclosing starts
    /// are split up to the reference's depth limit; their pointer base survives.
    pub fn subexpressions(&mut self, value: &Register) -> Result<Vec<Register>, RecurrenceError> {
        self.check(value)?;
        if value.has_zero_step() {
            return self.collect(&value.start, value.base, 0);
        }
        if value.base.is_none() && value.start.is_zero() {
            return Ok(vec![value.clone()]);
        }
        let mut parts = self.collect(&value.start, value.base, 1)?;
        let zero = self
            .analysis
            .expressions_mut()
            .constant(value.start.bits(), 0)?;
        parts.push(Expression {
            ty: Type::Integer(value.start.bits()),
            start: zero,
            step: value.step.clone(),
            base: None,
        });
        Ok(parts)
    }
    fn single(
        &mut self,
        bits: u32,
        term: TermId,
        factor: BigInt,
    ) -> Result<Register, RecurrenceError> {
        let start =
            self.analysis
                .expressions_mut()
                .linear(bits, BigInt::from(0), [(term, factor)])?;
        let step = self.analysis.expressions_mut().constant(bits, 0)?;
        Ok(Expression {
            ty: Type::Integer(bits),
            start,
            step,
            base: None,
        })
    }
    fn collect(
        &mut self,
        value: &Linear,
        mut base: Option<ValueId>,
        depth: u8,
    ) -> Result<Vec<Register>, RecurrenceError> {
        let bits = value.bits();
        let mut parts = Vec::new();
        // A sum of several operands is an add, whose operands are one level
        // deeper; the pointer base belongs to a recurrence's start.
        let absorbed = value.terms().iter().any(|(term, coefficient)| {
            coefficient.to_bigint() == BigInt::from(1)
                && matches!(
                    self.analysis.expressions().term(*term),
                    Ok(Term::Recurrence { .. })
                )
        });
        let operands = usize::from(value.constant().to_bigint() != BigInt::from(0))
            + value.terms().len()
            + usize::from(base.is_some() && !absorbed);
        let inner_depth = if operands > 1 { depth + 1 } else { depth };
        if value.constant().to_bigint() != BigInt::from(0) {
            parts.push((0, self.constant(bits, value.constant().to_bigint())?));
        }
        for (term, coefficient) in value.terms() {
            let factor = coefficient.to_bigint();
            let description = self.analysis.expressions().term(*term)?.clone();
            if let Term::Recurrence { .. } = description
                && factor == BigInt::from(1)
            {
                let (inner, rest) = self.split_recurrence(*term, base, inner_depth)?;
                base = None;
                parts.extend(inner.into_iter().map(|part| (3, part)));
                let step = self.analysis.expressions_mut().constant(bits, 0)?;
                parts.push((
                    3,
                    Expression {
                        ty: Type::Integer(bits),
                        start: rest,
                        step,
                        base: None,
                    },
                ));
                continue;
            }
            let rank = if factor != BigInt::from(1) {
                2
            } else {
                match description {
                    Term::Extended { .. } => 1,
                    Term::Quotient { .. } | Term::Product { .. } => 2,
                    Term::MinMax { .. } => 3,
                    _ => 4,
                }
            };
            parts.push((rank, self.single(bits, *term, factor)?));
        }
        if let Some(base) = base {
            parts.push((5, self.from_base(base, bits)?));
        }
        parts.sort_by_key(|(rank, _)| *rank);
        Ok(parts.into_iter().map(|(_, part)| part).collect())
    }
    fn split_recurrence(
        &mut self,
        term: TermId,
        base: Option<ValueId>,
        depth: u8,
    ) -> Result<(Vec<Register>, Linear), RecurrenceError> {
        let Term::Recurrence {
            header,
            start,
            step,
        } = self.analysis.expressions().term(term)?.clone()
        else {
            unreachable!()
        };
        let bits = start.bits();
        if depth >= 3 || start.is_zero() && base.is_none() {
            let parts = if let Some(base) = base {
                vec![self.from_base(base, bits)?]
            } else {
                Vec::new()
            };
            return Ok((
                parts,
                self.analysis.expressions_mut().linear(
                    bits,
                    BigInt::from(0),
                    [(term, BigInt::from(1))],
                )?,
            ));
        }
        let nested_recurrence = base.is_none()
            && start.constant().to_bigint() == BigInt::from(0)
            && matches!(start.terms(), [(nested, coefficient)]
            if coefficient.to_bigint() == BigInt::from(1)
                && matches!(
                    self.analysis.expressions().term(*nested),
                    Ok(Term::Recurrence { .. })
                ));
        if depth >= 2 && !nested_recurrence {
            // The start, one level deeper, stays whole with the base:
            // `{(4 + @a),+,804}` splits into `4 + @a` and `{0,+,804}`.
            let zero = self.analysis.expressions_mut().constant(bits, 0)?;
            let whole = Expression {
                ty: match base {
                    Some(base) => self.analysis.module().value(base)?.ty.clone(),
                    None => Type::Integer(bits),
                },
                start: start.clone(),
                step: zero.clone(),
                base,
            };
            let rest = self
                .analysis
                .expressions_mut()
                .recurrence(header, &zero, &step)?;
            return Ok((vec![whole], rest));
        }
        if nested_recurrence {
            let [(nested, _)] = start.terms() else {
                unreachable!()
            };
            let (parts, rest) = self.split_recurrence(*nested, None, depth + 1)?;
            let rebuilt = self
                .analysis
                .expressions_mut()
                .recurrence(header, &rest, &step)?;
            return Ok((parts, rebuilt));
        }
        let parts = self.collect(&start, base, depth + 1)?;
        let zero = self.analysis.expressions_mut().constant(bits, 0)?;
        let rest = self
            .analysis
            .expressions_mut()
            .recurrence(header, &zero, &step)?;
        Ok((parts, rest))
    }
}
