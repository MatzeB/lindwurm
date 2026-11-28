//! Zero-preserving multiplication, distinct from modular coefficient division.
use super::*;
use crate::hash::HashSet;

impl Registers<'_, '_> {
    /// Multiply while proving that equality/inequality with zero is preserved
    /// over the loop, including one extra iteration for post-increment reads.
    /// Odd factors are units modulo 2^bits and need no range assumptions.
    /// Even factors require the original expression's mathematical product to
    /// fit; checking only an already-truncated product is unsound.
    ///
    /// Callers rescaling a sum must prove the complete sum, including offsets;
    /// separate proofs for its registers do not prove the sum cannot wrap.
    pub fn scale_for_zero_compare(
        &mut self,
        value: &Register,
        factor: i64,
    ) -> Result<Option<Register>, RecurrenceError> {
        self.check(value)?;
        if factor == 0 || self.is_pointer(value)? {
            return Ok(None);
        }
        if factor & 1 == 0 {
            let Some(range) = self
                .analysis
                .expression_range(self.header, value, true, 1)?
            else {
                return Ok(None);
            };
            if !range.scale(factor).fits(value.start.bits(), true) {
                return Ok(None);
            }
        }
        self.multiply(value, factor)
    }
}

/// Python's compare-scale proofs (`_scalable_compare`, `_scaled_sum_fits`,
/// `_loop_range`, `_divisible`, `_no_signed_wrap`), which work register by
/// register and trust the `nsw` flags of address computations.
impl Registers<'_, '_> {
    fn is_addrec(register: &Register) -> bool {
        !register.has_zero_step()
    }
    fn signed_range(
        &mut self,
        linear: &Linear,
    ) -> Result<Option<(BigInt, BigInt)>, RecurrenceError> {
        Ok(self
            .analysis
            .value_range(self.header, linear, true)?
            .map(|range| (range.low, range.high)))
    }
    /// The values of `register` over the trip count, one more for
    /// post-increment reads.
    pub fn loop_range(
        &mut self,
        register: &Register,
    ) -> Result<Option<(BigInt, BigInt)>, RecurrenceError> {
        let Some(start) = self.signed_range(&register.start)? else {
            return Ok(None);
        };
        if !Self::is_addrec(register) {
            return Ok(Some(start));
        }
        if !register.step.terms().is_empty() {
            return Ok(None);
        }
        let Some(count) = self.analysis.max_backedge_count(self.header)? else {
            return Ok(None);
        };
        let step = register.step.constant().to_bigint();
        let moved = step * (count + 1);
        let ends: [BigInt; 2] = [&start.0 + &moved, &start.1 + &moved];
        let low = ends.iter().fold(start.0.clone(), |a, b| a.min(b.clone()));
        let high = ends.iter().fold(start.1.clone(), |a, b| a.max(b.clone()));
        Ok(Some((low, high)))
    }
    fn fits_signed(low: &BigInt, high: &BigInt, bits: u32) -> bool {
        let limit = BigInt::from(1) << (bits - 1);
        *low >= -&limit && *high < limit
    }
    fn fits_over_loop(
        &mut self,
        register: &Register,
        factor: i64,
    ) -> Result<bool, RecurrenceError> {
        let Some((low, high)) = self.loop_range(register)? else {
            return Ok(false);
        };
        let (a, b) = (&low * factor, &high * factor);
        Ok(Self::fits_signed(
            &a.clone().min(b.clone()),
            &a.max(b),
            register.start.bits(),
        ))
    }
    /// Whether `getExactSDiv` divides the products in `linear` back.
    fn divisible(&mut self, linear: &Linear) -> Result<bool, RecurrenceError> {
        for (term, coefficient) in linear.terms().to_vec() {
            let single;
            if let Term::Recurrence { start, step, .. } =
                self.analysis.expressions().term(term)?.clone()
            {
                if !(self.divisible(&start)? && self.divisible(&step)?) {
                    return Ok(false);
                }
                single = self.analysis.expressions_mut().linear(
                    linear.bits(),
                    BigInt::from(0),
                    [(term, BigInt::from(1))],
                )?;
                let Some((low, _)) = self.signed_range(&single)? else {
                    return Ok(false);
                };
                let _ = low;
            } else if coefficient.to_bigint() > BigInt::from(0) {
                single = self.analysis.expressions_mut().linear(
                    linear.bits(),
                    BigInt::from(0),
                    [(term, coefficient.to_bigint())],
                )?;
                match self.signed_range(&single)? {
                    Some((low, _)) if low >= BigInt::from(0) => {}
                    _ => return Ok(false),
                }
            } else {
                return Ok(false);
            }
        }
        Ok(true)
    }
    fn never_negative(&self, expression: &Register) -> Result<bool, RecurrenceError> {
        fn non_negative(
            this: &Registers<'_, '_>,
            linear: &Linear,
        ) -> Result<bool, RecurrenceError> {
            if linear.constant().to_bigint() < BigInt::from(0) {
                return Ok(false);
            }
            for (term, coefficient) in linear.terms() {
                let Term::Recurrence { start, step, .. } =
                    this.analysis.expressions().term(*term)?
                else {
                    return Ok(false);
                };
                if coefficient.to_bigint() != BigInt::from(1)
                    || !non_negative(this, start)?
                    || !non_negative(this, step)?
                {
                    return Ok(false);
                }
            }
            Ok(true)
        }
        Ok(expression.base.is_none()
            && non_negative(self, &expression.start)?
            && non_negative(self, &expression.step)?)
    }
    /// Recurrences that an `nsw` instruction of the loop computes where a
    /// wrapped value would be undefined behaviour: it runs every iteration and
    /// feeds the address of a memory access.
    pub fn no_signed_wrap(&mut self) -> Result<HashSet<Register>, RecurrenceError> {
        use crate::llvm_ir::Opcode;
        let mut result = HashSet::default();
        let module = self.analysis.module();
        let function = self.analysis.function();
        let Some(natural) = self.analysis.loop_info().loop_for_header(self.header)? else {
            return Ok(result);
        };
        let Some(latch) = natural.latch() else {
            return Ok(result);
        };
        let members: HashSet<_> = natural.blocks().iter().copied().collect();
        let dominance = module.dominance_info(function)?;
        let Some(tree) = dominance.dominator_tree() else {
            return Ok(result);
        };
        let mut candidates = Vec::new();
        for &block in module.function(function)?.blocks() {
            if !members.contains(&block) || !tree.dominates(block, latch) {
                continue;
            }
            for &id in module.block(block)?.instructions() {
                let instruction = module.instruction(id)?;
                if !matches!(
                    instruction.opcode,
                    Opcode::Add | Opcode::Sub | Opcode::Mul | Opcode::Shl
                ) || !instruction.integer_flags().is_some_and(|flags| flags.nsw)
                {
                    continue;
                }
                let Some(value) = instruction.result else {
                    continue;
                };
                // Through byte GEPs to the address of a load or store.
                let mut worklist = vec![value];
                let mut seen = HashSet::default();
                let mut feeds = false;
                while let Some(current) = worklist.pop() {
                    if !seen.insert(current) {
                        continue;
                    }
                    for &slot in module.value(current)?.uses() {
                        let crate::llvm_ir::OperandOwner::Instruction(user_id) =
                            module.operand(slot)?.owner
                        else {
                            continue;
                        };
                        let user = module.instruction(user_id)?;
                        if super::super::lsr_uses::memory_access(module, user_id, slot)?.is_some() {
                            if members.contains(&user.parent) && tree.dominates(user.parent, latch)
                            {
                                feeds = true;
                            }
                        } else if user.opcode == Opcode::GetElementPtr
                            && let Some(result) = user.result
                        {
                            worklist.push(result);
                        }
                    }
                }
                if feeds {
                    candidates.push(value);
                }
            }
        }
        for value in candidates {
            if let Some(described) = self.analysis.describe(self.header, value)?
                && !described.has_zero_step()
            {
                result.insert(described);
            }
        }
        Ok(result)
    }
    /// `register * factor` where the product is exact: -1 always; otherwise a
    /// constant that fits, or values over the trip count that fit, or a
    /// recurrence an `nsw` address computation vouches for.
    pub fn scalable_compare(
        &mut self,
        register: &Register,
        factor: i64,
        flagged: &HashSet<Register>,
    ) -> Result<Option<Register>, RecurrenceError> {
        if factor == -1 {
            return self.multiply(register, factor);
        }
        if self.is_pointer(register)? {
            return Ok(None);
        }
        let Some(product) = self.multiply(register, factor)? else {
            return Ok(None);
        };
        let bits = register.start.bits();
        if register.base.is_none() && register.step.is_zero() && register.start.terms().is_empty() {
            let value = register.start.constant().to_bigint() * factor;
            return Ok(if Self::fits_signed(&value, &value, bits) {
                Some(self.constant(bits, value)?)
            } else {
                None
            });
        }
        if self.unknown_value(register)?.is_some() {
            return Ok(None);
        }
        if !self.divisible(&product.start)? {
            return Ok(None);
        }
        if self.fits_over_loop(register, factor)? {
            return Ok(Some(product));
        }
        if Self::is_addrec(&product) {
            if flagged.contains(&product) {
                return Ok(Some(product));
            }
            if let Some(negated) = self.multiply(&product, -1)?
                && flagged.contains(&negated)
                && self.never_negative(&negated)?
            {
                return Ok(Some(product));
            }
        }
        Ok(None)
    }
}

impl Registers<'_, '_> {
    /// Whether `factor` times `formula` plus `offset` cannot wrap over the
    /// loop, so that the scaled sum is zero just where the sum is. Where the
    /// range of a part is not known, the flags that made its product exact are
    /// trusted for the sum as well.
    pub fn scaled_sum_fits(
        &mut self,
        formula: &crate::llvm_analysis::lsr_formula::Formula,
        offset: i64,
        factor: i64,
    ) -> Result<bool, RecurrenceError> {
        let mut parts: Vec<(Register, i64)> = formula
            .base_regs
            .iter()
            .map(|register| (register.clone(), 1))
            .collect();
        if let Some(scaled) = &formula.scaled {
            parts.push((scaled.register.clone(), scaled.scale.get()));
        }
        let constant = BigInt::from(formula.base_offset)
            + BigInt::from(offset)
            + BigInt::from(formula.unfolded_offset);
        if parts.len() + usize::from(constant != BigInt::from(0)) < 2 {
            return Ok(true);
        }
        let (mut low, mut high) = (constant.clone(), constant);
        let mut bits = 0;
        for (register, scale) in parts {
            let Some((a, b)) = self.loop_range(&register)? else {
                return Ok(true);
            };
            bits = register.start.bits();
            let (a, b) = (a * scale, b * scale);
            low += a.clone().min(b.clone());
            high += a.max(b);
        }
        let (a, b) = (&low * factor, &high * factor);
        Ok(Self::fits_signed(
            &a.clone().min(b.clone()),
            &a.max(b),
            bits,
        ))
    }
}
