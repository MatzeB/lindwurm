//! Python's `_phi`, `_merge` and `_shifted`: phis, with the phi standing for itself while
//! the values it takes on are described.
use super::*;

impl LoopRecurrences<'_> {
    /// Whether `term` is a term that stands for a phi under analysis (Python's `term in
    /// pending.values()`).
    fn is_pending(&self, header: BlockId, term: TermId) -> Result<bool, RecurrenceError> {
        let Some(state) = self.analyses.get(&header) else {
            return Ok(false);
        };
        for pending in state.pending.values() {
            if self.is(term, *pending)? {
                return Ok(true);
            }
        }
        Ok(false)
    }
    /// Whether `term` is `pending` (Python's `==` of a term and a pending entry).
    fn is(&self, term: TermId, pending: Pending) -> Result<bool, RecurrenceError> {
        Ok(match pending {
            Pending::Term(own) => term == own,
            Pending::Value(value) => *self.expressions.term(term)? == Term::Value(value),
        })
    }
    /// Make the phi of `key` stand for itself until [`Self::end_pending`], which takes the list
    /// of provisional descriptions that this returns (Python's `_begin`).
    fn begin_pending(
        &mut self,
        header: BlockId,
        key: Key,
        itself: &Expression,
    ) -> Result<Vec<Key>, RecurrenceError> {
        let pending = match (itself.base, key.1) {
            (Some(_), _) | (None, None) => Pending::Value(key.0),
            (None, Some(_)) => Pending::Term(itself.start.terms[0].0),
        };
        let bit = Reads::CUT_SHORT + 1 + self.pending_depth;
        self.pending_depth += 1;
        let state = self.state(header);
        state.pending.insert(key, pending);
        state.pending_bits.insert(key, bit);
        Ok(std::mem::take(&mut state.provisional))
    }
    /// Forget the descriptions that read the phi while it stood for itself, and those that rest
    /// on a cut or on a phi of another loop under analysis (Python's `_end`). The others stay,
    /// for the analyses around this one to judge: a sum in a chain of nested merges is an
    /// operand at each level, and would be described twice as often at every further level.
    fn end_pending(&mut self, header: BlockId, key: Key, outer: Vec<Key>) {
        self.pending_depth -= 1;
        let state = self.analyses.entry(header).or_default();
        state.pending.remove(&key);
        let bit = state.pending_bits.remove(&key).expect("a pending phi");
        self.reads.remove(bit);
        let mut keep = Reads::default();
        for &bit in state.pending_bits.values() {
            keep.insert(bit);
        }
        for provisional in std::mem::replace(&mut state.provisional, outer) {
            if state
                .reads
                .get(&provisional)
                .is_some_and(|reads| !reads.is_subset(&keep))
            {
                state.reads.remove(&provisional);
                state.cache.remove(&provisional);
            } else if !state.pending.is_empty() {
                state.provisional.push(provisional);
            }
        }
    }
    /// Python's `_phi`: a header phi `{start,+,step}`, where the values on entry agree and each
    /// back edge adds the same invariant step. Another phi is what all its incoming values are.
    pub(super) fn phi(
        &mut self,
        header: BlockId,
        phi: ValueId,
        id: InstructionId,
        extension: Option<Extension>,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let instruction = self.expressions.module.instruction(id)?;
        if instruction.parent != header {
            return self.merge(header, phi, id, extension);
        }
        let ty = match extension {
            None => self.expressions.module.value_type(phi)?.clone(),
            Some(extension) => Type::Integer(extension.bits),
        };
        let natural = self.loops.loop_for_header(header)?.unwrap();
        let mut entry = Vec::new();
        let mut back = Vec::new();
        for incoming in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
            let value = self.input(incoming.value)?;
            let ValueKind::Block(block) = self
                .expressions
                .module
                .value(self.input(incoming.predecessor)?)?
                .kind
            else {
                return Err(IrError::InvalidPhi.into());
            };
            if natural.contains(block) {
                back.push(value);
            } else {
                entry.push(value);
            }
        }
        if entry.is_empty() || back.is_empty() {
            return Ok(None);
        }
        let first = entry[0];
        for &other in &entry[1..] {
            if !self.same_value(other, first)? {
                return Ok(None);
            }
        }
        let start = self.describe_key(header, first, extension)?;
        let Some(start) = start.filter(Expression::has_zero_step) else {
            return Ok(None);
        };
        let key = (phi, extension);
        let itself = self.term_expression(phi, extension)?;
        let outer = self.begin_pending(header, key, &itself)?;
        let result = self.phi_steps(header, extension, &ty, &start, &itself, &back);
        self.end_pending(header, key, outer);
        result
    }
    /// The loop of Python's `_phi` over the back-edge values, while the phi stands for itself.
    fn phi_steps(
        &mut self,
        header: BlockId,
        extension: Option<Extension>,
        ty: &Type,
        start: &Expression,
        itself: &Expression,
        back: &[ValueId],
    ) -> Result<Option<Expression>, RecurrenceError> {
        let mut step: Option<Linear> = None;
        for &value in back {
            let Some(update) = self.describe_key(header, value, extension)? else {
                return Ok(None);
            };
            let difference = self.combine(ty.clone(), &update, itself, -1)?;
            // Neither this phi nor another under analysis may remain.
            let settled = match &difference {
                Some(difference) if difference.has_zero_step() && difference.base.is_none() => {
                    let mut pending = false;
                    for (term, _) in &difference.start.terms {
                        pending |= self.is_pending(header, *term)?;
                        if pending {
                            break;
                        }
                    }
                    !pending && !self.linear_varies(header, &difference.start)?
                }
                _ => false,
            };
            if !settled {
                if back.len() == 1 {
                    return self.shifted(header, ty, start, &update);
                }
                return Ok(None);
            }
            let difference = difference.expect("a settled difference");
            if step.as_ref().is_some_and(|step| *step != difference.start) {
                return Ok(None);
            }
            step = Some(difference.start);
        }
        Ok(Some(Expression {
            ty: ty.clone(),
            start: start.start.clone(),
            step: step.expect("a back edge"),
            base: start.base,
        }))
    }
    /// Python's `_merge`: a phi that is no header phi of this loop, where its incoming values
    /// all have the same description that does not go through the phi itself.
    pub(super) fn merge(
        &mut self,
        header: BlockId,
        phi: ValueId,
        id: InstructionId,
        extension: Option<Extension>,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let instruction = self.expressions.module.instruction(id)?;
        if self.loops.loop_for_header(instruction.parent)?.is_some() {
            // The header phi of another loop.
            return Ok(None);
        }
        let mut incoming = Vec::new();
        for edge in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
            let value = self.input(edge.value)?;
            if value != phi {
                incoming.push(value);
            }
        }
        if incoming.is_empty() {
            return Ok(None);
        }
        let key = (phi, extension);
        let itself = self.term_expression(phi, extension)?;
        let outer = self.begin_pending(header, key, &itself)?;
        let result = self.merge_incoming(header, key, &incoming);
        self.end_pending(header, key, outer);
        result
    }
    /// The loop of Python's `_merge` over the incoming values, while the phi stands for itself.
    fn merge_incoming(
        &mut self,
        header: BlockId,
        key: Key,
        incoming: &[ValueId],
    ) -> Result<Option<Expression>, RecurrenceError> {
        let mut first: Option<Expression> = None;
        for &value in incoming {
            let described = self.describe_key(header, value, key.1)?;
            let Some(described) = described else {
                return Ok(None);
            };
            if first.as_ref().is_some_and(|first| *first != described) {
                return Ok(None);
            }
            let own = self.state(header).pending[&key];
            if matches!(own, Pending::Value(own) if described.base == Some(own))
                || self.mentions(&described.start, own)?
                || self.mentions(&described.step, own)?
            {
                return Ok(None);
            }
            first = Some(described);
        }
        Ok(first)
    }
    /// Python's `_shifted`: a phi that takes on another recurrence of the loop one iteration
    /// late, `{s,+,x}` where the other one is `{s + x,+,x}` and `s` the value on entry.
    fn shifted(
        &mut self,
        header: BlockId,
        ty: &Type,
        start: &Expression,
        update: &Expression,
    ) -> Result<Option<Expression>, RecurrenceError> {
        if update.has_zero_step() || update.base != start.base {
            return Ok(None);
        }
        // Not where `s` may be poison through a value the other's start does not read: the
        // phi reads the other's start in the second iteration, defined where `s` is poison,
        // and `{s,+,x}` stays poison there (`s = %x` and `{0,+,-%x}`). SCEV shifts regardless.
        let update_inputs =
            crate::llvm_analysis::poison::poison_inputs(&self.expressions, &update.start, true)?;
        for input in
            crate::llvm_analysis::poison::poison_inputs(&self.expressions, &start.start, false)?
        {
            if !update_inputs.contains(&input) {
                return Ok(None);
            }
        }
        for linear in [&update.start, &update.step] {
            for (term, _) in &linear.terms {
                if self.is_pending(header, *term)? {
                    return Ok(None);
                }
            }
        }
        if self.expressions.add(&update.start, &update.step, -1)? != start.start {
            return Ok(None);
        }
        Ok(Some(Expression {
            ty: ty.clone(),
            start: start.start.clone(),
            step: update.step.clone(),
            base: start.base,
        }))
    }
    /// Python's `_mentions`: whether `wanted` occurs in `linear`, nested in other terms too.
    fn mentions(&self, linear: &Linear, wanted: Pending) -> Result<bool, RecurrenceError> {
        let mut pending: Vec<_> = linear.terms.iter().map(|(term, _)| *term).collect();
        let mut seen = HashSet::default();
        while let Some(term) = pending.pop() {
            if !seen.insert(term) {
                continue;
            }
            if self.is(term, wanted)? {
                return Ok(true);
            }
            match self.expressions.term(term)? {
                Term::Value(_) => {}
                Term::Recurrence { start, step, .. } => {
                    pending.extend(start.terms.iter().chain(&step.terms).map(|(term, _)| *term));
                }
                Term::MinMax { operands, .. } => {
                    for operand in operands {
                        pending.extend(operand.terms.iter().map(|(term, _)| *term));
                    }
                }
                Term::Quotient { numerator, .. } => {
                    pending.extend(numerator.terms.iter().map(|(term, _)| *term))
                }
                Term::Product { factors, .. } => {
                    for factor in factors {
                        match factor {
                            Factor::Term(term) => pending.push(*term),
                            Factor::Sum(value) => {
                                pending.extend(value.terms.iter().map(|(term, _)| *term))
                            }
                        }
                    }
                }
                Term::Extended { value, .. } => {
                    pending.extend(value.terms.iter().map(|(term, _)| *term))
                }
            }
        }
        Ok(false)
    }
}
