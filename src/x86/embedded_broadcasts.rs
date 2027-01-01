//! Embedded broadcasts: an AVX-512 instruction reading one 32- or 64-bit element from memory and
//! repeating it in every lane (`{1to2}` to `{1to16}`; Python's `x86/embedded_broadcasts.py`).
//!
//! `broadcast_form()` gives, for the memory form of an instruction, its EVEX form of that kind
//! where the subtarget has it. Two folds use it: that of a broadcast from memory into its only
//! reader before allocation (`fold_broadcast_loads()`, after placement), and that of a repeated
//! constant's pool entry after it (`constant_broadcasts.rs`).
use crate::hash::HashMap;
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId};
use crate::mir::{Context, MIFunction, OperationProperties, Type};
use crate::x86::access::operand_value;
use crate::x86::extension_analysis::{memory_property, opcode_of};
use crate::x86::features::{Feature, FeatureAVX512, Features};
use crate::x86::fold::{depends_on_operation, fold_operand_from, reload_form};
use crate::x86::gen_tables::folds::{
    BROADCAST_FORMS, BROADCAST_LOADS, COMMUTATIVE_PACKED, MASK_COMPARES,
};
use crate::x86::instructions::{Opcode, OperandSpec};
use crate::x86::operands::PropValue;
use crate::x86::regalloc::hooks::{CommutationInfo, CommuteKind, can_commute};
use std::sync::OnceLock;

/// The form of an instruction that repeats one element from memory.
#[derive(Clone, Copy)]
pub struct BroadcastForm {
    pub opcode: Opcode,
    /// Whether it has the operands and results of the plain memory form in the same places.
    pub same_operands: bool,
}

/// The form of the memory form `memory` that reads one `bits`-bit element and repeats it, where
/// the subtarget has it: of its EVEX form, of the element's width for a bitwise operation.
pub fn broadcast_form(memory: Opcode, bits: u32, features: &Features) -> Option<BroadcastForm> {
    type Forms = HashMap<(Opcode, u32), (BroadcastForm, &'static [Feature])>;
    static FORMS: OnceLock<Forms> = OnceLock::new();
    let forms = FORMS.get_or_init(|| {
        BROADCAST_FORMS
            .iter()
            .map(|&(memory, bits, opcode, required, same_operands)| {
                let form = BroadcastForm {
                    opcode,
                    same_operands,
                };
                ((memory, bits), (form, required))
            })
            .collect()
    });
    let &(form, required) = forms.get(&(memory, bits))?;
    required
        .iter()
        .all(|&feature| features.contains(feature))
        .then_some(form)
}

/// The width of the element the broadcast from memory `opcode` repeats.
fn broadcast_load(opcode: Opcode) -> Option<u32> {
    BROADCAST_LOADS
        .iter()
        .find(|&&(load, _)| load == opcode)
        .map(|&(_, bits)| bits)
}

/// Read a broadcast from memory in its only reader, in its block, as an embedded broadcast:
/// `vaddps (%rdi){1to4}, %xmm1, %xmm0` in place of a `vbroadcastss` and a `vaddps`.
///
/// The reader may take its other operand from memory where it commutes. It takes the load's place
/// in the state chain, which it may unless what else it reads depends on the load. A broadcast
/// that several instructions read, or that placement hoisted out of the loop of its reader, stays
/// in its register.
pub fn fold_broadcast_loads(cx: &mut Context, function: &MIFunction, features: &Features) {
    if !features.contains(FeatureAVX512) {
        return;
    }
    for block in function.blocks(cx).to_vec() {
        for load in cx.block(block).operations().to_vec() {
            if cx.operation_exists(load)
                && cx.operation(load).block == Some(block)
                && let Some(opcode) = opcode_of(cx, load)
                && let Some(bits) = broadcast_load(opcode)
            {
                fold_broadcast_load(cx, function, load, opcode, block, bits, features);
            }
        }
    }
}

fn fold_broadcast_load(
    cx: &mut Context,
    function: &MIFunction,
    load: OperationId,
    opcode: Opcode,
    block: BlockId,
    bits: u32,
    features: &Features,
) -> Option<OperationId> {
    let loaded = cx.operation(load).results()[written(opcode)?];
    let &[use_] = cx.value(loaded).uses() else {
        return None;
    };
    let OperandOwner::Operation(reader) = cx.operand(use_).owner else {
        return None;
    };
    let number = cx.operand(use_).number();
    if cx.operation(reader).block != Some(block) {
        return None;
    }
    memory_property(cx, load, "src")?;
    let others: Vec<ValueId> = (0..cx.operation(reader).operands().len())
        .filter(|&i| i != number)
        .map(|i| operand_value(cx, reader, i))
        .collect();
    if depends_on_operation(cx, &others, load) {
        return None;
    }
    let fold = |cx: &mut Context, index| {
        fold_into(cx, function, load, opcode, reader, index, bits, features)
    };
    if let Some(folded) = fold(cx, number) {
        return Some(folded);
    }
    let name = opcode_of(cx, reader)?;
    let compares = MASK_COMPARES.contains(&name);
    let swap = match can_commute(cx, reader).first() {
        Some(&swap) => swap,
        None if compares || COMMUTATIVE_PACKED.contains(&name) => CommutationInfo {
            index0: read(name, "src1")?,
            index1: read(name, "src2")?,
            kind: if compares {
                CommuteKind::MaskCompare
            } else {
                CommuteKind::Natural
            },
        },
        None => return None,
    };
    let other = if number == swap.index0 {
        swap.index1
    } else if number == swap.index1 {
        swap.index0
    } else {
        return None;
    };
    swap.commute(cx, reader);
    let folded = fold(cx, other);
    if folded.is_none() {
        swap.commute(cx, reader);
    }
    folded
}

/// Fold `load` into operand `index` of `reader`, if that has a broadcast form and reads the whole
/// register.
#[allow(clippy::too_many_arguments)] // the load and the reader, each with what was looked up
fn fold_into(
    cx: &mut Context,
    function: &MIFunction,
    load: OperationId,
    opcode: Opcode,
    reader: OperationId,
    index: usize,
    bits: u32,
    features: &Features,
) -> Option<OperationId> {
    let (memory, renames) = reload_form(opcode_of(cx, reader)?, index)?;
    let form = broadcast_form(*memory, bits, features)?.opcode;
    let constraint = cx
        .properties::<OperationProperties>(reader)?
        .operand_constraints
        .get(index)?;
    if !matches!(constraint, Some(Type::Class(read)) if read.subregister.is_none() && read.outer.is_none())
    {
        return None;
    }
    let state = cx.operand(cx.operation(load).operands()[0]).value?;
    let folded = fold_operand_from(
        cx,
        function,
        reader,
        index,
        load,
        (form, renames.clone()),
        state,
    )?;
    let old_state = cx.operation(load).results()[state_result(opcode)?];
    let new_state = cx.operation(folded).results()[state_result(form)?];
    cx.replace_uses_with(old_state, Some(new_state));
    cx.invalidate_operation(load);
    Some(folded)
}

/// The index of the register operand `name`.
fn read(opcode: Opcode, name: &str) -> Option<usize> {
    opcode
        .info()
        .operands()
        .iter()
        .find_map(|spec| match *spec {
            OperandSpec::ReadRegister {
                name: read,
                operand,
                ..
            } if read == name => Some(usize::from(operand)),
            _ => None,
        })
}

/// The index of the `dst` result.
fn written(opcode: Opcode) -> Option<usize> {
    opcode
        .info()
        .operands()
        .iter()
        .find_map(|spec| match *spec {
            OperandSpec::WriteRegister {
                name: "dst",
                result,
                ..
            } => Some(usize::from(result)),
            _ => None,
        })
}

/// The index of the state result.
fn state_result(opcode: Opcode) -> Option<usize> {
    opcode
        .info()
        .operands()
        .iter()
        .find_map(|spec| match *spec {
            OperandSpec::AntiDependencyState { result } => Some(usize::from(result)),
            _ => None,
        })
}

/// The predicate of a compare into a mask register that compares the operands the other way
/// round: less than for greater, not less than for less or equal, equal and not equal for
/// themselves.
pub fn swapped_predicate(predicate: &PropValue) -> PropValue {
    let PropValue::Int(predicate) = *predicate else {
        panic!("the predicate of a compare")
    };
    PropValue::Int([0, 6, 5, 3, 4, 2, 1, 7][predicate as usize])
}
