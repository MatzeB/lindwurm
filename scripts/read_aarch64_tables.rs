//! Standalone reader for --check-python. Compile the emitted Rust with the same
//! record types and accessors as the library. Resolve indices before comparing.
#![allow(dead_code, non_upper_case_globals)]
#[path = "../src/aarch64/features.rs"]
mod features;
#[path = "../src/aarch64/instructions.rs"]
mod instructions;
#[path = "../src/aarch64/registers.rs"]
mod registers;
use instructions::{Constraint, OperandKind, OperandSpec};
use registers::*;

fn units(mask: RegisterUnits) -> String {
    mask.0
        .into_iter()
        .rev()
        .map(|n| format!("{n:016x}"))
        .collect()
}

fn constraint(c: Constraint) -> String {
    match c {
        Constraint::Class(v) => format!("RegisterClass {}", v.info().name),
        Constraint::Register(v) => format!("Register {}", v.info().name),
    }
}

fn operand(spec: &OperandSpec) {
    use OperandKind::*;
    print!("  {} ", spec.name.unwrap_or("-"));
    match spec.kind {
        ReadState(i) => println!("ReadState {i}"),
        WriteState(i) => println!("WriteState {i}"),
        ReadRegister {
            index,
            constraint: c,
        } => println!("ReadRegister {index} {}", constraint(c)),
        WriteRegister {
            index,
            constraint: c,
            tied_to,
            early_clobber,
            omissible,
        } => println!(
            "WriteRegister {index} {} {} {early_clobber} {omissible}",
            constraint(c),
            tied_to.map_or(-1, i32::from)
        ),
        Immediate {
            kind,
            bits,
            step,
            signed,
            minimum,
        } => {
            let prefix = match kind {
                instructions::ImmediateKind::Integer => "Immediate",
                instructions::ImmediateKind::Extend => "Extend",
                instructions::ImmediateKind::Low => "Low",
                instructions::ImmediateKind::Float => "FPImmediate",
            };
            println!("{prefix}Operand {bits} {step} {signed} {minimum}");
        }
        Logical { width } => println!("LogicalImmediateOperand {width}"),
        Shift { width, logical } => println!("ShiftOperand {width} {logical}"),
        Page => println!("PageOperand"),
    }
}

fn main() {
    use features::*;
    use instructions::*;
    let (regs, classes, ops) = include!(env!("TABLE_IDS"));
    assert_eq!(
        (regs.len(), classes.len(), ops.len()),
        (REGISTER_COUNT, CLASS_COUNT, INSTRUCTION_COUNT)
    );
    assert_eq!(
        (REGISTERS.len(), CLASSES.len(), INSTRUCTIONS.len()),
        (REGISTER_COUNT, CLASS_COUNT, INSTRUCTION_COUNT)
    );
    assert_eq!(UNIT_NAMES.len(), UNIT_COUNT);
    for set in [IMPLIES, CPU_FEATURES] {
        for row in set {
            println!("{} {:?}", row.name, row.features);
        }
    }
    println!("units {:?} {}", UNIT_NAMES, units(FP_UNITS));
    println!("indices {:?}", SUBREG_INDEX_NAMES);
    println!(
        "D {:?}",
        D_REGISTERS
            .iter()
            .map(|r| r.info().name)
            .collect::<Vec<_>>()
    );
    for (index, r) in regs.iter().enumerate() {
        assert_eq!(index, r.index());
        let v = r.info();
        print!(
            "{} {} {} {} {}",
            v.name,
            v.asm_name,
            units(v.units),
            v.encoding,
            v.dwarf.map_or(-1, i32::from)
        );
        for (part, child) in v.sub_registers {
            print!(" {}={}", part.name(), child.info().name);
        }
        println!();
    }
    for c in classes {
        let v = c.info();
        println!(
            "{} {} {} {} {} {:?}",
            v.name,
            v.size_bits,
            v.alignment,
            v.allocatable,
            units(v.units),
            v.members.iter().map(|r| r.info().name).collect::<Vec<_>>()
        );
    }
    for (index, op) in ops.iter().enumerate() {
        assert_eq!(index, op.index());
        let v = op.info();
        println!(
            "{} {:?} {:?} {} {} {} {} {}",
            v.name,
            v.asm,
            v.flow,
            v.pure,
            v.may_load,
            v.may_store,
            v.side_effects,
            v.schedule_class
        );
        for field in v.properties() {
            println!("  {} {:?}", field.name, field.kind);
        }
        for spec in v.operands() {
            operand(spec);
        }
    }
}
