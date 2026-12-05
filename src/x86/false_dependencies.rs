//! `x86_break_false_dependencies` (Python `x86/false_dependencies.py` and
//! `scheduler/false_dependencies.py`).
//!
//! Instructions that write only part of their destination, or that some processors make wait
//! for its last value, get a zeroing idiom in front when the register was written closer than
//! the preferred distance on some path into them. Scalar VEX conversions with an ARBITRARY
//! upper-lane source get the physical source with the greatest clearance.
use crate::hash::HashMap;

use crate::ir::{BlockId, OperationId, Trait, ValueId};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, FixedRegister, MIFunction, Type};
use crate::x86::access::{block_of, value_of_operand};
use crate::x86::builder::MachineBuilder;
use crate::x86::extension_analysis::opcode_of;
use crate::x86::features::*;
use crate::x86::instructions::*;
use crate::x86::policy::X86Policy;
use crate::x86::regalloc::support::{
    assigned_register, liveness_step_backward, operand_constraints, set_operand_constraint,
};
use crate::x86::registers::*;
use crate::x86::schedule::pressure::{LiveValues, compute_liveness};

const PARTIAL_REGISTER_UPDATE_CLEARANCE: usize = 64;
const UNDEF_REGISTER_CLEARANCE: usize = 128;

const PARTIAL_REGISTER_UPDATES: &[Opcode] = &[
    CVTSI2SSrr,
    CVTSI2SSrm,
    CVTSI642SSrr,
    CVTSI642SSrm,
    CVTSI2SDrr,
    CVTSI2SDrm,
    CVTSI642SDrr,
    CVTSI642SDrm,
    CVTSD2SSrr,
    CVTSD2SSrm,
    CVTSS2SDrr,
    CVTSS2SDrm,
    SQRTSSr,
    SQRTSSm,
    SQRTSDr,
    SQRTSDm,
    RCPSSr,
    RCPSSm,
    RSQRTSSr,
    RSQRTSSm,
    ROUNDSSri,
    ROUNDSSmi,
    ROUNDSDri,
    ROUNDSDmi,
];
const POPCNT: &[Opcode] = &[POPCNT32rr, POPCNT32rm, POPCNT64rr, POPCNT64rm];
const LZCNT_TZCNT: &[Opcode] = &[
    LZCNT32rr, LZCNT32rm, LZCNT64rr, LZCNT64rm, TZCNT32rr, TZCNT32rm, TZCNT64rr, TZCNT64rm,
];
/// `VEX_INT_CONVERSIONS`, `VEX_INT_MEMORY_CONVERSIONS` and `VEX_FP_UNARY` (the VEX forms).
const UNDEF_SOURCE_INSTRUCTIONS: &[Opcode] = &[
    VCVTSI2SSrr,
    VCVTSI2SDrr,
    VCVTSI642SSrr,
    VCVTSI642SDrr,
    VCVTSI2SSrm,
    VCVTSI2SDrm,
    VCVTSI642SSrm,
    VCVTSI642SDrm,
    VSQRTSSr,
    VSQRTSDr,
    VCVTSS2SDrr,
    VCVTSD2SSrr,
    VROUNDSSri,
    VROUNDSDri,
    VCVTUSI2SDZrr,
    VCVTUSI2SDZrm,
    VCVTUSI2SSZrr,
    VCVTUSI2SSZrm,
    VCVTUSI642SDZrr,
    VCVTUSI642SDZrm,
    VCVTUSI642SSZrr,
    VCVTUSI642SSZrm,
];

fn units_of(cx: &Context, value: ValueId) -> RegisterUnits {
    assigned_register(cx, value).map_or(RegisterUnits::EMPTY, |r| r.units())
}

/// The register that holds `value`: the subregister its type selects of the assigned one.
fn value_register(cx: &Context, value: ValueId) -> Option<Register> {
    let register = assigned_register(cx, value)?;
    if let Type::Class(class) = &cx.value(value).ty
        && let Some(index) = class.subregister
    {
        return register.recursive_sub_register(index);
    }
    Some(register)
}

fn writes(cx: &Context, operation: OperationId, units: &RegisterUnits) -> bool {
    cx.operation(operation)
        .results()
        .iter()
        .any(|&r| units_of(cx, r).intersects(units))
}

fn instructions(cx: &Context, block: BlockId) -> Vec<OperationId> {
    cx.block(block)
        .operations()
        .iter()
        .copied()
        .filter(|&op| !cx.has_trait(op, &Trait::Unscheduled) && !cx.has_trait(op, &Trait::NoCode))
        .collect()
}

/// Instructions since `units` were last written, on the path into `operation` where that is
/// closest; `limit` where it is `limit` or more.
fn distance_to_last_write(
    cx: &Context,
    function: &MIFunction,
    operation: OperationId,
    units: &RegisterUnits,
    limit: usize,
) -> usize {
    let block = block_of(cx, operation);
    let mut cache: HashMap<BlockId, Vec<OperationId>> = HashMap::default();
    let own = instructions(cx, block);
    let at = own
        .iter()
        .position(|&o| o == operation)
        .expect("an instruction");
    let mut best = limit;
    let mut pending: Vec<(BlockId, Vec<OperationId>, usize)> = vec![(block, own[..at].to_vec(), 0)];
    let mut entered: HashMap<BlockId, usize> = HashMap::default();
    let entry = function.entry(cx).expect("an entry block");
    let mut entry_units = RegisterUnits::EMPTY;
    for &argument in cx.block(entry).arguments() {
        entry_units.insert(&units_of(cx, argument));
    }
    while let Some((current, walk, mut distance)) = pending.pop() {
        let mut written = false;
        for &candidate in walk.iter().rev() {
            distance += 1;
            if distance >= best {
                written = true;
                break;
            }
            if writes(cx, candidate, units) {
                best = distance;
                written = true;
                break;
            }
        }
        if written {
            continue;
        }
        if current == entry && cx.block(current).incoming().is_empty() {
            if entry_units.intersects(units) {
                best = best.min(distance + 1);
            }
            continue;
        }
        for &edge in cx.block(current).incoming() {
            let source = cx.edge(edge).source;
            if let Some(&known) = entered.get(&source)
                && known <= distance
            {
                continue;
            }
            entered.insert(source, distance);
            let walk = cache
                .entry(source)
                .or_insert_with(|| instructions(cx, source))
                .clone();
            pending.push((source, walk, distance));
        }
    }
    best
}

fn write_register_index(opcode: Opcode, name: &str) -> Option<usize> {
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
}

fn read_register_index(opcode: Opcode, name: &str) -> Option<usize> {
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
}

/// The register `operation` writes only in part and the preferred distance, if it does and
/// does not read it anyway.
fn partial_update(
    cx: &Context,
    names: &[&[Opcode]],
    operation: OperationId,
) -> Option<(Register, usize)> {
    let opcode = opcode_of(cx, operation)?;
    if !names.iter().any(|list| list.contains(&opcode)) {
        return None;
    }
    let result = write_register_index(opcode, "dst").expect("a dst");
    let register = value_register(cx, cx.operation(operation).results()[result])?;
    for &operand in cx.operation(operation).operands() {
        if let Some(source) = value_register(cx, value_of_operand(cx, operand))
            && source.units().intersects(&register.units())
        {
            return None;
        }
    }
    Some((register, PARTIAL_REGISTER_UPDATE_CLEARANCE))
}

fn assign(cx: &mut Context, value: ValueId, register: Register, class: Option<RegisterClass>) {
    let Type::Class(mut constraint) = cx.value(value).ty.clone() else {
        panic!("a result in a register class")
    };
    if let Some(class) = class {
        constraint.class = class;
    }
    constraint.assigned = Some(register);
    cx.set_value_type(value, Type::Class(constraint));
}

/// Put an instruction in front of `operation` that writes `register` without reading it.
fn zero(cx: &mut Context, operation: OperationId, mut register: Register) {
    let block = block_of(cx, operation);
    if CLS_GR32.contains(register) {
        register = CLS_GR64
            .outer_register(register)
            .expect("a 64-bit register");
    }
    if CLS_GR64.contains(register) {
        let built = MachineBuilder::new(MOV32r0, block)
            .before(operation)
            .build(cx)
            .expect("a zero");
        assign(cx, built.result("dst"), register, None);
        assert_eq!(
            assigned_register(cx, built.result("eflags")),
            Some(R_EFLAGS)
        );
        return;
    }
    let opcode = if CLS_VR128.contains(register) {
        V_SET0
    } else {
        AVX512_128_SET0
    };
    let built = MachineBuilder::new(opcode, block)
        .before(operation)
        .build(cx)
        .expect("a zero");
    assert!(CLS_VR128X.contains(register));
    assign(
        cx,
        built.result("dst"),
        register,
        (opcode == AVX512_128_SET0).then_some(CLS_VR128X),
    );
}

/// Reuse a true dependency or maximize an undef source's clearance; a recent chosen register
/// is returned for a possible break.
/// A choice in xmm16 to xmm31 gives `operation` its EVEX opcode of `forms`, whose class admits
/// it.
fn pick_undef_source(
    cx: &mut Context,
    function: &MIFunction,
    operation: OperationId,
    forms: &crate::x86::regalloc::evex::EvexForms,
) -> Option<Register> {
    let opcode = opcode_of(cx, operation)?;
    if !UNDEF_SOURCE_INSTRUCTIONS.contains(&opcode) {
        return None;
    }
    let index = read_register_index(opcode, "src1").expect("a src1");
    if !is_arbitrary(
        cx,
        value_of_operand(cx, cx.operation(operation).operands()[index]),
    ) {
        return None;
    }
    let constraints = operand_constraints(cx, operation);
    let Some(Type::Class(constraint)) = constraints[index].clone() else {
        return None;
    };
    let tied = opcode.info().operands().iter().any(|spec| {
        matches!(*spec, OperandSpec::WriteRegister { tied_to: Some(t), .. } if usize::from(t) == index)
    });
    if tied {
        return None;
    }
    let destination = write_register_index(opcode, "dst").expect("a dst");
    let register = value_register(cx, cx.operation(operation).results()[destination])
        .expect("an assigned destination");
    assert!(constraint.class.contains(register));
    for &operand in cx.operation(operation).operands() {
        if let Some(actual) = value_register(cx, value_of_operand(cx, operand))
            && constraint.class.contains(actual)
        {
            set_operand_constraint(
                cx,
                operation,
                index,
                Type::Register(FixedRegister {
                    register: actual,
                    subregister: None,
                    early_clobber: false,
                }),
            );
            crate::x86::regalloc::evex::use_evex_form(cx, operation, forms);
            return None;
        }
    }
    let mut candidates: Vec<Register> = constraint.class.members().collect();
    if CLS_VR128.contains(register) {
        candidates.retain(|&m| CLS_VR128.contains(m));
    }
    let (mut best, mut best_distance) = (register, -1i64);
    let mut destination_distance = -1i64;
    for &candidate in candidates.iter().rev() {
        let distance = distance_to_last_write(
            cx,
            function,
            operation,
            &candidate.units(),
            UNDEF_REGISTER_CLEARANCE,
        ) as i64;
        if candidate == register {
            destination_distance = distance;
        }
        if distance > best_distance {
            best = candidate;
            best_distance = distance;
        }
        if distance >= UNDEF_REGISTER_CLEARANCE as i64 {
            break;
        }
    }
    if best_distance < UNDEF_REGISTER_CLEARANCE as i64 && destination_distance == best_distance {
        best = register;
    }
    set_operand_constraint(
        cx,
        operation,
        index,
        Type::Register(FixedRegister {
            register: best,
            subregister: None,
            early_clobber: false,
        }),
    );
    crate::x86::regalloc::evex::use_evex_form(cx, operation, forms);
    (best_distance < UNDEF_REGISTER_CLEARANCE as i64).then_some(best)
}

fn live_units_before(cx: &Context, operation: OperationId, live_out: &LiveValues) -> RegisterUnits {
    let mut live = LiveValues::default();
    for value in live_out.iter() {
        live.insert(value);
    }
    for &candidate in cx.block(block_of(cx, operation)).operations().iter().rev() {
        liveness_step_backward(cx, candidate, &mut live);
        if candidate == operation {
            break;
        }
    }
    let mut units = RegisterUnits::EMPTY;
    for value in live.iter() {
        units.insert(&units_of(cx, value));
    }
    units
}

pub fn x86_break_false_dependencies(
    cx: &mut Context,
    function: &mut MIFunction,
) -> Result<(), String> {
    let policy = X86Policy::of_function(function)?;
    let function = &*function;
    let blocks: Vec<BlockId> = function.blocks(cx).to_vec();
    let forms = crate::x86::regalloc::evex::evex_forms(&policy.features);
    let mut liveness = None;
    for &block in &blocks {
        for operation in cx.block(block).operations().to_vec() {
            if let Some(register) = pick_undef_source(cx, function, operation, &forms) {
                let liveness = liveness.get_or_insert_with(|| compute_liveness(cx, function));
                let live = live_units_before(cx, operation, &liveness[&block].live_out);
                if !live.intersects(&register.units()) {
                    zero(cx, operation, register);
                }
            }
        }
    }
    let mut names: Vec<&[Opcode]> = vec![PARTIAL_REGISTER_UPDATES];
    if policy.features.contains(TuningPOPCNTFalseDeps) {
        names.push(POPCNT);
    }
    if policy.features.contains(TuningLZCNTFalseDeps) {
        names.push(LZCNT_TZCNT);
    }
    for &block in &blocks {
        for operation in cx.block(block).operations().to_vec() {
            let Some((register, preferred)) = partial_update(cx, &names, operation) else {
                continue;
            };
            let distance =
                distance_to_last_write(cx, function, operation, &register.units(), preferred);
            if distance >= preferred {
                continue;
            }
            zero(cx, operation, register);
        }
    }
    Ok(())
}
