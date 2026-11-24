//! Width-aware reads: flag proofs, bounded recurrences and exact fallback terms.
use super::*;

impl LoopRecurrences<'_> {
    /// Describe a scalar integer read at a wider width, filtering unmodeled
    /// local values just as describe does. Sign/zero extension is explicit.
    pub fn describe_extended(
        &mut self,
        header: BlockId,
        value: ValueId,
        signed: bool,
        bits: u32,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let result = self.describe_extended_any(header, value, signed, bits)?;
        match result {
            Some(result) if !self.has_variant_terms(header, &result)? => Ok(Some(result)),
            _ => Ok(None),
        }
    }
    /// Keep opaque extended terms when no recurrence/no-wrap proof applies.
    pub fn describe_extended_any(
        &mut self,
        header: BlockId,
        value: ValueId,
        signed: bool,
        bits: u32,
    ) -> Result<Option<Expression>, RecurrenceError> {
        RecurrenceExpressions::width(bits)?;
        self.describe_read(Read {
            header,
            value,
            extension: Some(Extension { signed, bits }),
        })
    }
    /// The value of `read` as a term of its own (Python's `_term_expression`).
    pub(super) fn opaque_read(
        &mut self,
        read: Read,
    ) -> Result<Option<Expression>, RecurrenceError> {
        self.opaque_read_as(read, false)
    }
    /// `opaque_read` where Python has made no form of the value before: the own term of a
    /// phi under description, or of a value met again while it is described. With `fresh`
    /// an extended value gets no rank of its own, only its extension does.
    pub(super) fn opaque_read_as(
        &mut self,
        read: Read,
        fresh: bool,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let Some(extension) = read.extension else {
            return self.opaque(read.value);
        };
        let ty = self
            .expressions
            .module
            .resolve_type(&self.expressions.module.value(read.value)?.ty)?;
        if !matches!(ty, Type::Integer(_) | Type::Byte(_)) {
            return Ok(None);
        }
        let source = if fresh {
            self.expressions.unknown_inside(read.value)?
        } else {
            self.expressions.unknown(read.value)?
        }
        .unwrap();
        Ok(Some(Expression {
            ty: Type::Integer(extension.bits),
            start: self
                .expressions
                .extend_plain(&source, extension.signed, extension.bits)?,
            step: self.expressions.constant(extension.bits, 0)?,
            base: None,
        }))
    }
    pub(super) fn extended_dependencies(
        &self,
        id: InstructionId,
        extension: Extension,
    ) -> Result<Option<Vec<ValueId>>, RecurrenceError> {
        let instruction = self.expressions.module.instruction(id)?;
        if !matches!(
            instruction.opcode,
            Opcode::Add | Opcode::Sub | Opcode::Mul | Opcode::Shl
        ) || !instruction.integer_flags().is_some_and(|flags| {
            if extension.signed {
                flags.nsw
            } else {
                flags.nuw
            }
        }) {
            return Ok(None);
        }
        instruction
            .operands()
            .iter()
            .map(|&slot| self.input(slot))
            .collect::<Result<Vec<_>, _>>()
            .map(Some)
    }
    pub(super) fn extended_structural(
        &mut self,
        header: BlockId,
        id: InstructionId,
        extension: Extension,
        inputs: &[Option<Expression>],
    ) -> Result<Option<Expression>, RecurrenceError> {
        let instruction = self.expressions.module.instruction(id)?;
        let (Some(a), Some(b)) = (
            inputs.first().and_then(Option::as_ref),
            inputs.get(1).and_then(Option::as_ref),
        ) else {
            return Ok(None);
        };
        let ty = Type::Integer(extension.bits);
        match instruction.opcode {
            Opcode::Add | Opcode::Sub => self.combine(
                ty,
                a,
                b,
                if instruction.opcode == Opcode::Sub {
                    -1
                } else {
                    1
                },
            ),
            Opcode::Mul if a.is_constant() => self.scaled(ty, b, a.start.constant.to_bigint()),
            Opcode::Mul if b.is_constant() => self.scaled(ty, a, b.start.constant.to_bigint()),
            Opcode::Mul => {
                if a.base.is_some() || b.base.is_some() {
                    return Ok(None);
                }
                let (invariant, recurrence) = if a.has_zero_step() { (a, b) } else { (b, a) };
                if !invariant.has_zero_step()
                    || !recurrence.has_zero_step()
                        && self.linear_varies(header, &invariant.start)?
                {
                    return Ok(None);
                }
                Ok(Some(Expression {
                    ty,
                    start: self
                        .expressions
                        .multiply(&recurrence.start, &invariant.start)?,
                    step: self
                        .expressions
                        .multiply(&recurrence.step, &invariant.start)?,
                    base: None,
                }))
            }
            Opcode::Shl => {
                let rhs = self.input(
                    *instruction
                        .operands()
                        .get(1)
                        .ok_or(IrError::InvalidOperandCount)?,
                )?;
                let Some(shift) = self.constant_integer(rhs)?.and_then(|value| value.to_u32())
                else {
                    return Ok(None);
                };
                let bits = self
                    .expressions
                    .value_bits(instruction.result.ok_or(IrError::BrokenLink)?)?
                    .unwrap();
                if shift >= bits {
                    return Ok(None);
                }
                self.scaled(ty, a, BigInt::from(1) << shift)
            }
            _ => Ok(None),
        }
    }
    pub(super) fn extend_by_range(
        &mut self,
        read: Read,
        narrow: Option<&Expression>,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let extension = read.extension.expect("extended query");
        let Some(narrow) = narrow else {
            return Ok(None);
        };
        if narrow.base.is_some() || self.has_variant_terms(read.header, narrow)? {
            return Ok(None);
        }
        self.entry_guards(read.header)?;
        let counts = self.counts_for(&narrow.start, extension.signed)?;
        let guards = &self.range_guards[&read.header];
        if narrow.has_zero_step() {
            let proven = self
                .expressions
                .range_with(
                    &narrow.start,
                    extension.signed,
                    guards,
                    &counts,
                    Some(Some(read.header)),
                )?
                .is_some();
            // A whole-form extension is exact even if invariant arithmetic
            // wraps. Opening a recurrence requires the separate range proof.
            if !proven
                && (self.local(read.header, read.value)?
                    || self.expressions.contains_recurrence(&narrow.start))
            {
                return Ok(None);
            }
            let start = if proven {
                self.extend_proven(&narrow.start, extension, read.header)?
            } else {
                // As SCEV, the extension of what the value computes; of the value itself
                // where it computes nothing else (Python's `_term_expression`).
                let own = self.expressions.unknown(read.value)?;
                let plain = own.as_ref() == Some(&narrow.start);
                self.expressions.extend_as(
                    &narrow.start,
                    extension.signed,
                    extension.bits,
                    plain,
                )?
            };
            return Ok(Some(Expression {
                ty: Type::Integer(extension.bits),
                start,
                step: self.expressions.constant(extension.bits, 0)?,
                base: None,
            }));
        }
        // An exit PHI is its value at the exit. Do not reinterpret that
        // already-escaping SSA value as a progressing in-loop widened read.
        if !self.local(read.header, read.value)? || !narrow.step.is_constant() {
            return Ok(None);
        }
        let Some(count) = self.count_of(read.header)? else {
            return Ok(None);
        };
        let guards = &self.range_guards[&read.header];
        let Some(start) = self.expressions.range_with(
            &narrow.start,
            extension.signed,
            guards,
            &counts,
            Some(Some(read.header)),
        )?
        else {
            return Ok(None);
        };
        let step = narrow.step.constant.to_bigint();
        if !extension.signed && step < BigInt::zero() {
            return Ok(None);
        }
        let span = ValueRange {
            low: start.low.clone().min(&start.low + &step * &count),
            high: start.high.clone().max(&start.high + &step * &count),
        };
        if !span.fits(narrow.start.bits, extension.signed) {
            return Ok(None);
        }
        let start = self.extend_proven(&narrow.start, extension, read.header)?;
        Ok(Some(Expression {
            ty: Type::Integer(extension.bits),
            start,
            step: self.expressions.constant(extension.bits, step)?,
            base: None,
        }))
    }
    /// The caller proved the whole form fits its source interpretation. Only
    /// a canonical enclosing recurrence can distribute that proof further.
    fn extend_proven(
        &mut self,
        value: &Linear,
        extension: Extension,
        header: BlockId,
    ) -> Result<Linear, RecurrenceError> {
        if value.constant.is_zero()
            && let [(term, coefficient)] = value.terms.as_slice()
            && coefficient.to_bigint() == BigInt::from(1)
            && let Term::Recurrence {
                header: outer,
                start,
                step,
            } = self.expressions.term(*term)?.clone()
        {
            self.entry_guards(header)?;
            let counts = self.counts_for(&step, true)?;
            let known_step = self.expressions.range_with(
                &step,
                true,
                &self.range_guards[&header],
                &counts,
                Some(Some(header)),
            )?;
            if known_step.is_some_and(|range| extension.signed || range.low >= BigInt::zero()) {
                let start = self.extend_proven(&start, extension, header)?;
                let step = self.extend_proven(
                    &step,
                    Extension {
                        signed: true,
                        ..extension
                    },
                    header,
                )?;
                return self.expressions.recurrence(outer, &start, &step);
            }
        }
        self.expressions
            .extend_linear(value, extension.signed, extension.bits)
    }
}
