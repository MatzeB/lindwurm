//! Iterative expression scheduling with a transaction around each root.
use super::expressions::{CounterFamily, Kind, NodeId, Nodes};
use super::reuse::ExistingCounter;
use super::*;
use crate::llvm_analysis::recurrence::{Expression, ExpressionData, RecurrenceExpressions};
use std::borrow::Cow;
mod application;
mod chains;
mod offsets;
pub use application::{ApplicationError, ApplicationPlan, ApplicationReport};
pub use chains::{ChainExpansionError, ChainExpansionPlan, ChainExpansionReport};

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
    Offset {
        value: ValueId,
        delta: Key,
    },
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
    tested: HashMap<NodeId, Vec<(ValueId, BlockId)>>,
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
        let existing = inputs.index(&mut nodes, &emitter)?;
        let tested = super::tested::index(inputs, &mut nodes, &emitter)?;
        let mut result = Self {
            emitter,
            data: Cow::Borrowed(&inputs.data),
            source_data: &inputs.data,
            nodes,
            options: Vec::new(),
            expanded: HashMap::new(),
            emitted_counters: HashMap::new(),
            offset_sources: HashMap::new(),
            offset_deltas: HashMap::new(),
            existing,
            tested,
            post_shifted: HashMap::new(),
        };
        result.index_offset_sources();
        Ok(result)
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
        self.data = Cow::Owned(algebra.into_data());
        let start = start?;
        // Reusing the unshifted source PHI is only safe if shifting does not
        // cancel a strict dependency of its initial value. Otherwise a poison
        // stride in that PHI could taint a defined first post-increment read.
        let preserves_start = expression
            .start
            .terms()
            .iter()
            .all(|(term, _)| start.terms().iter().any(|(shifted, _)| term == shifted));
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
    fn counter_options(&mut self, options: usize, header: BlockId) -> usize {
        let mut plain = self.options[options].clone();
        plain.post_increment.remove(&header);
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
        for header in e.placement.loops_at(e.module.instruction(before)?.parent) {
            if self.nodes.invariant(node, header) {
                let Some(preheader) = e.placement.loops[&header].preheader else {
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
                if !self.tested_counter_available(node, before, options)? {
                    before = e.placement.first_insertion(e.module, header)?;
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
    fn tested_counter_available(
        &self,
        node: NodeId,
        before: InstructionId,
        options: usize,
    ) -> Result<bool, ExpansionError> {
        if self
            .tested_value(Key {
                node,
                before,
                options,
            })?
            .is_some()
        {
            return Ok(true);
        }
        if let Some(family) = self.nodes.counter_family(node) {
            for &source in self.offset_sources.get(&family).into_iter().flatten() {
                if self
                    .tested_value(Key {
                        node: source,
                        before,
                        options,
                    })?
                    .is_some()
                {
                    return Ok(true);
                }
            }
        }
        Ok(false)
    }
    fn tested_value(&self, key: Key) -> Result<Option<ValueId>, ExpansionError> {
        let post = &self.options[key.options].post_increment;
        if matches!(self.nodes.node(key.node).kind, Kind::Counter { header, .. } if post.contains(&header))
            || self.nodes.children_read_post_increment(key.node, post)
        {
            return Ok(None);
        }
        let block = self.emitter.module.instruction(key.before)?.parent;
        for &(value, guard) in self.tested.get(&key.node).into_iter().flatten() {
            if self.emitter.placement.strictly_dominates(guard, block)
                && self
                    .emitter
                    .placement
                    .available(self.emitter.module, value, key.before)?
            {
                return Ok(Some(value));
            }
        }
        Ok(None)
    }
    fn schedule(
        &mut self,
        root: NodeId,
        before: InstructionId,
        options: usize,
        scope: Option<BlockId>,
    ) -> Result<ValueId, ExpansionError> {
        let root = self.key(root, before, options)?;
        let mut work = vec![Work::Visit(root)];
        while let Some(task) = work.pop() {
            match task {
                Work::Visit(key) => {
                    if self.expanded.contains_key(&key) {
                        continue;
                    }
                    if let Some(value) = self.tested_value(key)? {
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
                    if let Some(&counter) = self.existing.get(&key.node)
                        && shifted.is_none_or(|(_, preserves_start)| preserves_start)
                        && !self.nodes.children_read_post_increment(
                            key.node,
                            &self.options[key.options].post_increment,
                        )
                    {
                        let Kind::Counter { header, step, .. } = node.kind else {
                            unreachable!()
                        };
                        if !self.options[key.options].post_increment.contains(&header) {
                            self.emitter.available(counter.phi, key.before)?;
                            self.expanded.insert(key, counter.phi);
                        } else if self.emitter.placement.available(
                            self.emitter.module,
                            counter.increment,
                            key.before,
                        )? {
                            self.expanded.insert(key, counter.increment);
                        } else {
                            let first = self
                                .emitter
                                .placement
                                .first_insertion(self.emitter.module, header)?;
                            let step = self.key(step, first, key.options)?;
                            work.push(Work::Finish(key, Action::ReusedPost { counter, step }));
                            work.push(Work::Visit(step));
                        }
                        continue;
                    }
                    if let Kind::Counter { header, .. } = node.kind {
                        // Counter identity is independent of its read phase
                        // and of the moving first-insertion anchor. Prefer a
                        // counter already emitted for this selected register
                        // over retaining another source PHI at its next phase.
                        let options = self.counter_options(key.options, header);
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
                        if shifted.is_none_or(|(_, preserves_start)| preserves_start)
                            && let Some(scope) = scope
                            && scope != header
                            && self.emitter.placement.loops[&header]
                                .members
                                .contains(&scope)
                            && let Some((value, delta)) =
                                self.enclosing_offset_counter(key, header, options)?
                        {
                            let delta = self.key(delta, key.before, key.options)?;
                            work.push(Work::Finish(key, Action::Offset { value, delta }));
                            work.push(Work::Visit(delta));
                            continue;
                        }
                    }
                    // Keep the base recurrence for ordinary post reads, so
                    // pre/post users share its PHI and read the update as in
                    // Python's phi_for/_add_rec. Rebase only when computing
                    // that update would retain a cancelled poison dependency
                    // in the first value, or when the shifted recurrence is
                    // already available and avoids allocating another PHI.
                    if let Some((shifted, preserves_start)) = shifted
                        && (!preserves_start || self.existing.contains_key(&shifted))
                    {
                        let Kind::Counter { header, .. } = node.kind else {
                            unreachable!()
                        };
                        let mut options = self.options[key.options].clone();
                        options.post_increment.remove(&header);
                        let option = self
                            .options
                            .iter()
                            .position(|known| known == &options)
                            .unwrap_or_else(|| {
                                let id = self.options.len();
                                self.options.push(options);
                                id
                            });
                        let child = self.key(shifted, key.before, option)?;
                        work.push(Work::Finish(key, Action::Alias(child)));
                        work.push(Work::Visit(child));
                        continue;
                    }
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
                        Action::Offset { value, delta } => {
                            let delta = self.expanded[&delta];
                            if self.emitter.pointer(&node.ty)?.is_some() {
                                self.emitter.byte_gep(value, delta, key.before)?
                            } else {
                                self.emitter.binary(Opcode::Add, value, delta, key.before)?
                            }
                        }
                        Action::ReusedPost { counter, step } => {
                            let step = self.expanded[&step];
                            if self.emitter.pointer(&node.ty)?.is_some() {
                                self.emitter.byte_gep(counter.phi, step, key.before)?
                            } else {
                                self.emitter
                                    .binary(Opcode::Add, counter.phi, step, key.before)?
                            }
                        }
                        Action::Alias(child) => self.expanded[&child],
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
                            let options = self.counter_options(key.options, header);
                            self.emitted_counters.insert((key.node, options), counter);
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
                                Kind::Unknown(value) => {
                                    self.emitter.available(value, key.before)?;
                                    value
                                }
                                Kind::Binary(op, _, _) => {
                                    self.emitter.binary(op, values[0], values[1], key.before)?
                                }
                                Kind::ByteGep(_, _) => {
                                    self.emitter.byte_gep(values[0], values[1], key.before)?
                                }
                                Kind::MinMax(kind, _, _) => self.emitter.min_max(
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
