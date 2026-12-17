//! Zero the registers a caller may see after a return (Python's `x86/zero_call_used_regs.py`):
//! clang's `-fzero-call-used-regs=KIND`, the function attribute `"zero-call-used-regs"="KIND"`
//! (`X86Policy::zero_call_used_regs`).
//!
//! [`x86_zero_call_used_registers`] runs after register allocation, frame lowering and block
//! layout. In front of every return and tail call it zeroes the registers LLVM's
//! `PEI::insertZeroCallUsedRegs()` picks:
//!
//! - the general-purpose registers (`gpr` kinds) or those and the vector registers (the
//!   others) that the convention lets a callee change, not RSP, RBP and the callee-saved ones;
//! - of those, with `used`, the ones an operation of the function reads or writes (a call's
//!   clobbers do not count, as LLVM counts no implicit operand); with `arg`, the argument
//!   registers, and with both the arguments the function receives;
//! - less every register a return or tail call of the function passes on: return values, a
//!   tail call's arguments and target.
//!
//! `xorl %eax, %eax` zeroes RAX, `xorps %xmm0, %xmm0` (`vxorps` with AVX) XMM0; where the exit
//! reads the flags, `movl $0` zeroes without touching them. x87 and AVX-512 mask registers,
//! which `used` and `all` would include where the function uses them, are refused.
use crate::ir::{OperationId, ValueId};
use crate::mir::{Context, FunctionProperty, MIFunction, Type};
use crate::x86::access::value_of_operand;
use crate::x86::builder::MachineBuilder;
use crate::x86::extension_analysis::opcode_of;
use crate::x86::features::{FeatureAVX512, FeatureEGPR};
use crate::x86::instructions::{AVX512_128_SET0, ControlFlow, MOV32r0, MOV32ri, V_SET0};
use crate::x86::policy::X86Policy;
use crate::x86::regalloc::support::assigned_register;
use crate::x86::registers::*;

/// The caller-saved GPRs of every x86-64 CPU, in register order.
const LEGACY_GPRS: [Register; 9] = [R_RAX, R_RCX, R_RDX, R_RSI, R_RDI, R_R8, R_R9, R_R10, R_R11];

/// RSP and the registers a C callee saves (Python's `GR_CALLEE_SAVED`).
const GR_CALLEE_SAVED: [Register; 7] = [R_RSP, R_RBX, R_RBP, R_R12, R_R13, R_R14, R_R15];

/// The C convention's integer argument registers (Python's `GR_PARAMETER_REGS`).
const GR_PARAMETER_REGS: [Register; 6] = [R_RDI, R_RSI, R_RDX, R_RCX, R_R8, R_R9];

pub fn x86_zero_call_used_registers(
    cx: &mut Context,
    function: &MIFunction,
    policy: &X86Policy,
) -> Result<(), String> {
    if !function
        .properties
        .contains(&FunctionProperty::RegistersAssigned)
    {
        return Err("zero-call-used-regs runs after register allocation".into());
    }
    let kind = policy.zero_call_used_regs.as_str();
    if kind == "skip" {
        return Ok(());
    }
    let exits: Vec<OperationId> = function
        .blocks(cx)
        .iter()
        .flat_map(|&block| cx.block(block).operations().to_vec())
        .filter(|&operation| {
            opcode_of(cx, operation).is_some_and(|op| op.info().control_flow == ControlFlow::Exit)
        })
        .collect();
    if exits.is_empty() {
        return Ok(());
    }
    let registers = registers_to_zero(cx, function, kind, policy, &exits)?;
    for &exit in &exits {
        let flags =
            cx.operation(exit).operands().iter().any(|&operand| {
                assigned_register(cx, value_of_operand(cx, operand)) == Some(R_EFLAGS)
            });
        for &register in &registers {
            zero(cx, exit, register, flags);
        }
    }
    Ok(())
}

fn units(registers: impl IntoIterator<Item = Option<Register>>) -> RegisterUnits {
    let mut units = RegisterUnits::EMPTY;
    for register in registers.into_iter().flatten() {
        units.insert(&register.units());
    }
    units
}

fn registers_to_zero(
    cx: &Context,
    function: &MIFunction,
    kind: &str,
    policy: &X86Policy,
    exits: &[OperationId],
) -> Result<Vec<Register>, String> {
    let only_used = kind.starts_with("used");
    let only_gpr = kind.contains("gpr");
    let only_arg = kind.ends_with("arg");
    let callee_saved = units(GR_CALLEE_SAVED.map(Some));
    // R16 to R31 only where APX gives them.
    let general: Vec<Register> = if policy.features.contains(FeatureEGPR) {
        CLS_GR64.members().collect()
    } else {
        LEGACY_GPRS.to_vec()
    };
    let mut candidates: Vec<Register> = general
        .into_iter()
        .filter(|register| !register.units().intersects(&callee_saved) && *register != R_RIP)
        .collect();
    if !only_gpr {
        let vectors = if policy.features.contains(FeatureAVX512) {
            CLS_VR128X
        } else {
            CLS_VR128
        };
        candidates.extend(vectors.members());
    }
    let used = if only_used {
        used_units(cx, function)
    } else {
        RegisterUnits::EMPTY
    };
    let arguments = if only_used {
        let entry = function.entry(cx).expect("an entry block");
        units(
            cx.block(entry)
                .arguments()
                .iter()
                .map(|&a| assigned_register(cx, a)),
        )
    } else {
        units(
            GR_PARAMETER_REGS
                .iter()
                .copied()
                .chain(CLS_VR128.members().take(8))
                .map(Some),
        )
    };
    let mut passed = RegisterUnits::EMPTY;
    for &exit in exits {
        let mut values: Vec<ValueId> = cx
            .operation(exit)
            .operands()
            .iter()
            .map(|&operand| value_of_operand(cx, operand))
            .collect();
        let block = cx.operation(exit).block.expect("a placed exit");
        for &edge in cx.block(block).outgoing() {
            values.extend(
                cx.edge(edge)
                    .operands()
                    .iter()
                    .map(|&operand| value_of_operand(cx, operand))
                    // The callee writes a tail call's result.
                    .filter(|&value| crate::x86::access::owner_of(cx, value) != Some(exit)),
            );
        }
        passed.insert(&units(values.iter().map(|&v| assigned_register(cx, v))));
    }
    // LLVM zeroes the x87 stack (eight `fldz` and `fstp %st(0)`) and the mask registers too where
    // they are to be zeroed: under `all`, and under `used` where the function uses them.
    let special = units(CLS_RFP80.members().chain(CLS_VK64.members()).map(Some));
    if kind == "all" || (kind == "used" && used.intersects(&special)) {
        return Err(format!(
            "@{}: zero-call-used-regs={kind} of x87 or mask registers is not supported",
            function.name.escaped()
        ));
    }
    Ok(candidates
        .into_iter()
        .filter(|register| {
            let register_units = register.units();
            (!only_used || register_units.intersects(&used))
                && (!only_arg || register_units.intersects(&arguments))
                && !register_units.intersects(&passed)
        })
        .collect())
}

/// The registers of the values the function's operations define or its blocks receive, the
/// arguments among them: in SSA, every register an operation reads holds one of those.
fn used_units(cx: &Context, function: &MIFunction) -> RegisterUnits {
    let mut values: Vec<ValueId> = Vec::new();
    for &block in function.blocks(cx) {
        // The empty exit block receives the return values, including those
        // defined by a tail call beyond this function's own register uses.
        if cx.block(block).operations().is_empty() {
            continue;
        }
        values.extend_from_slice(cx.block(block).arguments());
        for &operation in cx.block(block).operations() {
            if !opcode_of(cx, operation)
                .is_some_and(|op| op.info().control_flow == ControlFlow::Exit)
            {
                values.extend_from_slice(cx.operation(operation).results());
            }
        }
    }
    units(values.iter().map(|&v| assigned_register(cx, v)))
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

/// Zero `register` in front of `exit`; without touching the flags where `flags` says the exit
/// reads them.
fn zero(cx: &mut Context, exit: OperationId, register: Register, flags: bool) {
    let block = cx.operation(exit).block.expect("a placed exit");
    if CLS_GR64.contains(register) {
        let builder = if flags {
            MachineBuilder::new(MOV32ri, block).imm("src", 0)
        } else {
            MachineBuilder::new(MOV32r0, block)
        };
        let built = builder.before(exit).build(cx).expect("a zero");
        assign(cx, built.result("dst"), register, None);
        return;
    }
    let opcode = if CLS_VR128.contains(register) {
        V_SET0
    } else {
        AVX512_128_SET0
    };
    let built = MachineBuilder::new(opcode, block)
        .before(exit)
        .build(cx)
        .expect("a zero");
    assign(
        cx,
        built.result("dst"),
        register,
        (opcode == AVX512_128_SET0).then_some(CLS_VR128X),
    );
}
