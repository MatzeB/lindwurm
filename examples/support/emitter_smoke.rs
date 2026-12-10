//! An emission fixture, not the general strength-reduction driver.
use llparse::llvm_analysis::recurrence::MinMaxKind;
use llparse::llvm_ir::{FunctionId, InstructionId, Module, Opcode, Type, ValueId, ValueKind};
use llparse::llvm_transform::{
    lsr_expand::{ExpansionError, IncrementDirection, InstructionEmitter, RecurrenceRequest},
    x86_default_data_layout,
};
fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn value(m: &Module, f: FunctionId, name: &str) -> ValueId {
    let f = m.function(f).unwrap();
    f.arguments()
        .iter()
        .copied()
        .chain(f.blocks().iter().flat_map(|&b| {
            m.block(b)
                .unwrap()
                .instructions()
                .iter()
                .filter_map(|&i| m.instruction(i).unwrap().result)
        }))
        .find(|&v| m.name_str(v).unwrap() == Some(name))
        .unwrap()
}
fn instruction(m: &Module, v: ValueId) -> InstructionId {
    let ValueKind::Instruction(i) = m.value(v).unwrap().kind else {
        panic!("instruction")
    };
    i
}
pub fn run(module: &mut Module) -> Result<(), ExpansionError> {
    let f = function(module, "arithmetic");
    let a = value(module, f, "a");
    let b = value(module, f, "b");
    let base = value(module, f, "base");
    let next = instruction(module, value(module, f, "next"));
    let header = module.instruction(next)?.parent;
    let end = *module
        .block(*module.function(f)?.blocks().last().unwrap())?
        .instructions()
        .last()
        .unwrap();
    let ret_slot = module.instruction(end)?.operands()[0];
    let replacement = {
        let mut e = InstructionEmitter::new(module, f, x86_default_data_layout())?;
        let sum = e.binary(Opcode::Add, a, b, next)?;
        e.byte_gep(base, sum, next)?;
        let max = e.min_max(MinMaxKind::UMax, &[a, b, sum], next)?;
        let small = e.convert(max, Type::Integer(8), next)?;
        let wide = e.cast(Opcode::ZExt, small, Type::Integer(64), next)?;
        let three = e.integer_constant(64, 3)?;
        let start = e.binary(Opcode::UDiv, wide, three, next)?;
        let counter = e.recurrence(RecurrenceRequest {
            header,
            ty: Type::Integer(64),
            start,
            step: b,
            direction: IncrementDirection::Add,
            increment_before: None,
        })?;
        e.counter_value(&counter, next, true)?;
        e.counter_value(&counter, end, true)?
    };
    module.set_operand(ret_slot, replacement)?;
    let f = function(module, "local_step");
    let loaded = value(module, f, "loaded");
    let start = value(module, f, "start");
    let header = module
        .instruction(instruction(module, value(module, f, "iv")))?
        .parent;
    let latch = module
        .instruction(instruction(module, value(module, f, "next")))?
        .parent;
    let before = *module.block(latch)?.instructions().last().unwrap();
    let end = *module
        .block(*module.function(f)?.blocks().last().unwrap())?
        .instructions()
        .last()
        .unwrap();
    let ret_slot = module.instruction(end)?.operands()[0];
    let replacement = {
        let mut e = InstructionEmitter::new(module, f, x86_default_data_layout())?;
        let two = e.integer_constant(64, 2)?;
        let step = e.binary(Opcode::Shl, loaded, two, before)?;
        let counter = e.recurrence(RecurrenceRequest {
            header,
            ty: Type::Integer(64),
            start,
            step,
            direction: IncrementDirection::Add,
            increment_before: None,
        })?;
        e.counter_value(&counter, end, false)?
    };
    module.set_operand(ret_slot, replacement)?;
    module.verify()?;
    Ok(())
}
