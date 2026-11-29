//! Canonical enclosing-loop recurrences, using the native natural-loop forest.
use super::*;
use crate::hash::HashSet;
use crate::llvm_ir::ValueKind;

impl<'m> RecurrenceExpressions<'m> {
    /// Know the loops of `function`: terms taken over from a suspended analysis are asked
    /// about without a loop of theirs being named first.
    pub(super) fn ensure_function(&mut self, function: FunctionId) -> Result<(), RecurrenceError> {
        if !self.loop_forests.contains_key(&function) {
            self.loop_forests
                .insert(function, self.module.loop_info(function)?);
        }
        Ok(())
    }
    /// Know the loops of `function` from the graph `held` was taken from, which must not
    /// have changed since.
    pub(super) fn ensure_held_function(
        &mut self,
        held: &crate::llvm_ir::HeldGraph,
    ) -> Result<(), RecurrenceError> {
        if !self.loop_forests.contains_key(&held.function()) {
            self.loop_forests
                .insert(held.function(), self.module.held_loop_info(held)?);
        }
        Ok(())
    }
    fn ensure_loop(&mut self, header: BlockId) -> Result<(), RecurrenceError> {
        let function = self.module.block(header)?.parent;
        if !self.loop_forests.contains_key(&function) {
            self.loop_forests
                .insert(function, self.module.loop_info(function)?);
        }
        if self.loop_forests[&function]
            .loop_for_header(header)?
            .is_none()
        {
            return Err(RecurrenceError::InvalidLoop(header));
        }
        Ok(())
    }
    fn encloses(&self, outer: BlockId, inner: BlockId) -> Result<bool, RecurrenceError> {
        let function = self.module.block(outer)?.parent;
        if self.module.block(inner)?.parent != function {
            return Ok(false);
        }
        Ok(outer != inner
            && self.loop_forests[&function]
                .loop_for_header(outer)?
                .is_some_and(|natural| natural.contains(inner)))
    }
    pub(super) fn contains_recurrence(&self, form: &Linear) -> bool {
        form.terms
            .iter()
            .any(|(term, _)| matches!(self.data.terms[term.index], Term::Recurrence { .. }))
    }
    /// A recurrence is invariant only in a strictly nested loop. All other
    /// terms are checked through their complete expression DAG.
    pub fn invariant_in(&mut self, term: TermId, header: BlockId) -> Result<bool, RecurrenceError> {
        self.term(term)?;
        self.ensure_loop(header)?;
        self.invariant_term(term, header)
    }
    pub(super) fn invariant_term(
        &self,
        term: TermId,
        header: BlockId,
    ) -> Result<bool, RecurrenceError> {
        if let Some(&known) = self.data.invariant.borrow().get(&(term.index, header)) {
            return Ok(known);
        }
        let function = self.module.block(header)?.parent;
        let natural = self.loop_forests[&function]
            .loop_for_header(header)?
            .ok_or(RecurrenceError::InvalidLoop(header))?;
        let root = term;
        let mut pending = vec![term];
        let mut seen = HashSet::default();
        let mut invariant = true;
        while let Some(term) = pending.pop() {
            if !seen.insert(term) {
                continue;
            }
            match self.term(term)? {
                Term::Value(value) => {
                    if self
                        .module
                        .value_function(*value)?
                        .is_some_and(|f| f != function)
                    {
                        return Err(IrError::CrossFunction.into());
                    }
                    if let ValueKind::Instruction(id) = self.module.value(*value)?.kind {
                        invariant &= !natural.contains(self.module.instruction(id)?.parent);
                    }
                }
                Term::Recurrence { header: outer, .. } => {
                    if self.module.block(*outer)?.parent != function {
                        return Err(IrError::CrossFunction.into());
                    }
                    invariant &= self.encloses(*outer, header)?;
                }
                Term::Extended { value, .. } => {
                    pending.extend(value.terms.iter().map(|(term, _)| *term));
                }
                Term::Quotient { numerator, .. } => {
                    pending.extend(numerator.terms.iter().map(|(term, _)| *term));
                }
                Term::MinMax { operands, .. } => {
                    for operand in operands {
                        pending.extend(operand.terms.iter().map(|(term, _)| *term));
                    }
                }
                Term::Product { factors, .. } => {
                    for factor in factors {
                        match factor {
                            Factor::Term(term) => pending.push(*term),
                            Factor::Sum(value) => {
                                pending.extend(value.terms.iter().map(|(term, _)| *term));
                            }
                        }
                    }
                }
            }
        }
        self.data
            .invariant
            .borrow_mut()
            .insert((root.index, header), invariant);
        Ok(invariant)
    }
    /// `{start,+,step}` evaluated at this loop's current iteration. A zero
    /// step collapses to the start. Widths and context ownership must agree.
    pub fn recurrence(
        &mut self,
        header: BlockId,
        start: &Linear,
        step: &Linear,
    ) -> Result<Linear, RecurrenceError> {
        self.check(start)?;
        self.check(step)?;
        if start.bits != step.bits {
            return Err(RecurrenceError::WidthMismatch {
                left: start.bits,
                right: step.bits,
            });
        }
        self.ensure_loop(header)?;
        // Scope validation must not be skipped by a zero-step shortcut. Visit
        // both roots even when their values are not invariant in this loop.
        let mut invariant = true;
        for (term, _) in start.terms.iter().chain(&step.terms) {
            invariant &= self.invariant_term(*term, header)?;
        }
        if !invariant {
            return Err(RecurrenceError::VariantRecurrence(header));
        }
        if step.is_zero() {
            return Ok(start.clone());
        }
        let term = self.intern(
            Term::Recurrence {
                header,
                start: start.clone(),
                step: step.clone(),
            },
            start.bits,
        );
        self.linear(start.bits, BigInt::zero(), [(term, BigInt::from(1))])
    }
    pub(super) fn normalize_recurrences(
        &mut self,
        bits: u32,
        mut constant: BigInt,
        terms: Vec<(TermId, BigInt)>,
    ) -> Result<(BigInt, Vec<(TermId, BigInt)>), RecurrenceError> {
        if !terms
            .iter()
            .any(|(term, _)| matches!(self.data.terms[term.index], Term::Recurrence { .. }))
        {
            return Ok((constant, terms));
        }
        let mut recs: Vec<(BlockId, Linear, Linear)> = Vec::new();
        let mut rest = Vec::new();
        for (term, factor) in terms {
            let (header, start, step) = match self.term(term)? {
                Term::Recurrence {
                    header,
                    start,
                    step,
                } => (*header, start.clone(), step.clone()),
                _ => {
                    rest.push((term, factor));
                    continue;
                }
            };
            if Self::normalized(factor.clone(), bits).is_zero() {
                continue;
            }
            let start = self.truncate(&start, bits)?;
            let step = self.truncate(&step, bits)?;
            let start = self.scale(&start, factor.clone())?;
            let step = self.scale(&step, factor)?;
            if let Some((_, previous_start, previous_step)) =
                recs.iter_mut().find(|(h, _, _)| *h == header)
            {
                *previous_start = self.add(previous_start, &start, 1)?;
                *previous_step = self.add(previous_step, &step, 1)?;
            } else {
                recs.push((header, start, step));
            }
        }
        if recs.is_empty() {
            return Ok((constant, rest));
        }
        if recs.iter().any(|(_, _, step)| step.is_zero()) {
            for (header, start, step) in recs {
                if step.is_zero() {
                    constant += start.constant.to_bigint();
                    rest.extend(
                        start
                            .terms
                            .into_iter()
                            .map(|(term, coefficient)| (term, coefficient.to_bigint())),
                    );
                } else {
                    let term = self.intern(
                        Term::Recurrence {
                            header,
                            start,
                            step,
                        },
                        bits,
                    );
                    rest.push((term, BigInt::from(1)));
                }
            }
            let normalized = self.linear(bits, constant, rest)?;
            return Ok((
                normalized.constant.to_bigint(),
                normalized
                    .terms
                    .into_iter()
                    .map(|(t, c)| (t, c.to_bigint()))
                    .collect(),
            ));
        }
        // A resumed expansion context retains term IDs but rebuilds its
        // module-borrowing loop cache lazily.
        for (header, _, _) in &recs {
            self.ensure_loop(*header)?;
        }
        let inner_index = recs
            .iter()
            .enumerate()
            .max_by_key(|(_, (header, _, _))| {
                let f = self.module.block(*header).expect("validated header").parent;
                self.loop_forests[&f]
                    .loop_for_header(*header)
                    .unwrap()
                    .unwrap()
                    .depth()
            })
            .unwrap()
            .0;
        let (inner, start, step) = recs.remove(inner_index);
        let mut folded: Vec<_> = start
            .terms
            .iter()
            .map(|(term, coefficient)| (*term, coefficient.to_bigint()))
            .collect();
        for (header, start, step) in recs {
            let term = self.intern(
                Term::Recurrence {
                    header,
                    start,
                    step,
                },
                bits,
            );
            if self.encloses(header, inner)? {
                folded.push((term, BigInt::from(1)));
            } else {
                rest.push((term, BigInt::from(1)));
            }
        }
        let mut remaining = Vec::new();
        for (term, factor) in rest {
            if !matches!(self.term(term)?, Term::Recurrence { .. })
                && self.invariant_term(term, inner)?
            {
                folded.push((term, factor));
            } else {
                remaining.push((term, factor));
            }
        }
        let start = self.linear(bits, start.constant.to_bigint() + constant, folded)?;
        let term = self.intern(
            Term::Recurrence {
                header: inner,
                start,
                step,
            },
            bits,
        );
        remaining.push((term, BigInt::from(1)));
        Ok((BigInt::zero(), remaining))
    }
    pub(super) fn multiply_recurrence(
        &mut self,
        a: &Linear,
        b: &Linear,
    ) -> Result<Option<Linear>, RecurrenceError> {
        let (a, b) = if self.contains_recurrence(b) {
            (b, a)
        } else {
            (a, b)
        };
        if !a.constant.is_zero() || a.terms.len() != 1 || self.contains_recurrence(b) {
            return Ok(None);
        }
        let Term::Recurrence {
            header,
            start,
            step,
        } = self.term(a.terms[0].0)?.clone()
        else {
            return Ok(None);
        };
        for (term, _) in &b.terms {
            if !self.invariant_term(*term, header)? {
                return Ok(None);
            }
        }
        // Canonical recurrences have coefficient one (except at width one,
        // where the signed encoding of one is -1, the same modular value).
        let start = self.multiply(&start, b)?;
        let step = self.multiply(&step, b)?;
        self.recurrence(header, &start, &step).map(Some)
    }
}
