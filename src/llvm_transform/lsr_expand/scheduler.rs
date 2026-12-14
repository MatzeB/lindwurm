//! Iterative expression scheduling with a transaction around each root.
use super::expressions::{CounterFamily, Kind, NodeId, Nodes};
use super::reuse::ExistingCounter;
use super::*;
use crate::llvm_analysis::recurrence::{Expression, ExpressionData, RecurrenceExpressions, Term};
use std::borrow::Cow;
mod application;
mod chains;
mod compared;
mod offsets;
mod sources;
pub use application::{ApplicationError, ApplicationPlan, ApplicationReport};
pub use chains::{ChainExpansionError, ChainExpansionPlan, ChainExpansionReport};
use sources::{SourceRead, SourceReuse};

/// Per-expansion recurrence reads and update positions. These are part of the
/// cache key: reading a recurrence before/after its increment is not equivalent.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct ExpansionOptions {
    pub post_increment: HashSet<BlockId>,
    pub increment_positions: HashMap<BlockId, InstructionId>,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
struct Key {
    node: NodeId,
    before: InstructionId,
    options: usize,
}
enum Work {
    Visit(Key),
    Finish(Key, Action),
}
enum Action {
    ReusedPost {
        counter: ExistingCounter,
        step: Key,
    },
    Alias(Key),
    Emit(Kind, Vec<Key>),
    Counter {
        start: Key,
        step: Key,
        header: BlockId,
        direction: IncrementDirection,
    },
}
/// Materializes expressions retained by ExpansionInputs::capture. The module
/// borrow prevents unrelated edits during expansion; ExpressionData is an owned
/// analysis snapshot and must describe the module state at entry.
/// Invariants consumed by a branch can reuse their source only at available
/// insertion points strictly dominated by that block. Enclosing recurrences
/// also require stable choices and a matching current-value read phase.
///
/// A failed root removes all instructions it created, including completed child
/// counters. Previously successful roots and their users are retained. No source
/// use is replaced here; callers select and update exact operand slots separately.
pub struct ExpressionExpander<'m, 'd, 'l> {
    emitter: InstructionEmitter<'m, 'l>,
    data: Cow<'d, ExpressionData>,
    source_data: &'d ExpressionData,
    nodes: Nodes,
    options: Vec<ExpansionOptions>,
    expanded: HashMap<Key, ValueId>,
    emitted_counters: HashMap<(NodeId, usize), EmittedCounter>,
    offset_sources: HashMap<CounterFamily, Vec<NodeId>>,
    offset_deltas: HashMap<(NodeId, NodeId), Option<NodeId>>,
    existing: HashMap<NodeId, ExistingCounter>,
    /// Source counters the expansion read; their updates lose wrap flags.
    reused: std::cell::RefCell<Vec<ExistingCounter>>,
    /// By recurrence, the header phis Python's `_reusable_phi` may take, in its order; one
    /// that may be poison where its description is not is skipped when it would be reused.
    alternatives: HashMap<NodeId, Vec<super::reuse::CounterChoice>>,
    /// Python's `shared_poison`: by recurrence, the sources of poison that every operand has
    /// whose rewrite reads it.
    shared_poison: HashMap<NodeId, Vec<ValueId>>,
    /// Python's `Expander.assumed`, `assumed_not_poison()` by block.
    assumed: std::cell::RefCell<HashMap<BlockId, Vec<ValueId>>>,
    /// Instructions whose poison-generating flags a reuse clears, as LLVM's
    /// `canReuseInstruction()` does; they go with the reused counters' wrap flags.
    flagged: std::cell::RefCell<Vec<InstructionId>>,
    /// Whether a counter whose update carries wrap flags may be read: only
    /// solutions that clear those flags afterwards (`apply`) may.
    flagged_reuse: bool,
    tested: HashMap<NodeId, Vec<super::tested::GuardedSource>>,
    post_shifted: HashMap<NodeId, (NodeId, bool)>,
}
impl<'m, 'd, 'l> ExpressionExpander<'m, 'd, 'l> {
    pub fn new(
        module: &'m mut Module,
        function: FunctionId,
        layout: &'l DataLayout,
        inputs: &'d ExpansionInputs,
    ) -> Result<Self, ExpansionError> {
        let emitter = InstructionEmitter::new(module, function, layout)?;
        let mut nodes = Nodes::default();
        let alternatives = inputs.index(&mut nodes, &emitter)?;
        let tested = super::tested::index(inputs, &mut nodes, &emitter)?;
        let mut result = Self {
            emitter,
            data: Cow::Borrowed(&inputs.data),
            source_data: &inputs.data,
            nodes,
            options: Vec::new(),
            expanded: HashMap::default(),
            emitted_counters: HashMap::default(),
            offset_sources: HashMap::default(),
            offset_deltas: HashMap::default(),
            existing: HashMap::default(),
            reused: std::cell::RefCell::new(Vec::new()),
            alternatives,
            shared_poison: HashMap::default(),
            assumed: Default::default(),
            flagged: Default::default(),
            flagged_reuse: false,
            tested,
            post_shifted: HashMap::default(),
        };
        result.existing = result.reusable_counters()?;
        result.index_offset_sources();
        Ok(result)
    }
    /// For each recurrence, the header phi Python's `_reusable_phi` takes as things stand.
    fn reusable_counters(&self) -> Result<HashMap<NodeId, ExistingCounter>, ExpansionError> {
        let mut nodes: Vec<_> = self.alternatives.keys().copied().collect();
        nodes.sort_unstable();
        let mut found = HashMap::default();
        for node in nodes {
            if let Some((counter, _)) = self.reusable_counter(node)? {
                found.insert(node, counter);
            }
        }
        Ok(found)
    }
    /// Python's `_reusable_phi`: the first header phi of the recurrence `node` whose reuse adds
    /// no poison (`Expander._reuse_poison`), checked now, as Python checks when it reuses, with
    /// the instructions whose flags the reuse must clear for that.
    #[allow(clippy::type_complexity)]
    pub(super) fn reusable_counter(
        &self,
        node: NodeId,
    ) -> Result<Option<(ExistingCounter, Vec<InstructionId>)>, ExpansionError> {
        for choice in self.alternatives.get(&node).into_iter().flatten() {
            if let Some(flagged) = self.choice_poison(node, choice)? {
                return Ok(Some((choice.counter, flagged)));
            }
        }
        Ok(None)
    }
    /// [`Self::choice_poison`] for the program's header phi `phi`, for whichever recurrence it
    /// is a choice of; nothing to clear for a phi that is none.
    pub(super) fn phi_reuse_poison(
        &self,
        phi: ValueId,
    ) -> Result<Option<Vec<InstructionId>>, ExpansionError> {
        let mut nodes: Vec<_> = self.alternatives.keys().copied().collect();
        nodes.sort_unstable();
        for node in nodes {
            for choice in &self.alternatives[&node] {
                if choice.counter.phi == phi {
                    return self.choice_poison(node, choice);
                }
            }
        }
        Ok(Some(Vec::new()))
    }
    /// Record a reuse's flagged instructions: they count as plain from now on.
    pub(super) fn clear_flags_soon(&self, flagged: Vec<InstructionId>) {
        self.emitter
            .plain_soon
            .borrow_mut()
            .extend(flagged.iter().copied());
        self.flagged.borrow_mut().extend(flagged);
    }
    /// Python's `Expander._reuse_poison`: values that code before the loop makes
    /// undefined behaviour, the expander's own instructions and the sources of poison that
    /// every operand whose rewrite reads `node` has add no poison.
    fn choice_poison(
        &self,
        node: NodeId,
        choice: &super::reuse::CounterChoice,
    ) -> Result<Option<Vec<InstructionId>>, ExpansionError> {
        let Some(inputs) = &choice.poison else {
            return Ok(Some(Vec::new()));
        };
        let module: &Module = self.emitter.module;
        let flagged = |assumed: &[ValueId]| {
            crate::llvm_analysis::poison::reuse_poison(
                module,
                choice.counter.phi,
                choice.counter.increment,
                inputs,
                assumed,
                &self.emitter.plain_soon.borrow(),
            )
        };
        // Mostly the description reads every source itself, and then more values that cannot be
        // poison change nothing: do not collect those of all blocks above the loop.
        if flagged(&[])?.is_some_and(|flagged| flagged.is_empty()) {
            return Ok(Some(Vec::new()));
        }
        let dominance = module.dominance_info(self.emitter.function())?;
        let tree = dominance.dominator_tree().ok_or(IrError::BrokenLink)?;
        let mut assumed = crate::llvm_analysis::poison::assumed_not_poison(
            module,
            tree,
            inputs.preheader,
            &mut self.assumed.borrow_mut(),
        )?;
        for &id in self.emitter.inserted() {
            if let Ok(instruction) = module.instruction(id)
                && let Some(result) = instruction.result
                && !assumed.contains(&result)
            {
                assumed.push(result);
            }
        }
        for &value in self.shared_poison.get(&node).into_iter().flatten() {
            if !assumed.contains(&value) {
                assumed.push(value);
            }
        }
        Ok(flagged(&assumed)?)
    }
    pub fn module(&self) -> &Module {
        self.emitter.module()
    }
    fn shifted_post_counter(&mut self, node: NodeId) -> Result<(NodeId, bool), ExpansionError> {
        if let Some(&shifted) = self.post_shifted.get(&node) {
            return Ok(shifted);
        }
        let (header, mut expression) = self
            .nodes
            .counter_form(node)
            .cloned()
            .ok_or(IrError::BrokenLink)?;
        // Keep canonical algebra in an expansion-private fork. Cancelling a
        // normalized -step + step before emission prevents a poison stride
        // from tainting an otherwise defined first-iteration value.
        let data = match std::mem::replace(&mut self.data, Cow::Borrowed(self.source_data)) {
            Cow::Borrowed(data) => data.clone(),
            Cow::Owned(data) => data,
        };
        let mut algebra =
            RecurrenceExpressions::for_expansion(self.emitter.module, self.emitter.layout, data);
        let start = algebra.add(&expression.start, &expression.step, 1);
        let start = start?;
        // Reusing the unshifted source PHI is only safe if shifting does not
        // cancel a strict dependency of its initial value. Otherwise a poison
        // stride in that PHI could taint a defined first post-increment read.
        // Adding recurrences of one enclosing loop merges them into a single
        // term, which keeps the dependency on that loop's iteration.
        let loop_of = |nodes: &RecurrenceExpressions<'_>, term| match nodes.term(term) {
            Ok(Term::Recurrence { header, .. }) => Some(*header),
            _ => None,
        };
        let preserves_start = expression.start.terms().iter().all(|(term, _)| {
            start.terms().iter().any(|(shifted, _)| {
                term == shifted
                    || loop_of(&algebra, *term)
                        .is_some_and(|header| loop_of(&algebra, *shifted) == Some(header))
            })
        });
        self.data = Cow::Owned(algebra.into_data());
        expression.start = start;
        let shifted = self
            .nodes
            .project(&expression, header, &self.data, &self.emitter)?;
        let result = (shifted, preserves_start);
        self.post_shifted.insert(node, result);
        Ok(result)
    }
    pub fn inserted(&self) -> &[InstructionId] {
        self.emitter.inserted()
    }
    pub fn into_inserted(self) -> Vec<InstructionId> {
        self.emitter.into_inserted()
    }
    /// The recurrence the analysis describes a counter the expansion made as, projected: what
    /// Python's `_reusable_phi` compares with when it looks for a phi to reuse. None where it
    /// describes none; Some(None) where the description is no counter of the nodes.
    fn described_counter(
        &mut self,
        header: BlockId,
        counter: &EmittedCounter,
    ) -> Result<Option<Option<NodeId>>, ExpansionError> {
        let phi = self
            .emitter
            .module
            .instruction(counter.phi())?
            .result
            .ok_or(IrError::BrokenLink)?;
        let data = match std::mem::replace(&mut self.data, Cow::Borrowed(self.source_data)) {
            Cow::Borrowed(data) => data.clone(),
            Cow::Owned(data) => data,
        };
        let module: &Module = self.emitter.module;
        let mut analysis = crate::llvm_analysis::recurrence::LoopRecurrences::resume(
            module,
            self.emitter.function(),
            self.emitter.layout,
            crate::llvm_analysis::recurrence::RecurrenceState::new(data, Default::default()),
        )?;
        let described = analysis.describe(header, phi);
        self.data = Cow::Owned(analysis.into_data());
        let Some(expression) = described? else {
            return Ok(None);
        };
        match self
            .nodes
            .project(&expression, header, &self.data, &self.emitter)
        {
            Ok(node) if matches!(self.nodes.node(node).kind, Kind::Counter { .. }) => {
                Ok(Some(Some(node)))
            }
            Ok(_)
            | Err(ExpansionError::PointerIndexWidth { .. } | ExpansionError::NonCanonicalLoop(_)) => {
                Ok(Some(None))
            }
            Err(error) => Err(error),
        }
    }
    /// The options a counter of `node` at `header` is known by: its own read phase does not
    /// make it another counter, and neither do the post-increment reads of other loops where its
    /// start and step read none of them. Python's `_reusable_phi` takes a header phi of the same
    /// recurrence whatever is read after its increment, unless the start or step read a
    /// recurrence incremented first (`_reads_post_increment`).
    fn counter_options(&mut self, options: usize, header: BlockId, node: NodeId) -> usize {
        let mut plain = self.options[options].clone();
        plain.post_increment.remove(&header);
        if !self
            .nodes
            .children_read_post_increment(node, &plain.post_increment)
        {
            plain.post_increment.clear();
        }
        self.options
            .iter()
            .position(|known| known == &plain)
            .unwrap_or_else(|| {
                let id = self.options.len();
                self.options.push(plain);
                id
            })
    }
    fn key(
        &self,
        node: NodeId,
        mut before: InstructionId,
        options: usize,
    ) -> Result<Key, ExpansionError> {
        let e = &self.emitter;
        e.placement.anchor(e.module, before, false)?;
        if self.nodes.is_step(node) {
            // Python's `_add` and `_product` emit their steps at the place of the whole sum:
            // `_binop` looks for an identical instruction there and only then hoists by the
            // operands. A step has no insertion point of its own.
            return Ok(Key {
                node,
                before,
                options,
            });
        }
        for header in e.placement.loops_at(e.module.instruction(before)?.parent) {
            if self.nodes.invariant(node, header) {
                // Python's `_insertion_point` goes to the loop's one outside predecessor, also
                // where that block branches around the loop.
                let Some(preheader) = e.placement.loops[&header].entry else {
                    break;
                };
                let target = e.placement.terminator(e.module, preheader)?;
                match e.placement.anchor(e.module, target, false) {
                    Ok(()) => before = target,
                    Err(ExpansionError::InvalidAnchor(_)) => break,
                    Err(error) => return Err(error),
                }
                continue;
            }
            if matches!(self.nodes.node(node).kind,Kind::Counter { header: own, .. } if own==header)
                && !self.options[options].post_increment.contains(&header)
            {
                // A consumed enclosing source is only safe after its guard.
                // Keep that placement while trying exact/offset source reuse;
                // ordinary counter emission still uses its header and cache.
                // Python's `_insertion_point` goes to the header's first insertion point,
                // unless the use is in the header after it.
                let first = e.placement.first_insertion(e.module, header)?;
                if !self.tested_counter_available(node, before, options)?
                    && (e.module.instruction(before)?.parent != header || before == first)
                {
                    before = first;
                    e.placement.anchor(e.module, before, false)?;
                }
            }
            break;
        }
        Ok(Key {
            node,
            before,
            options,
        })
    }
    fn schedule(
        &mut self,
        root: NodeId,
        before: InstructionId,
        options: usize,
        _scope: Option<BlockId>,
    ) -> Result<ValueId, ExpansionError> {
        let root = self.key(root, before, options)?;
        let mut work = vec![Work::Visit(root)];
        while let Some(task) = work.pop() {
            match task {
                Work::Visit(key) => {
                    // A step of a sum or product is emitted again each time: the whole sum
                    // was looked up before it was lowered to its steps.
                    let step = self.nodes.is_step(key.node);
                    if !step && self.expanded.contains_key(&key) {
                        continue;
                    }
                    if !step && let Some(value) = self.tested_value(key)? {
                        self.expanded.insert(key, value);
                        continue;
                    }
                    let lowered = self.nodes.lower(key.node, &self.emitter)?;
                    if lowered != key.node {
                        let child = self.key(lowered, key.before, key.options)?;
                        work.push(Work::Finish(key, Action::Alias(child)));
                        work.push(Work::Visit(child));
                        continue;
                    }
                    let node = self.nodes.node(key.node).clone();
                    let shifted = if let Kind::Counter { header, .. } = node.kind
                        && self.options[key.options].post_increment.contains(&header)
                    {
                        Some(self.shifted_post_counter(key.node)?)
                    } else {
                        None
                    };
                    if let Some(source) = self.existing_source(
                        key,
                        shifted.is_none_or(|(_, preserves_start)| preserves_start),
                        SourceRead::Exact,
                    )? {
                        match source {
                            SourceReuse::Available(value) => {
                                self.expanded.insert(key, value);
                            }
                            SourceReuse::ReconstructPost {
                                counter,
                                header,
                                step,
                            } => {
                                let first = self
                                    .emitter
                                    .placement
                                    .first_insertion(self.emitter.module, header)?;
                                let step = self.key(step, first, key.options)?;
                                work.push(Work::Finish(key, Action::ReusedPost { counter, step }));
                                work.push(Work::Visit(step));
                            }
                        }
                        continue;
                    }
                    if let Kind::Counter { header, .. } = node.kind {
                        // Counter identity is independent of its read phase
                        // and of the moving first-insertion anchor. Prefer a
                        // counter already emitted for this selected register
                        // over retaining another source PHI at its next phase.
                        let options = self.counter_options(key.options, header, key.node);
                        if shifted.is_none_or(|(_, preserves_start)| preserves_start)
                            && let Some(counter) = self.emitted_counters.get(&(key.node, options))
                        {
                            let value = self.emitter.counter_value(
                                counter,
                                key.before,
                                self.options[key.options].post_increment.contains(&header),
                            )?;
                            self.expanded.insert(key, value);
                            continue;
                        }
                        // Python's `phi_for` reuses a phi with this very recurrence or makes a
                        // new one: a counter of a loop around this one that differs by a constant
                        // is not read with an offset.
                    }
                    // Python keeps the base recurrence for post reads, even
                    // where the shifted start cancels a term (as LLVM does):
                    // a counter {a - s,+,s} read after its increment starts at
                    // a - s rather than being rebased to start at a.
                    let (action, children) = if let Kind::Counter {
                        header,
                        start,
                        step,
                    } = node.kind
                    {
                        let loop_ = &self.emitter.placement.loops[&header];
                        let (Some(predecessor), Some(_)) = (loop_.entry, loop_.latch) else {
                            return Err(ExpansionError::NonCanonicalLoop(header));
                        };
                        let entry = self
                            .emitter
                            .placement
                            .terminator(self.emitter.module, predecessor)?;
                        let first = self
                            .emitter
                            .placement
                            .first_insertion(self.emitter.module, header)?;
                        let direction = if self.emitter.pointer(&node.ty)?.is_none()
                            && self.nodes.negative(step)
                        {
                            IncrementDirection::Subtract
                        } else {
                            IncrementDirection::Add
                        };
                        let step = if direction == IncrementDirection::Subtract {
                            self.nodes.negate_scale(step, &self.emitter)?
                        } else {
                            step
                        };
                        let start = self.key(start, entry, key.options)?;
                        let step = self.key(step, first, key.options)?;
                        (
                            Action::Counter {
                                start,
                                step,
                                header,
                                direction,
                            },
                            vec![start, step],
                        )
                    } else {
                        let children = node
                            .kind
                            .children()
                            .into_iter()
                            .map(|id| self.key(id, key.before, key.options))
                            .collect::<Result<Vec<_>, _>>()?;
                        (Action::Emit(node.kind, children.clone()), children)
                    };
                    work.push(Work::Finish(key, action));
                    work.extend(children.into_iter().rev().map(Work::Visit));
                }
                Work::Finish(key, action) => {
                    let node = self.nodes.node(key.node);
                    let value = match action {
                        Action::ReusedPost { counter, step } => {
                            let step = self.expanded[&step];
                            if self.emitter.pointer(&node.ty)?.is_some() {
                                self.emitter.byte_gep(counter.phi, step, key.before)?
                            } else {
                                self.emitter
                                    .binary(Opcode::Add, counter.phi, step, key.before)?
                            }
                        }
                        Action::Alias(child) => {
                            let value = self.expanded[&child];
                            self.expanded.insert(key, value);
                            continue;
                        }
                        Action::Counter {
                            start,
                            step,
                            header,
                            direction,
                        } => {
                            let request = RecurrenceRequest {
                                header,
                                ty: node.ty.clone(),
                                start: self.expanded[&start],
                                step: self.expanded[&step],
                                direction,
                                increment_before: self.options[key.options]
                                    .increment_positions
                                    .get(&header)
                                    .copied(),
                            };
                            let counter = self.emitter.recurrence(request)?;
                            let value = self.emitter.counter_value(
                                &counter,
                                key.before,
                                self.options[key.options].post_increment.contains(&header),
                            )?;
                            // Python's `_reusable_phi` takes the new phi later for the
                            // recurrence it was made for (`phi_nodes`) and for the one its
                            // description is, which may differ: the analysis folds what the
                            // expansion spelled out. A phi it describes as nothing it passes over.
                            if let Some(described) = self.described_counter(header, &counter)? {
                                let options = self.counter_options(key.options, header, key.node);
                                self.emitted_counters
                                    .insert((key.node, options), counter.clone());
                                if let Some(described) = described {
                                    let options =
                                        self.counter_options(key.options, header, described);
                                    self.emitted_counters.insert((described, options), counter);
                                }
                            }
                            self.index_offset_counter(key.node);
                            value
                        }
                        Action::Emit(kind, children) => {
                            let values: Vec<_> =
                                children.iter().map(|k| self.expanded[k]).collect();
                            match kind {
                                Kind::Constant(number) => {
                                    if self.emitter.pointer(&node.ty)?.is_some() {
                                        if number != BigInt::from(0) {
                                            return Err(IrError::TypeMismatch.into());
                                        }
                                        self.emitter.null_pointer(node.ty.clone())?
                                    } else {
                                        self.emitter.integer_constant(
                                            self.emitter.bits(&node.ty)?,
                                            number,
                                        )?
                                    }
                                }
                                // Passed through where it is not available too, as Python does:
                                // hoisting may have gone to the front of the invoke that makes
                                // it. What reads it there checks it.
                                Kind::Unknown(value) => {
                                    self.expanded.insert(key, value);
                                    continue;
                                }
                                Kind::Binary(op, _, _) => {
                                    self.emitter.binary(op, values[0], values[1], key.before)?
                                }
                                Kind::ByteGep(_, _) => {
                                    self.emitter.byte_gep(values[0], values[1], key.before)?
                                }
                                Kind::MinMax(kind, _, _, _) => self.emitter.min_max(
                                    kind,
                                    &[values[1], values[0]],
                                    key.before,
                                )?,
                                Kind::Cast(op, _) => {
                                    self.emitter
                                        .cast(op, values[0], node.ty.clone(), key.before)?
                                }
                                Kind::Scale(..) | Kind::Sum(_) | Kind::Counter { .. } => {
                                    unreachable!("lowered before scheduling")
                                }
                            }
                        }
                    };
                    self.emitter.available(value, key.before)?;
                    self.expanded.insert(key, value);
                }
            }
        }
        Ok(self.expanded[&root])
    }
    /// Expand a scalar expression at an ordinary instruction insertion point.
    /// Counters require a unique outside predecessor and a single latch.
    /// The predecessor can branch elsewhere, as for unprepared enclosing
    /// loops. Start expressions use nontrapping arithmetic without new promises;
    /// general invariant hoisting still requires a single-edge preheader.
    /// Pointer arithmetic requires equal pointer/index widths, matching the
    /// affine analysis domain; the lower-level emitter also accepts other GEPs.
    pub fn expand(
        &mut self,
        expression: &Expression,
        header: BlockId,
        before: InstructionId,
        options: &ExpansionOptions,
    ) -> Result<ValueId, ExpansionError> {
        let mark = self.emitter.inserted.len();
        let result = (|| {
            for &header in options
                .post_increment
                .iter()
                .chain(options.increment_positions.keys())
            {
                if !self.emitter.placement.loops.contains_key(&header) {
                    return Err(ExpansionError::NonCanonicalLoop(header));
                }
            }
            for (&header, &position) in &options.increment_positions {
                self.emitter
                    .placement
                    .anchor(self.emitter.module, position, false)?;
                if !self.emitter.placement.loops[&header]
                    .members
                    .contains(&self.emitter.module.instruction(position)?.parent)
                {
                    return Err(ExpansionError::InvalidAnchor(position));
                }
            }
            self.emitter
                .placement
                .anchor(self.emitter.module, before, false)?;
            let root = self
                .nodes
                .project(expression, header, &self.data, &self.emitter)?;
            let option = if let Some(id) = self.options.iter().position(|known| known == options) {
                id
            } else {
                let id = self.options.len();
                self.options.push(options.clone());
                id
            };
            let value = self.schedule(root, before, option, Some(header))?;
            self.emitter.convert(value, expression.ty.clone(), before)
        })();
        match result {
            Ok(value) => Ok(value),
            Err(error) => {
                self.emitter.rollback(mark)?;
                self.expanded.clear();
                self.emitted_counters.clear();
                self.offset_deltas.clear();
                self.index_offset_sources();
                Err(error)
            }
        }
    }
}
