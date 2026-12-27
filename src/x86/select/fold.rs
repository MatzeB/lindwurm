//! Folding a load into the instruction that reads it (Python's `_match_load_address_operand`,
//! `_match_binary_load` and `isel/mir_state.py`).
use super::address::AddressMatch;
use super::{Result, Selector};
use crate::hash::HashMap;
use crate::ir::{BlockId, OperandOwner, OperationId, Trait, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, Type};

fn no_standing(cx: &crate::mir::Context, operation: OperationId) -> bool {
    matches!(
        GenericOp::from_id(cx.opcode(operation)),
        Some(GenericOp::Arbitrary | GenericOp::ArbitraryState | GenericOp::StateJoin)
    )
}

fn state_operands(cx: &crate::mir::Context, operation: OperationId) -> Vec<ValueId> {
    cx.operation(operation)
        .operands()
        .iter()
        .filter_map(|&operand| cx.operand(operand).value)
        .filter(|&value| cx.value(value).ty == Type::State)
        .collect()
}

/// The one state `operation` reads; none for a pure operation, and for one that reads an
/// arbitrary state: it waits for nothing, as a builtin call without effects does (Python
/// `_read_state`).
fn read_state(cx: &crate::mir::Context, operation: OperationId) -> Option<ValueId> {
    let states = state_operands(cx, operation);
    let [state] = states[..] else {
        return None;
    };
    if let ValueProducer::Operation(owner) = cx.value(state).owner
        && GenericOp::from_id(cx.opcode(owner)) == Some(GenericOp::ArbitraryState)
    {
        return None;
    }
    Some(state)
}

/// Whether `operation` has a place among the effects of its block: it reads a state, ends the
/// block, or is a comparison that the terminator reads, whose flags do not keep. Any other pure
/// operation is computed wherever between its operands and its readers suits, so a load can
/// fold into it where the load stands (Python `stands_with_readers`).
pub fn stands_with_readers(cx: &crate::mir::Context, operation: OperationId) -> bool {
    if read_state(cx, operation).is_some() || cx.has_trait(operation, &Trait::Terminator) {
        return true;
    }
    matches!(
        GenericOp::from_id(cx.opcode(operation)),
        Some(GenericOp::Icmp | GenericOp::Fcmp)
    ) && cx.operation(operation).results().iter().any(|&result| {
        cx.value(result).uses().iter().any(|&use_| {
            matches!(cx.operand(use_).owner, OperandOwner::Operation(user)
                if cx.has_trait(user, &Trait::Terminator))
        })
    })
}

/// How far each state made in `block` is from the states the block starts with, by the longest
/// way: a state has a higher rank than every state it comes after (Python `_state_ranks`).
fn state_ranks(cx: &crate::mir::Context, block: BlockId) -> HashMap<ValueId, i64> {
    let mut ranks: HashMap<ValueId, i64> = HashMap::default();
    for &operation in cx.block(block).operations() {
        for &result in cx.operation(operation).results() {
            if cx.value(result).ty != Type::State || ranks.contains_key(&result) {
                continue;
            }
            let mut stack = vec![result];
            while let Some(&value) = stack.last() {
                let owner = match cx.value(value).owner {
                    ValueProducer::Operation(owner) if cx.operation(owner).block == Some(block) => {
                        owner
                    }
                    _ => {
                        ranks.insert(value, 0);
                        stack.pop();
                        continue;
                    }
                };
                let inputs = state_operands(cx, owner);
                let missing: Vec<ValueId> = inputs
                    .iter()
                    .copied()
                    .filter(|state| !ranks.contains_key(state))
                    .collect();
                if !missing.is_empty() {
                    stack.extend(missing);
                    continue;
                }
                let rank = 1 + inputs.iter().map(|state| ranks[state]).max().unwrap_or(-1);
                ranks.insert(value, rank);
                stack.pop();
            }
        }
    }
    ranks
}

/// The state `block` ends with: what its terminator reads, or hands to its first edge (Python
/// `_end_state`).
fn end_state(cx: &crate::mir::Context, block: BlockId) -> Option<ValueId> {
    let &last = cx.block(block).operations().last()?;
    if let Some(state) = read_state(cx, last) {
        return Some(state);
    }
    for &edge in cx.block(block).outgoing() {
        for &operand in cx.edge(edge).operands() {
            if let Some(value) = cx.operand(operand).value
                && cx.value(value).ty == Type::State
            {
                return Some(value);
            }
        }
    }
    None
}

/// The earlier of two states of a block; none is no state at all. Two parallel reads of one
/// state are both behind that state, which is then the answer: neither read is in front of the
/// other (Python `_earlier`).
fn earlier(
    cx: &crate::mir::Context,
    first: Option<ValueId>,
    second: Option<ValueId>,
    ranks: &HashMap<ValueId, i64>,
) -> Option<ValueId> {
    let Some(a) = first else {
        return second;
    };
    let Some(b) = second else {
        return first;
    };
    if a == b {
        return first;
    }
    let rank = |value: ValueId| ranks.get(&value).copied().unwrap_or(0);
    let difference = rank(a) - rank(b);
    if difference != 0 {
        return if difference < 0 { first } else { second };
    }
    if let (ValueProducer::Operation(x), ValueProducer::Operation(y)) =
        (cx.value(a).owner, cx.value(b).owner)
    {
        let read = read_state(cx, x);
        if read.is_some() && read == read_state(cx, y) {
            return read;
        }
    }
    first
}

/// The state each operation stands at, for conservative matching; it is not state wiring
/// (Python `standing_states`).
///
/// An operation that reads a state stands there. A pure operation stands where the earliest of
/// its users in the block does, and at the end of the block where an edge or another block
/// reads it or nothing does. None is a block that ends without a state. The order of the
/// operation lists is not read.
pub fn standing_states(
    cx: &crate::mir::Context,
    function: &crate::mir::MIFunction,
) -> HashMap<OperationId, Option<ValueId>> {
    let mut result: HashMap<OperationId, Option<ValueId>> = HashMap::default();
    let blocks = function.blocks(cx);
    for &block in &blocks[..blocks.len() - 1] {
        let ranks = state_ranks(cx, block);
        let end = end_state(cx, block);
        for &operation in cx.block(block).operations() {
            if result.contains_key(&operation) || no_standing(cx, operation) {
                continue;
            }
            let mut stack = vec![operation];
            while let Some(&current) = stack.last() {
                if result.contains_key(&current) {
                    stack.pop();
                    continue;
                }
                let state = read_state(cx, current);
                if state.is_some() || cx.has_trait(current, &Trait::Terminator) {
                    result.insert(current, state.or(end));
                    stack.pop();
                    continue;
                }
                // The operations of the block that read a result, and whether anything else
                // does: an edge or another block.
                let mut users: Vec<OperationId> = Vec::new();
                let mut elsewhere = false;
                for &value in cx.operation(current).results() {
                    for &use_ in cx.value(value).uses() {
                        match cx.operand(use_).owner {
                            OperandOwner::Operation(user)
                                if cx.operation(user).block == Some(block) =>
                            {
                                users.push(user)
                            }
                            _ => elsewhere = true,
                        }
                    }
                }
                users.retain(|&user| !no_standing(cx, user));
                let missing: Vec<OperationId> = users
                    .iter()
                    .copied()
                    .filter(|user| !result.contains_key(user))
                    .collect();
                if !missing.is_empty() {
                    stack.extend(missing);
                    continue;
                }
                let (mut standing, rest) = if elsewhere || users.is_empty() {
                    (end, &users[..])
                } else {
                    (result[&users[0]], &users[1..])
                };
                for user in rest {
                    standing = earlier(cx, standing, result[user], &ranks);
                }
                result.insert(current, standing);
                stack.pop();
            }
        }
    }
    result
}

/// What a load fold may do beyond the default of one reader in the same block.
#[derive(Clone, Debug, Default)]
pub struct Fold {
    /// Move the load's sole pure user to the load's state (it has no ordered effects).
    pub hoist_consumer: Option<OperationId>,
    /// The exact replacement inputs when selection absorbs an intermediate operation.
    pub hoist_inputs: Option<Vec<ValueId>>,
    /// Permit a volatile read with a pure-consumer hoist.
    pub preserve_volatile: bool,
    /// Operations that also read the load (BLSR's `x & (x - 1)`).
    pub absorbed: Vec<OperationId>,
}

fn state_input_of(cx: &crate::mir::Context, op: OperationId) -> Option<ValueId> {
    crate::mir::state::optional_input_state(cx, op)
}

impl Selector<'_> {
    /// Whether an effect stands between `load` and a consumer of its block that has a place
    /// among the effects ([`stands_with_readers`]).
    ///
    /// Such a consumer has to stand at the state the load reads, or behind nothing but the load
    /// and reads of that same state: equal input states prove that the reads belong to one
    /// parallel group. Serial loads, calls, stores and unknown effects are barriers. A consumer
    /// without a place crosses nothing. This does not replace the dependency cycle check.
    pub(super) fn load_fold_crosses_barrier(
        &self,
        load: OperationId,
        consumer: OperationId,
    ) -> bool {
        let same_block = self.cx.operation(consumer).block == self.cx.operation(load).block;
        if same_block && !stands_with_readers(self.cx, consumer) {
            return false;
        }
        if !same_block {
            return true;
        }
        let incoming = state_input_of(self.cx, load).expect("a load's state");
        let Some(state) = self.standing.get(&consumer).copied().flatten() else {
            return true;
        };
        let mut pending = vec![state];
        while let Some(value) = pending.pop() {
            if value == incoming {
                continue;
            }
            let ValueProducer::Operation(owner) = self.cx.value(value).owner else {
                return true;
            };
            match GenericOp::from_id(self.cx.opcode(owner)) {
                Some(GenericOp::StateJoin) => pending.extend(
                    self.cx
                        .operation(owner)
                        .operands()
                        .iter()
                        .filter_map(|&operand| self.cx.operand(operand).value),
                ),
                Some(GenericOp::Load)
                    if matches!(matchers::generic(self.cx, owner), GenericProps::Load(l) if l.ordering.is_none() && !l.volatile)
                        && state_input_of(self.cx, owner) == Some(incoming) => {}
                _ => return true,
            }
        }
        false
    }

    /// Move `load` to read at `target` where the effects in between do not write its bytes
    /// (`isel::mir_state::sink_load_state`); the selected effects are those with a state.
    pub fn sink_load(&mut self, load: OperationId, target: ValueId) -> bool {
        let state_map = &self.state_map;
        crate::isel::mir_state::sink_load_state(
            self.cx,
            self.source,
            self.data,
            &self.layout,
            &self.policy.disambiguation,
            load,
            target,
            &|operation| state_map.contains_key(&operation),
        )
    }

    /// Move the load to read at the state the user stands at, where the instruction taking it
    /// as a memory operand stands, if the effects in between do not write its bytes (Python's
    /// `_sink_load_to_user`).
    fn sink_load_to_user(&mut self, load: OperationId, user: OperationId) -> bool {
        let Some(target) = self.standing.get(&user).copied().flatten() else {
            return false;
        };
        match self.cx.value(target).owner {
            ValueProducer::Operation(owner)
                if self.cx.operation(owner).block == self.cx.operation(load).block => {}
            _ => return false,
        }
        self.sink_load(load, target)
    }

    /// Check the other data inputs against a load moved into its consumer: an unscheduled graph
    /// cannot exclude a later definition that consumes the load's state.
    fn load_fold_would_cycle(
        &self,
        load: OperationId,
        consumer: OperationId,
        inputs: Option<&[ValueId]>,
    ) -> bool {
        let operands: Vec<ValueId> = match inputs {
            Some(inputs) => inputs.to_vec(),
            None => self
                .cx
                .operation(consumer)
                .operands()
                .iter()
                .filter_map(|&o| self.cx.operand(o).value)
                .collect(),
        };
        let data = operands.into_iter().filter(|&v| {
            self.cx.value(v).ty != Type::State
                && self.cx.value(v).owner != ValueProducer::Operation(load)
        });
        self.depends_on(data.collect(), load)
    }

    /// Whether one of `values`, which an operation of the load's block reads, is made by `load` or
    /// of what it makes.
    ///
    /// The walk goes backwards from `values`. It ends at the state the load reads, since nothing the
    /// load depends on depends on the load; without that end it would follow the effects back to the
    /// start of the block for every load. It ends at definitions of other blocks as well: one that
    /// read the load would stand below the load's block, not above it.
    pub(super) fn depends_on(&self, values: Vec<ValueId>, load: OperationId) -> bool {
        let incoming = crate::mir::state::optional_input_state(self.cx, load);
        let block = self.cx.operation(load).block;
        let mut pending = values;
        let mut seen = crate::hash::HashSet::default();
        while let Some(value) = pending.pop() {
            if Some(value) == incoming || !seen.insert(value) {
                continue;
            }
            let ValueProducer::Operation(owner) = self.cx.value(value).owner else {
                continue;
            };
            if owner == load {
                return true;
            }
            let data = self.cx.operation(owner);
            if data.block == block {
                let operands = data.operands().iter();
                pending.extend(operands.filter_map(|&o| self.cx.operand(o).value));
            }
        }
        false
    }

    /// A read whose value can be shared without contracting a state edge.
    pub fn is_independent_load(&mut self, load: OperationId) -> bool {
        let state = self.state_input(load);
        let arbitrary = crate::mir::state::is_arbitrary(self.cx, state);
        arbitrary
            && self
                .cx
                .operation(load)
                .results()
                .iter()
                .filter(|&&r| self.cx.value(r).ty == Type::State)
                .all(|&r| self.cx.value(r).uses().is_empty())
    }

    /// Match a load that the instruction using `source_value` can read from memory instead.
    pub fn match_load_address_operand(
        &mut self,
        source_value: ValueId,
        fold: &Fold,
    ) -> Result<Option<(OperationId, AddressMatch)>> {
        let mut source_value = source_value;
        let Some(owner) = matchers::defining_op(self.cx, source_value) else {
            return Ok(None);
        };
        let mut frozen = None;
        if GenericOp::from_id(self.cx.opcode(owner)) == Some(GenericOp::Freeze)
            && self.cx.value(source_value).uses().len() == 1
        {
            // The bits an instruction reads from memory are fixed: a freeze of a load it reads
            // changes nothing.
            frozen = Some(source_value);
            source_value = matchers::operand_value(self.cx, self.cx.operation(owner).operands()[0]);
            if matchers::defining_op(self.cx, source_value).is_none()
                || self.value_map.contains_key(&frozen.expect("frozen"))
            {
                return Ok(None);
            }
        }
        let Some(load) = matchers::defining_op(self.cx, source_value) else {
            return Ok(None);
        };
        if GenericOp::from_id(self.cx.opcode(load)) != Some(GenericOp::Load) {
            return Ok(None);
        }
        let GenericProps::Load(props) = matchers::generic(self.cx, load).clone() else {
            return Ok(None);
        };
        if props.extension.is_some()
            || props.ordering.is_some()
            || (props.volatile && (!fold.preserve_volatile || fold.hoist_consumer.is_none()))
        {
            return Ok(None);
        }
        let uses: Vec<_> = self.cx.value(source_value).uses().to_vec();
        if !fold.absorbed.is_empty() {
            let mut readers = vec![fold.hoist_consumer];
            readers.extend(fold.absorbed.iter().map(|&a| Some(a)));
            let owned_by_reader = |use_: crate::ir::OperandId| match self.cx.operand(use_).owner {
                OperandOwner::Operation(user) => readers.contains(&Some(user)),
                OperandOwner::Edge(_) => false,
            };
            if frozen.is_some() || !uses.iter().all(|&u| owned_by_reader(u)) {
                return Ok(None);
            }
        } else if uses.len() != 1 {
            return Ok(None);
        }
        let pointer = matchers::operand_value(self.cx, self.cx.operation(load).operands()[0]);
        if !props.volatile && self.is_independent_load(load) {
            // Keep shared reads available for placement to hoist and retain in a register.
            return Ok(Some((
                load,
                self.match_load_address(load, pointer, 64, false, true)?,
            )));
        }
        let use_ = self.cx.value(frozen.unwrap_or(source_value)).uses()[0];
        let OperandOwner::Operation(user) = self.cx.operand(use_).owner else {
            return Ok(None);
        };
        let user = match fold.hoist_consumer {
            Some(consumer) if !fold.absorbed.is_empty() => consumer,
            _ => user,
        };
        let consumer = fold.hoist_consumer.unwrap_or(user);
        let mut hoist_inputs = fold.hoist_inputs.clone();
        if let Some(frozen) = frozen {
            let inputs = hoist_inputs.unwrap_or_else(|| {
                self.cx
                    .operation(consumer)
                    .operands()
                    .iter()
                    .filter_map(|&o| self.cx.operand(o).value)
                    .collect()
            });
            hoist_inputs = Some(
                inputs
                    .into_iter()
                    .map(|v| if v == frozen { source_value } else { v })
                    .collect(),
            );
        }
        // Sibling loads with the same input state can be crossed. Other effects block folding
        // unless the caller permits hoisting this exact pure user.
        if self.value_map.contains_key(&source_value)
            || self.state_map.contains_key(&load)
            || self.cx.operation(load).block != self.cx.operation(consumer).block
            || (Some(user) != fold.hoist_consumer
                && self.load_fold_crosses_barrier(load, user)
                && !self.sink_load_to_user(load, user))
            || self.load_fold_would_cycle(load, consumer, hoist_inputs.as_deref())
        {
            return Ok(None);
        }
        Ok(Some((
            load,
            self.match_load_address(load, pointer, 64, false, true)?,
        )))
    }

    /// Choose the register operand and a legal memory operand for a binary operation: prefer an
    /// ordered load over an independent read, so placement can share the latter.
    pub fn match_binary_load(
        &mut self,
        lhs: ValueId,
        rhs: ValueId,
        commutative: bool,
    ) -> Result<(ValueId, Option<(OperationId, AddressMatch)>)> {
        let matched = self.match_load_address_operand(rhs, &Fold::default())?;
        let rhs_independent = match &matched {
            Some((load, _)) => self.is_independent_load(*load),
            None => false,
        };
        if commutative && (matched.is_none() || rhs_independent) {
            let other = self.match_load_address_operand(lhs, &Fold::default())?;
            if let Some((load, address)) = other
                && (matched.is_none() || !self.is_independent_load(load))
            {
                return Ok((rhs, Some((load, address))));
            }
        }
        Ok((lhs, matched))
    }
}
