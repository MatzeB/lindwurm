//! xmm16 to xmm31 under AVX-512: the classes before allocation, the EVEX opcodes after it
//! (Python `x86/evex.py`).
//!
//! `widen_evex_classes()` runs right before register allocation. With AVX-512F and VL, an
//! instruction whose EVEX form the subtarget has (`EVEX_FORMS`, generated from LLVM's records,
//! with the features each form needs) keeps its VEX opcode, but its register operands and
//! results take the EVEX classes, `x.vr128x` and `x.vr256x`, which add xmm16 to xmm31 (ymm16 to
//! ymm31), and so do block arguments. The passes before allocation, which match opcodes and
//! classes, see nothing new.
//! `prelude::narrow_to_use_classes()` then narrows each value read where only xmm0 to xmm15
//! will do back to those.
//!
//! `x86_use_evex_forms()` runs last: an instruction given a register of xmm16 to xmm31 takes
//! its EVEX opcode. The assembly is the same, `vaddss` either way, and the assembler encodes
//! EVEX where a register needs it; LLVM selects EVEX and re-encodes as VEX what does not
//! (X86CompressEVEX), which comes to the same. Only scalar loads get another instruction on some
//! CPUs (`INTEGER_SCALAR_LOADS`).

use crate::hash::HashMap;
use std::sync::{Arc, Mutex, OnceLock};

use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::mir::{Context, GenericOp, MIFunction, Type};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::features::*;
use crate::x86::instructions::*;
use crate::x86::policy::X86Policy;
use crate::x86::registers::*;

use super::vex::vex_move;
use crate::regalloc::support::{
    assigned_register, operand_constraints, retarget_opcode, set_operand_constraint,
};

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
    let mut forms = EvexForms::default();
    if key.0 && key.1 {
        for &(vex, evex, required) in EVEX_FORMS {
            if required.iter().all(|&f| features.contains(f)) && layout(vex) == layout(evex) {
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

/// Let the operands and results of instructions with an EVEX form take xmm16 to xmm31 as well,
/// and block arguments, which no instruction limits: what reads and feeds them does, in
/// `prelude::narrow_to_use_classes()`. Zero and all-ones have AVX-512 forms of their own
/// (`evex_constant()`).
pub fn widen_evex_classes(cx: &mut Context, function: &MIFunction, policy: &X86Policy) {
    let forms = evex_forms(&policy.features);
    if forms.is_empty() {
        return;
    }
    for &block in function.blocks(cx).to_vec().iter() {
        for argument in cx.block(block).arguments().to_vec() {
            widen_value(cx, argument);
        }
        for operation in cx.block(block).operations().to_vec() {
            let opcode = opcode_of(cx, operation);
            if let Some(&evex) = opcode.and_then(|o| forms.get(&o)) {
                widen(cx, operation, evex);
            } else if opcode.and_then(evex_constant).is_some()
                || cx.opcode(operation) == GenericOp::Arbitrary.id()
            {
                for result in cx.operation(operation).results().to_vec() {
                    widen_value(cx, result);
                }
            }
        }
    }
}

fn widen_value(cx: &mut Context, value: ValueId) {
    if let Type::Class(mut class) = cx.value(value).ty
        && class.subregister.is_none()
        && let Some(wide) = wide(class.class)
    {
        class.class = wide;
        cx.set_value_type(value, Type::Class(class));
    }
}

/// Whether `value` is a block argument that may be in xmm16 to xmm31.
pub fn is_wide_argument(cx: &Context, value: ValueId) -> bool {
    matches!(cx.value(value).owner, ValueProducer::Block(_))
        && matches!(&cx.value(value).ty, Type::Class(class)
            if class.subregister.is_none()
                && (class.class == CLS_VR128X || class.class == CLS_VR256X))
}

/// The class with xmm16 to xmm31 for `value`, a result in a class without them, if the EVEX
/// form of its instruction in `forms` ([`evex_forms`]) writes it: a copy, reload or recreated
/// value that allocation may put there ([`admit_extended_registers`]).
pub fn wider_result(cx: &Context, value: ValueId, forms: &EvexForms) -> Option<RegisterClass> {
    let ValueProducer::Operation(operation) = cx.value(value).owner else {
        return None;
    };
    let Type::Class(class) = &cx.value(value).ty else {
        return None;
    };
    if class.subregister.is_some() || forms.is_empty() {
        return None;
    }
    let wide = wide(class.class)?;
    let opcode = opcode_of(cx, operation)?;
    if evex_constant(opcode).is_some() {
        return Some(wide);
    }
    // The allocator's XMM moves are SSE ones until `use_vex_moves()`.
    let evex = forms.get(&vex_move(opcode).unwrap_or(opcode))?;
    let number = cx.value(value).number();
    evex.info().operands().iter().find_map(|spec| match *spec {
        OperandSpec::WriteRegister {
            result, constraint, ..
        } if usize::from(result) == number => Some(wide_class(class.class, constraint)),
        _ => None,
    })?
}

/// The class of `value` if recreating it can only write xmm0 to xmm15: its instruction reads no
/// register, which is what allocation recreates rather than copies or reloads, and has no EVEX
/// form in `forms`.
pub fn recreated_low(cx: &Context, value: ValueId, forms: &EvexForms) -> Option<RegisterClass> {
    let ValueProducer::Operation(operation) = cx.value(value).owner else {
        return None;
    };
    let Type::Class(class) = &cx.value(value).ty else {
        return None;
    };
    if wide(class.class).is_none()
        || cx.opcode(operation) == GenericOp::Arbitrary.id()
        || operand_constraints(cx, operation)
            .iter()
            .any(|c| matches!(c, Some(Type::Class(_) | Type::Register(_))))
        || wider_result(cx, value, forms).is_some()
    {
        return None;
    }
    Some(class.class)
}

fn widen(cx: &mut Context, operation: OperationId, evex: Opcode) {
    let constraints = operand_constraints(cx, operation).clone();
    for spec in evex.info().operands() {
        match *spec {
            OperandSpec::ReadRegister {
                operand,
                constraint,
                ..
            } => {
                let number = usize::from(operand);
                let Some(Type::Class(class)) = &constraints[number] else {
                    continue;
                };
                let wide = if class.class == CLS_VR512_0_15 && class.subregister.is_some() {
                    // The low part of a ZMM register read in place.
                    let evex = matches!(constraint, Constraint::Class(c) if modeled(c).is_some());
                    evex.then_some(CLS_VR512)
                } else if class.subregister.is_none() && class.outer.is_none() {
                    wide_class(class.class, constraint)
                } else {
                    None
                };
                if let Some(wide) = wide {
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
            let Some(opcode) = opcode_of(cx, operation) else {
                continue;
            };
            if let Some(constant) = evex_constant(opcode) {
                // Its class may be the wide one already.
                if is_extended(cx, operation, &extended) {
                    retarget_opcode(cx, operation, constant);
                    for result in cx.operation(operation).results().to_vec() {
                        widen_value(cx, result);
                    }
                }
                continue;
            }
            if let Some(&evex) = forms.get(&opcode)
                && outside_class(cx, operation, &extended)
            {
                widen(cx, operation, evex);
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
        .zip(constraints)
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

/// Scalar loads that some CPUs take longer for in the EVEX form, and the loads of the same bits that
/// they do not.
const INTEGER_SCALAR_LOADS: [(Opcode, Opcode); 3] = [
    (VMOVSDrm, VMOVQI2PQIZrm),
    (VMOVSSrm, VMOVDI2PDIZrm),
    (VMOVDDUPrm, VPBROADCASTQZ128rm),
];

/// Give the instructions allocation put in xmm16 to xmm31 their EVEX opcodes. With
/// `integer_scalar_evex_loads` those of scalar loads are the integer moves, `vmovq` for `vmovsd`.
pub fn x86_use_evex_forms(cx: &mut Context, function: &MIFunction, policy: &X86Policy) {
    let mut forms = evex_forms(&policy.features);
    if forms.is_empty() {
        return;
    }
    if policy.integer_scalar_evex_loads {
        let mut with_integer_loads = (*forms).clone();
        with_integer_loads.extend(INTEGER_SCALAR_LOADS);
        forms = Arc::new(with_integer_loads);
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
