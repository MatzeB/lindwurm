//! Python's `LoopRecurrences` and `Recurrences`: the descriptions of the values of a
//! function's loops, computed on demand, function by function as Python has them.
//!
//! [`LoopRecurrences`] is Python's manager: the terms and their order, the backedge counts,
//! guards and ranges. The state of one loop's `Recurrences` (its cache, the phis under
//! analysis and the descriptions resting on them, the nesting of computations) is a
//! [`Recurrences`] per header; its methods take the header. A method here carries the name
//! of the Python method it ports, without the underscore.
use super::*;
use crate::hash::HashSet;
use crate::llvm_ir::{
    Constant, FunctionId, IcmpPredicate, InstructionId, InstructionOperands, IntegerConstantFold,
    LoopInfo, Opcode, OperandId, ValueKind,
};
use num_integer::Integer;
use num_traits::ToPrimitive;
use smallvec::SmallVec;
use std::cell::RefCell;
mod arithmetic;
mod extensions;
mod phis;
mod ranges;

/// `base + start + iteration * step`, modulo the scalar width. A pointer
/// base is separate from its integer offset. No termination/no-wrap is implied.
/// describe_any may retain opaque current-iteration terms in the start/step;
/// describe filters those out using has_variant_terms.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct Expression {
    pub ty: Type,
    pub start: Linear,
    pub step: Linear,
    pub base: Option<ValueId>,
}
impl Expression {
    /// No modeled progression; opaque terms may still vary within the loop.
    /// Use LoopRecurrences::is_loop_invariant for a proven invariant.
    pub fn has_zero_step(&self) -> bool {
        self.step.is_zero()
    }
    pub fn is_constant(&self) -> bool {
        self.base.is_none() && self.has_zero_step() && self.start.is_constant()
    }
}

/// How a value is read: extended to `bits`, signed or not (Python's `_Extension`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
struct Extension {
    signed: bool,
    bits: u32,
}
/// A description: a value, read as it is or extended.
type Key = (ValueId, Option<Extension>);

/// How many computations of one description may be under way at a time (Python's
/// `_MAX_NESTING`).
const MAX_NESTING: usize = 8;

/// The term that stands for a phi under analysis (Python's `_pending` values): the phi
/// itself, or the extension of it.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Pending {
    Value(ValueId),
    Term(TermId),
}

/// Which phis under analysis a description read, itself or through a cached one: a bit for each
/// by its depth, and [`Reads::CUT_SHORT`]. Python has them in an `int`; a chain of merges nests
/// as deep as it is long, so a word is not enough.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
struct Reads(SmallVec<[u64; 2]>);
impl Reads {
    /// The bit of a description that rests on one cut short by [`MAX_NESTING`]; the phis have
    /// the bits above it.
    const CUT_SHORT: usize = 0;

    fn is_empty(&self) -> bool {
        self.0.iter().all(|&word| word == 0)
    }
    fn insert(&mut self, bit: usize) {
        if bit / 64 >= self.0.len() {
            self.0.resize(bit / 64 + 1, 0);
        }
        self.0[bit / 64] |= 1 << (bit % 64);
    }
    fn remove(&mut self, bit: usize) {
        if let Some(word) = self.0.get_mut(bit / 64) {
            *word &= !(1 << (bit % 64));
        }
    }
    fn add(&mut self, other: &Reads) {
        if other.0.len() > self.0.len() {
            self.0.resize(other.0.len(), 0);
        }
        for (word, other) in self.0.iter_mut().zip(&other.0) {
            *word |= other;
        }
    }
    fn is_subset(&self, other: &Reads) -> bool {
        self.0
            .iter()
            .enumerate()
            .all(|(index, word)| word & !other.0.get(index).copied().unwrap_or(0) == 0)
    }
}

/// The state of one loop's analysis (Python's `Recurrences`, without its header and blocks).
#[derive(Default)]
pub(super) struct Recurrences {
    cache: HashMap<Key, Option<Expression>>,
    /// Phis being analysed, as the terms that stand for them meanwhile, and their bits; the
    /// cache entries made since, and which phis under analysis those have read.
    pending: HashMap<Key, Pending>,
    pending_bits: HashMap<Key, usize>,
    provisional: Vec<Key>,
    reads: HashMap<Key, Reads>,
    /// How many computations of each description are under way, how often one was cut short
    /// ([`MAX_NESTING`]), and every cache entry in the order it was made.
    computing: HashMap<Key, usize>,
    cut_short: usize,
    made: Vec<Key>,
}

/// Python's `LoopRecurrences`: the analyses of the loops of a function, with one order of
/// terms. The immutable module borrow keeps the descriptions valid until it is suspended.
pub struct LoopRecurrences<'m> {
    expressions: RecurrenceExpressions<'m>,
    loops: LoopInfo<'m>,
    analyses: HashMap<BlockId, Recurrences>,
    range_guards: HashMap<BlockId, super::ranges::Guards>,
    range_counts: super::ranges::Counts,
    /// [`Self::invariant_in`] by term and loop.
    invariant: RefCell<HashMap<(TermId, BlockId), bool>>,
    /// The phis under analysis in all loops nest: each has the bit of its depth. `reads` are
    /// the bits of those that the description being computed has read.
    pending_depth: usize,
    reads: Reads,
    /// How many descriptions were computed.
    #[cfg(test)]
    computed: usize,
}
/// The cached descriptions of a [`LoopRecurrences`], without its terms.
#[derive(Default)]
pub struct RecurrenceCaches {
    analyses: HashMap<BlockId, Recurrences>,
    range_guards: HashMap<BlockId, super::ranges::Guards>,
    range_counts: super::ranges::Counts,
    invariant: HashMap<(TermId, BlockId), bool>,
}
/// A suspended [`LoopRecurrences`]: its terms and caches, with no borrow of the module.
pub struct RecurrenceState {
    data: ExpressionData,
    caches: RecurrenceCaches,
    /// The graph of the loops, while the function's graph has not changed: Python's
    /// `LoopRecurrences` keeps its loops through the plan, and strength reduction makes them
    /// anew only where it splits an edge ([`Self::forget_graph`]).
    graph: Option<crate::llvm_ir::HeldGraph>,
}
impl RecurrenceState {
    pub fn new(data: ExpressionData, caches: RecurrenceCaches) -> Self {
        Self {
            data,
            caches,
            graph: None,
        }
    }
    /// The function's graph changes: the loops are found again when the analysis resumes.
    pub fn forget_graph(&mut self) {
        self.graph = None;
    }
}
impl<'m> LoopRecurrences<'m> {
    pub fn new(
        module: &'m Module,
        function: FunctionId,
        layout: &'m DataLayout,
    ) -> Result<Self, RecurrenceError> {
        Ok(Self {
            expressions: RecurrenceExpressions::new(module, layout),
            loops: module.loop_info(function)?,
            analyses: HashMap::default(),
            range_guards: HashMap::default(),
            range_counts: HashMap::default(),
            invariant: RefCell::default(),
            pending_depth: 0,
            reads: Reads::default(),
            #[cfg(test)]
            computed: 0,
        })
    }
    /// Take the analysis up again where [`Self::suspend`] left it: the terms and every cached
    /// description stay, as Python's `Recurrences` keeps them while the function changes under
    /// it. A description made before a change is not made again. The loops are those of the
    /// function as it is now: those of the suspended analysis while its graph is held.
    pub fn resume(
        module: &'m Module,
        function: FunctionId,
        layout: &'m DataLayout,
        state: RecurrenceState,
    ) -> Result<Self, RecurrenceError> {
        let mut expressions = RecurrenceExpressions::for_expansion(module, layout, state.data);
        let loops = match state.graph.filter(|held| held.function() == function) {
            Some(held) => {
                expressions.ensure_held_function(&held)?;
                module.held_loop_info(&held)?
            }
            None => {
                expressions.ensure_function(function)?;
                module.loop_info(function)?
            }
        };
        Ok(Self {
            expressions,
            loops,
            analyses: state.caches.analyses,
            range_guards: state.caches.range_guards,
            range_counts: state.caches.range_counts,
            invariant: RefCell::new(state.caches.invariant),
            pending_depth: 0,
            reads: Reads::default(),
            #[cfg(test)]
            computed: 0,
        })
    }
    /// Release the module so that it can change, keeping the terms and the caches.
    pub fn suspend(mut self) -> RecurrenceState {
        let caches = self.take_caches();
        let graph = Some(self.loops.hold());
        RecurrenceState {
            data: self.expressions.into_data(),
            caches,
            graph,
        }
    }
    /// The caches alone, for a caller that hands the terms on (`into_data`).
    pub fn take_caches(&mut self) -> RecurrenceCaches {
        RecurrenceCaches {
            analyses: std::mem::take(&mut self.analyses),
            range_guards: std::mem::take(&mut self.range_guards),
            range_counts: std::mem::take(&mut self.range_counts),
            invariant: self.invariant.take(),
        }
    }
    /// The immutable graph underlying these descriptions.
    pub fn module(&self) -> &'m Module {
        self.expressions.module
    }
    pub fn function(&self) -> FunctionId {
        self.loops.function()
    }
    pub fn loop_info(&self) -> &LoopInfo<'m> {
        &self.loops
    }
    /// Share normalized sums for one walk over unchanged IR.
    pub(crate) fn memoize_additions<T>(&mut self, walk: impl FnOnce(&mut Self) -> T) -> T {
        let previous = self.expressions.additions.replace(HashMap::default());
        let result = walk(self);
        self.expressions.additions = previous;
        result
    }

    /// Extend the shared algebra without changing cached descriptions or IR.
    pub fn expressions_mut(&mut self) -> &mut RecurrenceExpressions<'m> {
        &mut self.expressions
    }
    pub fn expressions(&self) -> &RecurrenceExpressions<'m> {
        &self.expressions
    }
    pub fn into_data(self) -> ExpressionData {
        self.expressions.into_data()
    }
    fn check_header(&self, header: BlockId) -> Result<(), RecurrenceError> {
        if self.loops.loop_for_header(header)?.is_none() {
            return Err(RecurrenceError::InvalidLoop(header));
        }
        Ok(())
    }
    fn state(&mut self, header: BlockId) -> &mut Recurrences {
        self.analyses.entry(header).or_default()
    }
    /// Whether `value` is computed in the loop of `header` (Python's `is_invariant_value`,
    /// negated).
    fn local(&self, header: BlockId, value: ValueId) -> Result<bool, RecurrenceError> {
        if self
            .expressions
            .module
            .value_function(value)?
            .is_some_and(|function| function != self.loops.function())
        {
            return Err(IrError::CrossFunction.into());
        }
        Ok(match self.expressions.module.value(value)?.kind {
            ValueKind::Instruction(id) => self
                .loops
                .loop_for_header(header)?
                .unwrap()
                .contains(self.expressions.module.instruction(id)?.parent),
            _ => false,
        })
    }
    /// Whether the loop of header `outer` contains that of `inner` (Python's `encloses`).
    fn encloses(&self, outer: BlockId, inner: BlockId) -> Result<bool, RecurrenceError> {
        Ok(outer != inner
            && self
                .loops
                .loop_for_header(outer)?
                .is_some_and(|natural| natural.contains(inner)))
    }
    fn linear_varies(&self, header: BlockId, form: &Linear) -> Result<bool, RecurrenceError> {
        self.expressions.check(form)?;
        Ok(!self.terms_invariant(header, form)?)
    }
    fn terms_invariant(&self, header: BlockId, form: &Linear) -> Result<bool, RecurrenceError> {
        for (term, _) in &form.terms {
            if !self.invariant_in(*term, header)? {
                return Ok(false);
            }
        }
        Ok(true)
    }
    /// Whether `term` has one value throughout the loop of `header` (Python's `invariant_in`).
    /// The answer is kept with the descriptions: a cached one may read an instruction that was
    /// deleted since, whose place nothing tells any more.
    fn invariant_in(&self, term: TermId, header: BlockId) -> Result<bool, RecurrenceError> {
        enum Work {
            Visit(TermId),
            Finish(TermId),
        }
        use Work::{Finish, Visit};
        let mut pending = SmallVec::<[Work; 8]>::new();
        pending.push(Visit(term));
        let mut invariant = true;
        while let Some(work) = pending.pop() {
            // All composite terms are conjunctions. Once a child varies, skip the
            // remaining siblings and finish only its open ancestors, all false.
            let term = match work {
                Finish(term) => {
                    self.invariant
                        .borrow_mut()
                        .insert((term, header), invariant);
                    continue;
                }
                Visit(_) if !invariant => continue,
                Visit(term) => term,
            };
            if let Some(&known) = self.invariant.borrow().get(&(term, header)) {
                invariant = known;
                continue;
            }
            // Schedule in reverse so lookup, errors and cache writes keep DFS order.
            pending.push(Finish(term));
            let children = |pending: &mut SmallVec<[Work; 8]>, form: &Linear| {
                pending.extend(form.terms.iter().rev().map(|&(id, _)| Visit(id)));
            };
            match self.expressions.term(term)? {
                Term::Value(value) => invariant = !self.local(header, *value)?,
                Term::Recurrence { header: outer, .. } => {
                    invariant = self.encloses(*outer, header)?
                }
                Term::MinMax { operands, .. } => {
                    for form in operands.iter().rev() {
                        children(&mut pending, form);
                    }
                }
                Term::Quotient {
                    numerator: value, ..
                }
                | Term::Extended { value, .. } => {
                    children(&mut pending, value);
                }
                Term::Product { factors, .. } => {
                    for factor in factors.iter().rev() {
                        match factor {
                            Factor::Term(id) => pending.push(Visit(*id)),
                            Factor::Sum(value) => children(&mut pending, value),
                        }
                    }
                }
            }
        }
        Ok(invariant)
    }
    /// Whether `expression` adds values that vary in the loop, other than by its step
    /// (Python's `varies`).
    pub fn has_variant_terms(
        &self,
        header: BlockId,
        expression: &Expression,
    ) -> Result<bool, RecurrenceError> {
        self.check_header(header)?;
        self.expressions.check(&expression.start)?;
        self.expressions.check(&expression.step)?;
        let base_varies = match expression.base {
            Some(base) => self.local(header, base)?,
            None => false,
        };
        let start_varies = self.linear_varies(header, &expression.start)?;
        let step_varies = self.linear_varies(header, &expression.step)?;
        Ok(base_varies || start_varies || step_varies)
    }
    /// The checks of [`Self::has_variant_terms`] without its walk of the terms: the loop, the
    /// arena of the start and the step, and the function of the base.
    pub fn check_expression(
        &self,
        header: BlockId,
        expression: &Expression,
    ) -> Result<(), RecurrenceError> {
        self.check_header(header)?;
        self.expressions.check(&expression.start)?;
        self.expressions.check(&expression.step)?;
        if let Some(base) = expression.base {
            self.local(header, base)?;
        }
        Ok(())
    }
    /// True only when the step is zero and no opaque term varies in the loop.
    pub fn is_loop_invariant(
        &self,
        header: BlockId,
        expression: &Expression,
    ) -> Result<bool, RecurrenceError> {
        let variant = self.has_variant_terms(header, expression)?;
        Ok(expression.has_zero_step() && !variant)
    }
    /// `value` as a recurrence of the loop, or None; None as well where it adds values that
    /// vary in the loop (Python's `describe`).
    pub fn describe(
        &mut self,
        header: BlockId,
        value: ValueId,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let result = self.describe_any(header, value)?;
        match result {
            Some(result) if !self.has_variant_terms(header, &result)? => Ok(Some(result)),
            _ => Ok(None),
        }
    }
    /// `value` as SCEV sees it, with the values computed in the loop that are no recurrence
    /// as terms of their own (Python's `describe_any`).
    pub fn describe_any(
        &mut self,
        header: BlockId,
        value: ValueId,
    ) -> Result<Option<Expression>, RecurrenceError> {
        self.check_header(header)?;
        self.local(header, value)?; // Validate function ownership.
        crate::deep_stack::run(|| self.describe_key(header, value, None))
    }

    // The analysis of one loop (Python's `Recurrences`).

    /// Python's `_describe`: the cached description of `value` read with `extension`, made
    /// where there is none.
    fn describe_key(
        &mut self,
        header: BlockId,
        value: ValueId,
        extension: Option<Extension>,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let key = (value, extension);
        let state = self.analyses.entry(header).or_default();
        if let Some(known) = state.cache.get(&key) {
            if let Some(reads) = state.reads.get(&key) {
                self.reads.add(reads);
            }
            return Ok(known.clone());
        }
        if extension.is_none()
            && let Some(id) = self.instruction_of(value)?
            && self.opcode(id)? != Opcode::Phi
        {
            self.warm_up(header, value)?;
        }
        if let Some(&bit) = self.state(header).pending_bits.get(&key) {
            // A phi being analysed stands for itself for now.
            self.reads.insert(bit);
            return self.term_expression(value, extension).map(Some);
        }
        let state = self.state(header);
        let nesting = state.computing.get(&key).copied().unwrap_or(0);
        if nesting >= MAX_NESTING {
            // Describing the value needs its description again and again: as SCEV does with a
            // cycle, take it as unknown, a term of its own, which is never wrong.
            state.cut_short += 1;
            self.reads.insert(Reads::CUT_SHORT);
            return self.term_expression(value, extension).map(Some);
        }
        state.computing.insert(key, nesting + 1);
        let (cut_short, made) = (state.cut_short, state.made.len());
        let outer_reads = std::mem::take(&mut self.reads);
        #[cfg(test)]
        {
            self.computed += 1;
        }
        let result = self.compute(header, value, extension);
        let reads = std::mem::replace(&mut self.reads, outer_reads);
        self.reads.add(&reads);
        let state = self.state(header);
        if nesting != 0 {
            state.computing.insert(key, nesting);
        } else {
            state.computing.remove(&key);
        }
        let result = result?;
        if state.cut_short != cut_short {
            // What was described meanwhile may rest on the unknown term; it is described
            // again when asked.
            for entry in state.made.drain(made..) {
                state.cache.remove(&entry);
                state.reads.remove(&entry);
            }
        }
        state.cache.insert(key, result.clone());
        state.made.push(key);
        if !state.pending.is_empty() && !reads.is_empty() {
            // One that read no phi under analysis stays, whatever they become.
            state.provisional.push(key);
            state.reads.insert(key, reads);
        }
        Ok(result)
    }
    /// Python's `_warm_up`: describe the operands of `value` bottom-up, so that long chains
    /// of them do not recurse deeply. Phis are left out.
    fn warm_up(&mut self, header: BlockId, value: ValueId) -> Result<(), RecurrenceError> {
        let module = self.expressions.module;
        let mut stack = vec![(value, false)];
        let mut seen = HashSet::from_iter([value]);
        while let Some((current, expanded)) = stack.pop() {
            if expanded {
                if current != value && !self.state(header).cache.contains_key(&(current, None)) {
                    self.describe_key(header, current, None)?;
                }
                continue;
            }
            stack.push((current, true));
            let Some(id) = self.instruction_of(current)? else {
                continue;
            };
            for &slot in module.instruction(id)?.operands() {
                let Some(operand) = module.operand(slot)?.value else {
                    continue;
                };
                if let Some(definition) = self.instruction_of(operand)?
                    && self.opcode(definition)? != Opcode::Phi
                    && !seen.contains(&operand)
                    && !self.state(header).cache.contains_key(&(operand, None))
                {
                    seen.insert(operand);
                    stack.push((operand, false));
                }
            }
        }
        Ok(())
    }
    /// Python's `_term_expression`: `value` as a term of its own, or the base of a pointer.
    fn term_expression(
        &mut self,
        value: ValueId,
        extension: Option<Extension>,
    ) -> Result<Expression, RecurrenceError> {
        let Some(extension) = extension else {
            let bits = self.expressions.value_bits(value)?.expect("a scalar value");
            let ty = self.expressions.module.value_type(value)?.clone();
            let zero = self.expressions.constant(bits, 0)?;
            if self.is_pointer(value)? {
                return Ok(Expression {
                    ty,
                    start: zero.clone(),
                    step: zero,
                    base: Some(value),
                });
            }
            let start = self.expressions.unknown(value)?.expect("a scalar value");
            return Ok(Expression {
                ty,
                start,
                step: zero,
                base: None,
            });
        };
        let start = self
            .expressions
            .extended_value(value, extension.signed, extension.bits)?;
        Ok(Expression {
            ty: Type::Integer(extension.bits),
            start,
            step: self.expressions.constant(extension.bits, 0)?,
            base: None,
        })
    }
    /// Python's `_constant`.
    fn constant_expression(
        &mut self,
        ty: Type,
        bits: u32,
        value: impl Into<BigInt>,
    ) -> Result<Expression, RecurrenceError> {
        Ok(Expression {
            ty,
            start: self.expressions.constant(bits, value)?,
            step: self.expressions.constant(bits, 0)?,
            base: None,
        })
    }
    /// Python's `_compute`.
    fn compute(
        &mut self,
        header: BlockId,
        value: ValueId,
        extension: Option<Extension>,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let Some(bits) = self.expressions.value_bits(value)? else {
            return Ok(None);
        };
        if let Some(extension) = extension {
            return self.compute_extended(header, value, extension);
        }
        let ty = self.expressions.module.value_type(value)?.clone();
        if let Some(number) = self.constant_int(value)? {
            return self.constant_expression(ty, bits, number).map(Some);
        }
        if self.is_null(value)? {
            return self.constant_expression(ty, bits, 0).map(Some);
        }
        if let Some((pointer, offset)) = self.constant_byte_offset(value)? {
            // As SCEV, a constant byte offset from a global is the global plus the offset, so
            // that addresses into one global share it.
            let base = self.describe_key(header, pointer, None)?;
            if let (Some(base), Some(offset)) = (base, offset) {
                let offset_type = self.expressions.module.value_type(offset)?.clone();
                let number = self.constant_int(offset)?.expect("a constant offset");
                let offset = self.constant_expression(offset_type, bits, number)?;
                if let Some(combined) = self.combine(ty, &base, &offset, 1)? {
                    return Ok(Some(combined));
                }
            }
            return self.term_expression(value, None).map(Some);
        }
        if !self.local(header, value)? {
            if let Some(id) = self.instruction_of(value)? {
                if self.opcode(id)? == Opcode::Phi {
                    if let Some(outer) = self.enclosing_recurrence(header, value, id, None)? {
                        return Ok(Some(outer));
                    }
                    if let Some(merged) = self.merge(header, value, id, None)? {
                        return Ok(Some(merged));
                    }
                } else {
                    // As SCEV, arithmetic outside the loop is described by its operands:
                    // before the loop that folds invariants, after it it is the recurrence at
                    // the exit.
                    if let Some(structural) = self.structural(header, value, id)? {
                        return Ok(Some(structural));
                    }
                }
            }
            return self.term_expression(value, None).map(Some);
        }
        let id = self
            .instruction_of(value)?
            .expect("an instruction of the loop");
        let result = if self.opcode(id)? == Opcode::Phi {
            self.phi(header, value, id, None)?
        } else {
            self.structural(header, value, id)?
        };
        match result {
            Some(result) => Ok(Some(result)),
            // As SCEV, an opaque value: it varies in the loop.
            None => self.term_expression(value, None).map(Some),
        }
    }
    /// Python's `_enclosing_recurrence`: a header phi of a loop around this one, as a
    /// recurrence term, where it is a recurrence there.
    fn enclosing_recurrence(
        &mut self,
        header: BlockId,
        phi: ValueId,
        id: InstructionId,
        extension: Option<Extension>,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let outer = self.expressions.module.instruction(id)?.parent;
        if !self.encloses(outer, header)? {
            return Ok(None);
        }
        let described = match extension {
            None => self.describe(outer, phi)?,
            Some(extension) => {
                self.describe_extended(outer, phi, extension.signed, extension.bits)?
            }
        };
        let Some(described) = described.filter(|described| !described.has_zero_step()) else {
            return Ok(None);
        };
        let bits = described.start.bits;
        let start = self
            .expressions
            .recurrence(outer, &described.start, &described.step)?;
        Ok(Some(Expression {
            ty: described.ty,
            start,
            step: self.expressions.constant(bits, 0)?,
            base: described.base,
        }))
    }
    /// Python's `_structural`: `value` computed from its operands' descriptions.
    fn structural(
        &mut self,
        header: BlockId,
        value: ValueId,
        id: InstructionId,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let bits = self.expressions.value_bits(value)?.expect("a scalar value");
        let ty = self.expressions.module.value_type(value)?.clone();
        match self.opcode(id)? {
            Opcode::Trunc => {
                let Some(operand) = self.describe_key(header, self.operand(id, 0)?, None)? else {
                    return Ok(None);
                };
                return Ok(Some(Expression {
                    ty,
                    start: self.expressions.truncate(&operand.start, bits)?,
                    step: self.expressions.truncate(&operand.step, bits)?,
                    base: None,
                }));
            }
            Opcode::PtrToInt => {
                let pointer = self.operand(id, 0)?;
                let pointer_type = self
                    .expressions
                    .module
                    .resolve_type(self.expressions.module.value_type(pointer)?)?;
                if self
                    .expressions
                    .layout
                    .is_non_integral_pointer_type(pointer_type)
                {
                    // Its integer value is a value of its own, as for SCEV.
                    return Ok(None);
                }
                let Some(operand) = self.describe_key(header, pointer, None)? else {
                    return Ok(None);
                };
                let mut start = operand.start.clone();
                if let Some(base) = operand.base {
                    let base = self.expressions.unknown(base)?.expect("a pointer");
                    start = self.expressions.add(&start, &base, 1)?;
                }
                // A form cannot be wider than its terms: an integer wider than the pointer is
                // the extension of an invariant, and none of a recurrence.
                let start = if bits <= start.bits {
                    self.expressions.truncate(&start, bits)?
                } else if operand.has_zero_step() {
                    self.expressions.extend(&start, false, bits)?
                } else {
                    return Ok(None);
                };
                let step = if bits <= operand.step.bits {
                    self.expressions.truncate(&operand.step, bits)?
                } else {
                    self.expressions.constant(bits, 0)?
                };
                return Ok(Some(Expression {
                    ty,
                    start,
                    step,
                    base: None,
                }));
            }
            opcode @ (Opcode::SExt | Opcode::ZExt) => {
                let extension = Extension {
                    signed: opcode == Opcode::SExt,
                    bits,
                };
                return self.describe_key(header, self.operand(id, 0)?, Some(extension));
            }
            _ => {}
        }
        if let Some((kind, lhs, rhs)) = self.min_max_operands(id)? {
            let a = self.describe(header, lhs)?;
            let b = self.describe(header, rhs)?;
            let (Some(a), Some(b)) = (a, b) else {
                return Ok(None);
            };
            if a.base.is_some() || b.base.is_some() || !a.has_zero_step() || !b.has_zero_step() {
                return Ok(None);
            }
            let start = self.expressions.min_max(kind, &[a.start, b.start])?;
            return self
                .constant_expression(ty, bits, 0)
                .map(|zero| Some(Expression { start, ..zero }));
        }
        self.arithmetic(header, value, id, None)
    }

    // The IR as Python's analysis reads it.

    fn instruction_of(&self, value: ValueId) -> Result<Option<InstructionId>, RecurrenceError> {
        Ok(match self.expressions.module.value(value)?.kind {
            ValueKind::Instruction(id) => Some(id),
            _ => None,
        })
    }
    fn opcode(&self, id: InstructionId) -> Result<Opcode, RecurrenceError> {
        Ok(self.expressions.module.instruction(id)?.opcode)
    }
    fn input(&self, slot: OperandId) -> Result<ValueId, RecurrenceError> {
        Ok(self
            .expressions
            .module
            .operand(slot)?
            .value
            .ok_or(IrError::BrokenLink)?)
    }
    /// The `index`th operand of an instruction.
    fn operand(&self, id: InstructionId, index: usize) -> Result<ValueId, RecurrenceError> {
        let slot = *self
            .expressions
            .module
            .instruction(id)?
            .operands()
            .get(index)
            .ok_or(IrError::InvalidOperandCount)?;
        self.input(slot)
    }
    fn is_pointer(&self, value: ValueId) -> Result<bool, RecurrenceError> {
        Ok(matches!(
            self.expressions
                .module
                .resolve_type(self.expressions.module.value_type(value)?)?,
            Type::Pointer { .. } | Type::TypedPointer { .. }
        ))
    }
    fn is_integer(&self, value: ValueId) -> Result<bool, RecurrenceError> {
        Ok(matches!(
            self.expressions
                .module
                .resolve_type(self.expressions.module.value_type(value)?)?,
            Type::Integer(_) | Type::Byte(_)
        ))
    }
    fn is_null(&self, value: ValueId) -> Result<bool, RecurrenceError> {
        let node = self.expressions.module.value(value)?;
        Ok(node.kind == ValueKind::Constant && matches!(node.constant(), Some(Constant::Null)))
    }
    fn constant_integer(&self, value: ValueId) -> Result<Option<BigInt>, RecurrenceError> {
        if self.expressions.module.value(value)?.kind != ValueKind::Constant
            || !self.is_integer(value)?
        {
            return Ok(None);
        }
        Ok(
            match self.expressions.module.fold_integer_constant(value)? {
                IntegerConstantFold::Value(integer) => Some(integer.to_bigint()),
                _ => None,
            },
        )
    }
    /// The value of a `ConstantInt` as Python holds it: signed, except `i1 true`, which is 1.
    fn constant_int(&self, value: ValueId) -> Result<Option<BigInt>, RecurrenceError> {
        let Some(number) = self.constant_integer(value)? else {
            return Ok(None);
        };
        if self.expressions.value_bits(value)? == Some(1) && number == BigInt::from(-1) {
            return Ok(Some(BigInt::from(1)));
        }
        Ok(Some(number))
    }
    /// Whether two incoming values are the same (Python's `is`): constants of equal value are
    /// one, as Python pools them.
    fn same_value(&self, a: ValueId, b: ValueId) -> Result<bool, RecurrenceError> {
        if a == b {
            return Ok(true);
        }
        Ok(
            match (self.constant_integer(a)?, self.constant_integer(b)?) {
                (Some(a), Some(b)) => a == b,
                _ => false,
            },
        )
    }
    /// The pointer and the literal byte offset of a constant byte GEP that GEP lowering made
    /// (Python's `PtrAddConstantExpr`); the offset is none where it is not a `ConstantInt`.
    fn constant_byte_offset(
        &self,
        value: ValueId,
    ) -> Result<Option<(ValueId, Option<ValueId>)>, RecurrenceError> {
        let module = self.expressions.module;
        let Some(Constant::GetElementPtr {
            properties,
            operands,
        }) = module.value(value)?.constant()
        else {
            return Ok(None);
        };
        if !properties.ptr_add || operands.len() != 2 {
            return Ok(None);
        }
        let base = self.input(operands[0])?;
        let offset = self.input(operands[1])?;
        let literal = matches!(module.value(offset)?.constant(), Some(Constant::Integer(_)))
            && self.constant_int(offset)?.is_some();
        Ok(Some((base, literal.then_some(offset))))
    }
    /// Python's `combine`: `a + factor * b` as a value of `ty`, or None where that would scale
    /// a pointer base or add two.
    fn combine(
        &mut self,
        ty: Type,
        a: &Expression,
        b: &Expression,
        factor: i32,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let mut base = a.base;
        if let Some(other) = b.base {
            if factor == -1 && a.base == Some(other) {
                base = None;
            } else if factor != 1 || a.base.is_some() {
                return Ok(None);
            } else {
                base = Some(other);
            }
        }
        Ok(Some(Expression {
            ty,
            start: self.expressions.add(&a.start, &b.start, factor)?,
            step: self.expressions.add(&a.step, &b.step, factor)?,
            base,
        }))
    }
    /// Python's `_min_max`: a minimum or maximum, a call of the intrinsics or a `select` of a
    /// compare of the two values.
    fn min_max_operands(
        &self,
        id: InstructionId,
    ) -> Result<Option<(MinMaxKind, ValueId, ValueId)>, RecurrenceError> {
        let module = self.expressions.module;
        let instruction = module.instruction(id)?;
        let Some(result) = instruction.result else {
            return Ok(None);
        };
        let Type::Integer(bits) = module.resolve_type(module.value_type(result)?)? else {
            return Ok(None);
        };
        if instruction.opcode == Opcode::Call {
            let Some(properties) = instruction.call_properties() else {
                return Ok(None);
            };
            let call = instruction.call_operands().ok_or(IrError::InvalidCall)?;
            if call.arguments.len() != 2 {
                return Ok(None);
            }
            let Some(callee) = module.operand(call.callee)?.value else {
                return Ok(None);
            };
            let target = match module.strip_constant_identities(callee) {
                Err(IrError::BrokenLink) => return Ok(None),
                result => result?,
            };
            let ValueKind::Function(function) = module.value(target)?.kind else {
                return Ok(None);
            };
            let Some(name) = module.value_name(target)?.and_then(|name| name.as_bytes()) else {
                return Ok(None);
            };
            let Some(kind) = MinMaxKind::ALL
                .iter()
                .copied()
                .find(|kind| name == format!("llvm.{}.i{}", kind.as_str(), bits).as_bytes())
            else {
                return Ok(None);
            };
            if properties.forward_varargs {
                return Ok(None);
            }
            if let Some(function_type) = &properties.function_type {
                let Type::Function {
                    result,
                    parameters,
                    variadic: false,
                } = module.resolve_type(function_type)?
                else {
                    return Ok(None);
                };
                if parameters.len() != 2 || module.resolve_type(result)? != &Type::Integer(*bits) {
                    return Ok(None);
                }
                for parameter in parameters {
                    if module.resolve_type(parameter)? != &Type::Integer(*bits) {
                        return Ok(None);
                    }
                }
            }
            for &argument in call.arguments {
                if module.resolve_type(module.value_type(self.input(argument)?)?)?
                    != &Type::Integer(*bits)
                {
                    return Ok(None);
                }
            }
            let function = module.function(function)?;
            if !function.declaration
                || function.variadic
                || function.arguments().len() != 2
                || module.resolve_type(&function.return_type)? != &Type::Integer(*bits)
            {
                return Ok(None);
            }
            for &argument in function.arguments() {
                if module.resolve_type(module.value_type(argument)?)? != &Type::Integer(*bits) {
                    return Ok(None);
                }
            }
            return Ok(Some((
                kind,
                self.input(call.arguments[0])?,
                self.input(call.arguments[1])?,
            )));
        }
        let Some(InstructionOperands::Select {
            condition,
            true_value,
            false_value,
        }) = instruction.operand_roles()
        else {
            return Ok(None);
        };
        let condition = self.input(condition)?;
        let ValueKind::Instruction(compare) = module.value(condition)?.kind else {
            return Ok(None);
        };
        let compare = module.instruction(compare)?;
        let kind = match compare.icmp_predicate() {
            Some(IcmpPredicate::Sgt | IcmpPredicate::Sge) => MinMaxKind::SMax,
            Some(IcmpPredicate::Slt | IcmpPredicate::Sle) => MinMaxKind::SMin,
            Some(IcmpPredicate::Ugt | IcmpPredicate::Uge) => MinMaxKind::UMax,
            Some(IcmpPredicate::Ult | IcmpPredicate::Ule) => MinMaxKind::UMin,
            _ => return Ok(None),
        };
        let [lhs, rhs] = compare.operands() else {
            return Err(IrError::InvalidOperandCount.into());
        };
        let (lhs, rhs) = (self.input(*lhs)?, self.input(*rhs)?);
        let (yes, no) = (self.input(true_value)?, self.input(false_value)?);
        if (yes, no) == (lhs, rhs) {
            Ok(Some((kind, lhs, rhs)))
        } else if (yes, no) == (rhs, lhs) {
            Ok(Some((kind.opposite(), lhs, rhs)))
        } else {
            Ok(None)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A sum along a chain of merges, each of which reads the sum before it through a merge of
    /// its own first, as generated serializers add up the bytes of their optional fields.
    fn chain_of_merges(steps: usize) -> (String, String) {
        let mut lines = String::from("  br label %s0\ns0:\n");
        let mut total = "0".to_string();
        for i in 0..steps {
            let next = i + 1;
            lines += &format!(
                "  %b{i} = load volatile i1, ptr %p\n  br i1 %b{i}, label %t{i}, label %s{next}\n\
t{i}:\n  br i1 %b{i}, label %u{i}, label %v{i}\n\
u{i}:\n  %w{i} = call i64 @put(i64 {total})\n  br label %v{i}\n\
v{i}:\n  %x{i} = phi i64 [ {total}, %t{i} ], [ %w{i}, %u{i} ]\n  br label %s{next}\n\
s{next}:\n  %y{i} = phi i64 [ %x{i}, %v{i} ], [ {total}, %s{i} ]\n"
            );
            total = format!("%y{i}");
        }
        let source = format!(
            "declare i64 @put(i64)\ndefine void @f(ptr %p, i64 %n) {{\nentry:\n{lines}  br label %loop\n\
loop:\n  %i = phi i64 [ {total}, %s{steps} ], [ %i.next, %loop ]\n\
  %i.next = add i64 %i, 1\n  %stop = icmp eq i64 %i.next, %n\n\
  br i1 %stop, label %exit, label %loop\nexit:\n  ret void\n}}\n"
        );
        (source, total[1..].to_string())
    }

    #[test]
    fn nested_merges_are_described_once() {
        // One description per value, not twice as many for every further step. The longer
        // chain has more phis under analysis at once than a word has bits.
        for steps in [18, 100] {
            let (source, total) = chain_of_merges(steps);
            let module = crate::llvm_parse::parse_module(&source).unwrap();
            let named = |name: &str| {
                module
                    .values()
                    .map(|(value, _)| value)
                    .find(|&value| module.name_str(value).unwrap() == Some(name))
                    .unwrap()
            };
            let (function, _) = module
                .functions()
                .find(|(_, function)| !function.blocks().is_empty())
                .unwrap();
            let ValueKind::Block(header) = module.value(named("loop")).unwrap().kind else {
                panic!("a block")
            };
            let layout = crate::llvm_transform::x86_default_data_layout();
            let mut analysis = LoopRecurrences::new(&module, function, layout).unwrap();
            // Ask for the last sum only: from the first on, each would be in the cache.
            let described = analysis.describe(header, named("i")).unwrap().unwrap();
            assert_eq!(
                described.start,
                analysis
                    .expressions_mut()
                    .unknown(named(&total))
                    .unwrap()
                    .unwrap()
            );
            assert!(described.step.is_constant());
            assert!(
                analysis.computed <= 6 * steps,
                "{} for {steps}",
                analysis.computed
            );
        }
    }
}
