//! Python's `describe_extended` and `_compute_extended` with its helpers: values read
//! sign- or zero-extended.
use super::*;
use crate::llvm_ir::BranchOperands;

impl LoopRecurrences<'_> {
    /// `value` sign- or zero-extended to `bits`, or None; None as well where it adds values
    /// that vary in the loop (Python's `describe_extended`).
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
    /// [`Self::describe_extended`] with the values that vary in the loop kept as terms.
    pub fn describe_extended_any(
        &mut self,
        header: BlockId,
        value: ValueId,
        signed: bool,
        bits: u32,
    ) -> Result<Option<Expression>, RecurrenceError> {
        RecurrenceExpressions::width(bits)?;
        self.check_header(header)?;
        self.local(header, value)?; // Validate function ownership.
        let Some(own_bits) = self.expressions.value_bits(value)? else {
            return Ok(None);
        };
        if !self.is_integer(value)? {
            return Ok(None);
        }
        if bits < own_bits {
            return Err(RecurrenceError::InvalidExtension {
                from: own_bits,
                to: bits,
            });
        }
        crate::deep_stack::run(|| {
            self.describe_key(header, value, Some(Extension { signed, bits }))
        })
    }
    /// Python's `_compute_extended`.
    pub(super) fn compute_extended(
        &mut self,
        header: BlockId,
        value: ValueId,
        extension: Extension,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let bits = extension.bits;
        let ty = Type::Integer(bits);
        let Some(own_bits) = self.expressions.value_bits(value)? else {
            return Ok(None);
        };
        if !self.is_integer(value)? {
            return Ok(None);
        }
        if own_bits == bits {
            return self.describe_key(header, value, None);
        }
        if let Some(mut number) = self.constant_int(value)? {
            // The signed value of the width: `i1 true` is 1 in a ConstantInt, -1 sign-extended.
            if extension.signed {
                number = self.constant_integer(value)?.expect("a constant");
            } else {
                number = RecurrenceExpressions::unsigned(number, own_bits);
            }
            return self.constant_expression(ty, bits, number).map(Some);
        }
        if !self.local(header, value)? {
            if let Some(id) = self.instruction_of(value)? {
                let opcode = self.opcode(id)?;
                if opcode == Opcode::Phi {
                    if let Some(outer) =
                        self.enclosing_recurrence(header, value, id, Some(extension))?
                    {
                        return Ok(Some(outer));
                    }
                } else {
                    if matches!(opcode, Opcode::SExt | Opcode::ZExt)
                        && (opcode == Opcode::ZExt || extension.signed)
                    {
                        let inner = Extension {
                            signed: opcode == Opcode::SExt,
                            bits,
                        };
                        return self.describe_key(header, self.operand(id, 0)?, Some(inner));
                    }
                    if let Some(extended) = self.arithmetic(header, value, id, Some(extension))? {
                        return Ok(Some(extended));
                    }
                }
            }
            if let Some(ranged) = self.invariant_extended_by_range(header, value, extension)? {
                return Ok(Some(ranged));
            }
            if let Some(described) = self.describe(header, value)?
                && described.base.is_none()
                && described.has_zero_step()
                && Some(&described.start) != self.expressions.unknown(value)?.as_ref()
                && !self.expressions.contains_recurrence(&described.start)
            {
                // As SCEV, the extension of what the value computes.
                if described.start.is_constant() {
                    let mut number = described.start.constant.to_bigint();
                    if !extension.signed {
                        number = RecurrenceExpressions::unsigned(number, own_bits);
                    }
                    return self.constant_expression(ty, bits, number).map(Some);
                }
                let start =
                    self.expressions
                        .extend_as(&described.start, extension.signed, bits, false)?;
                return Ok(Some(Expression {
                    ty,
                    start,
                    step: self.expressions.constant(bits, 0)?,
                    base: None,
                }));
            }
            return self.term_expression(value, Some(extension)).map(Some);
        }
        let id = self
            .instruction_of(value)?
            .expect("an instruction of the loop");
        let mut result = self.extended_in_loop(header, value, id, extension)?;
        if result.is_none() {
            result = self.extended_by_range(header, value, extension)?;
        }
        if result.is_none() && extension.signed && self.known_non_negative(header, value)? {
            // As SCEV: the sign extension of a value known not to be negative is its zero
            // extension.
            let zero = Extension {
                signed: false,
                bits,
            };
            return self.describe_key(header, value, Some(zero));
        }
        match result {
            Some(result) => Ok(Some(result)),
            None => self.term_expression(value, Some(extension)).map(Some),
        }
    }
    /// Python's `_invariant_extended_by_range`: an invariant whose range fits its type extends
    /// into its form.
    fn invariant_extended_by_range(
        &mut self,
        header: BlockId,
        value: ValueId,
        extension: Extension,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let Some(described) = self.describe(header, value)? else {
            return Ok(None);
        };
        if described.base.is_some() || !described.has_zero_step() || described.start.is_constant() {
            return Ok(None);
        }
        if self
            .value_range(header, &described.start, extension.signed)?
            .is_none()
        {
            return Ok(None);
        }
        let start = self.extend_linear(&described.start, extension.signed, extension.bits)?;
        Ok(Some(Expression {
            ty: Type::Integer(extension.bits),
            start,
            step: self.expressions.constant(extension.bits, 0)?,
            base: None,
        }))
    }
    /// Python's `_extended_by_range`: a counter extended where its range over the loop's trip
    /// count fits the narrow type.
    fn extended_by_range(
        &mut self,
        header: BlockId,
        value: ValueId,
        extension: Extension,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let Some(described) = self.describe(header, value)? else {
            return Ok(None);
        };
        if described.base.is_some() || described.has_zero_step() || !described.step.is_constant() {
            return Ok(None);
        }
        let Some(count) = self.backedge_count(header)? else {
            return Ok(None);
        };
        let signed = extension.signed;
        let Some(start_range) = self.value_range(header, &described.start, signed)? else {
            return Ok(None);
        };
        let bits = described.start.bits;
        // A step is held signed; read unsigned, a positive one is the same.
        let step = described.step.constant.to_bigint();
        let last_low = &start_range.low + &step * &count;
        let last_high = &start_range.high + &step * &count;
        let span = ValueRange {
            low: start_range.low.clone().min(last_low),
            high: start_range.high.clone().max(last_high),
        };
        if !span.fits(bits, signed) {
            return Ok(None);
        }
        let wide = extension.bits;
        let start = self.extend_linear(&described.start, signed, wide)?;
        let mut step_value = described.step.constant.to_bigint();
        if !signed {
            step_value = RecurrenceExpressions::unsigned(step_value, bits);
            if described.step.constant.to_bigint() < BigInt::zero() {
                return Ok(None);
            }
        }
        Ok(Some(Expression {
            ty: Type::Integer(wide),
            start,
            step: self.expressions.constant(wide, step_value)?,
            base: None,
        }))
    }
    /// Python's `_extended_in_loop`.
    fn extended_in_loop(
        &mut self,
        header: BlockId,
        value: ValueId,
        id: InstructionId,
        extension: Extension,
    ) -> Result<Option<Expression>, RecurrenceError> {
        match self.opcode(id)? {
            Opcode::Phi => self.phi(header, value, id, Some(extension)),
            opcode @ (Opcode::SExt | Opcode::ZExt) => {
                if opcode == Opcode::ZExt || extension.signed {
                    // sext(sext x) and zext(zext x) extend once; sext(zext x) is zext x.
                    let inner = Extension {
                        signed: opcode == Opcode::SExt,
                        bits: extension.bits,
                    };
                    return self.describe_key(header, self.operand(id, 0)?, Some(inner));
                }
                Ok(None)
            }
            _ => self.arithmetic(header, value, id, Some(extension)),
        }
    }
    /// Python's `_known_non_negative`: whether a counter of the loop is never negative: it
    /// starts at a non-negative constant, rises without unsigned wrap, and the loop's latch
    /// leaves where the counter meets a bound that stays below the sign bit.
    fn known_non_negative(
        &mut self,
        header: BlockId,
        value: ValueId,
    ) -> Result<bool, RecurrenceError> {
        let described = self.describe(header, value)?;
        let bits = self.expressions.value_bits(value)?;
        let (Some(described), Some(bits)) = (described, bits) else {
            return Ok(false);
        };
        if described.base.is_some() {
            return Ok(false);
        }
        let (start, step) = (&described.start, &described.step);
        if !start.is_constant()
            || !step.is_constant()
            || start.constant.to_bigint() < BigInt::zero()
            || step.constant.to_bigint() <= BigInt::zero()
        {
            return Ok(false);
        }
        let wide = Extension {
            signed: false,
            bits: 2 * bits,
        };
        if self.describe_key(header, value, Some(wide))?.is_none() {
            return Ok(false);
        }
        let module = self.expressions.module;
        let natural = self.loops.loop_for_header(header)?.unwrap();
        let latches: Vec<BlockId> = self
            .loops
            .control_flow_graph()
            .predecessors(header)?
            .iter()
            .copied()
            .filter(|&block| natural.contains(block))
            .collect();
        for latch in latches {
            let Some(&terminator) = module.block(latch)?.instructions().last() else {
                continue;
            };
            let Some(BranchOperands::Conditional { condition, .. }) =
                module.instruction(terminator)?.branch_operands()
            else {
                continue;
            };
            let Some(compare) = self.instruction_of(self.input(condition)?)? else {
                continue;
            };
            if !matches!(
                module.instruction(compare)?.icmp_predicate(),
                Some(IcmpPredicate::Eq | IcmpPredicate::Ne)
            ) {
                continue;
            }
            let (lhs, rhs) = (self.operand(compare, 0)?, self.operand(compare, 1)?);
            for (counter, bound) in [(lhs, rhs), (rhs, lhs)] {
                let Some(counted) = self.describe(header, counter)? else {
                    continue;
                };
                if counted.step != *step || counted.base.is_some() {
                    continue;
                }
                if !counted.start.is_constant()
                    || self.describe_key(header, counter, Some(wide))?.is_none()
                {
                    continue;
                }
                self.entry_guards(header)?;
                let Some(maximum) =
                    self.expressions
                        .unsigned_maximum(bound, &self.range_guards[&header], 0)?
                else {
                    continue;
                };
                // The counter reaches at most the bound; this value differs from it by the
                // difference of the starts.
                let highest =
                    maximum - counted.start.constant.to_bigint() + start.constant.to_bigint();
                if highest >= BigInt::zero() && highest < BigInt::from(1) << (bits - 1) {
                    return Ok(true);
                }
            }
        }
        Ok(false)
    }
}
