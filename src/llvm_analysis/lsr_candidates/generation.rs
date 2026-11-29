use super::*;
#[derive(Clone, Copy)]
enum Slot {
    Base(usize),
    Scaled,
}
impl Slot {
    fn get(self, formula: &Formula) -> &Register {
        match self {
            Self::Base(index) => &formula.base_regs[index],
            Self::Scaled => &formula.scaled.as_ref().unwrap().register,
        }
    }
    fn replace(self, formula: &mut Formula, value: Register) {
        match self {
            Self::Base(index) => formula.base_regs[index] = value,
            Self::Scaled => formula.scaled.as_mut().unwrap().register = value,
        }
    }
    fn remove(self, formula: &mut Formula, swap: bool) {
        match self {
            Self::Base(index) => {
                if swap {
                    formula.delete_base_reg(index);
                } else {
                    formula.base_regs.remove(index);
                }
            }
            Self::Scaled => formula.scaled = None,
        }
    }
}
fn slots(formula: &Formula) -> impl Iterator<Item = Slot> {
    (0..formula.base_regs.len())
        .map(Slot::Base)
        .chain((formula.scale() == 1).then_some(Slot::Scaled))
}
impl<P: StrengthReductionPolicy> Generator<'_, '_, P> {
    pub(super) fn insert(&mut self, formula: Formula) -> Result<bool, GenerationError> {
        if !formula.is_canonical() {
            return Err(GenerationError::NonCanonicalFormula);
        }
        if !formula.legal_for(self.analysis, self.header, &self.use_.group, self.policy)? {
            return Err(GenerationError::IllegalFormula);
        }
        if !self.use_.remember(formula) {
            return Ok(false);
        }
        for register in self.use_.formulas.last().unwrap().registers() {
            self.register_uses.count(register, self.use_index);
        }
        Ok(true)
    }
    pub(super) fn legal(&mut self, formula: &Formula) -> Result<bool, GenerationError> {
        Ok(formula.legal_for(self.analysis, self.header, &self.use_.group, self.policy)?)
    }
    fn foldable_register(
        &mut self,
        value: &Register,
        has_base_reg: bool,
    ) -> Result<bool, GenerationError> {
        let mut registers = Registers::new(self.analysis, self.header)?;
        if registers.is_zero(value)? {
            return Ok(true);
        }
        let (offset, rest) = registers.extract_immediate(value)?;
        let (symbol, rest) = registers.extract_symbol(&rest)?;
        if !registers.is_zero(&rest)? {
            return Ok(false);
        }
        if offset == 0 && symbol.is_none() {
            return Ok(true);
        }
        Ok(am_completely_folded_range(
            self.policy,
            self.analysis.module(),
            self.use_.group.min_offset..=self.use_.group.max_offset,
            self.use_.group.kind,
            self.use_.group.access.as_ref(),
            AddressMode {
                base_global: symbol,
                offset,
                has_base_reg,
                scale: if self.use_.group.kind == UseKind::IcmpZero {
                    -1
                } else {
                    1
                },
            },
        )
        .map_err(RecurrenceError::from)?)
    }
    // Moving a narrow constant uses its zero-extended bits, followed by i64
    // wrapping. Wider constants/offset sums must not lose high bits.
    fn add_immediate(
        &mut self,
        value: &Register,
        current: i64,
    ) -> Result<Option<i64>, GenerationError> {
        let registers = Registers::new(self.analysis, self.header)?;
        let Some(constant) = registers.constant_value(value)? else {
            return Ok(None);
        };
        if value.start.bits() > 64 {
            return Ok(constant.to_i64().and_then(|c| current.checked_add(c)));
        }
        let unsigned = constant & ((BigInt::from(1) << value.start.bits()) - BigInt::from(1));
        Ok(Some(
            current.wrapping_add(unsigned.to_u64().unwrap() as i64),
        ))
    }
    pub(super) fn reassociate(
        &mut self,
        base: &Formula,
        depth: u32,
    ) -> Result<(), GenerationError> {
        if depth >= 3 {
            return Ok(());
        }
        for slot in slots(base) {
            let add_ops =
                Registers::new(self.analysis, self.header)?.subexpressions(slot.get(base))?;
            if add_ops.len() == 1 {
                continue;
            }
            for (j, part) in add_ops.iter().enumerate() {
                if Registers::new(self.analysis, self.header)?
                    .unknown_value(part)?
                    .is_some()
                    && self.analysis.has_variant_terms(self.header, part)?
                {
                    continue;
                }
                if self.foldable_register(part, base.num_regs() > 1)? {
                    continue;
                }
                let inner: Vec<_> = add_ops
                    .iter()
                    .enumerate()
                    .filter_map(|(i, part)| (i != j).then_some(part))
                    .collect();
                if inner.len() == 1 && self.foldable_register(inner[0], base.num_regs() > 1)? {
                    continue;
                }
                let Some(inner_sum) = Registers::new(self.analysis, self.header)?.sum(inner)?
                else {
                    continue;
                };
                if Registers::new(self.analysis, self.header)?.is_zero(&inner_sum)? {
                    continue;
                }
                let mut formula = base.clone();
                if let Some(offset) = self
                    .add_immediate(&inner_sum, formula.unfolded_offset)?
                    .filter(|c| self.policy.legal_add_immediate(*c))
                {
                    formula.unfolded_offset = offset;
                    slot.remove(&mut formula, false);
                } else {
                    slot.replace(&mut formula, inner_sum);
                }
                if let Some(offset) = self
                    .add_immediate(part, formula.unfolded_offset)?
                    .filter(|c| self.policy.legal_add_immediate(*c))
                {
                    formula.unfolded_offset = offset;
                } else {
                    formula.base_regs.push(part.clone());
                }
                formula.canonicalize();
                if self.insert(formula.clone())? {
                    self.reassociate(&formula, depth + 1 + (add_ops.len().ilog2() >> 2))?;
                }
            }
        }
        Ok(())
    }
    pub(super) fn combine(&mut self, base: &Formula) -> Result<(), GenerationError> {
        if base.base_regs.len()
            + usize::from(base.scale() == 1)
            + usize::from(base.unfolded_offset != 0)
            <= 1
        {
            return Ok(());
        }
        let mut base = base.clone();
        base.unscale();
        let mut formula = base.clone();
        formula.base_regs.clear();
        let mut ops = Vec::new();
        for value in base.base_regs {
            if value.has_zero_step() && !self.analysis.has_variant_terms(self.header, &value)? {
                ops.push(value);
            } else {
                formula.base_regs.push(value);
            }
        }
        if ops.is_empty() {
            return Ok(());
        }
        if ops.len() > 1 {
            self.combined_sum(&formula, &ops)?;
        }
        if formula.unfolded_offset != 0 {
            let constant = Registers::new(self.analysis, self.header)?
                .constant(ops[0].start.bits(), formula.unfolded_offset)?;
            ops.push(constant);
            formula.unfolded_offset = 0;
            self.combined_sum(&formula, &ops)?;
        }
        Ok(())
    }
    fn combined_sum(&mut self, base: &Formula, ops: &[Register]) -> Result<(), GenerationError> {
        let Some(total) = Registers::new(self.analysis, self.header)?.sum(ops)? else {
            return Ok(());
        };
        if Registers::new(self.analysis, self.header)?.is_zero(&total)? {
            return Ok(());
        }
        let mut formula = base.clone();
        formula.base_regs.push(total);
        formula.canonicalize();
        self.insert(formula)?;
        Ok(())
    }
    pub(super) fn symbolic_offsets(&mut self, base: &Formula) -> Result<(), GenerationError> {
        if base.base_global.is_some() {
            return Ok(());
        }
        for slot in slots(base) {
            let (symbol, rest) =
                Registers::new(self.analysis, self.header)?.extract_symbol(slot.get(base))?;
            if symbol.is_none() || Registers::new(self.analysis, self.header)?.is_zero(&rest)? {
                continue;
            }
            let mut formula = base.clone();
            formula.base_global = symbol;
            if !self.legal(&formula)? {
                continue;
            }
            slot.replace(&mut formula, rest);
            self.insert(formula)?;
        }
        Ok(())
    }
    pub(super) fn constant_offsets(&mut self, base: &Formula) -> Result<(), GenerationError> {
        let offsets = if self.use_.group.min_offset == self.use_.group.max_offset {
            vec![self.use_.group.min_offset]
        } else {
            vec![self.use_.group.min_offset, self.use_.group.max_offset]
        };
        for slot in slots(base) {
            let value = slot.get(base);
            for &offset in &offsets {
                let mut formula = base.clone();
                formula.base_offset = if value.start.bits() > 64 {
                    let Some(offset) = base.base_offset.checked_sub(offset) else {
                        continue;
                    };
                    offset
                } else {
                    base.base_offset.wrapping_sub(offset)
                };
                if !self.legal(&formula)? {
                    continue;
                }
                let new =
                    Registers::new(self.analysis, self.header)?.add_constant(value, offset)?;
                if Registers::new(self.analysis, self.header)?.is_zero(&new)? {
                    slot.remove(&mut formula, true);
                    formula.canonicalize();
                } else {
                    slot.replace(&mut formula, new);
                }
                self.insert(formula)?;
            }
            let (immediate, rest) =
                Registers::new(self.analysis, self.header)?.extract_immediate(value)?;
            if immediate == 0 || Registers::new(self.analysis, self.header)?.is_zero(&rest)? {
                continue;
            }
            let mut formula = base.clone();
            formula.base_offset = if value.start.bits() > 64 {
                let Some(offset) = formula.base_offset.checked_add(immediate) else {
                    continue;
                };
                offset
            } else {
                formula.base_offset.wrapping_add(immediate)
            };
            if !self.legal(&formula)? {
                continue;
            }
            slot.replace(&mut formula, rest);
            if matches!(slot, Slot::Base(_)) {
                formula.canonicalize();
            }
            self.insert(formula)?;
        }
        Ok(())
    }
    fn mode_legal(&self, kind: UseKind, mode: AddressMode) -> Result<bool, GenerationError> {
        let folded = |mode| {
            am_completely_folded_range(
                self.policy,
                self.analysis.module(),
                self.use_.group.min_offset..=self.use_.group.max_offset,
                kind,
                self.use_.group.access.as_ref(),
                mode,
            )
            .map_err(RecurrenceError::from)
        };
        Ok(folded(mode)?
            || mode.scale == 1
                && folded(AddressMode {
                    has_base_reg: true,
                    scale: 0,
                    ..mode
                })?)
    }
    pub(super) fn compare_scales(
        &mut self,
        base: &Formula,
        factors: &[i64],
    ) -> Result<(), GenerationError> {
        let group = &self.use_.group;
        if group.kind != UseKind::IcmpZero
            || group.min_offset != group.max_offset
            || base.base_global.is_some()
        {
            return Ok(());
        }
        let Some(first) = base.registers().next() else {
            return Ok(());
        };
        let bits = first.start.bits();
        if bits > 64 {
            return Ok(());
        }
        for register in base.registers() {
            if register.start.bits() != bits
                || Registers::new(self.analysis, self.header)?.is_pointer(register)?
            {
                return Ok(());
            }
        }
        let offset = group.min_offset;

        let fits = |value: i64| {
            let limit = BigInt::from(1) << (bits - 1);
            let value = BigInt::from(value);
            value >= -&limit && value < limit
        };
        let group_min = group.min_offset;
        if self.no_signed_wrap.is_none() {
            *self.no_signed_wrap = Some(std::rc::Rc::new(
                Registers::new(self.analysis, self.header)?.no_signed_wrap()?,
            ));
        }
        let flagged = std::rc::Rc::clone(self.no_signed_wrap.as_ref().expect("found above"));
        for &factor in factors {
            if factor == 0 || !fits(factor) {
                continue;
            }
            let Some(base_offset) = base.base_offset.checked_mul(factor).filter(|v| fits(*v))
            else {
                continue;
            };
            let Some(scaled_offset) = offset.checked_mul(factor).filter(|v| fits(*v)) else {
                continue;
            };
            let Some(unfolded_offset) = base
                .unfolded_offset
                .checked_mul(factor)
                .filter(|v| fits(*v))
            else {
                continue;
            };
            // Python's proofs, register by register.
            if !Registers::new(self.analysis, self.header)?
                .scaled_sum_fits(base, group_min, factor)?
            {
                continue;
            }
            let mut scaled_bases = Vec::new();
            let mut ok = true;
            for register in &base.base_regs {
                match Registers::new(self.analysis, self.header)?
                    .scalable_compare(register, factor, &flagged)?
                {
                    Some(scaled) => scaled_bases.push(scaled),
                    None => {
                        ok = false;
                        break;
                    }
                }
            }
            let mut scaled_register = None;
            if ok && let Some(scaled) = &base.scaled {
                match Registers::new(self.analysis, self.header)?.scalable_compare(
                    &scaled.register,
                    factor,
                    &flagged,
                )? {
                    Some(register) => scaled_register = Some(register),
                    None => ok = false,
                }
            }
            if !ok {
                continue;
            }
            let mut formula = base.clone();
            formula.base_offset = base_offset.wrapping_add(scaled_offset).wrapping_sub(offset);
            formula.unfolded_offset = unfolded_offset;
            formula.base_regs = scaled_bases;
            if let (Some(scaled), Some(register)) = (&mut formula.scaled, scaled_register) {
                scaled.register = register;
            }
            formula.canonicalize();
            if self.legal(&formula)? {
                self.insert(formula)?;
            }
        }
        Ok(())
    }
    pub(super) fn scales(
        &mut self,
        base: &Formula,
        factors: &[i64],
    ) -> Result<(), GenerationError> {
        if base.num_regs() == 0 && base.base_global.is_none() {
            return Ok(());
        }
        let mut base = base.clone();
        if base.scale() != 0 && !base.unscale() {
            return Ok(());
        }
        for &factor in factors {
            let Some(scale) = NonZeroI64::new(factor) else {
                continue;
            };
            let has_base_reg = base.base_regs.len() > 1;
            let mode = AddressMode {
                base_global: base.base_global,
                offset: base.base_offset,
                has_base_reg,
                scale: factor,
            };
            if !self.mode_legal(self.use_.group.kind, mode)? {
                if self.use_.group.kind == UseKind::Basic
                    && self.use_.group.all_fixups_outside_loop
                    && self.mode_legal(UseKind::Special, mode)?
                {
                    self.use_.group.kind = UseKind::Special;
                } else {
                    continue;
                }
            }
            if self.use_.group.kind == UseKind::IcmpZero
                && !has_base_reg
                && base.base_offset == 0
                && base.base_global.is_none()
            {
                continue;
            }
            for (index, value) in base.base_regs.iter().enumerate() {
                if value.has_zero_step() {
                    continue;
                }
                let Some(quotient) =
                    Registers::new(self.analysis, self.header)?.exact_divide(value, factor)?
                else {
                    continue;
                };
                if Registers::new(self.analysis, self.header)?.is_zero(&quotient)? {
                    continue;
                }
                let mut formula = base.clone();
                formula.scaled = Some(ScaledRegister {
                    scale,
                    register: quotient,
                });
                formula.delete_base_reg(index);
                if factor == 1 && formula.base_regs.is_empty() {
                    continue;
                }
                self.insert(formula)?;
            }
        }
        Ok(())
    }
    pub(super) fn widen(
        &mut self,
        base: &Formula,
        types: &[u32],
        shared: &HashSet<Register>,
    ) -> Result<(), GenerationError> {
        if base.base_global.is_some() {
            return Ok(());
        }
        let Some(first) = base
            .base_regs
            .first()
            .or_else(|| base.scaled.as_ref().map(|r| &r.register))
        else {
            return Ok(());
        };
        let destination = first.start.bits();
        for value in base.registers() {
            if Registers::new(self.analysis, self.header)?.is_pointer(value)? {
                return Ok(());
            }
        }
        for &source in types {
            if source <= destination || !self.policy.truncate_free(source, destination) {
                continue;
            }
            let mut formula = base.clone();
            if let Some(scaled) = &mut formula.scaled {
                let Some(extended) = Registers::new(self.analysis, self.header)?
                    .any_extend(&scaled.register, source)?
                else {
                    continue;
                };
                if Registers::new(self.analysis, self.header)?.is_zero(&extended)? {
                    continue;
                }
                scaled.register = extended;
            }
            let mut new_regs = Vec::new();
            for value in &formula.base_regs {
                let Some(extended) =
                    Registers::new(self.analysis, self.header)?.any_extend(value, source)?
                else {
                    break;
                };
                if Registers::new(self.analysis, self.header)?.is_zero(&extended)? {
                    break;
                }
                new_regs.push(extended);
            }
            if new_regs.len() != formula.base_regs.len() {
                continue;
            }
            formula.base_regs = new_regs;
            if !formula.registers().any(|r| shared.contains(r)) {
                continue;
            }
            formula.canonicalize();
            self.insert(formula)?;
        }
        Ok(())
    }
}
