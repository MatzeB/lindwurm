//! The target hooks of the register allocator (Python `x86/mutate.py`, and `_copy_cheaper` and
//! `_fold_reload` of `x86/regalloc.py`): the copies, swaps, spills, reloads and
//! rematerializations it inserts, folding a reload into the instruction that reads it, and the
//! operand swaps an instruction allows.
//!
//! Conventions:
//!
//! * Every hook takes the `Context`, and the `MIFunction` where Python derives it from
//!   `block.parent`. Operations are inserted in front of the `before` operation they are given.
//! * A frame slot (Python's `StackObject`, which is its own identity) is a [`SlotId`]: the index
//!   of the slot in `MIFunction::stack_objects`. [`make_spill_slot`] enters the slot there under a
//!   provisional name (`"\u{1}N"`, as selection's unnamed slots have) and clears
//!   `slots_named`, so that `mir::finalize_frame_names` names it when the function is first
//!   printed, in the order the printer reaches the slots. A `SlotId` is valid until that call,
//!   which reorders `stack_objects`; a slot that nothing addresses is dropped by it. The address
//!   of a slot is `ConstantAddress { relocation: StackAddress, target: FrameSlot(name) }`.
//! * Python's `tied_to` on the constraints of operands and results does not exist here: the ties
//!   are the instruction description's, and a result moved into a replacement instruction keeps
//!   its place in them.
pub mod value_flow;
use crate::hash::{HashMap, HashSet};
use std::sync::OnceLock;

use crate::ir::{OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::rewrite::builder::insert_before;
use crate::mir::state::is_arbitrary;
use crate::mir::x86_instructions::instruction_op;
use crate::mir::{
    ClassConstraint, Context, MIFunction, OperationProperties, StackModel, StackObject, Type,
    add_mi_operand,
};
use crate::x86::access::{block_of, operand_value, operand_values, owner_of};
use crate::x86::builder::{Address, Input, MachineBuilder, operand_constraint, result_constraint};
use crate::x86::extension_analysis::{immediate_number, memory_property, opcode_of, property};
use crate::x86::gen_tables::folds::{COMMUTATIONS, CONDITIONAL_MOVES, FMA_COMMUTED, RELOAD_FOLDS};
use crate::x86::instructions::*;
use crate::x86::operands::{
    AddressProps, AddressTarget, AsmOperand, CondCode, ConstantAddress, PropValue, Relocation,
};
use crate::x86::placement::{can_invert_ccode_uses, is_frame_ready};
use crate::x86::registers::{
    CLS_GR64, CLS_VK1, CLS_VK1WM, CLS_VK2, CLS_VK2WM, CLS_VK4, CLS_VK4WM, CLS_VK8, CLS_VK8WM,
    CLS_VK16, CLS_VK16WM, CLS_VK32, CLS_VK32WM, CLS_VK64, CLS_VK64WM, CLS_VR128, CLS_VR128X,
    CLS_VR256, CLS_VR256X, CLS_VR512, CLS_VR512_0_15, R_EFLAGS, Register, RegisterClass,
    SubRegIndex, sub_8bit, sub_8bit_hi, sub_16bit, sub_32bit, sub_xmm, sub_ymm,
};

use super::trap::{KEEPING, fold_trap};
use crate::regalloc::class_constraints::subclass_of;
use crate::regalloc::filled_stores::Transfer;
use crate::regalloc::support::{frame_setup, operand_constraints, set_operand_constraint};

/// A frame slot the allocator spills into: its index in `MIFunction::stack_objects`
/// (Python's `StackObject`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct SlotId(pub usize);

/// Remaining reads and exclusions on an unclassified instruction. Keeping
/// traps end their block, so their metadata follows its ordinary accesses.
pub(crate) fn slot_references(
    cx: &Context,
    op: OperationId,
    slots: &HashMap<crate::bytes::ByteString, SlotId>,
    mut visit: impl FnMut(SlotId, crate::regalloc::frame_layout::Reference),
) {
    use crate::regalloc::frame_layout::Reference;
    let Some(properties) = cx.properties::<OperationProperties>(op) else {
        return;
    };
    if properties.fields().is_empty() {
        return;
    }
    crate::x86::stack_ssa::visit_stack_addresses(cx, op, |name, _, _, address| {
        if let Some(&slot) = slots.get(name) {
            visit(slot, crate::x86::frame::reference_kind(cx, op, address));
        }
    });
    if let Some(PropValue::TrapSlots(folded)) = properties.fields().first()
        && opcode_of(cx, op).is_some_and(|opcode| KEEPING.contains(&opcode))
    {
        for (_, name) in folded {
            if let Some(&slot) = slots.get(name) {
                visit(slot, Reference::Access);
            }
        }
    }
}

/// The result of folding a reload: the replacement operation and, for each other operand of the
/// folded one (by its old index), its index in the replacement.
pub type Folded = (OperationId, HashMap<usize, usize>);

/// The address of `slot`.
pub fn slot_address(function: &MIFunction, slot: SlotId) -> ConstantAddress {
    ConstantAddress {
        offset: 0,
        relocation: Relocation::StackAddress,
        target: AddressTarget::FrameSlot(function.stack_objects[slot.0].name.clone()),
    }
}

// ---------------------------------------------------------------------------------------------
// Small helpers.

/// A new, empty operation of `opcode` in front of `anchor`.
fn begin(cx: &mut Context, opcode: Opcode, anchor: OperationId) -> OperationId {
    let block = block_of(cx, anchor);
    let name = instruction_op(cx, opcode);
    let operation = cx.add_operation(block, name, OperationProperties::machine(opcode));
    insert_before(cx, anchor, operation);
    operation
}

fn set_property(
    cx: &mut Context,
    operation: OperationId,
    opcode: Opcode,
    field: &str,
    value: PropValue,
) {
    let position = opcode
        .info()
        .properties()
        .iter()
        .position(|f| f.name == field)
        .expect("a property");
    cx.properties_mut::<OperationProperties>(operation)
        .expect("MIR properties")
        .fields_mut()[position] = value;
}

/// The constraint of operand `index` of `operation`.
fn operand_constraint_of(cx: &Context, operation: OperationId, index: usize) -> Option<Type> {
    cx.properties::<OperationProperties>(operation)?
        .operand_constraints
        .get(index)
        .cloned()
        .flatten()
}

/// The subregister of a register operand or result type.
fn subregister_of(ty: &Type) -> Option<SubRegIndex> {
    match ty {
        Type::Class(constraint) => constraint.subregister,
        Type::Register(fixed) => fixed.subregister,
        _ => None,
    }
}

fn is_register_type(ty: &Type) -> bool {
    matches!(ty, Type::Class(_) | Type::Register(_))
}

/// The size in bytes of `slot`.
pub fn slot_size(function: &MIFunction, slot: SlotId) -> u64 {
    function.stack_objects[slot.0].size_bytes
}

/// The size of the frame slot the constant `address` names, if it names one.
fn address_slot_size(function: &MIFunction, address: &ConstantAddress) -> Option<u64> {
    let AddressTarget::FrameSlot(name) = &address.target else {
        return None;
    };
    function
        .stack_objects
        .iter()
        .find(|slot| &slot.name == name)
        .map(|slot| slot.size_bytes)
}

// ---------------------------------------------------------------------------------------------
// Commutation.

/// How the operation changes besides its two operands swapping.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CommuteKind {
    /// Nothing else: the instruction computes the same.
    Natural,
    /// A conditional move: its condition is negated.
    CMov,
    /// A comparison: the conditions of the users of its flags are mirrored.
    Cmp,
    /// A compare into a mask register: its predicate is swapped.
    MaskCompare,
    /// Retie a register 213/231 or memory 132/231 form, preserving the product, addend, state
    /// chain and memory operand.
    Fma,
}

/// Two operands of an instruction that allocation may swap (Python's `CommutationInfo`, and its
/// subclasses as `kind`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CommutationInfo {
    pub index0: usize,
    pub index1: usize,
    pub kind: CommuteKind,
}

/// The parts of their values two swapped operands read go with the values: an operand reading
/// the XMM register inside a YMM value (`x.vr256<sub_xmm>`) passes that view on to the position
/// the value moves to, which would otherwise read an XMM value as a YMM one. A tie stays with
/// its position.
fn swap_views(cx: &mut Context, operation: OperationId, index0: usize, index1: usize) {
    let constraints = operand_constraints(cx, operation);
    let (Some(Type::Class(first)), Some(Type::Class(second))) =
        (&constraints[index0], &constraints[index1])
    else {
        return;
    };
    if (first.subregister, first.outer) == (second.subregister, second.outer) {
        return;
    }
    let (mut first, mut second) = (*first, *second);
    std::mem::swap(&mut first.class, &mut second.class);
    std::mem::swap(&mut first.subregister, &mut second.subregister);
    std::mem::swap(&mut first.outer, &mut second.outer);
    set_operand_constraint(cx, operation, index0, Type::Class(first));
    set_operand_constraint(cx, operation, index1, Type::Class(second));
}

impl CommutationInfo {
    /// Swap the two operands of `operation`, and do what `kind` asks besides.
    pub fn commute(&self, cx: &mut Context, operation: OperationId) {
        let operands = cx.operation(operation).operands();
        let (operand0, operand1) = (operands[self.index0], operands[self.index1]);
        let value0 = cx.operand(operand0).value;
        let value1 = cx.operand(operand1).value;
        cx.set_operand(operand0, value1);
        cx.set_operand(operand1, value0);
        swap_views(cx, operation, self.index0, self.index1);
        let opcode = opcode_of(cx, operation).expect("an x86 instruction");
        match self.kind {
            CommuteKind::Natural => {}
            CommuteKind::CMov => {
                let Some(PropValue::Cond(cond)) = property(cx, operation, "cond") else {
                    panic!("a conditional move has a condition")
                };
                let negated = CondCode(cond.0 ^ CondCode::NEGATED);
                set_property(cx, operation, opcode, "cond", PropValue::Cond(negated));
                // The probabilities follow the sources.
                if let Some((Some(probabilities), _)) = cx
                    .properties_mut::<crate::mir::OperationProperties>(operation)
                    .and_then(|p| crate::x86::operands::select_hints_mut(p.fields_mut()))
                {
                    probabilities.reverse();
                }
            }
            CommuteKind::MaskCompare => {
                let predicate = property(cx, operation, "cc").expect("a predicate");
                let swapped = crate::x86::embedded_broadcasts::swapped_predicate(predicate);
                set_property(cx, operation, opcode, "cc", swapped);
            }
            CommuteKind::Cmp => {
                let flags = eflags_result(cx, operation);
                invert_ccode_uses(cx, flags);
            }
            CommuteKind::Fma => {
                let target = FMA_COMMUTED
                    .iter()
                    .find(|(from, _)| *from == opcode)
                    .map(|&(_, to)| to)
                    .expect("a commuted FMA form");
                assert_eq!(
                    opcode.info().properties(),
                    target.info().properties(),
                    "the forms have the same properties"
                );
                let name = instruction_op(cx, target);
                cx.set_operation_name(operation, name);
            }
        }
    }
}

/// The flags result of a comparison.
fn eflags_result(cx: &Context, operation: OperationId) -> ValueId {
    let opcode = opcode_of(cx, operation).expect("an x86 instruction");
    let result = opcode
        .info()
        .operands()
        .iter()
        .find_map(|spec| match *spec {
            OperandSpec::WriteRegister {
                result,
                constraint: Constraint::Register(R_EFLAGS),
                ..
            } => Some(usize::from(result)),
            _ => None,
        })
        .expect("a flags result");
    cx.operation(operation).results()[result]
}

/// Make it so that inverting the conditions of the users of the flags `value` and swapping the
/// operands of the comparison that sets them gives the same result (Python's `invert_ccode_uses`;
/// `can_invert_ccode_uses` says whether every user can).
fn invert_ccode_uses(cx: &mut Context, value: ValueId) {
    let mut users = Vec::new();
    for &use_ in cx.value(value).uses() {
        let OperandOwner::Operation(owner) = cx.operand(use_).owner else {
            panic!("invert_ccode_uses failed: unsupported uses")
        };
        assert!(
            matches!(property(cx, owner, "cond"), Some(PropValue::Cond(_))),
            "invert_ccode_uses failed: unsupported uses"
        );
        users.push(owner);
    }
    for user in users {
        let Some(PropValue::Cond(cond)) = property(cx, user, "cond") else {
            unreachable!()
        };
        let inverted = cond.swapped().expect("a counterpart");
        let opcode = opcode_of(cx, user).expect("an x86 instruction");
        set_property(cx, user, opcode, "cond", PropValue::Cond(inverted));
    }
}

struct Commutations {
    /// Whether the swap needs flags users that can mirror their conditions.
    mirrored: bool,
    swaps: Vec<CommutationInfo>,
}

/// The swaps of each instruction that has any (Python's `NATURALLY_COMMUTATIVE`,
/// `CONDITIONAL_MOVES`, `COMPARISONS` and `_FMA_COMMUTATIONS`), from the generated table.
fn commutations() -> &'static HashMap<Opcode, Commutations> {
    static TABLE: OnceLock<HashMap<Opcode, Commutations>> = OnceLock::new();
    TABLE.get_or_init(|| {
        COMMUTATIONS
            .iter()
            .map(|&(opcode, mirrored, pairs)| {
                let commuted_fma = FMA_COMMUTED.iter().any(|(from, _)| *from == opcode);
                let moves = CONDITIONAL_MOVES.contains(&opcode);
                let swaps = pairs
                    .iter()
                    .enumerate()
                    .map(|(position, &(a, b))| {
                        // The swap of an FMA form that retie it is its last one.
                        let kind = if mirrored {
                            CommuteKind::Cmp
                        } else if moves {
                            CommuteKind::CMov
                        } else if commuted_fma && position + 1 == pairs.len() {
                            CommuteKind::Fma
                        } else {
                            CommuteKind::Natural
                        };
                        CommutationInfo {
                            index0: usize::from(a),
                            index1: usize::from(b),
                            kind,
                        }
                    })
                    .collect();
                (opcode, Commutations { mirrored, swaps })
            })
            .collect()
    })
}

/// The operand swaps `operation` allows, the most natural first.
pub fn can_commute(cx: &Context, operation: OperationId) -> Vec<CommutationInfo> {
    let Some(opcode) = opcode_of(cx, operation) else {
        return Vec::new();
    };
    let Some(row) = commutations().get(&opcode) else {
        return Vec::new();
    };
    // A comparison only where every flags user has a condition for swapped operands.
    if row.mirrored && !can_invert_ccode_uses(cx, eflags_result(cx, operation)) {
        return Vec::new();
    }
    row.swaps.clone()
}

// ---------------------------------------------------------------------------------------------
// Register classes of values.

/// The classes of AVX-512's mask registers k0 to k7, by the lanes they hold, and those of k1 to
/// k7, which can be write masks.
const MASK_CLASSES: [RegisterClass; 14] = [
    CLS_VK1, CLS_VK2, CLS_VK4, CLS_VK8, CLS_VK16, CLS_VK32, CLS_VK64, CLS_VK1WM, CLS_VK2WM,
    CLS_VK4WM, CLS_VK8WM, CLS_VK16WM, CLS_VK32WM, CLS_VK64WM,
];

/// Whether `value` is in an AVX-512 mask register.
pub fn is_mask(cx: &Context, value: ValueId) -> bool {
    match &cx.value(value).ty {
        Type::Register(fixed) => CLS_VK64.contains(fixed.register),
        Type::Class(constraint) => MASK_CLASSES.contains(&constraint.class),
        _ => false,
    }
}

/// The bytes of the vector register holding `value`: 16 for an XMM, 32 for a YMM, 64 for a ZMM,
/// 0 for a general purpose register.
pub fn vector_bytes(cx: &Context, value: ValueId) -> u32 {
    match &cx.value(value).ty {
        Type::Register(fixed) => {
            if CLS_VR512.contains(fixed.register) {
                64
            } else if CLS_VR256X.contains(fixed.register) {
                32
            } else if CLS_VR128X.contains(fixed.register) {
                16
            } else {
                0
            }
        }
        Type::Class(constraint) => {
            let class = constraint.class;
            if MASK_CLASSES.contains(&class) {
                return 0;
            }
            assert!(
                MOVED_CLASSES.contains(&class) || class.members().all(|r| CLS_GR64.contains(r)),
                "a register class a move supports: {}",
                class.name()
            );
            if class == CLS_VR512 || class == CLS_VR512_0_15 {
                64
            } else if class == CLS_VR256 || class == CLS_VR256X {
                32
            } else if class == CLS_VR128 || class == CLS_VR128X {
                16
            } else {
                0
            }
        }
        other => panic!("a register value, not {other}"),
    }
}

/// The classes of the values `make_copy()`, `spill()` and `reload()` move; those of xmm16 to
/// xmm31 under AVX-512 (`evex.rs`) move with VEX opcodes in those classes, which take their EVEX
/// forms where a register needs it. ZMM values move with the EVEX opcodes of all 32.
const MOVED_CLASSES: [RegisterClass; 7] = [
    CLS_GR64,
    CLS_VR128,
    CLS_VR256,
    CLS_VR128X,
    CLS_VR256X,
    CLS_VR512,
    CLS_VR512_0_15,
];

/// The class of `value` if it reaches xmm16 to xmm31.
fn extended_class(cx: &Context, value: ValueId) -> Option<RegisterClass> {
    match &cx.value(value).ty {
        Type::Class(constraint)
            if constraint.class == CLS_VR128X || constraint.class == CLS_VR256X =>
        {
            Some(constraint.class)
        }
        _ => None,
    }
}

/// Let a move's register operands and results take `register_class`.
fn widen_moved(cx: &mut Context, operation: OperationId, register_class: Option<RegisterClass>) {
    let Some(register_class) = register_class else {
        return;
    };
    for constraint in cx
        .properties_mut::<OperationProperties>(operation)
        .expect("MIR properties")
        .operand_constraints
        .stored_mut()
    {
        if let Some(Type::Class(class)) = constraint {
            class.class = register_class;
        }
    }
    for result in cx.operation(operation).results().to_vec() {
        if let Type::Class(mut class) = cx.value(result).ty.clone() {
            class.class = register_class;
            cx.set_value_type(result, Type::Class(class));
        }
    }
}

/// Whether `value` is a general purpose value of at most 32 bits, by its own type: a 32-bit
/// copy, spill or reload moves all of it. The upper half of the register is not, which is
/// cleared instead; nothing may rely on it other than to be zero (`x86_allocate_registers()`
/// widens the arguments that something reads as sign-extended).
pub fn is_narrow(cx: &Context, value: ValueId) -> bool {
    let ty = &cx.value(value).ty;
    // The subregisters of a general purpose value within its low 32 bits.
    is_register_type(ty)
        && subregister_of(ty)
            .is_some_and(|sub| [sub_8bit, sub_8bit_hi, sub_16bit, sub_32bit].contains(&sub))
}

/// GPR/XMM/YMM/ZMM locations supported by `make_copy`; flags cannot be preserved. A value narrowed
/// to a smaller GPR class, such as one read as a high byte (`x.gr64_abcd`), stays in it.
pub fn copy_register_class(cx: &Context, value: ValueId) -> Option<RegisterClass> {
    match &cx.value(value).ty {
        Type::Class(constraint) => {
            let class = constraint.class;
            if MOVED_CLASSES.contains(&class)
                || MASK_CLASSES.contains(&class)
                || class.members().all(|r| CLS_GR64.contains(r))
            {
                Some(class)
            } else {
                None
            }
        }
        Type::Register(fixed) => [CLS_GR64, CLS_VR128, CLS_VR256, CLS_VR512, CLS_VK64]
            .into_iter()
            .find(|class| class.contains(fixed.register)),
        _ => None,
    }
}

/// A 64-bit immediate: `movabs` takes ten bytes, a copy three (Python `x86/regalloc.py`
/// `_copy_cheaper`).
pub fn copy_cheaper(cx: &Context, value: ValueId) -> bool {
    owner_of(cx, value).is_some_and(|owner| opcode_of(cx, owner) == Some(MOV64ri))
}

/// The address of a symbol: seven bytes RIP-relative, or a load from the GOT (Python
/// `x86/regalloc.py` `_long_recreation`): one read several times is better kept in a register
/// that the calls between its reads leave.
pub fn long_recreation(cx: &Context, value: ValueId) -> bool {
    let Some(owner) = owner_of(cx, value) else {
        return false;
    };
    let opcode = opcode_of(cx, owner);
    if opcode != Some(LEA64r) && opcode != Some(MOV64rm) {
        return false;
    }
    let Some(address) = memory_property(cx, owner, "src").and_then(|m| m.address.as_ref()) else {
        return false;
    };
    if !matches!(
        address.target,
        crate::x86::operands::AddressTarget::Symbol(_)
    ) {
        return false;
    }
    if opcode == Some(LEA64r) {
        address.relocation == crate::x86::operands::Relocation::RipRel
    } else {
        address.relocation == crate::x86::operands::Relocation::GotPcRel
    }
}

// ---------------------------------------------------------------------------------------------
// Copies, swaps, rematerialization.

/// A copy of `value` in front of `before`; a narrow value is copied with `movl`, which leaves
/// the copy a narrow value too, and so is one with `narrow`, which is read as one
/// (`narrow_reads()`).
///
/// `register_class` is the class the copy is for, None for the value's own. A smaller class of
/// the same registers becomes the copy's. One of XMM registers takes a YMM value's low half
/// (`copy_low_half()`): the move by the value's width would write a YMM register. Without
/// `wide_masks` (AVX-512BW), `kmovw` copies masks.
pub fn make_copy(
    cx: &mut Context,
    before: OperationId,
    value: ValueId,
    narrow: bool,
    register_class: Option<RegisterClass>,
    wide_masks: bool,
) -> ValueId {
    if is_mask(cx, value) {
        return copy_mask(cx, before, value, register_class, wide_masks);
    }
    if let Some(class) = register_class
        && vector_bytes(cx, value) == 32
        && class
            .members()
            .all(|register| CLS_VR128X.contains(register))
    {
        return copy_low_half(cx, before, value, class);
    }
    let extended = extended_class(cx, value);
    let opcode = if narrow || is_narrow(cx, value) {
        MOV32rr
    } else if let Some(class) = extended {
        if class == CLS_VR256X {
            VMOVAPSYrr
        } else {
            VMOVAPSrr
        }
    } else {
        match vector_bytes(cx, value) {
            0 => MOV64rr,
            16 => MOVAPSrr,
            32 => VMOVAPSYrr,
            64 => VMOVAPSZrr,
            bytes => unreachable!("{bytes} vector bytes"),
        }
    };
    let block = block_of(cx, before);
    let built = MachineBuilder::new(opcode, block)
        .before(before)
        .reg("src", Input::Now(value))
        .build(cx)
        .expect("a register copy");
    widen_moved(cx, built.op, extended);
    let result = built.result("dst");
    if let Some(class) = register_class
        && let Type::Class(mut constraint) = cx.value(result).ty.clone()
        && class != constraint.class
        && subclass_of(class, constraint.class)
    {
        constraint.class = class;
        cx.set_value_type(result, Type::Class(constraint));
    }
    result
}

/// A copy of the mask register of `value`, in front of `before`, into one of its class or of
/// `register_class`. AVX-512F alone has KMOVW.
fn copy_mask(
    cx: &mut Context,
    before: OperationId,
    value: ValueId,
    register_class: Option<RegisterClass>,
    wide_masks: bool,
) -> ValueId {
    let class = register_class.unwrap_or(match &cx.value(value).ty {
        Type::Class(constraint) => constraint.class,
        _ => CLS_VK64,
    });
    let block = block_of(cx, before);
    let opcode = if wide_masks { KMOVQkk } else { KMOVWkk };
    let built = MachineBuilder::new(opcode, block)
        .before(before)
        .reg("src", Input::Now(value))
        .build(cx)
        .expect("a mask copy");
    let result = built.result("dst");
    if let Type::Class(mut constraint) = cx.value(result).ty.clone() {
        constraint.class = class;
        cx.set_value_type(result, Type::Class(constraint));
    }
    result
}

/// `vmovaps` of the XMM register inside the YMM register of `value` (`x.vr256<sub_xmm>`) into
/// one of `register_class`, in front of `before`: the copy an operand of XMM registers reading a
/// YMM value needs, which the scalar instructions reading a broadcast's low element tie or
/// commute to.
fn copy_low_half(
    cx: &mut Context,
    before: OperationId,
    value: ValueId,
    register_class: RegisterClass,
) -> ValueId {
    let source_class = match cx.value(value).ty.clone() {
        Type::Class(constraint) => constraint.class,
        Type::Register(fixed) => {
            if CLS_VR256.contains(fixed.register) {
                CLS_VR256
            } else {
                CLS_VR256X
            }
        }
        other => panic!("a vector copy of {other:?}"),
    };
    let block = block_of(cx, before);
    let built = MachineBuilder::new(VMOVAPSrr, block)
        .before(before)
        .reg("src", Input::Now(value))
        .build(cx)
        .expect("a register copy");
    let mut source = ClassConstraint::new(source_class);
    source.subregister = Some(sub_xmm);
    set_operand_constraint(cx, built.op, 0, Type::Class(source));
    let result = built.result("dst");
    let Type::Class(mut constraint) = cx.value(result).ty.clone() else {
        panic!("a class result")
    };
    constraint.class = register_class;
    cx.set_value_type(result, Type::Class(constraint));
    result
}

/// `xchg` of two general purpose registers in front of `before`: `first` comes out in the
/// register of `second` and the other way round, as `(first, second)` after the swap. None for
/// vector registers, which have no swap. Two narrow values, or `narrow` ones, are swapped with
/// `xchgl`.
pub fn swap(
    cx: &mut Context,
    before: OperationId,
    first: ValueId,
    second: ValueId,
    narrow: bool,
) -> Option<(ValueId, ValueId)> {
    if is_mask(cx, first)
        || is_mask(cx, second)
        || vector_bytes(cx, first) != 0
        || vector_bytes(cx, second) != 0
    {
        return None;
    }
    let opcode = if narrow || (is_narrow(cx, first) && is_narrow(cx, second)) {
        XCHG32rr
    } else {
        XCHG64rr
    };
    let block = block_of(cx, before);
    let built = MachineBuilder::new(opcode, block)
        .before(before)
        .reg("src1", Input::Now(first))
        .reg("src2", Input::Now(second))
        .build(cx)
        .expect("an exchange");
    // Each result is tied to its operand's register: dst1 holds what was in src2, dst2 what was
    // in src1.
    Some((built.result("dst2"), built.result("dst1")))
}

/// Constants materialized by instructions that clobber the flags, and their values: a
/// rematerialization uses `mov $imm` instead, as LLVM's `X86InstrInfo::reMaterialize()` does,
/// because the flags may be live where it goes. Late combine turns `mov $0` back into `xor`
/// where they are not.
fn flag_clobbering_constant(opcode: Opcode) -> Option<i128> {
    match opcode {
        MOV32r0 => Some(0),
        MOV32r1 => Some(1),
        MOV32r_1 => Some(-1),
        _ => None,
    }
}

/// Clone the definition of `value` immediately before `before`: a pure instruction without
/// operands, or a load from the constant pool, whose only operand is the ARBITRARY state and
/// whose state result nobody reads. The clone gets its own copy of any address. A constant whose
/// instruction clobbers the flags comes back as `mov $imm`, without the clobber.
pub fn rematerialize(cx: &mut Context, before: OperationId, value: ValueId) -> ValueId {
    let defining = owner_of(cx, value).expect("a value an operation defines");
    let opcode = opcode_of(cx, defining).expect("an x86 instruction");
    let block = block_of(cx, before);

    if let Some(constant) = flag_clobbering_constant(opcode) {
        let built = MachineBuilder::new(MOV32ri, block)
            .before(before)
            .imm("src", constant)
            .build(cx)
            .expect("a move of an immediate");
        return built.result("dst");
    }

    let mut properties = cx
        .properties::<OperationProperties>(defining)
        .expect("MIR properties")
        .clone();
    properties.operand_constraints = Default::default();
    let name = cx.operation(defining).name;
    let operation = cx.add_operation(block, name, properties);
    for operand in cx.operation(defining).operands().to_vec() {
        let state = cx.operand(operand).value.expect("an operand value");
        assert_eq!(cx.value(state).ty, Type::State);
        add_mi_operand(cx, operation, Some(state), Some(Type::State));
    }
    let mut result = None;
    for original in cx.operation(defining).results().to_vec() {
        if original != value {
            assert!(cx.value(original).uses().is_empty());
            let ty = cx.value(original).ty.clone();
            cx.add_result(operation, ty);
            continue;
        }
        let Type::Class(old) = cx.value(value).ty.clone() else {
            panic!("a register class result")
        };
        result = Some(cx.add_result(
            operation,
            Type::Class(ClassConstraint {
                class: old.class,
                subregister: old.subregister,
                outer: None,
                early_clobber: old.early_clobber,
                assigned: None,
            }),
        ));
    }
    insert_before(cx, before, operation);
    result.expect("the rematerialized value is a result")
}

// ---------------------------------------------------------------------------------------------
// Spill slots.

/// A frame slot able to hold `value`'s register.
///
/// Deciding a value needs a slot and filling it are separate steps: the allocator hands out the
/// address as soon as something reloads from it, and places the store that fills it once it
/// knows every point that needs it. A narrow value takes 4 bytes, and so does one with
/// `narrow`, which is read as one (`narrow_reads()`); other general purpose values take 8, as
/// does a narrow value with `whole`, which an instruction reads as a whole register and could
/// read from the slot instead (`folded_whole_reads()`).
pub fn make_spill_slot(
    cx: &Context,
    function: &mut MIFunction,
    value: ValueId,
    whole: bool,
    narrow: bool,
    wide_masks: bool,
) -> SlotId {
    let size = spill_slot_bytes(cx, value, whole, narrow, wide_masks);
    let mut number = function.stack_objects.len();
    let name = loop {
        let name = crate::bytes::ByteString::from(format!("\u{1}{number}"));
        if !function.stack_objects.iter().any(|slot| slot.name == name) {
            break name;
        }
        number += 1;
    };
    let mut object = StackObject::new(name, size, size.min(16));
    object.does_not_escape = true;
    object.model = StackModel::DirectAccesses;
    function.stack_objects.push(object);
    function.slots_named = false;
    SlotId(function.stack_objects.len() - 1)
}

/// The size of the slot [`make_spill_slot`] makes. Without `wide_masks` a mask takes 2 bytes, the
/// full width that KMOVW can preserve.
pub fn spill_slot_bytes(
    cx: &Context,
    value: ValueId,
    whole: bool,
    narrow: bool,
    wide_masks: bool,
) -> u64 {
    if !wide_masks && is_mask(cx, value) {
        return 2;
    }
    // Preserve the complete modeled register, including XMM upper lanes. A YMM or ZMM slot keeps
    // the frame's 16-byte alignment: vmovups needs no more.
    match vector_bytes(cx, value) {
        0 if (narrow || is_narrow(cx, value)) && !whole => 4,
        0 => 8,
        bytes => bytes.into(),
    }
}

/// The instructions whose reload folds read 64 bits of a slot.
fn whole_register_folds() -> &'static HashSet<Opcode> {
    static FOLDS: OnceLock<HashSet<Opcode>> = OnceLock::new();
    FOLDS.get_or_init(|| {
        let mut names = HashSet::from_iter([TEST64rr]);
        for &(register, _, memory, _) in RELOAD_FOLDS {
            if memory
                .info()
                .operands()
                .iter()
                .any(|s| matches!(s, OperandSpec::Address { bits: 64, .. }))
            {
                names.insert(register);
            }
        }
        names
    })
}

/// The narrow values that an instruction reads as a whole register, such as a zero-extended
/// `i32` added to an `i64`, where `fold_reload()` could read them from a spill slot: their slot
/// keeps 8 bytes, so that it still can.
pub fn folded_whole_reads(cx: &Context, function: &MIFunction) -> HashSet<ValueId> {
    let mut values = HashSet::default();
    let folds = whole_register_folds();
    for &block in function.blocks(cx) {
        for &operation in cx.block(block).operations() {
            if !opcode_of(cx, operation).is_some_and(|opcode| folds.contains(&opcode)) {
                continue;
            }
            for (number, &operand) in cx.operation(operation).operands().iter().enumerate() {
                if let Some(Type::Class(constraint)) = operand_constraint_of(cx, operation, number)
                    && constraint.subregister.is_none()
                {
                    let value = cx.operand(operand).value.expect("an operand value");
                    if is_narrow(cx, value) {
                        values.insert(value);
                    }
                }
            }
        }
    }
    values
}

/// The bits of a general purpose register that a subregister reaches up to.
fn subregister_bits(index: SubRegIndex) -> Option<u32> {
    if index == sub_8bit {
        Some(8)
    } else if index == sub_8bit_hi || index == sub_16bit {
        Some(16)
    } else if index == sub_32bit {
        Some(32)
    } else {
        None
    }
}

/// The 64-bit CRC32 forms.
const CRC32_64: [Opcode; 4] = [CRC32r64r8, CRC32r64m8, CRC32r64r64, CRC32r64m64];

/// How many low bits of its register operand `index` of `operation` reads; None for all of
/// them. The base and index of a 32-bit `lea` are whole registers, but the low 32 bits of the
/// sum are all it keeps, and they depend on the low 32 bits of each alone. The 64-bit `crc32`
/// reads only the low 32 bits of the CRC it continues.
pub fn operand_bits(cx: &Context, operation: OperationId, index: usize) -> Option<u32> {
    let opcode = opcode_of(cx, operation);
    if opcode == Some(LEA64_32r) {
        return Some(32);
    }
    if let Some(opcode) = opcode.filter(|o| CRC32_64.contains(o)) {
        let crc = crate::x86::callee_saves::register_operand(opcode, "src1");
        return (index == crc).then_some(32);
    }
    match operand_constraint_of(cx, operation, index)? {
        Type::Class(constraint) if constraint.outer.is_none() => {
            subregister_bits(constraint.subregister?)
        }
        Type::Register(fixed) => subregister_bits(fixed.subregister?),
        _ => None,
    }
}

/// The general purpose values that are whole registers by their own type and whose readers all
/// read 32 bits or fewer: operands of a subregister (`operand_bits()`), and edges into block
/// arguments that are narrow (`is_narrow()`) or such values themselves. The arguments of the
/// exit block, which the caller receives, are read whole.
///
/// A 32-bit copy, spill or reload of such a value moves all that is read of it, as of a narrow
/// value. The analysis starts from every candidate and removes the values read whole, then the
/// values reaching a removed argument, so a loop's arguments that read only each other stay
/// narrow.
pub fn narrow_reads(cx: &Context, function: &MIFunction) -> HashSet<ValueId> {
    let mut candidates: HashSet<ValueId> = HashSet::default();
    let exit = function.exit(cx);
    for &block in function.blocks(cx) {
        // The exit's arguments are what the function returns and keeps.
        if Some(block) != exit {
            for &value in cx.block(block).arguments() {
                if whole_register(cx, value) {
                    candidates.insert(value);
                }
            }
        }
        for &operation in cx.block(block).operations() {
            for &value in cx.operation(operation).results() {
                if whole_register(cx, value) {
                    candidates.insert(value);
                }
            }
        }
    }
    let mut wide: Vec<ValueId> = candidates
        .iter()
        .copied()
        .filter(|&v| !read_narrow(cx, v, &candidates))
        .collect();
    while let Some(value) = wide.pop() {
        if !candidates.remove(&value) {
            continue;
        }
        if let ValueProducer::Block(block) = cx.value(value).owner {
            let number = cx.value(value).number();
            for &edge in cx.block(block).incoming() {
                let incoming = cx
                    .operand(cx.edge(edge).operands()[number])
                    .value
                    .expect("an edge value");
                if candidates.contains(&incoming) {
                    wide.push(incoming);
                }
            }
        }
    }
    candidates
}

/// Whether `value` is a general purpose value of a whole register.
fn whole_register(cx: &Context, value: ValueId) -> bool {
    let ty = &cx.value(value).ty;
    if !is_register_type(ty) || subregister_of(ty).is_some() || is_arbitrary(cx, value) {
        return false;
    }
    copy_register_class(cx, value).is_some() && vector_bytes(cx, value) == 0
}

/// Whether every reader of `value` reads 32 bits or fewer of it, taking the arguments among
/// `candidates` to.
fn read_narrow(cx: &Context, value: ValueId, candidates: &HashSet<ValueId>) -> bool {
    for &use_ in cx.value(value).uses() {
        let operand = cx.operand(use_);
        match operand.owner {
            OperandOwner::Operation(owner) => {
                if operand_bits(cx, owner, operand.number()).is_none() {
                    return false;
                }
            }
            OperandOwner::Edge(edge) => {
                let argument = cx.block(cx.edge(edge).dest).arguments()[operand.number()];
                if !is_narrow(cx, argument) && !candidates.contains(&argument) {
                    return false;
                }
            }
        }
    }
    true
}

// ---------------------------------------------------------------------------------------------
// Spills and reloads.

/// Store `value` to the frame, into `slot`. Returns the state the store makes.
///
/// The slot's size decides how much: a 4-byte slot belongs to a narrow value, and whatever else
/// is stored there carries its bits, such as a wider value an edge passes to a narrow block
/// argument.
pub fn spill(
    cx: &mut Context,
    function: &MIFunction,
    before: OperationId,
    value: ValueId,
    slot: SlotId,
) -> ValueId {
    let frame_state = frame_setup(cx, function);
    let extended = extended_class(cx, value);
    let mask = is_mask(cx, value);
    let opcode = match function.stack_objects[slot.0].size_bytes {
        2 if mask => KMOVWmk,
        _ if mask => KMOVQmk,
        _ if extended == Some(CLS_VR256X) => VMOVUPSYmr,
        _ if extended.is_some() => VMOVUPSmr,
        4 => MOV32mr,
        8 => MOV64mr,
        16 => MOVUPSmr,
        32 => VMOVUPSYmr,
        64 => VMOVUPSZmr,
        size => panic!("a spill slot of {size} bytes"),
    };
    assert_eq!(
        opcode == MOV32mr || opcode == MOV64mr,
        vector_bytes(cx, value) == 0 && !mask
    );
    let block = block_of(cx, before);
    let built = MachineBuilder::new(opcode, block)
        .before(before)
        .state(Input::Now(frame_state))
        .reg("src", Input::Now(value))
        .address(
            "dst",
            Address {
                constant: Some(slot_address(function, slot)),
                scale: 1,
                ..Address::default()
            },
        )
        // The main state operand already names the frame-ready state.
        .without_frame_state()
        .build(cx)
        .expect("a spill");
    widen_moved(cx, built.op, extended);
    built.state().expect("a state result")
}

/// Load a spilled value back out of `slot`, in a register of `register_class` where that is an
/// extended one (xmm16 to xmm31).
///
/// Instruction order is fixed by the time anything reloads -- scheduling has run, and nothing
/// after register allocation reorders -- so the load only depends on frame setup, not the state
/// of the store that filled the slot.
pub fn reload(
    cx: &mut Context,
    function: &MIFunction,
    before: OperationId,
    slot: SlotId,
    register_class: Option<RegisterClass>,
) -> ValueId {
    // A 4-byte GPR reload is narrow. On AVX-512F without BW the mask spill is two bytes, the full
    // width that KMOVW can preserve.
    let extended = register_class.filter(|&class| class == CLS_VR128X || class == CLS_VR256X);
    let mask = register_class.filter(|class| MASK_CLASSES.contains(class));
    let opcode = match function.stack_objects[slot.0].size_bytes {
        2 if mask.is_some() => KMOVWkm,
        _ if mask.is_some() => KMOVQkm,
        _ if extended == Some(CLS_VR256X) => VMOVUPSYrm,
        _ if extended.is_some() => VMOVUPSrm,
        4 => MOV32rm,
        8 => MOV64rm,
        16 => MOVUPSrm,
        32 => VMOVUPSYrm,
        64 => VMOVUPSZrm,
        size => panic!("a spill slot of {size} bytes"),
    };
    let frame_state = frame_setup(cx, function);
    let block = block_of(cx, before);
    let built = MachineBuilder::new(opcode, block)
        .before(before)
        .state(Input::Now(frame_state))
        .address(
            "src",
            Address {
                constant: Some(slot_address(function, slot)),
                scale: 1,
                ..Address::default()
            },
        )
        .without_frame_state()
        .build(cx)
        .expect("a reload");
    widen_moved(cx, built.op, extended.or(mask));
    built.result("dst")
}

// ---------------------------------------------------------------------------------------------
// Folding a reload.

/// A memory form reading operand `index` of `operation` from `slot`, the trap after a noreturn
/// call included (`trap.rs`) (Python `x86/regalloc.py` `_fold_reload`). See [`fold_reload`].
pub fn fold_reload_or_trap(
    cx: &mut Context,
    function: &MIFunction,
    operation: OperationId,
    index: usize,
    slot: SlotId,
    dying: &HashSet<usize>,
    living_on: &HashSet<Register>,
) -> Option<Folded> {
    if opcode_of(cx, operation).is_some_and(|opcode| KEEPING.contains(&opcode)) {
        return Some(fold_trap(cx, function, operation, index, slot));
    }
    fold_reload(cx, function, operation, index, slot, dying, living_on)
}

/// Whether a whole rematerializable load reads a constant pool entry.
pub fn is_constant_pool_load(cx: &Context, operation: OperationId) -> bool {
    pool_read(cx, operation).is_some()
}

/// The address, access size in bits and ARBITRARY state of a whole load from the constant pool,
/// scalar or vector; none for any other operation (Python `_pool_read`).
fn pool_read(cx: &Context, load: OperationId) -> Option<(ConstantAddress, i16, ValueId)> {
    let opcode = opcode_of(cx, load)?;
    if !matches!(
        opcode,
        MOVUPSrm | VMOVUPSrm | VMOVUPSYrm | VMOVUPSZrm | MOVSSrm | MOVSDrm | VMOVSSrm | VMOVSDrm
    ) || cx.operation(load).operands().len() != 1
    {
        return None;
    }
    let state = operand_value(cx, load, 0);
    if !is_arbitrary(cx, state) {
        return None;
    }
    let size = opcode.info().operands().iter().find_map(|s| match *s {
        OperandSpec::Address {
            name: "src", bits, ..
        } => Some(bits),
        _ => None,
    })?;
    let memory = memory_property(cx, load, "src")?;
    let address = memory.address.clone()?;
    if address.relocation != Relocation::RipRel || memory.base != -1 || memory.index != -1 {
        return None;
    }
    Some((address, size, state))
}

/// The address, access size and frame-ready state of a load of an argument from its incoming
/// stack slot that depends on the frame alone (`X86Policy::stack_argument_homes`); none for any
/// other operation (Python `_argument_read`).
/// Selection makes these loads only if the function forwards no stack arguments
/// to a tail call, so no tail-call store can overwrite an incoming slot.
fn argument_read(
    cx: &Context,
    function: &MIFunction,
    load: OperationId,
) -> Option<(ConstantAddress, i16, ValueId)> {
    let opcode = opcode_of(cx, load)?;
    // The loads of an argument from its incoming stack slot, VEX forms included.
    if !matches!(
        opcode,
        MOV64rm | MOVSSrm | MOVSDrm | VMOVSSrm | VMOVSDrm | MOVUPSrm | VMOVUPSrm
    ) || cx.operation(load).operands().is_empty()
    {
        return None;
    }
    // The frame-ready state, also as the state of the address.
    if !operand_values(cx, load)
        .into_iter()
        .all(|value| is_frame_ready(cx, value))
    {
        return None;
    }
    let state = operand_value(cx, load, 0);
    let size = opcode.info().operands().iter().find_map(|s| match *s {
        OperandSpec::Address {
            name: "src", bits, ..
        } => Some(bits),
        _ => None,
    })?;
    let memory = memory_property(cx, load, "src")?;
    let address = memory.address.clone()?;
    if address.relocation != Relocation::StackAddress
        || address.offset != 0
        || memory.base != -1
        || memory.index != -1
    {
        return None;
    }
    let AddressTarget::FrameSlot(name) = &address.target else {
        return None;
    };
    function
        .stack_objects
        .iter()
        .find(|slot| slot.name == *name)?
        .incoming_offset?;
    Some((address, size, state))
}

/// Use the same decision as a call target load folded during selection.
/// A standalone MIR function can reach the allocator without a stored policy.
fn call_target_folds(function: &MIFunction) -> bool {
    if let Some(policy) = &function.policy {
        return policy.fold_call_target_loads;
    }
    crate::x86::policy::X86Policy::of_function(function)
        .expect("a valid x86 allocation policy")
        .fold_call_target_loads
}

/// Whether `fold_reload` has a memory form reading operand `index` of `operation` from a stack
/// slot, without building it: `RELOAD_FOLDS`'s form, a self-test's comparison with zero, or an
/// integer comparison's with its operands swapped. A LEA, whose fold depends on what dies there,
/// does not count (Python `folds_reload`).
pub fn folds_reload(
    cx: &Context,
    function: &MIFunction,
    operation: OperationId,
    index: usize,
) -> bool {
    let Some(opcode) = opcode_of(cx, operation) else {
        return false;
    };
    let value = operand_value(cx, operation, index);
    if cx
        .operation(operation)
        .operands()
        .iter()
        .filter(|&&o| cx.operand(o).value == Some(value))
        .count()
        > 1
    {
        return self_test_fold(opcode).is_some();
    }
    if matches!(opcode, INLINEASM | INLINEASM_BR) {
        return asm_input(cx, function, operation, index).is_some();
    }
    let folded = named_registers(opcode)
        .into_iter()
        .find(|&(_, at)| at == index)
        .map(|(name, _)| name);
    if opcode == CALL64r && !call_target_folds(function) {
        return false;
    }
    if !folded.is_some_and(|name| reload_folds().contains_key(&(opcode, name))) {
        if !is_comparison(opcode) {
            return false;
        }
        return can_commute(cx, operation)
            .first()
            .is_some_and(|swap| index == swap.index0 || index == swap.index1);
    }
    match operand_constraint_of(cx, operation, index) {
        Some(Type::Class(constraint)) => {
            constraint.subregister != Some(sub_8bit_hi) && constraint.outer.is_none()
        }
        _ => true,
    }
}

/// The access size in bits of the memory form `RELOAD_FOLDS` has for operand `index` of
/// `operation`, read alone; none where there is none (Python `_memory_form_size`). With
/// `low_part`, also for an operand that reads the low part of its value, which is at the start
/// of the value's bytes.
fn memory_form_size(
    cx: &Context,
    operation: OperationId,
    index: usize,
    low_part: bool,
) -> Option<i16> {
    let opcode = opcode_of(cx, operation)?;
    let value = operand_value(cx, operation, index);
    if cx
        .operation(operation)
        .operands()
        .iter()
        .filter(|&&o| cx.operand(o).value == Some(value))
        .count()
        != 1
    {
        return None;
    }
    let register = named_registers(opcode)
        .into_iter()
        .find(|&(_, at)| at == index)?
        .0;
    let (memory, _) = reload_folds().get(&(opcode, register))?;
    let Some(Type::Class(constraint)) = operand_constraint_of(cx, operation, index) else {
        return None;
    };
    if constraint.outer.is_some()
        || constraint
            .subregister
            .is_some_and(|sub| !low_part || sub == sub_8bit_hi)
    {
        return None;
    }
    memory.info().operands().iter().find_map(|s| match *s {
        OperandSpec::Address { bits, .. } => Some(bits),
        _ => None,
    })
}

/// Read operand `index` of `operation` from the constant pool entry that `definition` loads, in
/// place of rematerializing the load: the memory form, as [`fold_reload`] gives it, where it reads
/// exactly the entry (Python `fold_constant`). The same for an argument that `definition` loads
/// from its incoming stack slot (`argument_read`), where the form reads no more than the load: a
/// read of fewer bits reads the low part, as it does of a spill slot.
pub fn fold_constant(
    cx: &mut Context,
    function: &MIFunction,
    operation: OperationId,
    index: usize,
    definition: ValueId,
) -> Option<Folded> {
    // A target in an incoming argument slot follows the same policy as a spill.
    if opcode_of(cx, operation) == Some(CALL64r) && !call_target_folds(function) {
        return None;
    }
    let ValueProducer::Operation(load) = cx.value(definition).owner else {
        return None;
    };
    if let Some((address, size, state)) = pool_read(cx, load) {
        if memory_form_size(cx, operation, index, false) != Some(size) {
            return None;
        }
        return fold_operand(cx, function, operation, index, &address, state, None);
    }
    let (address, size, state) = argument_read(cx, function, load)?;
    let form = memory_form_size(cx, operation, index, true)?;
    if form > size {
        return None;
    }
    fold_operand(cx, function, operation, index, &address, state, None)
}

/// `TEST x,x` and `CMP x,0` produce the same modeled flags. Unlike an ordinary register/memory
/// fold this consumes both occurrences of the spilled value.
fn self_test_fold(opcode: Opcode) -> Option<Opcode> {
    Some(match opcode {
        TEST8rr => CMP8mi,
        TEST16rr => CMP16mi,
        TEST32rr => CMP32mi,
        TEST64rr => CMP64mi32,
        _ => return None,
    })
}

type Renames = Vec<(&'static str, &'static str)>;
/// By register opcode and folded operand: the memory opcode and its operand renames.
type ReloadFolds = HashMap<(Opcode, &'static str), (Opcode, Renames)>;

fn reload_folds() -> &'static ReloadFolds {
    static FOLDS: OnceLock<ReloadFolds> = OnceLock::new();
    FOLDS.get_or_init(|| {
        RELOAD_FOLDS
            .iter()
            .map(|&(register, operand, memory, renames)| {
                ((register, operand), (memory, renames.to_vec()))
            })
            .collect()
    })
}

/// The named register operands of an instruction, with their operand indices.
fn named_registers(opcode: Opcode) -> Vec<(&'static str, usize)> {
    opcode
        .info()
        .operands()
        .iter()
        .filter_map(|spec| match *spec {
            OperandSpec::ReadRegister { name, operand, .. } if !name.is_empty() => {
                Some((name, usize::from(operand)))
            }
            _ => None,
        })
        .collect()
}

fn is_comparison(opcode: Opcode) -> bool {
    matches!(opcode, CMP8rr | CMP16rr | CMP32rr | CMP64rr)
}

/// Read operand `index` of `operation` from `slot` instead.
///
/// Where `RELOAD_FOLDS` has a memory form for that operand, build it in place of `operation` and
/// return it, with the new index of each of the other operands. A repeated input must be folded
/// in all positions: `TEST x,x` becomes a same-width `CMP` of the slot against zero. The
/// results keep their identity, as values the allocator already knows. The slot is read at the
/// operation, as a reload in front of it would have; the load depends on frame setup only, as
/// `reload()` explains. An integer comparison may swap operands to fold its left input when
/// every flags consumer has a corresponding condition. Returned operand indices still refer to
/// the original, unswapped operation.
///
/// `dying` holds the operands whose values `operation` reads last, and `living_on` the registers
/// holding values that live on past it. A LEA that adds two registers becomes an `add` from the
/// slot into the other register where that one dies here and no flags live on across it
/// (`fold_lea()`).
pub fn fold_reload(
    cx: &mut Context,
    function: &MIFunction,
    operation: OperationId,
    index: usize,
    slot: SlotId,
    dying: &HashSet<usize>,
    living_on: &HashSet<Register>,
) -> Option<Folded> {
    let opcode = opcode_of(cx, operation)?;
    if opcode == CALL64r && !call_target_folds(function) {
        return None;
    }
    if matches!(opcode, INLINEASM | INLINEASM_BR)
        && !dying.contains(&index)
        && cx.value(operand_value(cx, operation, index)).uses().len() > 1
    {
        // Another reader (possibly on an edge) would still need this reload.
        return None;
    }
    let address = slot_address(function, slot);
    let state = frame_setup(cx, function);
    let size = address_slot_size(function, &address);
    if let Some(folded) = fold_operand(cx, function, operation, index, &address, state, size) {
        return Some(folded);
    }
    if matches!(opcode, LEA64_32r | LEA64r) {
        return fold_lea(
            cx, operation, index, &address, state, size, dying, living_on,
        );
    }
    if !is_comparison(opcode) {
        return None;
    }
    let swap = *can_commute(cx, operation).first()?;
    if index != swap.index0 && index != swap.index1 {
        return None;
    }
    let other = if index == swap.index0 {
        swap.index1
    } else {
        swap.index0
    };
    swap.commute(cx, operation);
    let Some((replacement, moved)) =
        fold_operand(cx, function, operation, other, &address, state, size)
    else {
        swap.commute(cx, operation);
        return None;
    };
    let renamed = |old: usize| {
        if old == swap.index0 {
            swap.index1
        } else if old == swap.index1 {
            swap.index0
        } else {
            old
        }
    };
    Some((
        replacement,
        moved
            .into_iter()
            .map(|(old, new)| (renamed(old), new))
            .collect(),
    ))
}

/// The LEA of two registers, and the addition reading one of them from memory.
fn lea_addition(opcode: Opcode) -> Option<Opcode> {
    match opcode {
        LEA64_32r => Some(ADD32rm),
        LEA64r => Some(ADD64rm),
        _ => None,
    }
}

/// `lea (%a,%b), %r` with `%a` read from `address`: `add mem, %b` into the register of `%b`,
/// which must die here, as selection's LEA avoided a copy of a value that lives on. The addition
/// writes the flags the LEA left alone, so no flags may live on across it, `living_on` says: not
/// those defined earlier in the block, nor those a predecessor computed for a branch here or
/// further on. Late combining turns the LEAs that end up in their operand's register into
/// additions too.
#[allow(clippy::too_many_arguments)]
fn fold_lea(
    cx: &mut Context,
    operation: OperationId,
    index: usize,
    address: &ConstantAddress,
    state: ValueId,
    slot_size: Option<u64>,
    dying: &HashSet<usize>,
    living_on: &HashSet<Register>,
) -> Option<Folded> {
    let opcode = opcode_of(cx, operation)?;
    let memory = lea_addition(opcode)?;
    let lea = memory_property(cx, operation, "src")?;
    let constant = lea.address.as_ref();
    if cx.operation(operation).operands().len() != 2
        || cx.operation(operation).results().len() != 1
        || !matches!((lea.base, lea.index), (0, 1) | (1, 0))
        || lea.scale != 0
        || lea.segment.is_some()
        || constant.is_some_and(|c| {
            c.offset != 0 || c.relocation != Relocation::Absolute || c.target != AddressTarget::None
        })
    {
        return None;
    }
    let other = 1 - index;
    let kept = operand_value(cx, operation, other);
    if !dying.contains(&other) || kept == operand_value(cx, operation, index) {
        return None;
    }
    let width = if memory == ADD64rm { 8 } else { 4 };
    if slot_size.is_some_and(|size| width > size) {
        return None;
    }
    if living_on.contains(&R_EFLAGS) {
        return None;
    }
    let replacement = begin(cx, memory, operation);
    let mut moved = HashMap::default();
    for spec in memory.info().operands() {
        match *spec {
            OperandSpec::ReadState { .. } => {
                add_mi_operand(cx, replacement, Some(state), Some(Type::State));
            }
            OperandSpec::ReadRegister {
                operand,
                constraint,
                ..
            } => {
                add_mi_operand(
                    cx,
                    replacement,
                    Some(kept),
                    Some(operand_constraint(constraint)),
                );
                moved.insert(other, usize::from(operand));
            }
            OperandSpec::Address { name, kind, .. } => {
                set_address(cx, replacement, memory, name, kind, address);
            }
            OperandSpec::WriteState { .. } | OperandSpec::AntiDependencyState { .. } => {
                cx.add_result(replacement, Type::State);
            }
            OperandSpec::WriteRegister {
                tied_to: Some(_), ..
            } => {
                // The sum keeps its identity, a value the allocator knows.
                let result = cx.operation(operation).results()[0];
                assert!(matches!(cx.value(result).ty, Type::Class(_)));
                cx.transfer_result(result, replacement);
            }
            OperandSpec::WriteRegister { constraint, .. } => {
                cx.add_result(replacement, result_constraint(constraint));
            }
            _ => {}
        }
    }
    cx.invalidate_operation(operation);
    Some((replacement, moved))
}

/// Set the address operand `name` of `operation`, of `opcode`, to the constant `address`
/// without registers.
fn set_address(
    cx: &mut Context,
    operation: OperationId,
    opcode: Opcode,
    name: &str,
    kind: AddressKind,
    address: &ConstantAddress,
) {
    let mut props = AddressProps::new(kind);
    props.address = Some(address.clone());
    props.scale = 1;
    set_property(cx, operation, opcode, name, PropValue::Mem(props));
}

/// Let operand `number` of `operation` read the XMM or YMM register inside a wider value as the
/// operand of the register form did (`x.vr256<sub_xmm>`, `x86_combine`); `old` is that operand's
/// constraint there.
fn keep_low_half(cx: &mut Context, operation: OperationId, number: usize, old: Option<Type>) {
    let Some(Type::Class(old)) = old else { return };
    if old.subregister != Some(sub_xmm) && old.subregister != Some(sub_ymm) {
        return;
    }
    let properties = cx
        .properties_mut::<OperationProperties>(operation)
        .expect("MIR properties");
    let Some(Some(Type::Class(new))) = properties.operand_constraints.stored_mut().get_mut(number)
    else {
        panic!("a register class operand")
    };
    new.class = old.class;
    new.subregister = old.subregister;
}

/// Operands of the opcode itself. Calls can also carry arguments and frame readiness.
fn declared_operands(opcode: Opcode) -> usize {
    opcode
        .info()
        .operands()
        .iter()
        .filter(|spec| {
            matches!(
                spec,
                OperandSpec::ReadRegister { .. } | OperandSpec::ReadState { .. }
            )
        })
        .count()
}

/// Only fixed stack addresses survive an asm that leaves RSP alone.
fn asm_input<'a>(
    cx: &'a Context,
    function: &MIFunction,
    operation: OperationId,
    index: usize,
) -> Option<&'a AsmOperand> {
    if function
        .properties
        .contains(&crate::mir::FunctionProperty::DynamicStack)
        || matches!(property(cx,operation,"clobbers"),Some(PropValue::Clobbers(units)) if units.intersects(&crate::x86::registers::R_RSP.units()))
        || crate::x86::naked::is_naked(function)
    {
        return None;
    }
    let PropValue::Asm(asm) = property(cx, operation, "asm")? else {
        return None;
    };
    asm.entries
        .iter()
        .find(|entry| entry.memory_allowed && entry.index == index as i64)
}

/// `fold_reload()` for any constant address, read in `state`; `slot_size` is the size of the
/// frame slot the address names, if it names one.
fn fold_operand(
    cx: &mut Context,
    function: &MIFunction,
    operation: OperationId,
    index: usize,
    address: &ConstantAddress,
    state: ValueId,
    slot_size: Option<u64>,
) -> Option<Folded> {
    let opcode = opcode_of(cx, operation).expect("an x86 instruction");
    let registers = named_registers(opcode);
    let folded = registers
        .iter()
        .find(|&&(_, at)| at == index)
        .map(|&(name, _)| name);
    let value = operand_value(cx, operation, index);
    let repeated = cx
        .operation(operation)
        .operands()
        .iter()
        .filter(|&&o| cx.operand(o).value == Some(value))
        .count()
        > 1;
    let self_test = self_test_fold(opcode).filter(|_| repeated);
    let asm_input = if matches!(opcode, INLINEASM | INLINEASM_BR) {
        if repeated || !matches!(address.target, AddressTarget::FrameSlot(_)) {
            return None;
        }
        Some(asm_input(cx, function, operation, index)?.bits)
    } else {
        None
    };
    let (memory, renames): (Opcode, Renames) = match self_test {
        _ if asm_input.is_some() => (opcode, Vec::new()),
        Some(memory) => (memory, Vec::new()),
        None => {
            // Folding only one occurrence still needs a reload for the other.
            if repeated {
                return None;
            }
            let (memory, renames) = reload_folds().get(&(opcode, folded?))?;
            (*memory, renames.clone())
        }
    };
    let access = asm_input.map(i64::from).or_else(|| {
        memory.info().operands().iter().find_map(|s| match s {
            OperandSpec::Address { bits, .. } => Some(i64::from(*bits)),
            _ => None,
        })
    })?;
    // A 64-bit read of a narrow value's 4-byte slot.
    if slot_size.is_some_and(|size| access > 8 * size as i64) {
        return None;
    }
    if let Some(Type::Class(constraint)) = operand_constraint_of(cx, operation, index) {
        // That byte is at offset 1 in the slot; the fold reads offset 0.
        if constraint.subregister == Some(sub_8bit_hi) {
            return None;
        }
        // The memory form would read past the value's slot.
        if constraint.outer.is_some() {
            return None;
        }
    }
    // The operand of the register form each register of the memory form reads.
    let mut sources = Vec::new();
    for spec in memory.info().operands() {
        if let OperandSpec::ReadRegister { name, .. } = *spec {
            let source_name = renames
                .iter()
                .find(|(from, _)| *from == name)
                .map_or(name, |&(_, to)| to);
            sources.push(registers.iter().find(|&&(n, _)| n == source_name)?.1);
        }
    }

    let replacement = begin(cx, memory, operation);
    // Immediates, such as the one a `cmp` or `test` compares with; a self-test compares with zero.
    let old_layout = opcode.info().properties();
    for field in memory.info().properties() {
        if matches!(field.kind, PropKind::Address(_)) {
            continue;
        }
        if self_test.is_some() {
            set_property(cx, replacement, memory, field.name, PropValue::Int(0));
        } else if let Some(position) = old_layout.iter().position(|f| f.name == field.name) {
            let value = cx
                .properties::<OperationProperties>(operation)
                .expect("MIR properties")
                .fields()[position]
                .clone();
            set_property(cx, replacement, memory, field.name, value);
        }
    }
    if let Some(bits) = asm_input {
        let fields = cx
            .properties_mut::<OperationProperties>(replacement)
            .unwrap()
            .fields_mut();
        let entry = fields
            .iter_mut()
            .find_map(|v| match v {
                PropValue::Asm(asm) => asm
                    .entries
                    .iter_mut()
                    .find(|e| e.memory_allowed && e.index == index as i64),
                _ => None,
            })
            .expect("copied asm input");
        let mut props = AddressProps::new(AddressKind::Plain);
        props.address = Some(address.clone());
        *entry = AsmOperand::memory(bits, props);
        entry.index = index as i64;
    }
    if let Some(probe) = crate::mir::pseudo_probe::call_probe(cx, operation).cloned() {
        cx.properties_mut::<OperationProperties>(replacement)
            .expect("MIR properties")
            .set_call_probe(Some(probe));
    }
    // transfer_result removes the result from its old owner. Keep the original
    // numbering while moving the state and register results in spec order.
    let results = smallvec::SmallVec::<[ValueId; 4]>::from_slice(cx.operation(operation).results());
    let specs = opcode.info().operands();
    let mut old_results = specs.iter().filter_map(|spec| match *spec {
        OperandSpec::WriteRegister { result, .. } => Some(results[usize::from(result)]),
        _ => None,
    });
    let mut old_states = specs.iter().filter_map(|spec| match *spec {
        OperandSpec::WriteState { result } => Some(results[usize::from(result)]),
        _ => None,
    });
    // A call stays at its own place in the state chain. Other memory forms
    // depend on frame setup alone.
    let own_state = specs
        .iter()
        .find_map(|spec| match *spec {
            OperandSpec::ReadState { operand } => {
                Some(operand_value(cx, operation, operand.into()))
            }
            _ => None,
        })
        .unwrap_or(state);
    let mut moved = HashMap::default();
    let mut sources = sources.into_iter();
    for spec in memory.info().operands() {
        match *spec {
            OperandSpec::ReadState { .. } => {
                add_mi_operand(cx, replacement, Some(own_state), Some(Type::State));
            }
            OperandSpec::ReadRegister {
                operand,
                constraint,
                ..
            } => {
                let source = sources.next().expect("a source");
                let number = cx.operation(replacement).operands().len();
                let value = operand_value(cx, operation, source);
                add_mi_operand(
                    cx,
                    replacement,
                    Some(value),
                    Some(operand_constraint(constraint)),
                );
                let old = operand_constraint_of(cx, operation, source);
                keep_low_half(cx, replacement, number, old);
                moved.insert(source, usize::from(operand));
            }
            OperandSpec::Address { name, kind, .. } => {
                set_address(cx, replacement, memory, name, kind, address);
            }
            OperandSpec::WriteState { .. } if let Some(result) = old_states.next() => {
                cx.transfer_result(result, replacement);
            }
            OperandSpec::WriteState { .. } | OperandSpec::AntiDependencyState { .. } => {
                cx.add_result(replacement, Type::State);
            }
            OperandSpec::WriteRegister { .. } => {
                // The register form's results, in the same order.
                let result = old_results
                    .next()
                    .expect("a register result of the register form");
                cx.transfer_result(result, replacement);
            }
            _ => {}
        }
    }
    assert!(old_results.next().is_none());

    // Carry over the operands and results beyond the instruction description.
    for source in declared_operands(opcode)..cx.operation(operation).operands().len() {
        if asm_input.is_some() && source == index {
            // Keep every other operand number intact, including ties and address registers.
            add_mi_operand(cx, replacement, Some(state), Some(Type::State));
            continue;
        }
        let constraint =
            operand_constraint_of(cx, operation, source).expect("extra operand constraint");
        let input = cx.operand(cx.operation(operation).operands()[source]).value;
        moved.insert(source, cx.operation(replacement).operands().len());
        add_mi_operand(cx, replacement, input, Some(constraint));
    }
    for &result in results
        .iter()
        .skip(cx.operation(replacement).results().len())
    {
        cx.transfer_result(result, replacement);
    }
    assert!(
        cx.operation(operation)
            .operands()
            .iter()
            .enumerate()
            .all(|(i, &o)| {
                let input = cx.operand(o).value;
                moved.contains_key(&i) || input == Some(value) || input == Some(own_state)
            }),
        "{}: an operand is lost in the fold into {}",
        opcode.name(),
        memory.name()
    );
    assert!(
        results
            .iter()
            .all(|&r| cx.value(r).owner == ValueProducer::Operation(replacement)),
        "{}: a result is lost in the fold into {}",
        opcode.name(),
        memory.name()
    );
    cx.invalidate_operation(operation);
    Some((replacement, moved))
}

// ---------------------------------------------------------------------------------------------
// What the allocator's transfers do with values.

/// The index of the register operand `name` of `opcode`.
fn register_operand(opcode: Opcode, name: &str) -> usize {
    opcode
        .info()
        .operands()
        .iter()
        .find_map(|spec| match *spec {
            OperandSpec::ReadRegister {
                name: n, operand, ..
            } if n == name => Some(usize::from(operand)),
            _ => None,
        })
        .expect("a register operand")
}

/// The index of the register result `name` of `opcode`.
fn register_result(opcode: Opcode, name: &str) -> usize {
    opcode
        .info()
        .operands()
        .iter()
        .find_map(|spec| match *spec {
            OperandSpec::WriteRegister {
                name: n, result, ..
            } if n == name => Some(usize::from(result)),
            _ => None,
        })
        .expect("a register result")
}

/// The allocator slot the memory operand `field` addresses, if it is nothing else: one of
/// `slots`, the allocator's slots by their names.
fn spill_slot(
    cx: &Context,
    operation: OperationId,
    field: &str,
    slots: &HashMap<crate::bytes::ByteString, SlotId>,
) -> Option<SlotId> {
    let properties = memory_property(cx, operation, field)?;
    let address = properties.address.as_ref()?;
    if address.relocation != Relocation::StackAddress
        || address.offset != 0
        || properties.base != -1
        || properties.index != -1
    {
        return None;
    }
    let AddressTarget::FrameSlot(name) = &address.target else {
        return None;
    };
    slots.get(name).copied()
}

/// What an instruction the allocator inserted does with values: the copies, swaps, spills and
/// reloads made above, also in the VEX forms `use_vex_moves` gives them (Python
/// `classify_transfer`). A store into or a load from a slot is one only for a slot of `slots`.
/// The contents of the whole register, as an unsigned number, that an instruction without
/// register operands sets to an integer; None for other operations.
pub(crate) fn register_constant(cx: &Context, operation: OperationId) -> Option<u64> {
    let opcode = opcode_of(cx, operation)?;
    let constant = match flag_clobbering_constant(opcode) {
        Some(constant) => constant,
        None if matches!(opcode, MOV32ri | MOV64ri32 | MOV64ri) => {
            immediate_number(cx, operation, "src")?
        }
        None => return None,
    };
    Some(if matches!(opcode, MOV64ri32 | MOV64ri) {
        constant as u64
    } else {
        u64::from(constant as u32)
    })
}

/// Store the constant `value` to the frame as an immediate, where an instruction has room for it:
/// one of 32 bits, sign-extended for a slot of 8 bytes. False, and no change, for anything else.
pub fn spill_constant(
    cx: &mut Context,
    function: &MIFunction,
    before: OperationId,
    value: ValueId,
    slot: SlotId,
) -> bool {
    let defining = owner_of(cx, value).expect("a value an operation defines");
    let Some(constant) = register_constant(cx, defining) else {
        return false;
    };
    let (opcode, source) = match function.stack_objects[slot.0].size_bytes {
        4 => (MOV32mi, constant as i32),
        8 => match i32::try_from(constant as i64) {
            Ok(source) => (MOV64mi32, source),
            Err(_) => return false,
        },
        _ => return false,
    };
    let frame_state = frame_setup(cx, function);
    let block = block_of(cx, before);
    MachineBuilder::new(opcode, block)
        .before(before)
        .state(Input::Now(frame_state))
        .imm("src", i128::from(source))
        .address(
            "dst",
            Address {
                constant: Some(slot_address(function, slot)),
                scale: 1,
                ..Address::default()
            },
        )
        // The main state operand already names the frame-ready state.
        .without_frame_state()
        .build(cx)
        .expect("a store of an immediate");
    true
}

pub fn classify_transfer(
    cx: &Context,
    operation: OperationId,
    slots: &HashMap<crate::bytes::ByteString, SlotId>,
) -> Option<Transfer> {
    let opcode = opcode_of(cx, operation)?;
    // The transfers that keep only the low 32 bits of a general purpose register.
    let bits = (opcode == MOV32rr || opcode == MOV32mr || opcode == MOV32rm || opcode == XCHG32rr)
        .then_some(32);
    if opcode == MOV32rr
        || opcode == MOV64rr
        || opcode == MOVAPSrr
        || opcode == VMOVAPSrr
        || opcode == VMOVAPSYrr
        || opcode == VMOVAPSZrr
        || opcode == KMOVQkk
        || opcode == KMOVWkk
    {
        return Some(Transfer::Move {
            pairs: vec![(
                register_operand(opcode, "src"),
                register_result(opcode, "dst"),
            )],
            bits,
        });
    }
    if opcode == XCHG32rr || opcode == XCHG64rr {
        // dst1 receives what src2 held, dst2 what src1 held.
        return Some(Transfer::Move {
            pairs: vec![
                (
                    register_operand(opcode, "src1"),
                    register_result(opcode, "dst2"),
                ),
                (
                    register_operand(opcode, "src2"),
                    register_result(opcode, "dst1"),
                ),
            ],
            bits,
        });
    }
    if opcode == MOV32mr
        || opcode == MOV64mr
        || opcode == MOVUPSmr
        || opcode == VMOVUPSmr
        || opcode == VMOVUPSYmr
        || opcode == VMOVUPSZmr
        || opcode == KMOVQmk
        || opcode == KMOVWmk
    {
        let slot = spill_slot(cx, operation, "dst", slots)?;
        return Some(Transfer::SlotStore {
            slot,
            operand: register_operand(opcode, "src"),
            bits,
        });
    }
    if matches!(opcode, MOV32mi | MOV64mi32) {
        let slot = spill_slot(cx, operation, "dst", slots)?;
        let constant = immediate_number(cx, operation, "src")?;
        let narrow = opcode == MOV32mi;
        return Some(Transfer::SlotConstant {
            slot,
            constant: if narrow {
                u64::from(constant as u32)
            } else {
                constant as u64
            },
            bits: narrow.then_some(32),
        });
    }
    if opcode == MOV32rm
        || opcode == MOV64rm
        || opcode == MOVUPSrm
        || opcode == VMOVUPSrm
        || opcode == VMOVUPSYrm
        || opcode == VMOVUPSZrm
        || opcode == KMOVQkm
        || opcode == KMOVWkm
    {
        let slot = spill_slot(cx, operation, "src", slots)?;
        return Some(Transfer::SlotLoad {
            slot,
            result: register_result(opcode, "dst"),
            bits,
        });
    }
    None
}
