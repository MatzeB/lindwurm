//! Instruction scheduling within blocks (Python `scheduler/schedule.py`): libfirm's normal
//! scheduler with an extra rule for loop-carried block arguments, then repair of the lifetimes of
//! unspillable registers such as EFLAGS, by moving, recomputing or copying their producers.
//!
//! `schedule_function` requires placed MIR and leaves every block in an order that respects its
//! operands, with the terminator last and unscheduled operations first.

use crate::graph::dfs::postorder;
use crate::graph::dominance::DominatorTree;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperandId, OperandOwner, OperationId, Trait, ValueId, ValueProducer};
use crate::mir::{Context, MIFunction, OperationProperties, Type, add_mi_operand};
use crate::scheduler::pressure::PressureBank;
use crate::x86::access::{block_of, operand_values, owner_of, value_of_operand};
use crate::x86::extension_analysis::{opcode_of, property};
use crate::x86::instructions::traits;
use crate::x86::operands::PropValue;
use crate::x86::placement::clone_properties;
use crate::x86::registers::{Register, RegisterUnits};
use crate::x86::schedule::flags::{prepare_rematerialization, recompute_flags};

pub type Failure = String;

/// A set of registers, as the scheduler's `registers` arguments.
#[derive(Clone, Debug, Default)]
pub struct Registers {
    pub list: Vec<Register>,
    pub units: RegisterUnits,
}

impl Registers {
    pub fn new(list: &[Register]) -> Self {
        let mut units = RegisterUnits::EMPTY;
        for register in list {
            units.insert(&register.units());
        }
        Self {
            list: list.to_vec(),
            units,
        }
    }
    pub fn is_empty(&self) -> bool {
        self.list.is_empty()
    }
    pub fn union(&self, other: &Self) -> Self {
        let mut list = self.list.clone();
        for &register in &other.list {
            if !list.contains(&register) {
                list.push(register);
            }
        }
        Self::new(&list)
    }
    /// The registers that share a unit with `units`.
    fn overlapping(&self, units: &RegisterUnits) -> Vec<Register> {
        self.list
            .iter()
            .copied()
            .filter(|r| r.units().intersects(units))
            .collect()
    }
}

pub fn describe(cx: &Context, operation: OperationId) -> String {
    cx.op_name(cx.operation(operation).name).name.to_string()
}

fn block_label(cx: &Context, block: BlockId) -> String {
    cx.block(block).label.escaped().to_string()
}

pub fn position(cx: &Context, block: BlockId, operation: OperationId) -> usize {
    cx.block(block)
        .operations()
        .iter()
        .position(|&o| o == operation)
        .expect("an operation of the block")
}

/// The terminator of `block`, which need not be in last place yet.
pub fn terminator(cx: &Context, block: BlockId) -> OperationId {
    cx.block(block)
        .operations()
        .iter()
        .rev()
        .copied()
        .find(|&o| cx.has_trait(o, &Trait::Terminator))
        .unwrap_or_else(|| {
            panic!(
                "{}: block with edges has no terminator",
                block_label(cx, block)
            )
        })
}

pub fn use_operation(cx: &Context, use_: OperandId) -> OperationId {
    match cx.operand(use_).owner {
        OperandOwner::Edge(edge) => terminator(cx, cx.edge(edge).source),
        OperandOwner::Operation(operation) => operation,
    }
}

fn is_terminator(cx: &Context, operation: OperationId) -> bool {
    cx.has_trait(operation, &Trait::Terminator)
}

pub fn is_state(cx: &Context, value: ValueId) -> bool {
    matches!(cx.value(value).ty, Type::State | Type::AntiDependency)
}

/// The register units an operation overwrites: its fixed-register results and its clobbers.
pub fn clobbered_register_units(cx: &Context, operation: OperationId) -> RegisterUnits {
    let mut result = RegisterUnits::EMPTY;
    for &value in cx.operation(operation).results() {
        if let Type::Register(fixed) = &cx.value(value).ty {
            result.insert(&fixed.register.units());
        }
    }
    if let Some(PropValue::Clobbers(units)) = property(cx, operation, "clobbers") {
        result.insert(units);
    }
    result
}

fn defined_unspillable_registers(
    cx: &Context,
    operation: OperationId,
    registers: &Registers,
) -> Vec<Register> {
    let mut units = RegisterUnits::EMPTY;
    for &value in cx.operation(operation).results() {
        if let Type::Register(fixed) = &cx.value(value).ty {
            units.insert(&fixed.register.units());
        }
    }
    registers.overlapping(&units)
}

fn clobbered_unspillable_registers(
    cx: &Context,
    operation: OperationId,
    registers: &Registers,
) -> Vec<Register> {
    registers.overlapping(&clobbered_register_units(cx, operation))
}

pub fn is_unspillable_type(ty: &Type, registers: &Registers) -> bool {
    matches!(ty, Type::Register(fixed) if fixed.register.units().intersects(&registers.units))
}

pub fn is_unspillable_result(cx: &Context, value: ValueId, registers: &Registers) -> bool {
    is_unspillable_type(&cx.value(value).ty, registers)
}

fn intersects(a: &[Register], b: &[Register]) -> bool {
    a.iter().any(|r| b.contains(r))
}

/// Positions of the selected same-block result uses.
fn use_positions(
    cx: &Context,
    block: BlockId,
    operation: OperationId,
    positions: &HashMap<OperationId, usize>,
    registers: &Registers,
    unspillable: Option<bool>,
) -> Vec<usize> {
    let mut result = Vec::new();
    for &value in cx.operation(operation).results() {
        let is_unspillable = is_unspillable_result(cx, value, registers);
        if unspillable.is_some_and(|wanted| wanted != is_unspillable) {
            continue;
        }
        for &use_ in cx.value(value).uses() {
            let user = use_operation(cx, use_);
            if cx.operation(user).block == Some(block) {
                result.push(positions[&user]);
            }
        }
    }
    result
}

fn position_map(operations: &[OperationId]) -> HashMap<OperationId, usize> {
    operations
        .iter()
        .enumerate()
        .map(|(i, &o)| (o, i))
        .collect()
}

/// Move an operation rightward, preserving all non-target result uses.
fn move_before(
    cx: &Context,
    operations: &mut Vec<OperationId>,
    index: usize,
    before_index: usize,
) -> bool {
    let operation = operations[index];
    if is_terminator(cx, operation) {
        return false;
    }
    operations.remove(index);
    let at = (before_index - 1).min(operations.len());
    operations.insert(at, operation);
    true
}

/// Move an operation rightward when no dependency or terminator blocks it.
fn move_after(
    cx: &Context,
    block: BlockId,
    operations: &mut Vec<OperationId>,
    index: usize,
    after_index: usize,
    positions: &HashMap<OperationId, usize>,
    registers: &Registers,
) -> bool {
    let operation = operations[index];
    if is_terminator(cx, operation) || is_terminator(cx, operations[after_index]) {
        return false;
    }
    let users = use_positions(cx, block, operation, positions, registers, None);
    if users.iter().any(|&p| p <= after_index) {
        return false;
    }
    operations.remove(index);
    // `after_index` shifts left by one when removing an earlier operation, so inserting at the
    // old index places the operation immediately after it.
    let at = after_index.min(operations.len());
    operations.insert(at, operation);
    true
}

/// Move an operation leftward when all of its inputs remain available.
fn move_earlier(
    cx: &Context,
    operations: &mut Vec<OperationId>,
    index: usize,
    before_index: usize,
    positions: &HashMap<OperationId, usize>,
) -> bool {
    let operation = operations[index];
    if is_terminator(cx, operation) {
        return false;
    }
    for value in operand_values(cx, operation) {
        let Some(definition) = owner_of(cx, value) else {
            continue;
        };
        if cx.operation(definition).block == cx.operation(operation).block
            && positions[&definition] >= before_index
        {
            return false;
        }
    }
    operations.remove(index);
    operations.insert(before_index, operation);
    true
}

/// Move clobbers out of unspillable-register live ranges. Physical definitions such as EFLAGS
/// also impose an anti-dependency: a later write must not happen until every use of the previous
/// value is complete.
pub fn fix_unspillable_register_ranges(cx: &mut Context, block: BlockId, registers: &Registers) {
    if registers.is_empty() {
        return;
    }
    let mut operations = cx.block(block).operations().to_vec();
    let mut seen_orders: HashSet<Vec<OperationId>> = HashSet::default();
    loop {
        if !seen_orders.insert(operations.clone()) {
            break;
        }
        let mut moved = false;
        let positions = position_map(&operations);
        for index in 0..operations.len() {
            let operation = operations[index];
            let fixed = defined_unspillable_registers(cx, operation, registers);
            if fixed.is_empty() {
                continue;
            }
            let users = use_positions(cx, block, operation, &positions, registers, Some(true));
            if users.is_empty() {
                continue;
            }
            let first_use = *users.iter().min().expect("a use");
            let last_use = *users.iter().max().expect("a use");
            let Some(clobber_index) = (index + 1..last_use).find(|&between| {
                intersects(
                    &clobbered_unspillable_registers(cx, operations[between], registers),
                    &fixed,
                )
            }) else {
                continue;
            };
            // Prefer placing the defining operation immediately before its first use. This also
            // works when that use is the terminator.
            if clobber_index < first_use {
                let others =
                    use_positions(cx, block, operation, &positions, registers, Some(false));
                if !others.iter().any(|&p| p < first_use) {
                    moved = move_before(cx, &mut operations, index, first_use);
                    if moved {
                        break;
                    }
                }
            }
            // If another result needs the definition to stay where it is, postpone the clobber
            // until the whole flag lifetime is over.
            moved = move_after(
                cx,
                block,
                &mut operations,
                clobber_index,
                last_use,
                &positions,
                registers,
            );
            if moved {
                break;
            }
            // Two live flag values can also be serialized by consuming the older one before the
            // newer definition, provided that use does not itself depend on anything in between.
            let mut sorted = users.clone();
            sorted.sort_unstable();
            if let Some(use_index) = sorted.into_iter().find(|&p| p > clobber_index) {
                moved = move_earlier(cx, &mut operations, use_index, clobber_index, &positions);
                if moved {
                    break;
                }
            }
        }
        if !moved {
            break;
        }
    }
    if operations != cx.block(block).operations() {
        cx.reorder_operations(block, operations);
    }
}

pub fn check_unspillable_register_ranges(
    cx: &Context,
    block: BlockId,
    registers: &Registers,
) -> Result<(), Failure> {
    let operations = cx.block(block).operations();
    let positions = position_map(operations);
    for (index, &operation) in operations.iter().enumerate() {
        let fixed = defined_unspillable_registers(cx, operation, registers);
        if fixed.is_empty() {
            continue;
        }
        for use_index in use_positions(cx, block, operation, &positions, registers, Some(true)) {
            for between in index + 1..use_index {
                let clobbered = clobbered_unspillable_registers(cx, operations[between], registers);
                if intersects(&clobbered, &fixed) {
                    return Err(format!(
                        "{}: {} clobbers a register between {} and {}",
                        block_label(cx, block),
                        describe(cx, operations[between]),
                        describe(cx, operation),
                        describe(cx, operations[use_index]),
                    ));
                }
            }
        }
    }
    Ok(())
}

/// Whether the computation behind `result` can be repeated for flags: no flag inputs or state.
/// The target must also be able to copy its properties.
pub fn is_clonable_definition(cx: &Context, result: ValueId, registers: &Registers) -> bool {
    let Some(operation) = owner_of(cx, result) else {
        return false;
    };
    is_repeatable_link(cx, operation)
        && !operand_values(cx, operation)
            .into_iter()
            .any(|value| is_unspillable_result(cx, value, registers))
        && cx
            .operation(operation)
            .results()
            .iter()
            .all(|&output| output == result || !is_unspillable_result(cx, output, registers))
}

/// Whether `operation` can be repeated where the flags it reads, if any, are still there.
fn is_repeatable_link(cx: &Context, operation: OperationId) -> bool {
    if is_terminator(cx, operation)
        || cx.has_trait(operation, &Trait::Keep)
        || cx.has_trait(operation, &Trait::Clobbers)
    {
        return false;
    }
    cx.operation(operation).operands().iter().all(|&o| {
        cx.operand(o)
            .value
            .is_some_and(|v| cx.value(v).ty != Type::State)
    }) && cx
        .operation(operation)
        .results()
        .iter()
        .all(|&v| cx.value(v).ty != Type::State)
}

fn definition_properties(
    cx: &Context,
    result: ValueId,
    registers: &Registers,
) -> Option<OperationProperties> {
    if !is_clonable_definition(cx, result, registers) {
        return None;
    }
    clone_properties(cx, owner_of(cx, result)?)
}

/// Prepare the whole chain before redirecting any readers.
fn link_properties(cx: &Context, links: &[OperationId]) -> Option<Vec<OperationProperties>> {
    links
        .iter()
        .map(|&link| clone_properties(cx, link))
        .collect()
}

/// A copy of operation with the target's properties and the original operand constraints.
fn clone_before(
    cx: &mut Context,
    operation: OperationId,
    properties: OperationProperties,
    before: OperationId,
) -> OperationId {
    let block = block_of(cx, before);
    let name = cx.operation(operation).name;
    let constraints = cx
        .properties::<OperationProperties>(operation)
        .expect("properties")
        .operand_constraints
        .clone();
    let values = operand_values(cx, operation);
    let clone = cx.add_operation(block, name, properties);
    for (value, constraint) in values.into_iter().zip(constraints) {
        add_mi_operand(cx, clone, Some(value), constraint);
    }
    for result in cx.operation(operation).results().to_vec() {
        let ty = cx.value(result).ty.clone();
        cx.add_result(clone, ty);
    }
    let index = position(cx, block, before);
    cx.move_operation(clone, block, index);
    clone
}

type Dominates<'a> = &'a DominatorTree<BlockId>;

fn dominates(tree: Dominates, definition: BlockId, destination: BlockId) -> bool {
    definition == destination
        || (tree.is_reachable(definition)
            && tree.is_reachable(destination)
            && tree.dominates(definition, destination))
}

fn inputs_available(
    cx: &Context,
    operation: OperationId,
    block: BlockId,
    index: usize,
    tree: Dominates,
) -> bool {
    for value in operand_values(cx, operation) {
        if let Some(definition) = owner_of(cx, value)
            && cx.operation(definition).block == Some(block)
        {
            if position(cx, block, definition) >= index {
                return false;
            }
            continue;
        }
        let Some(home) = cx.value_block(value) else {
            return false;
        };
        if !dominates(tree, home, block) {
            return false;
        }
    }
    true
}

/// The values the repair replaced, in the order they were first replaced: the old producer or
/// its copy, with the result that stands for it.
#[derive(Default)]
pub struct Cleanup(Vec<(OperationId, ValueId)>);

impl Cleanup {
    fn set(&mut self, operation: OperationId, value: ValueId) {
        match self.0.iter_mut().find(|(o, _)| *o == operation) {
            Some(entry) => entry.1 = value,
            None => self.0.push((operation, value)),
        }
    }
}

/// Move the producer of `result`, if its position allows, to after the clobber `after`.
fn try_move(
    cx: &mut Context,
    block: BlockId,
    after: Option<OperationId>,
    result: ValueId,
    registers: &Registers,
) -> bool {
    let Some(operation) = owner_of(cx, result) else {
        return false;
    };
    let Some(after) = after else { return false };
    if cx.operation(operation).block != Some(block) {
        return false;
    }
    // Moving a carry-consuming producer across a flag write is unsafe.
    if is_terminator(cx, operation)
        || operand_values(cx, operation)
            .into_iter()
            .any(|v| is_unspillable_result(cx, v, registers))
    {
        return false;
    }
    let mut operations = cx.block(block).operations().to_vec();
    let positions = position_map(&operations);
    let (index, after_index) = (positions[&operation], positions[&after]);
    if index >= after_index {
        return false;
    }
    if move_after(
        cx,
        block,
        &mut operations,
        index,
        after_index,
        &positions,
        registers,
    ) {
        cx.reorder_operations(block, operations);
        return true;
    }
    false
}

fn restore_flags(
    cx: &mut Context,
    uses: &[OperandId],
    block: BlockId,
    after: Option<OperationId>,
    registers: &Registers,
    tree: Dominates,
    cleanup: &mut Cleanup,
) -> Result<(), Failure> {
    let mut result = value_of_operand(cx, uses[0]);
    let producer = owner_of(cx, result).expect("a produced flag value");
    let boundary = after.map_or("block entry".to_string(), |a| describe(cx, a));
    let fail = |cx: &Context, reason: &str, result: ValueId| -> Failure {
        format!(
            "{}: cannot restore {} for {} after {}: {}",
            block_label(cx, block),
            describe(cx, owner_of(cx, result).unwrap_or(producer)),
            describe(cx, use_operation(cx, uses[0])),
            boundary,
            reason
        )
    };
    if after.is_some_and(|a| is_terminator(cx, a)) {
        return Err(fail(cx, "clobber at terminator", result));
    }
    if try_move(cx, block, after, result, registers) {
        return Ok(());
    }
    {
        let index = after.map_or(0, |a| position(cx, block, a) + 1);
        let original = owner_of(cx, result).expect("a producer");
        let unspillable: Vec<ValueId> = cx
            .operation(original)
            .results()
            .iter()
            .copied()
            .filter(|&o| is_unspillable_result(cx, o, registers))
            .collect();
        // Repairing multiple physical flag families together needs a different contract. For
        // now a replacement may only define the requested one.
        if unspillable.len() == 1 {
            let anchor = cx.block(block).operations()[index];
            if let Some(cheaper) = recompute_flags(cx, original, anchor) {
                let required = cx.value(result).ty.clone();
                let Type::Register(required) = required else {
                    panic!("a fixed-register flag value")
                };
                let replacement = cx.operation(cheaper).results()[0];
                let ok = matches!(&cx.value(replacement).ty, Type::Register(r)
                    if r.register.units().intersects(&required.register.units()))
                    && definition_properties(cx, replacement, registers).is_some()
                    && inputs_available(cx, cheaper, block, index, tree);
                if ok {
                    for &use_ in uses {
                        cx.set_operand(use_, Some(replacement));
                    }
                    cleanup.set(original, result);
                    cleanup.set(cheaper, replacement);
                    return Ok(());
                }
                // A result-based TEST may be unavailable where repeating the original operands
                // would work. Discard the proposal and try the normal preparation/cloning path.
                cx.invalidate_operation(cheaper);
            }
        }
    }
    let properties = if let Some(properties) = definition_properties(cx, result, registers) {
        properties
    } else {
        let Type::Register(required) = cx.value(result).ty.clone() else {
            panic!("a fixed-register flag value")
        };
        let Some(replacement) = prepare_rematerialization(cx, result) else {
            return Err(fail(
                cx,
                "clobber requires an unsupported rematerialization",
                result,
            ));
        };
        result = replacement;
        let right_family = matches!(&cx.value(result).ty, Type::Register(r)
            if r.register.units().intersects(&required.register.units()));
        if !right_family {
            return Err(fail(
                cx,
                "rematerialization hook returned the wrong register family",
                result,
            ));
        }
        if uses.iter().any(|&u| value_of_operand(cx, u) != result) {
            return Err(fail(
                cx,
                "rematerialization hook did not redirect existing uses",
                result,
            ));
        }
        let Some(properties) = definition_properties(cx, result, registers) else {
            return Err(fail(
                cx,
                "rematerialization hook returned a nonrepeatable producer",
                result,
            ));
        };
        if try_move(cx, block, after, result, registers) {
            return Ok(());
        }
        properties
    };
    let index = after.map_or(0, |a| position(cx, block, a) + 1);
    let producer = owner_of(cx, result).expect("a producer");
    if !inputs_available(cx, producer, block, index, tree) {
        return Err(fail(
            cx,
            "producer operands do not dominate the restoration point",
            result,
        ));
    }
    let anchor = cx.block(block).operations()[index];
    let clone = clone_before(cx, producer, properties, anchor);
    let clone_result = cx.operation(clone).results()[cx.value(result).number()];
    cleanup.set(producer, result);
    cleanup.set(clone, clone_result);
    for &use_ in uses {
        cx.set_operand(use_, Some(clone_result));
    }
    Ok(())
}

pub type Deferred = Vec<(BlockId, Vec<OperandId>)>;

/// Repair a suffix once, restoring flags at each conflicting boundary. Insertions happen behind
/// the reverse cursor and have no flag inputs. A target normalization may replace an earlier
/// producer, so recover the predecessor from the current operation's identity after every
/// mutation.
///
/// Uses that reach the block's start with a producer in the block's only predecessor go to
/// `deferred`, where given, instead of being restored: `restore_or_keep_across_edges` decides
/// about them once every block's own lifetimes are repaired.
fn repair_unspillable_registers(
    cx: &mut Context,
    block: BlockId,
    registers: &Registers,
    tree: Dominates,
    cleanup: &mut Cleanup,
    mut deferred: Option<&mut Deferred>,
) -> Result<(), Failure> {
    for &register in &registers.list {
        let units = register.units();
        let mut pending: Vec<OperandId> = Vec::new();
        let mut index = cx.block(block).operations().len() as isize - 1;
        while index >= 0 {
            let operation = cx.block(block).operations()[index as usize];
            if !pending.is_empty() {
                let value = value_of_operand(cx, pending[0]);
                let owner = owner_of(cx, value).expect("a produced flag value");
                if owner == operation {
                    pending.clear();
                } else if clobbered_register_units(cx, operation).intersects(&units) {
                    restore_flags(
                        cx,
                        &pending,
                        block,
                        Some(operation),
                        registers,
                        tree,
                        cleanup,
                    )?;
                    pending.clear();
                }
            }
            let inputs: Vec<OperandId> = cx
                .operation(operation)
                .operands()
                .iter()
                .copied()
                .filter(|&o| {
                    matches!(&cx.value(value_of_operand(cx, o)).ty, Type::Register(r) if r.register.units().intersects(&units))
                })
                .collect();
            if !inputs.is_empty() {
                let value = value_of_operand(cx, inputs[0]);
                if owner_of(cx, value).is_none() {
                    return Err(format!(
                        "{}: block argument uses an unspillable register",
                        block_label(cx, block)
                    ));
                }
                if inputs.iter().any(|&o| value_of_operand(cx, o) != value) {
                    return Err(format!(
                        "{}: requires different values of {}",
                        describe(cx, operation),
                        register.name()
                    ));
                }
                if !pending.is_empty() && value_of_operand(cx, pending[0]) != value {
                    restore_flags(
                        cx,
                        &pending,
                        block,
                        Some(operation),
                        registers,
                        tree,
                        cleanup,
                    )?;
                    pending.clear();
                }
                pending.extend(inputs);
            }
            index = position(cx, block, operation) as isize - 1;
        }
        if !pending.is_empty() {
            let value = value_of_operand(cx, pending[0]);
            match deferred.as_deref_mut() {
                Some(deferred) if from_only_predecessor(cx, value, block) => {
                    deferred.push((block, pending))
                }
                _ => restore_flags(cx, &pending, block, None, registers, tree, cleanup)?,
            }
        }
    }
    Ok(())
}

/// Whether `value` is defined in the source of `block`'s only edge, which is another block.
fn from_only_predecessor(cx: &Context, value: ValueId, block: BlockId) -> bool {
    let Some(owner) = owner_of(cx, value) else {
        return false;
    };
    if cx.block(block).incoming().len() != 1 {
        return false;
    }
    let source = cx.edge(cx.block(block).incoming()[0]).source;
    source != block && cx.operation(owner).block == Some(source)
}

/// Whether the unspillable `value` may stay live into `block`: defined in the source of the
/// block's only edge, with nothing after it there and nothing in `block` before its last use
/// there that writes or clobbers the register.
fn survives_edge(cx: &Context, value: ValueId, block: BlockId, registers: &Registers) -> bool {
    if !from_only_predecessor(cx, value, block) {
        return false;
    }
    let producer = owner_of(cx, value).expect("a producer");
    let Type::Register(fixed) = &cx.value(value).ty else {
        return false;
    };
    let units = fixed.register.units();
    let source = block_of(cx, producer);
    let source_ops = cx.block(source).operations();
    let after = &source_ops[position(cx, source, producer) + 1..];
    let operations = cx.block(block).operations();
    let uses: Vec<usize> = operations
        .iter()
        .enumerate()
        .filter(|(_, o)| operand_values(cx, **o).contains(&value))
        .map(|(i, _)| i)
        .collect();
    if uses.is_empty()
        || cx
            .value(value)
            .uses()
            .iter()
            .any(|&u| !matches!(cx.operand(u).owner, OperandOwner::Operation(_)))
    {
        return false;
    }
    let before = &operations[..*uses.iter().max().expect("a use")];
    !after
        .iter()
        .chain(before)
        .any(|&o| writes_units(cx, o, &units, registers))
}

fn writes_units(
    cx: &Context,
    operation: OperationId,
    units: &RegisterUnits,
    registers: &Registers,
) -> bool {
    if clobbered_register_units(cx, operation).intersects(units) {
        return true;
    }
    cx.operation(operation).results().iter().any(|&r| {
        is_unspillable_result(cx, r, registers)
            && matches!(&cx.value(r).ty, Type::Register(f) if f.register.units().intersects(units))
    })
}

/// Keep each deferred group reading flags from the predecessor where they survive the edge, and
/// restore them at the block's start where not.
fn restore_or_keep_across_edges(
    cx: &mut Context,
    deferred: &Deferred,
    registers: &Registers,
    tree: Dominates,
    cleanup: &mut Cleanup,
) -> Result<(), Failure> {
    for (block, pending) in deferred {
        let value = value_of_operand(cx, pending[0]);
        if !survives_edge(cx, value, *block, registers) {
            restore_flags(cx, pending, *block, None, registers, tree, cleanup)?;
        }
    }
    Ok(())
}

fn cleanup_rematerializations(cx: &mut Context, cleanup: &mut Cleanup, registers: &Registers) {
    let mut changed = true;
    while changed {
        changed = false;
        for (_, result) in cleanup.0.clone() {
            let operation = owner_of(cx, result).expect("a producer");
            if !cleanup.0.iter().any(|(o, _)| *o == operation) {
                continue;
            }
            if cx
                .operation(operation)
                .results()
                .iter()
                .all(|&r| cx.value(r).uses().is_empty())
                && is_clonable_definition(cx, result, registers)
            {
                cleanup.0.retain(|(o, _)| *o != operation);
                cx.invalidate_operation(operation);
                changed = true;
            }
        }
    }
}

/// Reject cross-block unspillable-register lifetimes, but for those that survive a single edge
/// where `across_edges` allows them.
fn check_cross_block_unspillable_register_use(
    cx: &Context,
    block: BlockId,
    registers: &Registers,
    across_edges: bool,
) -> Result<(), Failure> {
    for (number, &argument) in cx.block(block).arguments().iter().enumerate() {
        if is_unspillable_result(cx, argument, registers) {
            return Err(format!(
                "{}: block argument {number} uses an unspillable register",
                block_label(cx, block)
            ));
        }
    }
    for &operation in cx.block(block).operations() {
        for &result in cx.operation(operation).results() {
            if !is_unspillable_result(cx, result, registers) {
                continue;
            }
            for &use_ in cx.value(result).uses() {
                let user = use_operation(cx, use_);
                let use_block = block_of(cx, user);
                if use_block != block
                    && !(across_edges && survives_edge(cx, result, use_block, registers))
                {
                    return Err(format!(
                        "{}: {} defines an unspillable register, but it is used by {} in {}",
                        block_label(cx, block),
                        describe(cx, operation),
                        describe(cx, user),
                        block_label(cx, use_block),
                    ));
                }
            }
        }
    }
    Ok(())
}

/// Fail unless no write of an unspillable register falls into a live range of one of its values,
/// and no value lives into another block but as `across_edges` allows.
pub fn check_unspillable_register_lifetimes(
    cx: &Context,
    function: &MIFunction,
    registers: &Registers,
    across_edges: bool,
) -> Result<(), Failure> {
    for &block in function.blocks(cx) {
        check_cross_block_unspillable_register_use(cx, block, registers, across_edges)?;
        check_unspillable_register_ranges(cx, block, registers)?;
    }
    Ok(())
}

/// Whether `value` occupies an allocatable register while it lives.
fn holds_register(cx: &Context, value: ValueId, registers: &Registers) -> bool {
    !is_state(cx, value) && !is_unspillable_result(cx, value, registers)
}

/// What `operation` reads. The terminator also reads what its block passes along its edges.
fn operand_values_with_edges(cx: &Context, operation: OperationId) -> Vec<ValueId> {
    let mut values = operand_values(cx, operation);
    if is_terminator(cx, operation) {
        for &edge in cx.block(block_of(cx, operation)).outgoing() {
            for &operand in cx.edge(edge).operands() {
                if let Some(value) = cx.operand(operand).value {
                    values.push(value);
                }
            }
        }
    }
    values
}

// Positions in the block, in first operand order. Most fit inline.
type LocalDefinitions = smallvec::SmallVec<[usize; 3]>;

/// The operations of the same block whose results `operation` reads.
fn local_definitions(
    cx: &Context,
    operation: OperationId,
    index: &HashMap<OperationId, usize>,
) -> LocalDefinitions {
    let mut result = LocalDefinitions::new();
    // Beyond a few, a set finds those in `result` already: a join can have thousands of operands.
    let mut seen: HashSet<usize> = HashSet::default();
    for value in operand_values_with_edges(cx, operation) {
        if let Some(owner) = owner_of(cx, value)
            && owner != operation
            && let Some(&pos) = index.get(&owner)
            && !(if result.len() < 32 {
                result.contains(&pos)
            } else {
                if seen.is_empty() {
                    seen.extend(&result);
                }
                seen.contains(&pos)
            })
        {
            result.push(pos);
            if !seen.is_empty() {
                seen.insert(pos);
            }
        }
    }
    result
}

/// The registers `operation` needs to be computed with its local operands, by Sethi-Ullman:
/// evaluating the operands in descending order of their needs, the i-th one is computed while i
/// earlier results wait. Operands from other blocks are already there and count one each.
fn register_need(
    cx: &Context,
    operation: OperationId,
    definitions: &[usize],
    index: &HashMap<OperationId, usize>,
    need: &[i32],
    registers: &Registers,
) -> i32 {
    let mut costs: Vec<i32> = Vec::new();
    let mut seen: Vec<ValueId> = Vec::new();
    for value in operand_values(cx, operation) {
        if !holds_register(cx, value, registers) || seen.contains(&value) {
            continue;
        }
        seen.push(value);
        match owner_of(cx, value).and_then(|owner| index.get(&owner)) {
            Some(&pos) if definitions.contains(&pos) => costs.push(need[pos]),
            _ => costs.push(1),
        }
    }
    costs.sort_unstable_by(|a, b| b.cmp(a));
    let result = costs
        .iter()
        .enumerate()
        .map(|(i, &c)| c + i as i32)
        .max()
        .unwrap_or(0);
    let results = cx
        .operation(operation)
        .results()
        .iter()
        .filter(|&&r| holds_register(cx, r, registers))
        .count() as i32;
    result.max(results.min(1))
}

/// The operations `operation` has to come after already.
fn reached(
    operation: OperationId,
    before: &HashMap<OperationId, Vec<OperationId>>,
) -> HashSet<OperationId> {
    let mut seen = HashSet::default();
    let mut stack = before[&operation].clone();
    while let Some(current) = stack.pop() {
        if seen.insert(current) {
            stack.extend(before[&current].iter().copied());
        }
    }
    seen
}

/// Whether `add_loop_carried_order` may put `reader` of an old value in front of `definition` of
/// the new one.
fn reads_first(
    cx: &Context,
    reader: OperationId,
    definition: OperationId,
    before: &HashMap<OperationId, Vec<OperationId>>,
) -> bool {
    !(reader == definition
        || is_terminator(cx, reader)
        || before[&definition].contains(&reader)
        || depends_on(reader, definition, before))
}

/// The register values that computing `reader` and what it needs first leaves for operations of
/// `block`, or its edges, that come later.
fn waiting_values(
    cx: &Context,
    reader: OperationId,
    block: BlockId,
    before: &HashMap<OperationId, Vec<OperationId>>,
    registers: &Registers,
) -> Vec<ValueId> {
    let mut inside = reached(reader, before);
    inside.insert(reader);
    let mut waiting = Vec::new();
    for &operation in &inside {
        if operation == reader {
            continue;
        }
        for &result in cx.operation(operation).results() {
            if holds_register(cx, result, registers)
                && cx
                    .value(result)
                    .uses()
                    .iter()
                    .any(|&use_| match cx.operand(use_).owner {
                        OperandOwner::Edge(_) => true,
                        OperandOwner::Operation(user) => {
                            cx.operation(user).block == Some(block) && !inside.contains(&user)
                        }
                    })
            {
                waiting.push(result);
            }
        }
    }
    waiting
}

/// Which readers of an old value `add_loop_carried_order` leaves where the walk puts them
/// (`carried_readers_unreached`): those of a register value that its next value depends on
/// already and that, put first, would compute more values for later readers than a register bank
/// holds. `reached` caches `reached()` per definition; readers added later only make it miss a
/// skip.
struct ReachedReaders<'a> {
    block: BlockId,
    registers: &'a Registers,
    banks: &'a [PressureBank],
    reached: HashMap<OperationId, HashSet<OperationId>>,
}

impl ReachedReaders<'_> {
    fn skip(
        &mut self,
        cx: &Context,
        old: ValueId,
        reader: OperationId,
        definition: OperationId,
        before: &HashMap<OperationId, Vec<OperationId>>,
    ) -> bool {
        if self.banks.is_empty() || is_state(cx, old) {
            return false;
        }
        let reached = self
            .reached
            .entry(definition)
            .or_insert_with(|| reached(definition, before));
        if !reached.contains(&reader) {
            return false;
        }
        let waiting = waiting_values(cx, reader, self.block, before, self.registers);
        self.banks.iter().any(|bank| {
            waiting
                .iter()
                .filter(|&&value| bank.domain(Some(&cx.value(value).ty)) != 0)
                .count()
                > bank.registers.len()
        })
    }
}

/// Whether `operation` has to come after `definition` already.
fn depends_on(
    operation: OperationId,
    definition: OperationId,
    before: &HashMap<OperationId, Vec<OperationId>>,
) -> bool {
    let mut seen: HashSet<OperationId> = HashSet::default();
    let mut stack = vec![operation];
    while let Some(current) = stack.pop() {
        if current == definition {
            return true;
        }
        if !seen.insert(current) {
            continue;
        }
        stack.extend(before[&current].iter().copied());
    }
    false
}

/// The operations of the block `index` numbers that read `value`, by their place in it: the
/// order of a use list is that in which the uses were made, which says nothing and which a dump
/// does not keep (Python `_readers`).
fn readers(cx: &Context, value: ValueId, index: &HashMap<OperationId, usize>) -> Vec<OperationId> {
    let mut readers: Vec<OperationId> = cx
        .value(value)
        .uses()
        .iter()
        .filter_map(|&use_| match cx.operand(use_).owner {
            OperandOwner::Operation(reader) if index.contains_key(&reader) => Some(reader),
            _ => None,
        })
        .collect();
    readers.sort_by_key(|reader| index[reader]);
    readers.dedup();
    readers
}

/// Read the old value of a block argument before computing its next one.
///
/// A block passes the new value of argument `a` along an edge back to the block of `a`, typically
/// the next value of a loop counter. If the new value is computed while operations of this block
/// still read `a`, both are live at once, need two registers, and the edge needs a copy. So the
/// readers go first, unless one of them depends on the new value (LLVM's CopyConstrain).
///
/// Critical edge splitting leaves the operands of a split edge on the edge out of its new block,
/// so the edges of a successor that only this block reaches count as well.
///
/// With `reached_readers`, some readers that the new value depends on already are left alone:
/// they come first anyway, and put first in the list the walk would compute them, and all they
/// read, before the operands that need the most registers.
/// The value `operation`'s result overwrites in place: the operand its first tied result is tied
/// to, or None (Python `_tied_input`).
fn tied_input(cx: &Context, operation: OperationId) -> Option<ValueId> {
    let constraints = crate::regalloc::support::operand_constraints(cx, operation);
    for (number, (&operand, constraint)) in cx
        .operation(operation)
        .operands()
        .iter()
        .zip(constraints)
        .enumerate()
    {
        if matches!(constraint, Some(Type::Class(_)))
            && super::pressure::operand_tied_result(cx, operation, number).is_some()
        {
            return Some(value_of_operand(cx, operand));
        }
    }
    None
}

/// Read each value on the tied chain of a carried value before the link that overwrites it.
///
/// The next value of `argument` comes out of a chain of two-address operations, each overwriting
/// the result of the one before: CRC's `crc = (crc << 8) ^ table[(crc >> 24) ^ byte]` unrolled is
/// such a chain of `shl`s and `xor`s. Where another operation reads a link's input too, the `shr`
/// of the table index, and comes after the link, the input lives on past it, the allocator copies
/// it for the link, and the chain moves to another register; the back edge then needs a copy. So
/// like the readers of `argument` itself, the other readers of each value on the chain that
/// overwrite it as well go before the link that overwrites it. The walk follows tied operands
/// from the edge value back to `argument`, at most 64 links (Python `_add_tied_chain_order`).
fn add_tied_chain_order(
    cx: &Context,
    block: BlockId,
    definition: OperationId,
    argument: ValueId,
    before: &mut HashMap<OperationId, Vec<OperationId>>,
    index: &HashMap<OperationId, usize>,
    reached_readers: &mut Option<ReachedReaders<'_>>,
) {
    let mut link = definition;
    for _ in 0..64 {
        let Some(value) = tied_input(cx, link) else {
            return;
        };
        if value == argument {
            return;
        }
        for reader in readers(cx, value, index) {
            // Only a reader that overwrites the value too competes with the link for its
            // register; others, an `lea` of it, say, are left to the walk.
            if tied_input(cx, reader) != Some(value) {
                continue;
            }
            if reader != link
                && reads_first(cx, reader, link, before)
                && !reached_readers
                    .as_mut()
                    .is_some_and(|r| r.skip(cx, value, reader, link, before))
            {
                before
                    .get_mut(&link)
                    .expect("an operation")
                    .insert(0, reader);
            }
        }
        match owner_of(cx, value) {
            Some(owner) if cx.operation(owner).block == Some(block) => link = owner,
            _ => return,
        }
    }
}

fn add_loop_carried_order(
    cx: &Context,
    block: BlockId,
    before: &mut HashMap<OperationId, Vec<OperationId>>,
    index: &HashMap<OperationId, usize>,
    mut reached_readers: Option<ReachedReaders<'_>>,
) {
    let mut edges = cx.block(block).outgoing().to_vec();
    for &edge in cx.block(block).outgoing() {
        let dest = cx.edge(edge).dest;
        if cx.block(dest).incoming().len() == 1 && dest != block {
            edges.extend(cx.block(dest).outgoing().iter().copied());
        }
    }
    for edge in edges {
        let dest = cx.edge(edge).dest;
        for (number, &edge_operand) in cx.edge(edge).operands().iter().enumerate() {
            let value = value_of_operand(cx, edge_operand);
            let Some(definition) = owner_of(cx, value) else {
                continue;
            };
            if cx.operation(definition).block != Some(block) {
                continue;
            }
            let argument = cx.block(dest).arguments()[number];
            for reader in readers(cx, argument, index) {
                if reads_first(cx, reader, definition, before)
                    && !reached_readers
                        .as_mut()
                        .is_some_and(|r| r.skip(cx, argument, reader, definition, before))
                {
                    before
                        .get_mut(&definition)
                        .expect("an operation")
                        .insert(0, reader);
                }
            }
            add_tied_chain_order(
                cx,
                block,
                definition,
                argument,
                before,
                index,
                &mut reached_readers,
            );
        }
    }

    // A loop update can reach its header through intermediate joins instead of a direct
    // backedge. Follow only edge transfers, not computations: they preserve the affinity between
    // the update and the original argument.
    for &definition in cx.block(block).operations() {
        let arguments: HashSet<ValueId> = operand_values(cx, definition)
            .into_iter()
            .filter(|&v| matches!(cx.value(v).owner, ValueProducer::Block(b) if b == block))
            .collect();
        if arguments.is_empty() {
            continue;
        }
        let mut work: Vec<ValueId> = cx.operation(definition).results().to_vec();
        let mut seen: HashSet<ValueId> = work.iter().copied().collect();
        while !work.is_empty() && seen.len() <= 64 {
            let value = work.pop().expect("work");
            for &use_ in cx.value(value).uses() {
                let OperandOwner::Edge(edge) = cx.operand(use_).owner else {
                    continue;
                };
                let argument = cx.block(cx.edge(edge).dest).arguments()[cx.operand(use_).number()];
                if arguments.contains(&argument) {
                    for reader in readers(cx, argument, index) {
                        if reads_first(cx, reader, definition, before)
                            && !reached_readers
                                .as_mut()
                                .is_some_and(|r| r.skip(cx, argument, reader, definition, before))
                        {
                            before
                                .get_mut(&definition)
                                .expect("an operation")
                                .insert(0, reader);
                        }
                    }
                }
                if !seen.contains(&argument) {
                    work.push(argument);
                    seen.insert(argument);
                }
            }
        }
    }
}

/// The operation of `block` whose unspillable result `operation` reads.
fn flag_input(
    cx: &Context,
    operation: OperationId,
    block: BlockId,
    registers: &Registers,
) -> Option<OperationId> {
    for value in operand_values(cx, operation) {
        if let Some(owner) = owner_of(cx, value)
            && cx.operation(owner).block == Some(block)
            && is_unspillable_result(cx, value, registers)
        {
            return Some(owner);
        }
    }
    None
}

/// Give every chain of flags (`add_flag_chain_order()`) links of its own (Python's
/// `_split_flag_chains`). Two chains that start alike share their first links once CSE has run,
/// as the sums of `x` with two wide constants that agree in their low limbs. The links behind a
/// shared one each read its flags and overwrite them, so no order keeps both chains together:
/// all but the first of these links get a copy of the links in front of them, as far as those
/// can be repeated. A link whose own flags nothing reads starts no chain, and the repair gives
/// it the flags again.
fn split_flag_chains(cx: &mut Context, block: BlockId, registers: &Registers) {
    for producer in cx.block(block).operations().to_vec() {
        for result in cx.operation(producer).results().to_vec() {
            if !is_unspillable_result(cx, result, registers) {
                continue;
            }
            let mut links: Vec<(OperandId, OperationId)> = cx
                .value(result)
                .uses()
                .iter()
                .filter_map(|&use_| match cx.operand(use_).owner {
                    OperandOwner::Operation(owner) => Some((use_, owner)),
                    _ => None,
                })
                .filter(|&(_, owner)| {
                    cx.operation(owner).block == Some(block)
                        && cx.operation(owner).results().iter().any(|&output| {
                            !cx.value(output).uses().is_empty()
                                && is_unspillable_result(cx, output, registers)
                        })
                })
                .collect();
            if links.len() < 2 {
                continue;
            }
            let mut shared = vec![producer];
            while let Some(link) = flag_input(cx, shared[shared.len() - 1], block, registers) {
                shared.push(link);
            }
            if !shared.iter().all(|&link| is_repeatable_link(cx, link)) {
                continue;
            }
            links.sort_by_cached_key(|&(_, owner)| position(cx, block, owner));
            for &(use_, owner) in &links[1..] {
                let (mut reader, mut before) = (use_, owner);
                let Some(copies) = link_properties(cx, &shared) else {
                    break;
                };
                for (&link, properties) in shared.iter().zip(copies) {
                    let clone = clone_before(cx, link, properties, before);
                    let read = cx.operand(reader).value.expect("the flags");
                    let flags = cx.operation(clone).results()[cx.value(read).number()];
                    cx.set_operand(reader, Some(flags));
                    let next = cx
                        .operation(clone)
                        .operands()
                        .iter()
                        .copied()
                        .find(|&operand| {
                            cx.operand(operand)
                                .value
                                .is_some_and(|value| is_unspillable_result(cx, value, registers))
                        });
                    if let Some(next) = next {
                        (reader, before) = (next, clone);
                    }
                }
            }
        }
    }
}

/// Keep a chain of flags together where a link reads them and defines them again, as x86's `adc`
/// does: such a link cannot be repeated, so nothing that clobbers the flags may come between the
/// links. The walk puts a flag producer right before its reader when it reaches the producer
/// through that reader, but a reader of another result of a link, such as a limb of a sum that a
/// later chain adds to, reaches it first and starts the chain early. Such a reader waits for the
/// whole chain instead, and first, so that the walk reaches the chain from its end.
fn add_flag_chain_order(
    cx: &Context,
    block: BlockId,
    before: &mut HashMap<OperationId, Vec<OperationId>>,
    registers: &Registers,
) {
    let mut readers: HashMap<OperationId, Vec<OperationId>> = HashMap::default();
    let mut carrying: Vec<OperationId> = Vec::new();
    for &operation in cx.block(block).operations() {
        let Some(producer) = flag_input(cx, operation, block, registers) else {
            continue;
        };
        readers.entry(producer).or_default().push(operation);
        if cx
            .operation(operation)
            .results()
            .iter()
            .any(|&r| is_unspillable_result(cx, r, registers))
        {
            carrying.push(operation);
        }
    }
    let mut chained: HashSet<OperationId> = HashSet::default();
    for link in carrying {
        if chained.contains(&link) {
            continue;
        }
        let mut head = link;
        while let Some(producer) = flag_input(cx, head, block, registers) {
            head = producer;
        }
        let mut members: Vec<OperationId> = Vec::new();
        let mut work = vec![head];
        while let Some(member) = work.pop() {
            if chained.insert(member) {
                members.push(member);
                if let Some(rs) = readers.get(&member) {
                    work.extend(rs.iter().copied());
                }
            }
        }
        let ends: Vec<OperationId> = members
            .iter()
            .copied()
            .filter(|m| !readers.contains_key(m))
            .collect();
        for &member in &members {
            for &result in cx.operation(member).results() {
                // Readers of the flags are the chain; those of every other result, such as the
                // state of a link that reads memory, wait for its end.
                if is_unspillable_result(cx, result, registers) {
                    continue;
                }
                for &use_ in cx.value(result).uses() {
                    let OperandOwner::Operation(reader) = cx.operand(use_).owner else {
                        continue;
                    };
                    if cx.operation(reader).block != Some(block)
                        || members.contains(&reader)
                        || is_terminator(cx, reader)
                    {
                        continue;
                    }
                    for &end in &ends {
                        if !before[&reader].contains(&end) && !depends_on(end, reader, before) {
                            before
                                .get_mut(&reader)
                                .expect("an operation")
                                .insert(0, end);
                        }
                    }
                }
            }
        }
    }
}

const SHARING_GROUP: usize = 8;
const SHARING_WALK: usize = 32;

/// Scratch for one block. Each operand in a group gets a bit in the
/// reached set at each block position. The extra bit is for a walk of
/// the remaining inputs, which is cleared before trying the next sibling.
#[derive(Default)]
struct Sharing {
    readers: Vec<u8>,
    reached: Vec<u16>,
    touched: Vec<usize>,
    queue: Vec<usize>,
    delayed: Vec<bool>,
}

impl Sharing {
    fn new(definitions: &[LocalDefinitions]) -> Self {
        let mut readers = vec![0u8; definitions.len()];
        for &input in definitions.iter().flatten() {
            readers[input] = readers[input].saturating_add(1);
        }
        Self {
            readers,
            delayed: vec![false; definitions.len()],
            ..Self::default()
        }
    }

    /// Breadth first, counting queue positions even for repeats. Nothing
    /// enqueued beyond the limit can ever be visited.
    fn walk(&mut self, bit: u16, definitions: &[LocalDefinitions]) {
        let mut position = 0;
        while position < self.queue.len() && position < SHARING_WALK {
            let i = self.queue[position];
            position += 1;
            if self.reached[i] & bit == 0 {
                self.reached[i] |= bit;
                self.touched.push(i);
                let inputs = &definitions[i];
                let remaining = SHARING_WALK.saturating_sub(self.queue.len());
                self.queue
                    .extend_from_slice(&inputs[..inputs.len().min(remaining)]);
            }
        }
    }

    /// Delay a reader until after a sibling that still computes with
    /// its input, so it may overwrite that register. Sharing anything
    /// deeper via another input would keep it live across the sibling.
    fn sharing_operands(
        &mut self,
        local: &mut [usize],
        need: &[i32],
        definitions: &[LocalDefinitions],
    ) {
        if local.len() < 2 || (local.len() == 2 && need[local[0]] != need[local[1]]) {
            return;
        }
        // Stable within a group. The final sort breaks all ties by position.
        local.sort_by_key(|&d| need[d]);
        for group in local.chunk_by(|&a, &b| need[a] == need[b]) {
            if !(2..=SHARING_GROUP).contains(&group.len()) {
                continue;
            }
            let mut walked = 0;
            for &definition in group {
                let inputs = &definitions[definition];
                // With no other reader, the sibling can reach an input
                // only via this definition, which rules out a delay.
                if !inputs.iter().any(|&input| self.readers[input] > 1) {
                    continue;
                }
                for (j, &other) in group.iter().enumerate() {
                    if definition == other
                        || inputs.contains(&other)
                        || definitions[other].is_empty()
                    {
                        continue;
                    }
                    let bit = 1 << j;
                    if walked & bit == 0 {
                        self.reached.resize(definitions.len(), 0);
                        self.queue.clear();
                        let seeds = &definitions[other];
                        self.queue
                            .extend_from_slice(&seeds[..seeds.len().min(SHARING_WALK)]);
                        self.walk(bit, definitions);
                        walked |= bit;
                    }
                    if self.reached[definition] & bit != 0 {
                        continue;
                    }
                    self.queue.clear();
                    self.queue.extend(
                        inputs
                            .iter()
                            .copied()
                            .filter(|&op| self.reached[op] & bit == 0),
                    );
                    if self.queue.len() == inputs.len() {
                        continue;
                    }
                    const REST: u16 = 1 << SHARING_GROUP;
                    let mark = self.touched.len();
                    self.walk(REST, definitions);
                    let mut deeper = false;
                    for p in self.touched.drain(mark..) {
                        deeper |= self.reached[p] & bit != 0;
                        self.reached[p] &= !REST;
                    }
                    if !deeper {
                        self.delayed[definition] = true;
                        break;
                    }
                }
            }
            for p in self.touched.drain(..) {
                self.reached[p] = 0;
            }
        }
    }
}

/// Order the operations of `block` the way libfirm's "normal" scheduler (beschednormal.c) does.
/// Given banks, readers of carried values follow `ReachedReaders`.
fn schedule_dependencies(
    cx: &mut Context,
    block: BlockId,
    registers: &Registers,
    reached_reader_banks: &[PressureBank],
) {
    let operations = cx.block(block).operations().to_vec();
    if operations.is_empty() {
        return;
    }
    if cx
        .block(block)
        .outgoing()
        .iter()
        .any(|&e| !cx.edge(e).operands().is_empty())
    {
        terminator(cx, block); // which reads the edge operands; fails without one
    }
    let index = position_map(&operations);
    let definitions: Vec<_> = operations
        .iter()
        .map(|&o| local_definitions(cx, o, &index))
        .collect();
    let mut need = vec![0; operations.len()];
    for i in postorder(0..operations.len(), |i| definitions[i].iter().copied()) {
        need[i] = register_need(cx, operations[i], &definitions[i], &index, &need, registers);
    }
    let mut sharing = Sharing::new(&definitions);
    let mut before: HashMap<OperationId, Vec<OperationId>> = HashMap::default();
    for (i, &operation) in operations.iter().enumerate() {
        let mut sorted = definitions[i].clone();
        let mut tie_order: HashMap<OperationId, usize> = HashMap::default();
        let is_call =
            opcode_of(cx, operation).is_some_and(|opcode| opcode.info().has_trait(traits::IS_CALL));
        if is_call {
            let count = cx.operation(operation).operands().len();
            tie_order = sorted.iter().map(|&d| (operations[d], count + d)).collect();
            let constraints = cx
                .properties::<OperationProperties>(operation)
                .map_or(&crate::mir::OperandConstraints::Unconstrained(0), |p| {
                    &p.operand_constraints
                });
            for (number, (&operand, constraint)) in cx
                .operation(operation)
                .operands()
                .iter()
                .zip(constraints)
                .enumerate()
            {
                let definition = owner_of(cx, value_of_operand(cx, operand));
                if matches!(constraint, Some(Type::Register(_)))
                    && let Some(definition) = definition
                    && let Some(entry) = tie_order.get_mut(&definition)
                {
                    *entry = (*entry).min(number);
                }
            }
        } else {
            sharing.sharing_operands(&mut sorted, &need, &definitions);
        }
        // The most demanding operand first, and a flag producer right in front of its reader, so
        // that nothing clobbers the flags in between.
        let unspillable: HashSet<OperationId> = operand_values(cx, operation)
            .into_iter()
            .filter(|&value| !holds_register(cx, value, registers) && !is_state(cx, value))
            .filter_map(|value| owner_of(cx, value))
            .collect();
        sorted.sort_by_key(|&d| {
            (
                unspillable.contains(&operations[d]),
                -need[d],
                sharing.delayed[d],
                if is_call {
                    tie_order[&operations[d]]
                } else {
                    d
                },
            )
        });
        before.insert(
            operation,
            sorted
                .iter()
                .map(|&d| {
                    sharing.delayed[d] = false;
                    operations[d]
                })
                .collect(),
        );
    }
    let reached_readers = (!reached_reader_banks.is_empty()).then(|| ReachedReaders {
        block,
        registers,
        banks: reached_reader_banks,
        reached: HashMap::default(),
    });
    add_loop_carried_order(cx, block, &mut before, &index, reached_readers);
    if !registers.is_empty() {
        add_flag_chain_order(cx, block, &mut before, registers);
    }

    let used: HashSet<OperationId> = before.values().flatten().copied().collect();
    let mut roots: Vec<OperationId> = operations
        .iter()
        .copied()
        .filter(|o| !used.contains(o))
        .collect();
    // Walking an unread join before the terminator can pull a whole chain of
    // stores ahead of the computations consuming their inputs.
    roots.sort_by_key(|&o| {
        (
            cx.opcode(o) == crate::mir::GenericOp::StateJoin.id()
                && cx.value(cx.operation(o).results()[0]).uses().is_empty(),
            is_terminator(cx, o),
            cx.operation(o)
                .results()
                .iter()
                .any(|&r| holds_register(cx, r, registers)),
            index[&o],
        )
    });
    let mut schedule = postorder(roots.iter().chain(&operations).copied(), |o| {
        before[&o].clone()
    });
    // Store unscheduled operations at the front of the instruction list. Stable sorting
    // preserves their dependencies.
    schedule.sort_by_key(|&o| !cx.has_trait(o, &Trait::Unscheduled));
    fix_terminator(cx, &mut schedule);
    cx.reorder_operations(block, schedule);
}

fn fix_terminator(cx: &Context, operations: &mut Vec<OperationId>) {
    assert!(!operations.is_empty());
    if is_terminator(cx, *operations.last().expect("an operation")) {
        return;
    }
    // Live-through values may have no local dependency on the terminator. Move it last without
    // disturbing the topological order of other operations.
    if let Some(index) = operations.iter().position(|&o| is_terminator(cx, o)) {
        let terminator = operations.remove(index);
        operations.push(terminator);
    }
}

/// Schedule every block of `function`. `across_edges` lets an unspillable value stay live into
/// the block whose only predecessor defines it, where nothing writes the register between the
/// definition and the last read; elsewhere the repair restores it at the block's start.
/// `single_registers` are registers the allocator does not assign, such as the stack pointer,
/// whose values may pass between blocks but must not be live at the same time.
/// `reached_reader_banks`, the pressure banks where `carried_readers_unreached` is on, leave a
/// reader of a carried value that its next value depends on already where the walk puts it,
/// where putting it first would leave more values waiting than a bank holds
/// (`add_loop_carried_order`).
pub fn schedule_function(
    cx: &mut Context,
    function: &MIFunction,
    unspillable: &Registers,
    single: &Registers,
    across_edges: bool,
    reached_reader_banks: &[PressureBank],
) -> Result<(), Failure> {
    schedule_function_with_analyses(
        cx,
        function,
        unspillable,
        single,
        across_edges,
        reached_reader_banks,
        &mut crate::mir::analyses::Manager::new(&mut Default::default()),
    )
}

pub(crate) fn schedule_function_with_analyses(
    cx: &mut Context,
    function: &MIFunction,
    unspillable: &Registers,
    single: &Registers,
    across_edges: bool,
    reached_reader_banks: &[PressureBank],
    am: &mut crate::mir::analyses::Manager<'_>,
) -> Result<(), Failure> {
    // Ties between operations go by their place in the definition order of the function, which
    // the lists are put into first: where a pass left an operation in its block says nothing,
    // and a dump does not keep it.
    crate::mir::definition_order::sort_into_definition_order(cx, function);
    for block in function.blocks(cx).to_vec() {
        if !unspillable.is_empty() {
            split_flag_chains(cx, block, unspillable);
        }
        schedule_dependencies(cx, block, unspillable, reached_reader_banks);
        fix_unspillable_register_ranges(cx, block, unspillable);
        fix_unspillable_register_ranges(cx, block, single);
        check_unspillable_register_ranges(cx, block, single)?;
    }
    if !unspillable.is_empty() && !function.blocks(cx).is_empty() {
        let tree = am.get_analysis((cx, function), crate::mir::analyses::dominators);
        let mut cleanup = Cleanup::default();
        let mut deferred: Deferred = Vec::new();
        for block in function.blocks(cx).to_vec() {
            repair_unspillable_registers(
                cx,
                block,
                unspillable,
                &tree,
                &mut cleanup,
                if across_edges {
                    Some(&mut deferred)
                } else {
                    None
                },
            )?;
        }
        if !deferred.is_empty() {
            restore_or_keep_across_edges(cx, &deferred, unspillable, &tree, &mut cleanup)?;
        }
        cleanup_rematerializations(cx, &mut cleanup, unspillable);
        check_unspillable_register_lifetimes(cx, function, unspillable, across_edges)?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn example(body: &str) -> crate::mir::Module {
        crate::mir_parse::parse_file(format!(r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
x = import x86
func @f {{
  ^entry(%s:state, %a:x.rdi, %b:x.rsi):
    {body}
    %t:state = x.TRAP %s:state
    > ^exit %t
  ^exit(%e:state):
}}
"#).as_str()).unwrap()
    }

    #[test]
    fn unread_state_join_does_not_schedule_its_inputs_first() {
        let mut module = crate::mir_parse::parse_file(
            r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-f80:128-n8:16:32:64-S128"
g = import generic
x = import x86
func @f {
  ^entry(%s:state, %a:x.rdi, %b:x.rsi):
    %t:state, %load:x.gr64 = x.MOV64rm [(#1)] %s:state, %a:x.gr64
    %joined:state = g.state_join %t:state, %s:state
    %left:x.gr64 = x.LEA64r [1(#0)] %a:x.gr64
    %right:x.gr64 = x.LEA64r [2(#0)] %b:x.gr64
    %sum:x.gr64 = x.LEA64r [(#0,#1)] %left:x.gr64, %right:x.gr64
    x.JMP64r %load:x.gr64
    > ^exit %sum
  ^exit(%v:x.gr64):
}
"#,
        )
        .unwrap();
        let cx = &mut module.contexts[0];
        let f = &module.functions[0];
        let block = f.entry(cx).unwrap();
        let &[load, join, _, _, combine, jump] = cx.block(block).operations() else {
            panic!("six operations")
        };
        schedule_function(
            cx,
            f,
            &Registers::default(),
            &Registers::default(),
            true,
            &[],
        )
        .unwrap();
        let ops = cx.block(block).operations();
        let position = |op| ops.iter().position(|&o| o == op).unwrap();
        assert!(position(combine) < position(load));
        assert!(ops.ends_with(&[join, jump]));
    }

    #[test]
    fn walk_counts_queue_positions_including_duplicates() {
        let mut defs = vec![LocalDefinitions::new(); 33];
        for count in 1..=33 {
            if count > 1 {
                defs[count - 2].push(count - 1);
            }
            if count >= 31 {
                let mut walk = Sharing {
                    reached: vec![0; 33],
                    queue: vec![0],
                    ..Sharing::default()
                };
                walk.walk(1, &defs);
                assert_eq!(walk.touched, (0..count.min(32)).collect::<Vec<_>>());
            }
        }
        // Both roots enqueue 2. Its second occurrence takes position
        // four without adding the child's inputs a second time.
        defs[0][0] = 2;
        let mut walk = Sharing {
            reached: vec![0; 33],
            queue: vec![0, 1],
            ..Sharing::default()
        };
        walk.walk(1, &defs);
        assert_eq!(walk.touched, (0..31).collect::<Vec<_>>());
    }

    #[test]
    fn sharing_respects_group_size_and_sibling_dependencies() {
        use smallvec::smallvec;
        let mut defs = vec![LocalDefinitions::new(); 12];
        let mut need = vec![1; 12];
        let delayed = |count, defs: &[LocalDefinitions], need: &[i32]| {
            let mut s = Sharing::new(defs);
            s.sharing_operands(&mut (0..count).collect::<Vec<_>>(), need, defs);
            s.delayed[0]
        };
        defs[0] = smallvec![10];
        defs[1] = smallvec![11];
        defs[11] = smallvec![10];
        assert!(delayed(8, &defs, &need)); // Empty rest.
        assert!(!delayed(9, &defs, &need));
        need[8] = 2;
        assert!(delayed(9, &defs, &need));
        defs[1] = smallvec![0];
        assert!(!delayed(2, &defs, &need));
        defs[1] = smallvec![10];
        defs[0] = smallvec![1, 10];
        assert!(!delayed(2, &defs, &need));
        defs[0] = smallvec![11, 10]; // Shared deeper via 11.
        assert!(!delayed(2, &defs, &need));
        defs[2] = smallvec![11, 10];
        assert!(delayed(3, &defs, &need));
    }

    #[test]
    fn repeated_symbol_compare_has_its_own_address() {
        let mut module = example(
            "%flags:x.eflags = x.CMP64ri32 [@handler+8] %a:x.gr64
    %first:x.gr64 = x.CMOV64rr [$x.equal] %flags:x.eflags, %a:x.gr64, %b:x.gr64
    %sum:x.gr64, %cc:x.eflags = x.ADD64rr %first:x.gr64, %b:x.gr64
    %last:x.gr64 = x.CMOV64rr [$x.equal] %flags:x.eflags, %sum:x.gr64, %b:x.gr64",
        );
        let cx = &mut module.contexts[0];
        let f = &module.functions[0];
        let block = f.entry(cx).unwrap();
        let original = property(cx, cx.block(block).operations()[0], "src2")
            .unwrap()
            .clone();
        schedule_function(
            cx,
            f,
            &crate::x86::schedule::unspillable_registers(),
            &Registers::default(),
            true,
            &[],
        )
        .unwrap();
        let addresses: Vec<_> = cx
            .block(block)
            .operations()
            .iter()
            .filter_map(|&op| property(cx, op, "src2"))
            .collect();
        assert_eq!(addresses, [&original, &original]);
        assert!(!std::ptr::eq(addresses[0], addresses[1]));
    }

    #[test]
    fn recomputed_flags_of_a_symbol_have_their_own_address() {
        for op in ["SUB64ri32", "ADD64ri32"] {
            let mut module = example(&format!(
                "%v:x.gr64, %flags:x.eflags = x.{op} [@handler +8] %a:x.gr64
    %byte:x.gr8 = x.SETCCr [$x.below] %flags:x.eflags"
            ));
            let cx = &mut module.contexts[0];
            let block = module.functions[0].entry(cx).unwrap();
            let total = cx.block(block).operations()[0];
            let user = cx.block(block).operations()[1];
            let compare = recompute_flags(cx, total, user).unwrap();
            assert_eq!(
                opcode_of(cx, compare),
                Some(crate::x86::instructions::CMP64ri32)
            );
            let source = if op == "SUB64ri32" {
                operand_values(cx, total)[0]
            } else {
                cx.operation(total).results()[0]
            };
            assert_eq!(operand_values(cx, compare), [source]);
            let address = |op| property(cx, op, "src2").unwrap();
            assert_eq!(address(compare), address(total));
            assert!(!std::ptr::eq(address(compare), address(total)));
        }
    }

    #[test]
    fn shift_by_a_symbol_promises_no_flags() {
        use crate::x86::select::compare::flag_producer_kind;
        for (count, kind) in [("@count", None), ("3", Some((false, 64)))] {
            let module = example(&format!(
                "%v:x.gr64, %flags:x.eflags = x.SHL64ri [{count}] %a:x.gr64"
            ));
            let cx = &module.contexts[0];
            let block = module.functions[0].entry(cx).unwrap();
            let shift = cx.block(block).operations()[0];
            assert_eq!(
                flag_producer_kind(
                    opcode_of(cx, shift).unwrap(),
                    cx.properties::<OperationProperties>(shift)
                        .unwrap()
                        .fields()
                ),
                kind
            );
        }
    }

    #[test]
    fn copy_keeps_its_address_when_the_original_is_remapped() {
        let mut module = example("%dst:x.gr64 = x.LEA64r [13(#0,#1,2)] %a:x.gr64, %b:x.gr64");
        let cx = &mut module.contexts[0];
        let block = module.functions[0].entry(cx).unwrap();
        let lea = cx.block(block).operations()[0];
        let properties = clone_properties(cx, lea).unwrap();
        let copy = clone_before(cx, lea, properties, lea);
        assert_eq!(property(cx, copy, "src"), property(cx, lea, "src"));
        cx.properties_mut::<OperationProperties>(lea)
            .unwrap()
            .fields_mut()[0]
            .remap_operands(&[Some(1), Some(0)], false);
        let indices = |op| {
            let Some(PropValue::Mem(m)) = property(cx, op, "src") else {
                panic!()
            };
            (m.base, m.index)
        };
        assert_eq!(indices(lea), (1, 0));
        assert_eq!(indices(copy), (0, 1));
    }
}
