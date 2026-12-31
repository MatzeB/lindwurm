//! `x86_reconstruct_stack_contents` (Python `x86/stack_ssa.py` and `regalloc/stack_ssa.py`).
//!
//! Describes the direct accesses to private stack objects and rebuilds their contents as SSA
//! values (`Type::StackContents(slot name)`), after allocation and before edge hoisting. The
//! contents types carry the slot's name as it is at the time: `mir::finalize_frame_names` renames
//! them together with the addresses when the provisional names become final.
use crate::hash::{HashMap, HashSet};

use crate::ir::ssa_construction::SSAConstruct;
use crate::ir::{BlockId, OperationId};
use crate::mir::{
    Context, FunctionProperty, MIFunction, OperationProperties, StackModel, Type, add_mi_operand,
    remove_mi_operands,
};
use crate::x86::access::block_of;
use crate::x86::extension_analysis::opcode_of;
use crate::x86::gen_tables::folds::{is_bounded_access, is_full_store};
use crate::x86::instructions::{LIFETIME_END, LIFETIME_START, Opcode, OperandSpec, traits};
use crate::x86::operands::{AddressProps, AddressTarget, PropValue, Relocation};

fn is_marker(opcode: Opcode) -> bool {
    opcode == LIFETIME_START || opcode == LIFETIME_END
}

/// One symbolic stack address of an instruction (Python's `stack_addresses` triples), with the
/// index of its slot in `function.stack_objects`.
pub(crate) struct StackReference {
    pub(crate) operation: OperationId,
    pub(crate) asm_index: usize,
    pub(crate) field: &'static str,
    pub(crate) properties: AddressProps,
    pub(crate) slot: usize,
}

fn slot_indices(function: &MIFunction) -> HashMap<&[u8], usize> {
    function
        .stack_objects
        .iter()
        .enumerate()
        .map(|(i, o)| (o.name.as_bytes(), i))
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
            result.extend(addresses_of(cx, &slots, operation)?);
        }
    }
    Ok(result)
}

/// The symbolic stack addresses of `operation` (Python `x86/frame.py`
/// `_operation_stack_addresses`).
pub(crate) fn operation_stack_addresses(
    cx: &Context,
    function: &MIFunction,
    operation: OperationId,
) -> Result<Vec<StackReference>, String> {
    addresses_of(cx, &slot_indices(function), operation)
}

fn addresses_of(
    cx: &Context,
    slots: &HashMap<&[u8], usize>,
    operation: OperationId,
) -> Result<Vec<StackReference>, String> {
    let mut result = Vec::new();
    let mut missing = None;
    visit_stack_addresses(cx, operation, |name, field, asm_index, address| {
        if let Some(&slot) = slots.get(name.as_bytes()) {
            result.push(StackReference {
                operation,
                field,
                asm_index,
                properties: address.clone(),
                slot,
            });
        } else if missing.is_none() {
            missing = Some(format!(
                "{} refers to the unknown slot {}",
                opcode_of(cx, operation).unwrap().name(),
                name.escaped()
            ));
        }
    });
    missing.map_or(Ok(result), Err)
}

/// Borrow the operands in description order. The allocator needs just
/// their names and reference kinds, frame layout also keeps the addresses.
pub(crate) fn visit_stack_addresses(
    cx: &Context,
    operation: OperationId,
    mut visit: impl FnMut(&crate::bytes::ByteString, &'static str, usize, &AddressProps),
) {
    let Some(properties) = cx.properties::<OperationProperties>(operation) else {
        return;
    };
    if !properties
        .fields()
        .iter()
        .any(|v| matches!(v, PropValue::Mem(_) | PropValue::Asm(_)))
    {
        return;
    }
    let Some(opcode) = opcode_of(cx, operation) else {
        return;
    };
    if matches!(
        opcode,
        crate::x86::instructions::INLINEASM | crate::x86::instructions::INLINEASM_BR
    ) {
        for value in properties.fields() {
            let PropValue::Asm(asm) = value else { continue };
            for (i, entry) in asm.entries.iter().enumerate() {
                let Some(address) = &entry.address else {
                    continue;
                };
                let Some(constant) = &address.address else {
                    continue;
                };
                let AddressTarget::FrameSlot(name) = &constant.target else {
                    continue;
                };
                if constant.relocation != Relocation::StackAddress
                    || asm.entries[..i].iter().any(|e| {
                        e.address
                            .as_ref()
                            .is_some_and(|a| std::sync::Arc::ptr_eq(a, address))
                    })
                {
                    continue;
                }
                visit(name, "asm", i, address);
            }
        }
        return;
    }
    let layout = opcode.info().properties();
    for spec in opcode.info().operands() {
        let OperandSpec::Address { name, .. } = spec else {
            continue;
        };
        let Some(position) = layout.iter().position(|f| f.name == *name) else {
            continue;
        };
        let Some(PropValue::Mem(address)) = properties.fields().get(position) else {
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
        visit(slot, name, usize::MAX, address);
    }
}

/// Do not allocate storage for objects referenced only by markers.
pub(crate) fn discard_unused_lifetimes(cx: &mut Context, references: &[StackReference]) {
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
        let state = cx.operand(cx.operation(operation).operands()[0]).value;
        cx.replace_uses_with(result, state);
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
    if reference.field == "asm"
        && let Some(PropValue::Asm(asm)) =
            crate::x86::extension_analysis::property(cx, operation, "asm")
        && asm.entries[reference.asm_index].index >= 0
    {
        return Ok(StackAccess {
            operation,
            slot: reference.slot,
            reads: true,
            writes: false,
            full_write: false,
        });
    }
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
        && is_full_store(opcode)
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
        if opaque && !is_bounded_access(opcode) && !is_marker(opcode) {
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
            let Some(properties) = cx.properties::<OperationProperties>(operation) else {
                continue;
            };
            for value in properties.fields() {
                let PropValue::TrapSlots(trap_slots) = value else {
                    continue;
                };
                for (_, name) in trap_slots {
                    let Some(&slot) = slots.get(name.as_bytes()) else {
                        return Err(format!("a trap reads the unknown slot {}", name.escaped()));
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
pub fn remove_stack_contents(cx: &mut Context, function: &mut MIFunction) {
    let mut slots: HashSet<crate::bytes::ByteString> = HashSet::default();
    let blocks = function.blocks(cx).to_vec();
    for &block in &blocks {
        for operation in cx.block(block).operations().to_vec() {
            let Some(properties) = cx.properties::<OperationProperties>(operation) else {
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

/// Above this many possible edge and block facts (slots times blocks and edges), stack-contents
/// SSA of a function with landing pads is bounded (Python's `_STACK_SSA_BUDGET`).
const STACK_SSA_BUDGET: usize = 1 << 20;

/// The slots whose single full store supplies every read, which it dominates: each with that
/// store (Python's `_single_store_slots`), in the order of their first stores.
fn single_store_slots(
    cx: &Context,
    function: &MIFunction,
    accesses: &[StackAccess],
) -> Vec<(usize, OperationId)> {
    // Per slot in the order of its first write: the index of its only access that writes, if
    // that is a full store that reads nothing.
    let mut writes: Vec<(usize, Option<usize>)> = Vec::new();
    let mut position: HashMap<usize, usize> = HashMap::default();
    for (index, access) in accesses.iter().enumerate() {
        if access.writes {
            match position.get(&access.slot) {
                Some(&at) => writes[at].1 = None,
                None => {
                    position.insert(access.slot, writes.len());
                    writes.push((
                        access.slot,
                        (access.full_write && !access.reads).then_some(index),
                    ));
                }
            }
        }
    }
    // Per slot its store, for those still in question.
    let mut candidates: HashMap<usize, usize> = writes
        .iter()
        .filter_map(|&(slot, index)| index.map(|index| (slot, index)))
        .collect();
    if candidates.is_empty() {
        return Vec::new();
    }
    let entry = function.entry(cx).expect("an entry block");
    let dominators = crate::graph::dominance::compute_dominator_tree(
        entry,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    );
    for (index, access) in accesses.iter().enumerate() {
        if !access.reads {
            continue;
        }
        let Some(&store_index) = candidates.get(&access.slot) else {
            continue;
        };
        let store = block_of(cx, accesses[store_index].operation);
        let reader = block_of(cx, access.operation);
        if (store == reader && store_index >= index)
            || !dominators.is_reachable(store)
            || !dominators.is_reachable(reader)
            || !dominators.dominates(store, reader)
        {
            candidates.remove(&access.slot);
        }
    }
    writes
        .iter()
        .filter_map(|(slot, _)| Some((*slot, accesses[*candidates.get(slot)?].operation)))
        .collect()
}

/// Append contents uses/definitions to modeled accesses, then seal SSA. Above the budget, slots
/// whose single full store dominates every read take that store's contents directly, and without
/// room for the remaining slots' SSA only those slots become contents SSA.
fn reconstruct_stack_contents(
    cx: &mut Context,
    function: &mut MIFunction,
    accesses: &[StackAccess],
    budget: Option<usize>,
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
    let contents_type = |function: &MIFunction, slot: usize| {
        Type::StackContents(function.stack_objects[slot].name.clone())
    };
    // Each remaining slot can need arguments in every block. Frame layout can give
    // these slots separate storage without contents SSA. This fallback is only for the large
    // cleanup graphs that produce those artificial contents ranges; other functions use
    // ordinary SSA.
    let blocks = function.blocks(cx).to_vec();
    let boundaries = if budget.is_some() || function.type_infos.is_some() {
        blocks.len()
            + blocks
                .iter()
                .map(|&b| cx.block(b).incoming().len())
                .sum::<usize>()
    } else {
        0
    };
    let limit = budget.unwrap_or(STACK_SSA_BUDGET);
    let mut definitions: HashMap<usize, crate::ir::ValueId> = HashMap::default();
    if indices.len() * boundaries > limit {
        for (slot, operation) in single_store_slots(cx, function, accesses) {
            let ty = contents_type(function, slot);
            definitions.insert(slot, cx.add_result(operation, ty));
        }
    }
    let build_phis = (indices.len() - definitions.len()) * boundaries <= limit;
    // The accesses that are left to contents SSA, per object (by its number), in order.
    let mut modeled: Vec<Vec<&StackAccess>> = vec![Vec::new(); indices.len()];
    for access in accesses {
        if let Some(&definition) = definitions.get(&access.slot) {
            if access.reads {
                let ty = contents_type(function, access.slot);
                add_mi_operand(cx, access.operation, Some(definition), Some(ty));
            }
        } else if build_phis {
            modeled[numbers[&access.slot]].push(access);
        }
    }
    // A single store that supplies every read needs no walk over the blocks between them.
    let single: HashMap<usize, OperationId> = if build_phis {
        single_store_slots(cx, function, accesses)
            .into_iter()
            .collect()
    } else {
        HashMap::default()
    };
    for (&slot, accessed) in indices.iter().zip(&modeled) {
        if accessed.is_empty() {
            continue;
        }
        let ty = contents_type(function, slot);
        let Some(&operation) = single.get(&slot) else {
            construct_contents(cx, &ty, accessed);
            continue;
        };
        let contents = cx.add_result(operation, ty.clone());
        for access in accessed.iter().filter(|access| access.reads) {
            add_mi_operand(cx, access.operation, Some(contents), Some(ty.clone()));
        }
    }
    if build_phis {
        for &slot in &indices {
            function.stack_objects[slot].model = StackModel::ContentsSSA;
        }
    } else {
        for &slot in definitions.keys() {
            function.stack_objects[slot].model = StackModel::ContentsSSA;
        }
    }
    Ok(())
}

/// Contents SSA of one object, in the blocks between its stores and loads.
fn construct_contents(cx: &mut Context, ty: &Type, accesses: &[&StackAccess]) {
    let mut construct = SSAConstruct::new();
    let mut writers: HashSet<BlockId> = HashSet::default();
    let mut readers: Vec<BlockId> = Vec::new();
    for access in accesses {
        let operation = access.operation;
        let block = block_of(cx, operation);
        if access.reads || (access.writes && !access.full_write) {
            // The accesses come block by block; a block listed twice would do no harm.
            if !writers.contains(&block) && readers.last() != Some(&block) {
                readers.push(block);
            }
            let value = construct.read(cx, block, 0, ty.clone());
            add_mi_operand(cx, operation, Some(value), Some(ty.clone()));
        }
        if access.writes {
            writers.insert(block);
            let result = cx.add_result(operation, ty.clone());
            construct.write(block, 0, result);
        }
    }
    if !readers.is_empty() {
        construct.share_definitions(cx, &writers, &readers);
    }
    construct.seal_all(cx);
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
    reconstruct_stack_contents(cx, function, &accesses, None)
}
