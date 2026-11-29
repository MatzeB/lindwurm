//! Cross-use offset choices, ordered by first-seen registers and signed offset.
use super::*;
use num_traits::Signed;
use std::collections::BTreeMap;

fn midpoint(first: i64, last: i64) -> i64 {
    ((i128::from(first) + i128::from(last)) / 2) as i64
}
fn trailing_zeros(value: &BigInt, bits: u32) -> u64 {
    let unsigned: BigInt = value & ((BigInt::from(1) << bits) - 1);
    unsigned.trailing_zeros().unwrap_or(u64::from(bits))
}
fn wrap(value: BigInt, bits: u32) -> BigInt {
    let modulus = BigInt::from(1) << bits;
    let value = value & (&modulus - 1);
    if value >= (&modulus >> 1) {
        value - modulus
    } else {
        value
    }
}
struct OffsetFamily {
    offsets: BTreeMap<i64, Register>,
    users: BTreeSet<usize>,
}
impl CandidatePlan {
    pub(super) fn cross_use_offsets(
        &mut self,
        analysis: &mut LoopRecurrences<'_>,
        policy: &impl StrengthReductionPolicy,
    ) -> Result<(), GenerationError> {
        let mut families: Vec<OffsetFamily> = Vec::new();
        let mut by_base: HashMap<Register, usize> = HashMap::default();
        for register in self.register_uses.registers() {
            let (immediate, rest) =
                Registers::new(analysis, self.header)?.extract_immediate(register)?;
            let family = *by_base.entry(rest).or_insert_with(|| {
                let index = families.len();
                families.push(OffsetFamily {
                    offsets: BTreeMap::new(),
                    users: BTreeSet::new(),
                });
                index
            });
            families[family].offsets.insert(immediate, register.clone());
            families[family]
                .users
                .extend(self.register_uses.indices(register).unwrap());
        }
        let mut work = Vec::new();
        let mut unique = HashSet::default();
        for family in families {
            if family.offsets.len() == 1 {
                continue;
            }
            let first = *family.offsets.first_key_value().unwrap().0;
            let last = *family.offsets.last_key_value().unwrap().0;
            let lower = family
                .offsets
                .range(midpoint(first, last)..)
                .next()
                .map(|(&offset, _)| offset);
            for (&immediate, original) in &family.offsets {
                if Registers::new(analysis, self.header)?
                    .constant_value(original)?
                    .is_none()
                    && family.users.len() == 1
                {
                    continue;
                }
                for other in [Some(first), Some(last), lower].into_iter().flatten() {
                    if other == immediate {
                        continue;
                    }
                    let difference = immediate.wrapping_sub(other);
                    for &index in self.register_uses.indices(original).unwrap() {
                        if unique.insert((index, difference)) {
                            work.push((index, difference, original.clone()));
                        }
                    }
                }
            }
        }
        for (index, immediate, original) in work {
            let count = self.uses[index].formulas.len();
            let mut generator = Generator {
                analysis,
                header: self.header,
                policy,
                use_: &mut self.uses[index],
                use_index: index,
                register_uses: &mut self.register_uses,
                no_signed_wrap: &mut self.no_signed_wrap,
            };
            for position in 0..count {
                let mut formula = generator.use_.formulas[position].clone();
                formula.unscale();
                generator.cross_offset(&formula, immediate, &original)?;
            }
        }
        Ok(())
    }
}
impl<P: StrengthReductionPolicy> Generator<'_, '_, P> {
    fn shifted_offset(&self, current: i64, immediate: i64, scale: i64) -> Option<i64> {
        if self.use_.group.expression.start.bits() > 64 {
            immediate
                .checked_mul(scale)
                .and_then(|d| current.checked_add(d))
        } else {
            Some(current.wrapping_add(immediate.wrapping_mul(scale)))
        }
    }
    fn cross_offset(
        &mut self,
        formula: &Formula,
        immediate: i64,
        original: &Register,
    ) -> Result<(), GenerationError> {
        let bits = original.start.bits();
        if formula
            .scaled
            .as_ref()
            .is_some_and(|r| r.register == *original)
        {
            let Some(offset) = self.shifted_offset(formula.base_offset, immediate, formula.scale())
            else {
                return Ok(());
            };
            let constant = Registers::new(self.analysis, self.header)?
                .constant(bits, -BigInt::from(offset))?;
            if formula.references(&constant) {
                return Ok(());
            }
            let mut new = formula.clone();
            new.base_offset = offset;
            if !self.legal(&new)? {
                return Ok(());
            }
            let register = Registers::new(self.analysis, self.header)?
                .add_constant(original, -BigInt::from(immediate))?;
            let constant = Registers::new(self.analysis, self.header)?.constant_value(&register)?;
            if let Some(constant) = constant
                && (constant < BigInt::from(0)) != (new.base_offset < 0)
                && ((constant.abs() * formula.scale()) & ((BigInt::from(1) << bits) - 1))
                    <= BigInt::from(new.base_offset).abs()
            {
                return Ok(());
            }
            new.scaled.as_mut().unwrap().register = register;
            new.canonicalize();
            self.insert(new)?;
            return Ok(());
        }
        for (index, register) in formula.base_regs.iter().enumerate() {
            if register != original {
                continue;
            }
            let mut new = formula.clone();
            let Some(offset) = self.shifted_offset(new.base_offset, immediate, 1) else {
                continue;
            };
            new.base_offset = offset;
            if !self.legal(&new)? {
                let Some(unfolded) = self.shifted_offset(formula.unfolded_offset, immediate, 1)
                else {
                    continue;
                };
                if !self.policy.legal_add_immediate(unfolded) {
                    continue;
                }
                new = formula.clone();
                new.unfolded_offset = unfolded;
            }
            new.base_regs[index] = Registers::new(self.analysis, self.header)?
                .add_constant(register, -BigInt::from(immediate))?;
            if self.worse_constant(&new)? {
                continue;
            }
            new.canonicalize();
            self.insert(new)?;
            break;
        }
        Ok(())
    }
    fn worse_constant(&mut self, formula: &Formula) -> Result<bool, GenerationError> {
        let offset = BigInt::from(formula.base_offset);
        for register in &formula.base_regs {
            let Some(constant) =
                Registers::new(self.analysis, self.header)?.constant_value(register)?
            else {
                continue;
            };
            let bits = register.start.bits();
            let total = wrap(constant + &offset, bits);
            if total.abs() < offset.abs()
                && trailing_zeros(&total, bits) >= trailing_zeros(&offset, 64)
            {
                return Ok(true);
            }
        }
        Ok(false)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn signed_midpoints_round_towards_zero_without_overflow() {
        for first in [
            i64::MIN,
            i64::MIN + 1,
            -11,
            -1,
            0,
            1,
            12,
            i64::MAX - 1,
            i64::MAX,
        ] {
            for last in [
                i64::MIN,
                i64::MIN + 1,
                -12,
                -1,
                0,
                1,
                11,
                i64::MAX - 1,
                i64::MAX,
            ] {
                assert_eq!(
                    BigInt::from(midpoint(first, last)),
                    (BigInt::from(first) + BigInt::from(last)) / 2
                );
            }
        }
    }
}
