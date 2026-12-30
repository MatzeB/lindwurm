//! Narrow values to the register classes of the operands that read them (Python
//! `regalloc/class_constraints.py`).
//!
//! `constrain_operand_classes()` runs before allocation. An operand may ask for a smaller class
//! than the value it reads was defined in: x86's high-byte registers need RAX, RBX, RCX or RDX,
//! and the registers around them none that takes a REX prefix. The allocator only keeps a value
//! in its own class (doc/x86_isel.md, "High-byte registers"), so each such value either gets
//! the operand's class as its own, as LLVM's `constrainRegClass()` does, or a copy in that class
//! right in front of the reader where narrowing would leave it too few registers, where its
//! definition decides its register, where it lives beyond its block, or where the class's
//! registers would all hold narrowed values at some point of its life.
//!
//! Requires the operand constraints on every operation and a scheduled function; the copy hook
//! must insert its copy in front of the operation it is given.

use crate::hash::HashMap;

use crate::ir::{BlockId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::mir::state::is_arbitrary;
use crate::mir::{ClassConstraint, Context, MIFunction, Type};
use crate::x86::registers::{RegisterClass, RegisterUnits};

use super::support::operand_constraints;

/// Positions in a block are twice an operation's index, a copy taking the odd position in front
/// of its reader; ranges of them are half-open.
type Positions = HashMap<OperationId, i64>;
type Ranges = Vec<(i64, i64, RegisterClass)>;

/// Whether every register of `narrow` is one of `wide`.
pub fn subclass_of(narrow: RegisterClass, wide: RegisterClass) -> bool {
    narrow.members().all(|register| wide.contains(register))
}

/// Whether every register `value` may get is one of `register_class`.
pub fn fits_class(cx: &Context, value: ValueId, register_class: RegisterClass) -> bool {
    match &cx.value(value).ty {
        Type::Register(fixed) => register_class.contains(fixed.register),
        Type::Class(class) => subclass_of(class.class, register_class),
        _ => true,
    }
}

fn allocatable(register_class: RegisterClass, unallocatable_units: &RegisterUnits) -> usize {
    register_class
        .members()
        .filter(|register| !register.units().intersects(unallocatable_units))
        .count()
}

/// Where `value` lives in `block`, or None if it lives beyond it.
fn local_range(
    cx: &Context,
    value: ValueId,
    block: BlockId,
    positions: &Positions,
    block_end: i64,
) -> Option<(i64, i64)> {
    let start = match cx.value(value).owner {
        ValueProducer::Block(owner) if owner == block => -1,
        ValueProducer::Operation(owner) if cx.operation(owner).block == Some(block) => {
            positions[&owner]
        }
        _ => return None,
    };
    let mut end = start + 1;
    for &use_ in cx.value(value).uses() {
        match cx.operand(use_).owner {
            OperandOwner::Operation(owner) if cx.operation(owner).block == Some(block) => {
                end = end.max(positions[&owner]);
            }
            OperandOwner::Edge(edge) if cx.edge(edge).source == block => end = end.max(block_end),
            _ => return None,
        }
    }
    Some((start, end))
}

/// The most of `ranges` in registers of `register_class` that are live at once at some position
/// of `live`.
fn most_live(ranges: &Ranges, live: (i64, i64), register_class: RegisterClass) -> usize {
    let (start, end) = live;
    let within: Vec<(i64, i64)> = ranges
        .iter()
        .filter(|&&(other_start, other_end, other_class)| {
            other_start < end && start < other_end && subclass_of(other_class, register_class)
        })
        .map(|&(s, e, _)| (s, e))
        .collect();
    let mut most = 0;
    for &(position, _) in &within {
        let position = position.max(start);
        let count = within
            .iter()
            .filter(|&&(s, e)| s <= position && position < e)
            .count();
        most = most.max(count);
    }
    most
}

fn can_narrow(
    cx: &Context,
    function: &MIFunction,
    value: ValueId,
    register_class: RegisterClass,
    allocatable: usize,
    min_registers: usize,
) -> bool {
    let Type::Class(constraint) = &cx.value(value).ty else {
        return false;
    };
    if cx.value(value).owner == ValueProducer::Block(function.blocks(cx)[0]) {
        return false;
    }
    if !subclass_of(register_class, constraint.class) {
        return false;
    }
    allocatable >= min_registers
}

fn narrow(cx: &mut Context, value: ValueId, register_class: RegisterClass) {
    let Type::Class(old) = cx.value(value).ty.clone() else {
        panic!("a register class result")
    };
    let new = ClassConstraint {
        class: register_class,
        subregister: old.subregister,
        outer: None,
        early_clobber: old.early_clobber,
        assigned: None,
    };
    cx.set_value_type(value, Type::Class(new));
}

/// Give every value read by an operand of a smaller register class that class, or the operand a
/// copy of it in that class.
///
/// Only operand classes within the class a value is copied in (`copy_register_class`) count: a
/// smaller class of the same registers, not another view of them, such as the XMM register
/// inside a YMM one. Narrowing needs the class to keep `min_registers` allocatable registers
/// (LLVM's MinRCSize, 4). A fixed register outside the class, and an entry argument, take the
/// copy. So does a value that lives beyond its block, or one during whose life, in the block's
/// order, values narrowed to the class or to a class within it, and copies, already fill all of
/// its allocatable registers at some point: a narrowed value keeps the class for its whole
/// life, which the allocator cannot split, while a copy holds it for one instruction.
///
/// `make_copy(context, before, value, class)` inserts a copy of `value` in front of `before`,
/// for a register of `class`, and returns it.
// The callback's signature is its documentation.
#[allow(clippy::type_complexity)]
pub fn constrain_operand_classes(
    cx: &mut Context,
    function: &MIFunction,
    make_copy: &mut dyn FnMut(&mut Context, OperationId, ValueId, Option<RegisterClass>) -> ValueId,
    copy_register_class: &dyn Fn(&Context, ValueId) -> Option<RegisterClass>,
    unallocatable_units: &RegisterUnits,
    min_registers: usize,
) {
    for block in function.blocks(cx).to_vec() {
        let operations = cx.block(block).operations().to_vec();
        let mut positions: Positions = operations
            .iter()
            .enumerate()
            .map(|(i, &o)| (o, 2 * i as i64))
            .collect();
        let block_end = 2 * operations.len() as i64;
        let mut ranges: Ranges = Vec::new();
        for &operation in &operations {
            let constraints = operand_constraints(cx, operation).clone();
            let operands = cx.operation(operation).operands().to_vec();
            assert_eq!(operands.len(), constraints.len());
            for (&operand, constraint) in operands.iter().zip(&constraints) {
                let Some(Type::Class(constraint)) = constraint else {
                    continue;
                };
                let value = cx.operand(operand).value.expect("a value");
                let register_class = constraint.class;
                if is_arbitrary(cx, value) || fits_class(cx, value, register_class) {
                    continue;
                }
                let Some(home) = copy_register_class(cx, value) else {
                    continue;
                };
                if !subclass_of(register_class, home) {
                    continue;
                }
                let room = allocatable(register_class, unallocatable_units);
                if can_narrow(cx, function, value, register_class, room, min_registers)
                    && let Some(live) = local_range(cx, value, block, &positions, block_end)
                    && most_live(&ranges, live, register_class) < room
                {
                    narrow(cx, value, register_class);
                    ranges.push((live.0, live.1, register_class));
                    continue;
                }
                let copy = make_copy(cx, operation, value, Some(register_class));
                let Type::Class(copy_type) = cx.value(copy).ty.clone() else {
                    panic!("a register class copy")
                };
                assert_eq!(copy_type.class, register_class);
                cx.set_operand(operand, Some(copy));
                let position = positions[&operation];
                let ValueProducer::Operation(copy_operation) = cx.value(copy).owner else {
                    panic!("a copy operation")
                };
                positions.insert(copy_operation, position - 1);
                ranges.push((position - 1, position, register_class));
            }
        }
    }
}
