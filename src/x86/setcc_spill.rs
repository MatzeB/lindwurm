//! Store a spilled SETCC result with SETCCm, and read its slot byte-wide (Python
//! `x86/setcc_spill.py`).
//!
//! Run after allocation and its edge moves, and before frame layout. A byte boolean that the
//! allocator spills at its definition is stored with the 32-bit move of its register and reloaded
//! with another, though only its low byte means anything:
//!
//! ```text
//!     setb    %r9b                      setb    0x20(%rsp)
//!     mov     %r9d, 0x20(%rsp)    ->    ...
//!     ...                               movzbl  0x20(%rsp), %eax
//!     mov     0x20(%rsp), %eax          and     0x24(%rsp), %al
//!     and     0x24(%rsp), %al
//! ```
//!
//! The fold takes a slot whose one store writes a SETCC result that nothing else reads, where
//! nothing accesses the slot between the two, and whose reads are all byte-wide or are 32-bit
//! reloads whose readers use only the low byte. Those reloads become `movzbl`, so that no wider
//! load reads the byte store, which a store could not forward; the slot shrinks to the byte.

use crate::hash::{HashMap, HashSet};
use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::mir::x86_instructions::instruction_op;
use crate::mir::{Context, MIFunction, OperationProperties, Type};
use crate::x86::access::{operand_value, owner_of};
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::extension_analysis::{memory_property, opcode_of, property};
use crate::x86::instructions::{
    MOV32mr, MOV32rm, MOV64mr, MOVZX32rm8, OperandSpec, SETCCm, SETCCr, traits,
};
use crate::x86::operands::{AddressProps, CondCode, PropValue};
use crate::x86::regalloc::hooks::operand_bits;
use crate::x86::stack_ssa::stack_addresses;

/// Fold each SETCC spill the module documentation describes (Python `store_spilled_setcc`).
pub fn store_spilled_setcc(cx: &mut Context, function: &mut MIFunction) -> Result<(), String> {
    let mut order: Vec<usize> = Vec::new();
    let mut accesses: HashMap<usize, Vec<(OperationId, AddressProps)>> = HashMap::default();
    for reference in stack_addresses(cx, function)? {
        let uses = accesses.entry(reference.slot).or_default();
        if uses.is_empty() {
            order.push(reference.slot);
        }
        uses.push((reference.operation, reference.properties));
    }
    let names: HashMap<&[u8], usize> = function
        .stack_objects
        .iter()
        .enumerate()
        .map(|(i, object)| (object.name.as_bytes(), i))
        .collect();
    let mut trapped: HashSet<usize> = HashSet::default();
    for &block in function.blocks(cx) {
        for &operation in cx.block(block).operations() {
            let Some(properties) = cx.operation(operation).properties::<OperationProperties>()
            else {
                continue;
            };
            for value in properties.fields() {
                if let PropValue::TrapSlots(slots) = value {
                    for (_, name) in slots {
                        if let Some(&slot) = names.get(name.as_bytes()) {
                            trapped.insert(slot);
                        }
                    }
                }
            }
        }
    }
    for slot in order {
        if !trapped.contains(&slot) {
            fold(cx, function, slot, &accesses[&slot]);
        }
    }
    Ok(())
}

fn stores(cx: &Context, operation: OperationId) -> bool {
    opcode_of(cx, operation).is_some_and(|opcode| opcode.info().has_trait(traits::MAY_STORE))
}

fn fold(
    cx: &mut Context,
    function: &mut MIFunction,
    slot: usize,
    uses: &[(OperationId, AddressProps)],
) {
    let stores: Vec<OperationId> = uses
        .iter()
        .map(|&(operation, _)| operation)
        .filter(|&operation| stores(cx, operation))
        .collect();
    if stores.len() != 1 || !matches!(opcode_of(cx, stores[0]), Some(MOV32mr | MOV64mr)) {
        return;
    }
    let store = stores[0];
    let source = store_source(cx, store);
    let Some(setcc) = owner_of(cx, source) else {
        return;
    };
    if opcode_of(cx, setcc) != Some(SETCCr)
        || cx.operation(setcc).block != cx.operation(store).block
        || cx.value(source).uses().len() != 1
    {
        return;
    }
    let mut reloads: Vec<OperationId> = Vec::new();
    for (operation, properties) in uses {
        let operation = *operation;
        if operation == store {
            continue;
        }
        if properties
            .address
            .as_ref()
            .is_none_or(|address| address.offset != 0)
        {
            return;
        }
        if byte_wide(cx, operation) {
            continue;
        }
        if opcode_of(cx, operation) != Some(MOV32rm) || !low_byte_read(cx, operation) {
            return;
        }
        reloads.push(operation);
    }
    let block = cx.operation(store).block.expect("a placed store");
    let operations = cx.block(block).operations();
    let from = operations
        .iter()
        .position(|&o| o == setcc)
        .expect("in its block");
    let to = operations
        .iter()
        .position(|&o| o == store)
        .expect("in its block");
    let users: HashSet<OperationId> = uses.iter().map(|&(operation, _)| operation).collect();
    if operations[from..to].iter().any(|o| users.contains(o)) {
        return;
    }
    let cond = match property(cx, setcc, "cond") {
        Some(PropValue::Cond(cond)) => *cond,
        _ => CondCode::OVERFLOW,
    };
    let address = memory_property(cx, store, "dst")
        .expect("a store's address")
        .clone();
    let state = operand_value(cx, store, 0);
    let flags = operand_value(cx, setcc, 0);
    // As Python's `add_address_op`, without a frame state operand: the store's state orders it.
    let built = MachineBuilder::new(SETCCm, block)
        .before(setcc)
        .without_frame_state()
        .cond("cond", cond)
        .state(Input::Now(state))
        .reg("eflags", Input::Now(flags))
        .address(
            "dst",
            Address {
                constant: address.address.clone(),
                base: None,
                index: None,
                scale: 1,
                segment: None,
            },
        )
        .build(cx)
        .expect("a condition store");
    let combined = built.op;
    let stored = cx.operation(store).results()[0];
    cx.replace_uses_with(stored, built.state());
    // The slot's contents version, which its reads take (`x86/stack_ssa.rs`).
    let versions: Vec<ValueId> = cx.operation(store).results()[1..].to_vec();
    for contents in versions {
        let ty = cx.value(contents).ty.clone();
        assert!(matches!(ty, Type::StackContents(_)), "a contents version");
        let new = cx.add_result(combined, ty);
        cx.replace_uses_with(contents, Some(new));
    }
    cx.invalidate_operation(store);
    cx.invalidate_operation(setcc);
    for reload in reloads {
        // The same operands, constraints included, at a narrower width.
        let op = instruction_op(cx, MOVZX32rm8);
        cx.set_operation_name(reload, op);
    }
    function.stack_objects[slot].size_bytes = 1;
    function.stack_objects[slot].alignment = 1;
}

/// The register a spill store writes to memory.
fn store_source(cx: &Context, store: OperationId) -> crate::ir::ValueId {
    let operand =
        crate::x86::callee_saves::register_operand(opcode_of(cx, store).expect("a store"), "src");
    operand_value(cx, store, operand)
}

fn byte_wide(cx: &Context, operation: OperationId) -> bool {
    let Some(opcode) = opcode_of(cx, operation) else {
        return true;
    };
    opcode.info().operands().iter().all(|spec| match spec {
        OperandSpec::Address { bits, .. } => *bits <= 8,
        _ => true,
    })
}

/// Whether the readers of `reload`'s register use only its low byte.
fn low_byte_read(cx: &Context, reload: OperationId) -> bool {
    let loaded = cx
        .operation(reload)
        .results()
        .iter()
        .copied()
        .find(|&result| matches!(cx.value(result).ty, Type::Class(_) | Type::Register(_)))
        .expect("a loaded register");
    for &use_ in cx.value(loaded).uses() {
        let OperandOwner::Operation(owner) = cx.operand(use_).owner else {
            return false;
        };
        let number = cx.operand(use_).number();
        match operand_bits(cx, owner, number) {
            Some(bits) if bits <= 8 => {}
            _ => return false,
        }
    }
    true
}
