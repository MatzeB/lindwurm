//! `x86_reconstruct_stack_contents` (Python `x86/stack_ssa.py` and `regalloc/stack_ssa.py`).
//!
//! Describes the direct accesses to private stack objects and rebuilds their contents as SSA
//! values (`Type::StackContents(slot name)`), after allocation and before edge hoisting. The
//! contents types carry the slot's name as it is at the time: `mir::finalize_frame_names` renames
//! them together with the addresses when the provisional names become final.
use crate::hash::{HashMap, HashSet};
use std::sync::OnceLock;

use crate::ir::OperationId;
use crate::ir::ssa_construction::SSAConstruct;
use crate::mir::{
    Context, FunctionProperty, MIFunction, OperationProperties, StackModel, Type, add_mi_operand,
    remove_mi_operands,
};
use crate::x86::access::{block_of, operand_value};
use crate::x86::extension::opcode_of;
use crate::x86::instructions::{LIFETIME_END, LIFETIME_START, Opcode, OperandSpec, traits};
use crate::x86::operands::{AddressProps, AddressTarget, PropValue, Relocation};

/// Plain moves between a register and memory, by the stem of their opcode names (Python's `MOVES`).
const MOVES: [&str; 26] = [
    "MOV8", "MOV16", "MOV32", "MOV64", "MOVSS", "MOVSD", "MOVUPS", "MOVAPS", "MOVUPD", "MOVAPD",
    "MOVDQU", "MOVDQA", "VMOVSS", "VMOVSD", "VMOVUPS", "VMOVUPSY", "VMOVAPS", "VMOVAPSY",
    "VMOVUPD", "VMOVUPDY", "VMOVAPD", "VMOVAPDY", "VMOVDQU", "VMOVDQUY", "VMOVDQA", "VMOVDQAY",
];

/// The ordinary stores, which overwrite every byte they address and nothing else (`FULL_STORES`).
fn is_full_store(name: &str) -> bool {
    matches!(name, "MOV8mi" | "MOV16mi" | "MOV32mi" | "MOV64mi32")
        || name
            .strip_suffix("mr")
            .is_some_and(|stem| MOVES.contains(&stem))
}

/// Inference needs a stronger proof than mayLoad/mayStore and an operand width: ordinary moves and
/// bounded integer ALU operations are opted in (Python's `_BOUNDED_ACCESSES`).
fn is_bounded_access(name: &str) -> bool {
    static BOUNDED: OnceLock<HashSet<String>> = OnceLock::new();
    if is_full_store(name) {
        return true;
    }
    BOUNDED
        .get_or_init(|| {
            let mut set = HashSet::default();
            for stem in MOVES {
                set.insert(format!("{stem}rm"));
            }
            for extension in ["SX", "ZX"] {
                for bits in [16, 32, 64] {
                    for source in [8, 16, 32] {
                        if source < bits {
                            set.insert(format!("MOV{extension}{bits}rm{source}"));
                        }
                    }
                }
            }
            for stem in [
                "ADD", "SUB", "AND", "OR", "XOR", "ADC", "SBB", "CMP", "TEST",
            ] {
                for bits in [8, 16, 32, 64] {
                    for form in ["rm", "mr", "mi", "mi8", "mi32"] {
                        set.insert(format!("{stem}{bits}{form}"));
                    }
                }
            }
            set
        })
        .contains(name)
}

fn is_marker(opcode: Opcode) -> bool {
    opcode == LIFETIME_START || opcode == LIFETIME_END
}

/// One symbolic stack address of an instruction (Python's `stack_addresses` triples), with the
/// index of its slot in `function.stack_objects`.
pub(crate) struct StackReference {
    pub(crate) operation: OperationId,
    pub(crate) field: &'static str,
    pub(crate) properties: AddressProps,
    pub(crate) slot: usize,
}

fn slot_indices(function: &MIFunction) -> HashMap<&str, usize> {
    function
        .stack_objects
        .iter()
        .enumerate()
        .map(|(i, o)| (o.name.as_str(), i))
        .collect()
}

/// Instructions, property names and symbolic stack addresses, in program order.
pub(crate) fn stack_addresses(
    cx: &Context,
    function: &MIFunction,
) -> Result<Vec<StackReference>, String> {
    let slots = slot_indices(function);
    let mut result = Vec::new();
    for &block in function.blocks(cx) {
        for &operation in cx.block(block).operations() {
            let Some(opcode) = opcode_of(cx, operation) else {
                continue;
            };
            let Some(properties) = cx.operation(operation).properties::<OperationProperties>()
            else {
                continue;
            };
            let layout = opcode.info().properties();
            for spec in opcode.info().operands() {
                let OperandSpec::Address { name, .. } = spec else {
                    continue;
                };
                let Some(position) = layout.iter().position(|f| f.name == *name) else {
                    continue;
                };
                let Some(PropValue::Mem(address)) = properties.machine.get(position) else {
                    continue;
                };
                let Some(constant) = &address.address else {
                    continue;
                };
                if constant.relocation != Relocation::StackAddress {
                    continue;
                }
                let AddressTarget::FrameSlot(slot) = &constant.target else {
                    continue;
                };
                let Some(&slot) = slots.get(slot.as_str()) else {
                    return Err(format!(
                        "{} refers to the unknown slot {slot}",
                        opcode.name()
                    ));
                };
                result.push(StackReference {
                    operation,
                    field: name,
                    properties: address.clone(),
                    slot,
                });
            }
        }
    }
    Ok(result)
}

/// Do not allocate storage for objects referenced only by markers.
fn discard_unused_lifetimes(cx: &mut Context, references: &[StackReference]) {
    let is_marker_of =
        |cx: &Context, r: &StackReference| opcode_of(cx, r.operation).is_some_and(is_marker);
    let used: HashSet<usize> = references
        .iter()
        .filter(|r| !is_marker_of(cx, r))
        .map(|r| r.slot)
        .collect();
    for reference in references {
        if !is_marker_of(cx, reference) || used.contains(&reference.slot) {
            continue;
        }
        let operation = reference.operation;
        let result = cx.operation(operation).results()[0];
        let state = operand_value(cx, operation, 0);
        cx.replace_uses_with(result, Some(state));
        cx.invalidate_operation(operation);
    }
}

#[derive(Clone, Copy)]
struct StackAccess {
    operation: OperationId,
    slot: usize,
    reads: bool,
    writes: bool,
    full_write: bool,
}

fn stack_access(
    cx: &Context,
    function: &MIFunction,
    reference: &StackReference,
) -> Result<StackAccess, String> {
    let operation = reference.operation;
    let properties = &reference.properties;
    let address = properties.address.as_ref().expect("a stack address");
    let slot = &function.stack_objects[reference.slot];
    let opcode = opcode_of(cx, operation).expect("an x86 instruction");
    if is_marker(opcode) {
        if address.offset != 0
            || properties.base != -1
            || properties.index != -1
            || properties.segment.is_some()
        {
            return Err("Lifetime boundary must name an entire stack object".into());
        }
        return Ok(StackAccess {
            operation,
            slot: reference.slot,
            reads: false,
            writes: true,
            full_write: true,
        });
    }
    let addresses: Vec<(&str, i16)> = opcode
        .info()
        .operands()
        .iter()
        .filter_map(|spec| match spec {
            OperandSpec::Address { name, bits, .. } => Some((*name, *bits)),
            _ => None,
        })
        .collect();
    let reads = opcode.info().has_trait(traits::MAY_LOAD);
    let writes = opcode.info().has_trait(traits::MAY_STORE);
    if addresses.len() != 1 || addresses[0].0 != reference.field || !(reads || writes) {
        return Err(format!(
            "Unsupported access to modeled stack object by {}",
            opcode.name()
        ));
    }
    let size = i64::from(addresses[0].1);
    if properties.base != -1
        || properties.index != -1
        || properties.segment.is_some()
        || size <= 0
        || size % 8 != 0
        || address.offset < 0
        || address.offset + size / 8 > slot.size_bytes as i64
    {
        return Err(format!(
            "Nonconstant or out-of-bounds modeled stack access by {}",
            opcode.name()
        ));
    }
    let full = writes
        && is_full_store(opcode.name())
        && address.offset == 0
        && size / 8 == slot.size_bytes as i64;
    Ok(StackAccess {
        operation,
        slot: reference.slot,
        reads,
        writes,
        full_write: full,
    })
}

/// Describe complete direct accesses, proving coverage for opaque locals: a symbolic address used
/// only by direct memory operands cannot escape or have unmodeled indirect users.
fn stack_accesses(cx: &Context, function: &mut MIFunction) -> Result<Vec<StackAccess>, String> {
    let references = stack_addresses(cx, function)?;
    let mut accesses = Vec::new();
    let mut candidates: Vec<usize> = Vec::new();
    let mut rejected: HashSet<usize> = HashSet::default();
    for reference in &references {
        let slot = &function.stack_objects[reference.slot];
        let opaque = slot.model == StackModel::Opaque;
        if opaque
            && (slot.incoming_offset.is_some()
                || slot.outgoing_offset.is_some()
                || slot.pushed.is_some())
        {
            continue;
        }
        let opcode = opcode_of(cx, reference.operation).expect("an x86 instruction");
        if opaque && !is_bounded_access(opcode.name()) && !is_marker(opcode) {
            rejected.insert(reference.slot);
            continue;
        }
        match stack_access(cx, function, reference) {
            Ok(access) => accesses.push(access),
            Err(error) => {
                if !opaque {
                    return Err(error);
                }
                rejected.insert(reference.slot);
                continue;
            }
        }
        if opaque {
            candidates.push(reference.slot);
        }
    }
    for slot in candidates {
        if !rejected.contains(&slot) {
            function.stack_objects[slot].does_not_escape = true;
            function.stack_objects[slot].model = StackModel::DirectAccesses;
        }
    }
    accesses.retain(|access| !rejected.contains(&access.slot));
    with_trap_reads(cx, function, accesses)
}

/// `accesses` with the slot reads of the traps that keep the caller's values, in schedule order.
fn with_trap_reads(
    cx: &Context,
    function: &MIFunction,
    mut accesses: Vec<StackAccess>,
) -> Result<Vec<StackAccess>, String> {
    let slots = slot_indices(function);
    let mut position: HashMap<OperationId, (usize, usize)> = HashMap::default();
    let mut reads = Vec::new();
    for (block_index, &block) in function.blocks(cx).iter().enumerate() {
        for (operation_index, &operation) in cx.block(block).operations().iter().enumerate() {
            position.insert(operation, (block_index, operation_index));
            let Some(properties) = cx.operation(operation).properties::<OperationProperties>()
            else {
                continue;
            };
            for value in &properties.machine {
                let PropValue::TrapSlots(trap_slots) = value else {
                    continue;
                };
                for (_, name) in trap_slots {
                    let Some(&slot) = slots.get(name.as_str()) else {
                        return Err(format!("a trap reads the unknown slot {name}"));
                    };
                    reads.push(StackAccess {
                        operation,
                        slot,
                        reads: true,
                        writes: false,
                        full_write: false,
                    });
                }
            }
        }
    }
    if reads.is_empty() {
        return Ok(accesses);
    }
    accesses.extend(reads);
    accesses.sort_by_key(|access| position[&access.operation]);
    Ok(accesses)
}

/// Drop contents operands/results and phis before reconstructing them. DIRECT_ACCESSES is
/// retained so reconstruction remains possible while symbolic addresses exist.
fn remove_stack_contents(cx: &mut Context, function: &mut MIFunction) {
    let mut slots: HashSet<String> = HashSet::default();
    let blocks = function.blocks(cx).to_vec();
    for &block in &blocks {
        for operation in cx.block(block).operations().to_vec() {
            let Some(properties) = cx.operation(operation).properties::<OperationProperties>()
            else {
                continue;
            };
            let constraints = properties.operand_constraints.clone();
            for index in (0..constraints.len()).rev() {
                if let Some(Type::StackContents(name)) = &constraints[index] {
                    slots.insert(name.clone());
                    remove_mi_operands(cx, operation, index, 1);
                }
            }
        }
    }
    for &block in &blocks {
        for argument in cx.block(block).arguments().to_vec().into_iter().rev() {
            if let Type::StackContents(name) = &cx.value(argument).ty {
                slots.insert(name.clone());
                cx.remove_block_argument(argument);
            }
        }
    }
    for &block in &blocks {
        for operation in cx.block(block).operations().to_vec() {
            while let Some(&result) = cx.operation(operation).results().last() {
                let Type::StackContents(name) = &cx.value(result).ty else {
                    break;
                };
                slots.insert(name.clone());
                cx.pop_result(operation);
            }
        }
    }
    for slot in &mut function.stack_objects {
        if slots.contains(&slot.name) {
            slot.model = StackModel::DirectAccesses;
        }
    }
}

/// Append contents uses/definitions to modeled accesses, then seal SSA.
fn reconstruct_stack_contents(
    cx: &mut Context,
    function: &mut MIFunction,
    accesses: &[StackAccess],
) -> Result<(), String> {
    let properties = &function.properties;
    if !properties.contains(&FunctionProperty::Scheduled)
        || !properties.contains(&FunctionProperty::RegistersAssigned)
        || properties.contains(&FunctionProperty::FrameLowered)
    {
        return Err("Stack SSA requires scheduled, allocated, symbolic MIR".into());
    }
    let mut indices: Vec<usize> = Vec::new();
    let mut numbers: HashMap<usize, usize> = HashMap::default();
    for access in accesses {
        let slot = &function.stack_objects[access.slot];
        if slot.model != StackModel::DirectAccesses || !slot.does_not_escape {
            return Err("Stack SSA requires completely modeled nonescaping objects".into());
        }
        if slot.incoming_offset.is_some() || slot.outgoing_offset.is_some() || slot.pushed.is_some()
        {
            return Err("Stack SSA does not model fixed ABI storage".into());
        }
        numbers.entry(access.slot).or_insert_with(|| {
            indices.push(access.slot);
            indices.len() - 1
        });
    }
    let mut construct = SSAConstruct::new();
    for access in accesses {
        let operation = access.operation;
        let block = block_of(cx, operation);
        let index = numbers[&access.slot];
        let ty = Type::StackContents(function.stack_objects[access.slot].name.clone());
        if access.reads || (access.writes && !access.full_write) {
            let value = construct.read(cx, block, index, ty.clone());
            add_mi_operand(cx, operation, Some(value), Some(ty.clone()));
        }
        if access.writes {
            let result = cx.add_result(operation, ty);
            construct.write(block, index, result);
        }
    }
    for block in function.blocks(cx).to_vec() {
        construct.seal_predecessors(cx, block);
    }
    for &slot in &indices {
        function.stack_objects[slot].model = StackModel::ContentsSSA;
    }
    Ok(())
}

pub fn x86_reconstruct_stack_contents(
    cx: &mut Context,
    function: &mut MIFunction,
) -> Result<(), String> {
    if function
        .properties
        .contains(&FunctionProperty::FrameLowered)
    {
        return Err("Stack SSA reconstruction requires symbolic frame addresses".into());
    }
    remove_stack_contents(cx, function);
    let references = stack_addresses(cx, function)?;
    discard_unused_lifetimes(cx, &references);
    let accesses = stack_accesses(cx, function)?;
    reconstruct_stack_contents(cx, function, &accesses)
}
