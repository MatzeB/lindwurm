//! xmm16 to xmm31 under AVX-512: the classes before allocation, the EVEX opcodes after it
//! (Python `x86/evex.py`).
//!
//! `widen_evex_classes()` runs right before register allocation. With AVX-512F and VL, an
//! instruction whose EVEX form the subtarget has (`EVEX_FORMS`, generated from LLVM's records,
//! with the features each form needs) keeps its VEX opcode, but its register operands and
//! results take the EVEX classes, `x.vr128x` and `x.vr256x`, which add xmm16 to xmm31 (ymm16 to
//! ymm31). The passes before allocation, which match opcodes and classes, see nothing new.
//! `prelude::narrow_to_use_classes()` then narrows each value read where only xmm0 to xmm15
//! will do back to those.
//!
//! `x86_use_evex_forms()` runs last: an instruction given a register of xmm16 to xmm31 takes
//! its EVEX opcode. The assembly is the same, `vaddss` either way, and the assembler encodes
//! EVEX where a register needs it; LLVM selects EVEX and re-encodes as VEX what does not
//! (X86CompressEVEX), which comes to the same.

use std::collections::HashMap;
use std::sync::{Arc, Mutex, OnceLock};

use crate::ir::{OperationId, ValueId};
use crate::mir::{Context, MIFunction, Type};
use crate::x86::extension::opcode_of;
use crate::x86::features::*;
use crate::x86::instructions::*;
use crate::x86::policy::X86Policy;
use crate::x86::registers::*;

use super::support::{
    assigned_register, operand_constraints, retarget_opcode, set_operand_constraint,
};

/// The predicates of EVEX forms, by the feature each requires; a form with another predicate is
/// not used.
fn predicate_feature(predicate: &str) -> Option<Feature> {
    Some(match predicate {
        "HasAVX512" => FeatureAVX512,
        "HasVLX" => FeatureVLX,
        "HasBWI" => FeatureBWI,
        "HasDQI" => FeatureDQI,
        _ => return None,
    })
}

/// The VEX classes and the EVEX classes that extend them.
fn wide(class: RegisterClass) -> Option<RegisterClass> {
    if class == CLS_VR128 {
        Some(CLS_VR128X)
    } else if class == CLS_VR256 {
        Some(CLS_VR256X)
    } else {
        None
    }
}

/// The EVEX classes of operand specifications as the register model has them: scalars in XMM
/// registers.
fn modeled(class: RegisterClass) -> Option<RegisterClass> {
    if class == CLS_FR32X || class == CLS_FR64X || class == CLS_VR128X {
        Some(CLS_VR128X)
    } else if class == CLS_VR256X {
        Some(CLS_VR256X)
    } else {
        None
    }
}

/// The registers only EVEX instructions reach.
fn extended_units() -> RegisterUnits {
    CLS_VR128X
        .info()
        .units
        .union(&CLS_VR256X.info().units)
        .without(&CLS_VR128.info().units.union(&CLS_VR256.info().units))
}

pub type EvexForms = HashMap<Opcode, Opcode>;

/// The VEX instructions whose EVEX forms `features` provide, and those forms; none without
/// AVX-512F and VL.
pub fn evex_forms(features: &Features) -> Arc<EvexForms> {
    // Keyed by the four features.
    #[allow(clippy::type_complexity)]
    static CACHE: OnceLock<Mutex<HashMap<(bool, bool, bool, bool), Arc<EvexForms>>>> =
        OnceLock::new();
    let key = (
        features.contains(FeatureAVX512),
        features.contains(FeatureVLX),
        features.contains(FeatureBWI),
        features.contains(FeatureDQI),
    );
    let mut cache = CACHE
        .get_or_init(Default::default)
        .lock()
        .expect("the evex cache");
    if let Some(forms) = cache.get(&key) {
        return forms.clone();
    }
    let mut forms = EvexForms::new();
    if key.0 && key.1 {
        for &(vex, evex, predicates) in EVEX_FORMS {
            let satisfied = predicates
                .iter()
                .all(|p| predicate_feature(p).is_some_and(|f| features.contains(f)));
            if satisfied && layout(vex) == layout(evex) {
                forms.insert(vex, evex);
            }
        }
    }
    let forms = Arc::new(forms);
    cache.insert(key, forms.clone());
    forms
}

/// What exchanging the opcodes must keep: the operands and results by position and kind, their
/// ties, the traits and the properties' fields.
// Python's tuple.
#[allow(clippy::type_complexity)]
fn layout(
    opcode: Opcode,
) -> (
    Vec<(u8, &'static str, u8, Option<u8>)>,
    u16,
    Vec<&'static str>,
) {
    let specs = opcode
        .info()
        .operands()
        .iter()
        .filter_map(|spec| {
            Some(match *spec {
                OperandSpec::ReadState { operand } => (0, "", operand, None),
                OperandSpec::WriteState { result } => (1, "", result, None),
                OperandSpec::AntiDependencyState { result } => (2, "", result, None),
                OperandSpec::ReadRegister { name, operand, .. } => (3, name, operand, None),
                OperandSpec::WriteRegister {
                    name,
                    result,
                    tied_to,
                    ..
                } => (4, name, result, tied_to),
                _ => return None,
            })
        })
        .collect();
    let properties = opcode.info().properties().iter().map(|f| f.name).collect();
    (specs, opcode.info().traits, properties)
}

fn wide_class(class: RegisterClass, spec: Constraint) -> Option<RegisterClass> {
    let wide = wide(class)?;
    match spec {
        Constraint::Class(c) if modeled(c) == Some(wide) => Some(wide),
        _ => None,
    }
}

/// Let the operands and results of instructions with an EVEX form take xmm16 to xmm31 as well.
pub fn widen_evex_classes(cx: &mut Context, function: &MIFunction, policy: &X86Policy) {
    let forms = evex_forms(&policy.features);
    if forms.is_empty() {
        return;
    }
    for &block in function.blocks(cx).to_vec().iter() {
        for operation in cx.block(block).operations().to_vec() {
            if let Some(&evex) = opcode_of(cx, operation).and_then(|o| forms.get(&o)) {
                widen(cx, operation, evex);
            }
        }
    }
}

fn widen(cx: &mut Context, operation: OperationId, evex: Opcode) {
    let constraints = operand_constraints(cx, operation);
    for spec in evex.info().operands() {
        match *spec {
            OperandSpec::ReadRegister {
                operand,
                constraint,
                ..
            } => {
                let number = usize::from(operand);
                if let Some(Type::Class(class)) = &constraints[number]
                    && class.subregister.is_none()
                    && class.outer.is_none()
                    && let Some(wide) = wide_class(class.class, constraint)
                {
                    let mut widened = *class;
                    widened.class = wide;
                    set_operand_constraint(cx, operation, number, Type::Class(widened));
                }
            }
            OperandSpec::WriteRegister {
                result, constraint, ..
            } => {
                let value = cx.operation(operation).results()[usize::from(result)];
                if let Type::Class(class) = &cx.value(value).ty
                    && class.subregister.is_none()
                    && let Some(wide) = wide_class(class.class, constraint)
                {
                    let mut widened = *class;
                    widened.class = wide;
                    cx.set_value_type(value, Type::Class(widened));
                }
            }
            _ => {}
        }
    }
}

/// Give the classes of their EVEX forms to the instructions allocation put in xmm16 to xmm31
/// outside their classes: the copies, reloads and rematerializations it makes take their class
/// from the value they stand in for, but a register from where they go. A copy of a value of
/// `x.vr256` for a tied operand of `x.vr256x` gets the tied result's register, which may be
/// ymm16, and so does an edge's copy to a block argument that lives there. Runs after
/// `use_vex_moves()`, when the moves are VEX ones; a zero or all-ones pseudo becomes the
/// AVX-512 one.
pub fn admit_extended_registers(cx: &mut Context, function: &MIFunction, policy: &X86Policy) {
    let forms = evex_forms(&policy.features);
    if forms.is_empty() {
        return;
    }
    let extended = extended_units();
    for &block in function.blocks(cx).to_vec().iter() {
        for operation in cx.block(block).operations().to_vec() {
            if !outside_class(cx, operation, &extended) {
                continue;
            }
            let Some(opcode) = opcode_of(cx, operation) else {
                continue;
            };
            if let Some(&evex) = forms.get(&opcode) {
                widen(cx, operation, evex);
                continue;
            }
            if let Some(constant) = evex_constant(opcode) {
                retarget_opcode(cx, operation, constant);
                let result = cx.operation(operation).results()[0];
                let Type::Class(class) = cx.value(result).ty else {
                    panic!("a register class result")
                };
                let mut widened = class;
                widened.class = wide(class.class).expect("a VEX class");
                cx.set_value_type(result, Type::Class(widened));
            }
        }
    }
}

/// Zero and all-ones pseudos, as allocation's rematerializations make them, and their AVX-512
/// forms, `vpxord` and `vpternlogd`, which reach xmm16 to xmm31.
fn evex_constant(opcode: Opcode) -> Option<Opcode> {
    Some(match opcode {
        V_SET0 => AVX512_128_SET0,
        AVX_SET0 => AVX512_256_SET0,
        V_SETALLONES => AVX512_128_SETALLONES,
        AVX2_SETALLONES => AVX512_256_SETALLONES,
        _ => return None,
    })
}

/// What each of the constants stands in for, for regalloc/check.py.
pub fn evex_constant_origin(opcode: Opcode) -> Option<Opcode> {
    [V_SET0, AVX_SET0, V_SETALLONES, AVX2_SETALLONES]
        .into_iter()
        .find(|&vex| evex_constant(vex) == Some(opcode))
}

/// Whether a register operand or result of `operation` is in xmm16 to xmm31 but not in the class
/// of its constraint.
fn outside_class(cx: &Context, operation: OperationId, extended: &RegisterUnits) -> bool {
    let op = cx.operation(operation);
    let constraints = operand_constraints(cx, operation);
    let operands = op
        .operands()
        .iter()
        .zip(&constraints)
        .map(|(&o, c)| (cx.operand(o).value.expect("a value"), c.clone()));
    let results = op
        .results()
        .iter()
        .map(|&r| (r, Some(cx.value(r).ty.clone())));
    operands.chain(results).any(|(value, constraint)| {
        let Some(Type::Class(class)) = constraint else {
            return false;
        };
        match assigned_register(cx, value) {
            Some(register) => {
                register.units().intersects(extended) && !class.class.contains(register)
            }
            None => false,
        }
    })
}

/// Give the instructions allocation put in xmm16 to xmm31 their EVEX opcodes.
pub fn x86_use_evex_forms(cx: &mut Context, function: &MIFunction, policy: &X86Policy) {
    let forms = evex_forms(&policy.features);
    if forms.is_empty() {
        return;
    }
    for &block in function.blocks(cx).to_vec().iter() {
        for operation in cx.block(block).operations().to_vec() {
            // Without a pair the instruction is EVEX already, as VPMULLQ.
            use_evex_form(cx, operation, &forms);
        }
    }
}

/// Give `operation` its EVEX opcode of `forms` ([`evex_forms`]) if a register of it is in xmm16
/// to xmm31; for a pass after allocation that puts a register into an operand's constraint,
/// which the VEX opcode's class does not admit, as the undefined source of a conversion.
pub fn use_evex_form(cx: &mut Context, operation: OperationId, forms: &EvexForms) {
    if let Some(&evex) = opcode_of(cx, operation).and_then(|o| forms.get(&o))
        && is_extended(cx, operation, &extended_units())
    {
        retarget_opcode(cx, operation, evex);
    }
}

/// Whether an operand or result of `operation` is in xmm16 to xmm31.
fn is_extended(cx: &Context, operation: OperationId, units: &RegisterUnits) -> bool {
    let op = cx.operation(operation);
    let values: Vec<ValueId> = op
        .results()
        .iter()
        .copied()
        .chain(
            op.operands()
                .iter()
                .map(|&o| cx.operand(o).value.expect("a value")),
        )
        .collect();
    let mut registers: Vec<Register> = values
        .into_iter()
        .filter_map(|v| assigned_register(cx, v))
        .collect();
    // An undefined source has its register in its constraint only (x86/false_dependencies.py).
    for constraint in operand_constraints(cx, operation) {
        if let Some(Type::Register(fixed)) = constraint {
            registers.push(fixed.register);
        }
    }
    registers.iter().any(|r| r.units().intersects(units))
}
