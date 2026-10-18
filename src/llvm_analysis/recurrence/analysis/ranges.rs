//! Entry guards and conservative maximum backedge counts for range queries.
use super::*;
use crate::llvm_analysis::recurrence::ranges::Guards;
use crate::llvm_ir::BranchOperands;

impl LoopRecurrences<'_> {
    fn block_input(&self, slot: OperandId) -> Result<BlockId, RecurrenceError> {
        let ValueKind::Block(block) = self.expressions.module.value(self.input(slot)?)?.kind else {
            return Err(IrError::BrokenLink.into());
        };
        Ok(block)
    }
    fn conditional_branch(
        &self,
        block: BlockId,
    ) -> Result<Option<(ValueId, BlockId, BlockId)>, RecurrenceError> {
        let Some(&id) = self.expressions.module.block(block)?.instructions().last() else {
            return Ok(None);
        };
        let Some(BranchOperands::Conditional {
            condition,
            true_destination,
            false_destination,
        }) = self.expressions.module.instruction(id)?.branch_operands()
        else {
            return Ok(None);
        };
        Ok(Some((
            self.input(condition)?,
            self.block_input(true_destination)?,
            self.block_input(false_destination)?,
        )))
    }
    /// Unsigned inclusive bounds known on entry to this loop. Guards constrain
    /// SSA values at entry, not the inputs from earlier iterations of a PHI.
    pub fn entry_guards(
        &mut self,
        header: BlockId,
    ) -> Result<&HashMap<ValueId, ValueRange>, RecurrenceError> {
        self.check_header(header)?;
        if !self.range_guards.contains_key(&header) {
            let mut guards = Guards::new();
            let predecessors = self
                .loops
                .loop_for_header(header)?
                .unwrap()
                .outside_predecessors();
            let unique: HashSet<_> = predecessors.iter().copied().collect();
            let mut block = if unique.len() == 1 {
                unique.into_iter().next()
            } else {
                None
            };
            for _ in 0..32 {
                let Some(current) = block else {
                    break;
                };
                let predecessors: HashSet<_> = self
                    .loops
                    .control_flow_graph()
                    .predecessors(current)?
                    .iter()
                    .copied()
                    .collect();
                if predecessors.len() != 1 {
                    break;
                }
                let predecessor = *predecessors.iter().next().unwrap();
                if let Some((condition, yes, no)) = self.conditional_branch(predecessor)?
                    && (yes == current) != (no == current)
                {
                    self.apply_guard(&mut guards, condition, yes == current)?;
                }
                block = Some(predecessor);
            }
            self.range_guards.insert(header, guards);
        }
        Ok(&self.range_guards[&header])
    }
    fn apply_guard(
        &self,
        guards: &mut Guards,
        condition: ValueId,
        holds: bool,
    ) -> Result<(), RecurrenceError> {
        use IcmpPredicate::*;
        let ValueKind::Instruction(id) = self.expressions.module.value(condition)?.kind else {
            return Ok(());
        };
        let instruction = self.expressions.module.instruction(id)?;
        let Some(mut predicate) = instruction.icmp_predicate() else {
            return Ok(());
        };
        if !holds {
            predicate = predicate.inverse();
        }
        let [left, right] = instruction.operands() else {
            return Err(IrError::InvalidOperandCount.into());
        };
        let (mut lhs, mut rhs) = (self.input(*left)?, self.input(*right)?);
        if self.constant_integer(lhs)?.is_some() && self.constant_integer(rhs)?.is_none() {
            std::mem::swap(&mut lhs, &mut rhs);
            predicate = predicate.swapped();
        }
        let Some(constant) = self.constant_integer(rhs)? else {
            return Ok(());
        };
        if self.constant_integer(lhs)?.is_some() {
            return Ok(());
        }
        let ty = self
            .expressions
            .module
            .resolve_type(&self.expressions.module.value(lhs)?.ty)?;
        if !matches!(ty, Type::Integer(_) | Type::Byte(_)) {
            return Ok(());
        }
        let bits = self.expressions.value_bits(lhs)?.unwrap();
        let mut value = lhs;
        let mut offset = BigInt::zero();
        if let ValueKind::Instruction(id) = self.expressions.module.value(value)?.kind {
            let instruction = self.expressions.module.instruction(id)?;
            if instruction.opcode == Opcode::Add
                && instruction.operands().len() == 2
                && let Some(number) =
                    self.constant_integer(self.input(instruction.operands()[1])?)?
            {
                offset = number;
                value = self.input(instruction.operands()[0])?;
            }
        }
        let signed = matches!(predicate, Slt | Sle | Sgt | Sge);
        let bound = if signed {
            constant
        } else {
            RecurrenceExpressions::unsigned(constant, bits)
        };
        let mut range = ValueRange::full(bits, signed);
        match predicate {
            Ult | Slt => range.high = &bound - 1,
            Ule | Sle => range.high = bound,
            Ugt | Sgt => range.low = &bound + 1,
            Uge | Sge => range.low = bound,
            Eq => range = ValueRange::point(bound),
            Ne if offset.is_zero() => {
                let known = match guards.get(&value) {
                    Some(known) => Some(known.clone()),
                    None => self
                        .expressions
                        .unsigned_maximum(value, &Guards::new(), 0)?
                        .map(|high| ValueRange {
                            low: BigInt::zero(),
                            high,
                        }),
                };
                if let Some(mut known) = known {
                    if bound == known.low {
                        known.low += 1;
                    } else if bound == known.high {
                        known.high -= 1;
                    }
                    if known.low <= known.high {
                        guards.insert(value, known);
                    }
                }
                return Ok(());
            }
            _ => return Ok(()),
        }
        if range.low > range.high {
            return Ok(());
        }
        let first = RecurrenceExpressions::unsigned(&range.low - &offset, bits);
        let last = RecurrenceExpressions::unsigned(&range.high - offset, bits);
        if &range.high - &range.low >= (BigInt::from(1) << bits) - 1 || first > last {
            return Ok(());
        }
        let range = ValueRange {
            low: first,
            high: last,
        };
        let range = match guards.get(&value) {
            Some(known) => known.intersect(&range),
            None => Some(range),
        };
        if let Some(range) = range {
            guards.insert(value, range);
        }
        Ok(())
    }
    /// A proven upper bound on backedges, not a termination assertion for
    /// loops whose counter may wrap or whose exit test can be bypassed.
    pub fn max_backedge_count(
        &mut self,
        header: BlockId,
    ) -> Result<Option<BigInt>, RecurrenceError> {
        self.check_header(header)?;
        self.prepare_ranges()?;
        Ok(self.range_counts[&header].clone())
    }
    /// Bounds in this loop's entry-guard context, including enclosing-loop
    /// recurrences for which a nonwrapping backedge bound was established.
    pub fn value_range(
        &mut self,
        header: BlockId,
        value: &Linear,
        signed: bool,
    ) -> Result<Option<ValueRange>, RecurrenceError> {
        self.check_header(header)?;
        self.linear_varies(header, value)?; // Includes ownership/function checks.
        self.prepare_ranges()?;
        self.expressions.range_with(
            value,
            signed,
            &self.range_guards[&header],
            &self.range_counts,
        )
    }
    /// Bounds without this loop's entry guards, retaining proven enclosing-loop
    /// counts. Useful when a reusable register must not depend on a use's guard.
    pub fn value_range_without_guards(
        &mut self,
        header: BlockId,
        value: &Linear,
        signed: bool,
    ) -> Result<Option<ValueRange>, RecurrenceError> {
        self.check_header(header)?;
        self.linear_varies(header, value)?;
        self.prepare_ranges()?;
        self.expressions
            .range_with(value, signed, &Guards::new(), &self.range_counts)
    }
    /// A nonwrapping interval for a complete scalar expression across this
    /// loop, including `extra_iterations` beyond its maximum backedge count.
    /// One extra iteration covers a post-increment read. This is not a
    /// termination assertion and does not infer no-wrap from modular products.
    /// Pointer bases, opaque variant terms, missing bounds and possible wrap
    /// return None. Invariant expressions do not require a trip-count bound.
    pub fn expression_range(
        &mut self,
        header: BlockId,
        value: &Expression,
        signed: bool,
        extra_iterations: u64,
    ) -> Result<Option<ValueRange>, RecurrenceError> {
        self.check_header(header)?;
        let variant = self.has_variant_terms(header, value)?;
        let bits = value.start.bits();
        if value.step.bits() != bits || self.expressions.type_bits(&value.ty)? != Some(bits) {
            return Err(IrError::TypeMismatch.into());
        }
        if value.base.is_some()
            || !matches!(self.module().resolve_type(&value.ty)?, Type::Integer(_))
            || variant
        {
            return Ok(None);
        }
        let Some(mut range) = self.value_range(header, &value.start, signed)? else {
            return Ok(None);
        };
        if value.has_zero_step() {
            return Ok(Some(range));
        }
        let Some(count) = self.max_backedge_count(header)? else {
            return Ok(None);
        };
        // Steps are signed displacements even when the requested values are
        // unsigned. All endpoint arithmetic remains arbitrary precision.
        let Some(step) = self.value_range(header, &value.step, true)? else {
            return Ok(None);
        };
        let last = step.scale(count + BigInt::from(extra_iterations));
        range.low += last.low.min(BigInt::from(0));
        range.high += last.high.max(BigInt::from(0));
        Ok(range.fits(bits, signed).then_some(range))
    }
    pub(super) fn prepare_ranges(&mut self) -> Result<(), RecurrenceError> {
        if self.ranges_prepared || self.ranges_preparing {
            return Ok(());
        }
        self.ranges_preparing = true;
        let result = self.compute_ranges();
        self.ranges_preparing = false;
        if result.is_ok() {
            self.ranges_prepared = true;
        }
        result
    }
    fn compute_ranges(&mut self) -> Result<(), RecurrenceError> {
        let mut loops: Vec<_> = self
            .loops
            .loops()
            .iter()
            .map(|natural| (natural.depth(), natural.header()))
            .collect();
        loops.sort_by_key(|(depth, _)| *depth);
        for (_, header) in loops {
            self.entry_guards(header)?;
            let natural = self.loops.loop_for_header(header)?.unwrap();
            let mut candidates = vec![header];
            candidates.extend(natural.backedge_sources());
            let mut seen = HashSet::new();
            let mut best: Option<BigInt> = None;
            for block in candidates {
                if !seen.insert(block) {
                    continue;
                }
                // Every backedge must pass this test. A conditional latch alone
                // does not bound executions that use a different latch.
                let Some(tree) = self.loops.dominance_info().dominator_tree() else {
                    continue;
                };
                if !self
                    .loops
                    .loop_for_header(header)?
                    .unwrap()
                    .backedge_sources()
                    .iter()
                    .all(|&latch| tree.dominates(block, latch))
                {
                    continue;
                }
                if let Some(count) = self.exit_count(header, block)? {
                    best = Some(best.map_or(count.clone(), |best| best.min(count)));
                }
            }
            self.range_counts.insert(header, best);
        }
        Ok(())
    }
    fn exit_count(
        &mut self,
        header: BlockId,
        block: BlockId,
    ) -> Result<Option<BigInt>, RecurrenceError> {
        use IcmpPredicate::*;
        let Some((condition, yes, no)) = self.conditional_branch(block)? else {
            return Ok(None);
        };
        let natural = self.loops.loop_for_header(header)?.unwrap();
        let exit_yes = !natural.contains(yes);
        if exit_yes != natural.contains(no) {
            return Ok(None);
        }
        let ValueKind::Instruction(id) = self.expressions.module.value(condition)?.kind else {
            return Ok(None);
        };
        let instruction = self.expressions.module.instruction(id)?;
        let Some(mut predicate) = instruction.icmp_predicate() else {
            return Ok(None);
        };
        let [lhs, rhs] = instruction.operands() else {
            return Err(IrError::InvalidOperandCount.into());
        };
        let (lhs, mut rhs) = (self.input(*lhs)?, self.input(*rhs)?);
        let (Some(mut left), Some(mut right)) =
            (self.describe(header, lhs)?, self.describe(header, rhs)?)
        else {
            return Ok(None);
        };
        if left.has_zero_step() && !right.has_zero_step() {
            std::mem::swap(&mut left, &mut right);
            rhs = lhs;
            predicate = predicate.swapped();
        }
        if left.has_zero_step()
            || !right.has_zero_step()
            || left.base.is_some()
            || right.base.is_some()
            || !left.start.is_constant()
            || !left.step.is_constant()
        {
            return Ok(None);
        }
        if exit_yes {
            predicate = predicate.inverse();
        }
        let signed = matches!(predicate, Slt | Sle | Sgt | Sge);
        let bits = left.start.bits;
        let guards = &self.range_guards[&header];
        let mut bound =
            self.expressions
                .range_with(&right.start, signed, guards, &self.range_counts)?;
        if !signed && let Some(guard) = guards.get(&rhs) {
            bound = match bound {
                Some(bound) => bound.intersect(guard),
                None => Some(guard.clone()),
            };
        }
        let Some(bound) = bound else {
            return Ok(None);
        };
        let start = if signed {
            left.start.constant.to_bigint()
        } else {
            RecurrenceExpressions::unsigned(left.start.constant.to_bigint(), bits)
        };
        let step = left.step.constant.to_bigint();
        if step.is_zero() {
            return Ok(None);
        }
        let count = if predicate == Ne {
            if step != BigInt::from(1) && step != BigInt::from(-1) {
                let distance = &bound.low - &start;
                if bound.low != bound.high || (&distance % &step) != BigInt::zero() {
                    return Ok(None);
                }
                let count = distance / &step;
                if count < BigInt::zero() {
                    return Ok(None);
                }
                count
            } else {
                let a = (&bound.low - &start) * &step;
                let b = (&bound.high - &start) * &step;
                if a < BigInt::zero() || b < BigInt::zero() {
                    return Ok(None);
                }
                a.max(b)
            }
        } else {
            let rising = matches!(predicate, Slt | Sle | Ult | Ule);
            let falling = matches!(predicate, Sgt | Sge | Ugt | Uge);
            let inclusive = matches!(predicate, Sle | Sge | Ule | Uge);
            let (distance, divisor, limit) = if rising && step > BigInt::zero() {
                let limit = &bound.high + u8::from(inclusive);
                (&limit - &start, step.clone(), limit)
            } else if falling && step < BigInt::zero() {
                let limit = &bound.low - u8::from(inclusive);
                (&start - &limit, -&step, limit)
            } else {
                return Ok(None);
            };
            if !(ValueRange {
                low: start.clone().min(limit.clone()),
                high: start.clone().max(limit),
            })
            .fits(bits, signed)
            {
                return Ok(None);
            }
            if distance <= BigInt::zero() {
                BigInt::zero()
            } else {
                (&distance + &divisor - 1) / divisor
            }
        };
        // Include the actual final counter, not just the comparison bound:
        // a non-unit step can overshoot that bound and wrap before the test.
        let last = &start + &step * &count;
        let span = ValueRange {
            low: start.clone().min(last.clone()),
            high: start.max(last),
        };
        Ok(span.fits(bits, signed).then_some(count))
    }
}
