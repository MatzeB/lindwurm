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
            let mut guards = Guards::default();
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
            .resolve_type(self.expressions.module.value_type(lhs)?)?;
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
                        .unsigned_maximum(value, &Guards::default(), 0)?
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
    /// The most times the loop can take its back edge, where an exit test at its header or a
    /// latch that every iteration runs compares a counter with a constant step with a bound of
    /// known range (Python's `max_backedge_count`). While it is being found, it is none.
    pub fn max_backedge_count(
        &mut self,
        header: BlockId,
    ) -> Result<Option<BigInt>, RecurrenceError> {
        self.check_header(header)?;
        crate::deep_stack::run(|| self.backedge_count(header))
    }
    /// [`Self::max_backedge_count`] on the stack it runs on.
    pub(super) fn backedge_count(
        &mut self,
        header: BlockId,
    ) -> Result<Option<BigInt>, RecurrenceError> {
        if let Some(known) = self.range_counts.get(&header) {
            return Ok(known.clone());
        }
        self.range_counts.insert(header, None);
        let natural = self.loops.loop_for_header(header)?.unwrap();
        let latches: Vec<BlockId> = self
            .loops
            .control_flow_graph()
            .predecessors(header)?
            .iter()
            .copied()
            .filter(|&block| natural.contains(block))
            .collect();
        let mut candidates = vec![header];
        for &latch in &latches {
            if !candidates.contains(&latch) {
                candidates.push(latch);
            }
        }
        let mut best: Option<BigInt> = None;
        for block in candidates {
            if !self.dominates_latches(block, header, &latches)? {
                continue;
            }
            if let Some(count) = self.exit_count(header, block)?
                && best.as_ref().is_none_or(|best| count < *best)
            {
                best = Some(count);
            }
        }
        self.range_counts.insert(header, best.clone());
        Ok(best)
    }
    /// Python's `_dominates_latches`: whether every path through the loop from `header` to one
    /// of its `latches` passes `block`.
    fn dominates_latches(
        &self,
        block: BlockId,
        header: BlockId,
        latches: &[BlockId],
    ) -> Result<bool, RecurrenceError> {
        if block == header {
            return Ok(true);
        }
        let natural = self.loops.loop_for_header(header)?.unwrap();
        let mut seen = HashSet::from_iter([header, block]);
        let mut stack = vec![header];
        while let Some(current) = stack.pop() {
            for successor in self.expressions.module.successors(current)? {
                if natural.contains(successor) && !seen.contains(&successor) {
                    if latches.contains(&successor) {
                        return Ok(false);
                    }
                    seen.insert(successor);
                    stack.push(successor);
                }
            }
        }
        Ok(true)
    }
    /// Python's `_exit_count`: how often the loop can go on before the exit test of `block`
    /// leaves it, where the test compares a counter with a constant step against a bound of
    /// known range.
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
        let exits_if_true = !natural.contains(yes);
        if exits_if_true != natural.contains(no) {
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
        let left = self.describe(header, lhs)?;
        let right = self.describe(header, rhs)?;
        let (Some(mut left), Some(mut right)) = (left, right) else {
            return Ok(None);
        };
        if left.has_zero_step() && !right.has_zero_step() {
            std::mem::swap(&mut left, &mut right);
            rhs = lhs;
            predicate = predicate.swapped();
        }
        if left.has_zero_step() || !right.has_zero_step() {
            return Ok(None);
        }
        if left.base.is_some() || right.base.is_some() {
            return Ok(None);
        }
        if !left.start.is_constant() || !left.step.is_constant() {
            return Ok(None);
        }
        // The condition under which the loop goes on.
        if exits_if_true {
            predicate = predicate.inverse();
        }
        let bits = left.start.bits;
        let signed = matches!(predicate, Slt | Sle | Sgt | Sge);
        let mut bound = self.value_range(header, &right.start, signed)?;
        // A guard on the bound itself narrows it further.
        let guarded = self.entry_guards(header)?.get(&rhs).cloned();
        if let Some(guarded) = guarded
            && !signed
        {
            bound = Some(match bound {
                None => guarded,
                Some(bound) => ValueRange {
                    low: bound.low.max(guarded.low),
                    high: bound.high.min(guarded.high),
                },
            });
        }
        let Some(bound) = bound.filter(|bound| bound.low <= bound.high) else {
            return Ok(None);
        };
        let mut start = left.start.constant.to_bigint();
        let step = left.step.constant.to_bigint();
        if !signed {
            start = RecurrenceExpressions::unsigned(start, bits);
        }
        if predicate == Ne {
            // Goes on until the counter meets the bound; exact only with unit steps, which
            // cannot pass it.
            if step != BigInt::from(1) && step != BigInt::from(-1) {
                let distance = &bound.low - &start;
                if bound.low != bound.high || !(&distance % &step).is_zero() {
                    return Ok(None);
                }
                let count = distance.div_floor(&step);
                return Ok((count >= BigInt::zero()).then_some(count));
            }
            let a = (&bound.low - &start) * &step;
            let b = (&bound.high - &start) * &step;
            if a.clone().min(b.clone()) < BigInt::zero() {
                return Ok(None);
            }
            return Ok(Some(a.max(b)));
        }
        let rising = matches!(predicate, Slt | Sle | Ult | Ule);
        let falling = matches!(predicate, Sgt | Sge | Ugt | Uge);
        let inclusive = BigInt::from(u8::from(matches!(predicate, Sle | Ule | Sge | Uge)));
        let count = if rising && step > BigInt::zero() {
            let limit = &bound.high + &inclusive;
            -(&start - &limit).div_floor(&step)
        } else if falling && step < BigInt::zero() {
            let limit = &bound.low - &inclusive;
            -(&limit - &start).div_floor(&-&step)
        } else {
            return Ok(None);
        };
        let count = count.max(BigInt::zero());
        // The counter must not wrap on the way to the first value that fails the test, which a
        // step other than one may take past the bound.
        let end = &start + &count * &step;
        let span = ValueRange {
            low: start.clone().min(end.clone()),
            high: start.max(end),
        };
        Ok(span.fits(bits, signed).then_some(count))
    }
    /// The values `value` takes, read signed or unsigned, where they are known and do not wrap
    /// its width; within the loop of `header`, whose guards narrow opaque values (Python's
    /// `value_range` with a header).
    pub fn value_range(
        &mut self,
        header: BlockId,
        value: &Linear,
        signed: bool,
    ) -> Result<Option<ValueRange>, RecurrenceError> {
        self.check_header(header)?;
        self.linear_varies(header, value)?; // Includes ownership/function checks.
        self.entry_guards(header)?;
        crate::deep_stack::run(|| self.range(value, signed, Some(header)))
    }
    /// [`Self::value_range`] without guards (Python's `value_range` without a header).
    pub fn value_range_without_guards(
        &mut self,
        header: BlockId,
        value: &Linear,
        signed: bool,
    ) -> Result<Option<ValueRange>, RecurrenceError> {
        self.check_header(header)?;
        self.linear_varies(header, value)?;
        crate::deep_stack::run(|| self.range(value, signed, None))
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
    /// Python's `_range`: the range of a form under the guards of the loop of `guards`, none
    /// for no guards.
    fn range(
        &mut self,
        linear: &Linear,
        signed: bool,
        guards: Option<BlockId>,
    ) -> Result<Option<ValueRange>, RecurrenceError> {
        let bits = linear.bits;
        let constant = if !signed && linear.is_constant() {
            RecurrenceExpressions::unsigned(linear.constant.to_bigint(), bits)
        } else {
            linear.constant.to_bigint()
        };
        let mut range = ValueRange::point(constant);
        for (term, factor) in &linear.terms {
            let Some(known) = self.term_range(*term, signed, guards)? else {
                return Ok(None);
            };
            let factor = factor.to_bigint();
            let a = &known.low * &factor;
            let b = &known.high * &factor;
            range.low += a.clone().min(b.clone());
            range.high += a.max(b);
        }
        Ok(range.fits(bits, signed).then_some(range))
    }
    /// Python's `_term_range`: [`Self::compute_term_range`], remembered by term, reading and
    /// guards.
    fn term_range(
        &mut self,
        term: TermId,
        signed: bool,
        guards: Option<BlockId>,
    ) -> Result<Option<ValueRange>, RecurrenceError> {
        let key = (term.index, signed, guards);
        if let Some(known) = self.expressions.data.ranges.borrow().get(&key) {
            return Ok(known.clone());
        }
        let known = self.compute_term_range(term, signed, guards)?;
        self.expressions
            .data
            .ranges
            .borrow_mut()
            .insert(key, known.clone());
        Ok(known)
    }
    /// Python's `_compute_term_range`.
    fn compute_term_range(
        &mut self,
        term: TermId,
        signed: bool,
        guards: Option<BlockId>,
    ) -> Result<Option<ValueRange>, RecurrenceError> {
        Ok(match self.expressions.term(term)?.clone() {
            Term::Recurrence {
                header,
                start,
                step,
            } => {
                // A recurrence of a block that is no loop header any more has no count.
                let count = if self.loops.loop_for_header(header)?.is_some() {
                    self.backedge_count(header)?
                } else {
                    None
                };
                let start = self.range(&start, signed, guards)?;
                let step = self.range(&step, true, guards)?;
                let (Some(count), Some(start), Some(step)) = (count, start, step) else {
                    return Ok(None);
                };
                Some(ValueRange {
                    low: start.low.clone().min(&start.low + &step.low * &count),
                    high: start.high.clone().max(&start.high + &step.high * &count),
                })
            }
            Term::Extended {
                value,
                signed: extension_signed,
                plain,
                ..
            } => {
                let inner = if plain {
                    let Term::Value(source) = *self.expressions.term(value.terms[0].0)? else {
                        unreachable!("the extension of a value")
                    };
                    self.own_range(source, extension_signed, guards)?
                } else {
                    self.range(&value, extension_signed, guards)?
                };
                Some(inner.unwrap_or_else(|| ValueRange::full(value.bits, extension_signed)))
            }
            Term::MinMax {
                kind,
                bits,
                operands,
            } => self.min_max_range(kind, bits, &operands, signed, guards)?,
            Term::Product { bits, factors } => {
                let mut range = ValueRange::point(BigInt::from(1));
                for factor in &factors {
                    let known = match factor {
                        Factor::Sum(value) => self.range(value, signed, guards)?,
                        Factor::Term(term) => self.term_range(*term, signed, guards)?,
                    };
                    let Some(known) = known else {
                        return Ok(None);
                    };
                    range = range.product(&known);
                }
                range.fits(bits, signed).then_some(range)
            }
            Term::Quotient { numerator, divisor } => {
                let known = self
                    .range(&numerator, false, guards)?
                    .unwrap_or_else(|| ValueRange::full(numerator.bits, false));
                Some(ValueRange {
                    low: known.low.div_floor(&divisor),
                    high: known.high.div_floor(&divisor),
                })
            }
            Term::Value(value) => self.own_range(value, signed, guards)?,
        })
    }
    /// Python's `_own_range` of an opaque value under the guards of the loop of `guards`.
    fn own_range(
        &self,
        value: ValueId,
        signed: bool,
        guards: Option<BlockId>,
    ) -> Result<Option<ValueRange>, RecurrenceError> {
        let empty = Guards::default();
        let guards = guards.map_or(&empty, |header| &self.range_guards[&header]);
        self.expressions.own_range(value, signed, guards, 0)
    }
    /// Python's `_min_max_range`: the range of a minimum or maximum, from its operands' ranges
    /// in its own signedness; read the other way where it cannot be negative.
    fn min_max_range(
        &mut self,
        kind: MinMaxKind,
        bits: u32,
        operands: &[Linear],
        signed: bool,
        guards: Option<BlockId>,
    ) -> Result<Option<ValueRange>, RecurrenceError> {
        let own = kind.is_signed();
        let mut ranges = Vec::new();
        for operand in operands {
            ranges.push(
                self.range(operand, own, guards)?
                    .unwrap_or_else(|| ValueRange::full(bits, own)),
            );
        }
        let pick = |values: Vec<BigInt>| {
            if kind.is_maximum() {
                values.into_iter().max().unwrap()
            } else {
                values.into_iter().min().unwrap()
            }
        };
        let low = pick(ranges.iter().map(|known| known.low.clone()).collect());
        let high = pick(ranges.iter().map(|known| known.high.clone()).collect());
        if own == signed || low >= BigInt::zero() && high < BigInt::from(1) << (bits - 1) {
            return Ok(Some(ValueRange { low, high }));
        }
        Ok(None)
    }
    /// Python's `extend_linear`: `linear`, which does not wrap as `signed` says, extended to
    /// `bits`: a constant or single term extends itself, a recurrence of an enclosing loop its
    /// start and step, anything else as a whole.
    pub(super) fn extend_linear(
        &mut self,
        linear: &Linear,
        signed: bool,
        bits: u32,
    ) -> Result<Linear, RecurrenceError> {
        if linear.constant.is_zero()
            && let [(term, coefficient)] = linear.terms.as_slice()
            && coefficient.to_bigint() == BigInt::from(1)
            && let Term::Recurrence {
                header,
                start,
                step,
            } = self.expressions.term(*term)?.clone()
        {
            let step_range = self.range(&step, true, None)?;
            if step_range.is_some_and(|range| signed || range.low >= BigInt::zero()) {
                let start = self.extend_linear(&start, signed, bits)?;
                let step = self.extend_linear(&step, true, bits)?;
                return self.expressions.recurrence(header, &start, &step);
            }
        }
        self.expressions.extend_linear(linear, signed, bits)
    }
}
