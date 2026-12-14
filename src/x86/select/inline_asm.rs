//! A call of inline assembly as `INLINEASM` (Python `_isel_inline_asm.py`).
//!
//! LLVM numbers the constraints outputs first: each direct output is a result of the call, a
//! struct of them where there are several; an indirect one, as `=*m`, and every input take the
//! call's arguments in order. Inputs are registers, fixed or of a class, immediates where the
//! constraint allows one and the value is a constant, or memory where the argument is its
//! address. An input tied to an output shares the output's register. An early-clobber output
//! (`=&r`) is written before the inputs are read. The operation takes the call's state and makes
//! one, whether or not the assembly has side effects: it stays where the program has it.

use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::generic::GenericOp;
use crate::mir::{ClassConstraint, DataValue, FixedRegister, LlvmType, Type};
use crate::x86::available_registers::missing_register_units;
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::{FeatureEGPR, Features};
use crate::x86::inline_asm::{Constraint, parse_constraints};
use crate::x86::instructions::{
    INLINEASM, INLINEASM_BR, MOV64toPQIrr, MOVDI2PDIrr, MOVPDI2DIrr, MOVPQIto64rr, Opcode, SHL32ri,
    SHR32ri,
};
use crate::x86::operands::{AsmOperand, AsmOperandKind, AsmOperands, PropValue};
use crate::x86::registers::{
    CLS_GR64, CLS_VR128, CLS_VR128X, CLS_VR256, CLS_VR256X, CLS_VR512, Register, RegisterClass,
    SubRegIndex, sub_8bit, sub_8bit_hi, sub_16bit, sub_32bit,
};

fn bits_of(ty: &LlvmType) -> Result<u32> {
    match ty {
        LlvmType::Integer(1) => Ok(8),
        LlvmType::Integer(bits @ (8 | 16 | 32 | 64)) => Ok(*bits),
        LlvmType::Pointer { .. } | LlvmType::Double => Ok(64),
        LlvmType::Float => Ok(32),
        other => match vector_bits(other) {
            0 => Err(format!("inline asm operand of type {other}")),
            bits => Ok(bits),
        },
    }
}

/// The width of a vector one vector register holds whole, 0 for other types.
fn vector_bits(ty: &LlvmType) -> u32 {
    let LlvmType::Vector {
        count,
        scalable: false,
        element,
    } = ty
    else {
        return 0;
    };
    let lane = match **element {
        LlvmType::Float => 32,
        LlvmType::Double => 64,
        LlvmType::Half | LlvmType::BFloat => 16,
        LlvmType::Integer(bits) if [8, 16, 32, 64].contains(&bits) => bits,
        LlvmType::Pointer { address_space: 0 } => 64,
        _ => return 0,
    };
    match u64::from(lane) * count {
        bits @ (128 | 256 | 512) => bits as u32,
        _ => 0,
    }
}

/// A float, double or vector that fits one vector register.
fn is_vector(ty: &LlvmType) -> bool {
    matches!(ty, LlvmType::Float | LlvmType::Double) || vector_bits(ty) != 0
}

/// A float or double in a general-purpose register, moved there and back around the template.
fn gpr_float(ty: &LlvmType) -> Result<bool> {
    if matches!(ty, LlvmType::Vector { .. }) {
        return Err(format!(
            "inline asm vector of type {ty} in a general register"
        ));
    }
    Ok(matches!(ty, LlvmType::Float | LlvmType::Double))
}

fn width_sub_register(bits: u32) -> Option<SubRegIndex> {
    match bits {
        8 => Some(sub_8bit),
        16 => Some(sub_16bit),
        32 => Some(sub_32bit),
        _ => None,
    }
}

/// The 64-bit register around a general-purpose register `{eax}` names, and the part of it;
/// vector registers are as they are.
fn full_register(register: Register) -> (Register, Option<SubRegIndex>) {
    for full in CLS_GR64.members() {
        if full == register {
            return (full, None);
        }
        for index in [sub_32bit, sub_16bit, sub_8bit, sub_8bit_hi] {
            if full.recursive_sub_register(index) == Some(register) {
                return (full, Some(index));
            }
        }
    }
    (register, None)
}

/// Refuse a register named for an operand that the target does not have, as llc does for vector
/// and mask registers. It takes R16 to R31 without EGPR too; nothing here can hold a value in one,
/// with it or without. A clobber may name any register, for both.
fn check_named_register(features: &Features, register: Register) -> Result<()> {
    let name = register.info().asm_name;
    if register
        .units()
        .intersects(&missing_register_units(features))
    {
        return Err(format!(
            "inline asm register {name}, which the target does not have"
        ));
    }
    let mut legacy = features.clone();
    legacy.remove(FeatureEGPR);
    if register
        .units()
        .intersects(&missing_register_units(&legacy))
    {
        return Err(format!("inline asm register {name}"));
    }
    Ok(())
}

fn fixed(register: Register, ty: &LlvmType) -> Result<FixedRegister> {
    let bits = bits_of(ty)?;
    let (full, mut index) = full_register(register);
    if CLS_GR64.contains(full) {
        // Diagnose a vector in a general-purpose register before allocation.
        gpr_float(ty)?;
        if index != Some(sub_8bit_hi) || *ty != LlvmType::Integer(8) {
            index = width_sub_register(bits);
        }
    } else {
        // LLVM selects the width of a general-purpose register from the operand type. The XMM,
        // YMM and ZMM spellings, however, each require their own vector width.
        let expected = match bits {
            256 => CLS_VR256X,
            512 => CLS_VR512,
            _ => CLS_VR128X,
        };
        if !expected.contains(full) || bits < 32 {
            return Err(format!(
                "inline asm register {} for a {bits}-bit value",
                full.info().asm_name
            ));
        }
    }
    Ok(FixedRegister {
        register: full,
        subregister: index,
        early_clobber: false,
    })
}

fn register_class(constraint: &Constraint, ty: &LlvmType) -> Result<RegisterClass> {
    if is_vector(ty) && constraint.allows_vector() {
        return Ok(match vector_bits(ty) {
            256 => CLS_VR256,
            512 => CLS_VR512,
            _ => CLS_VR128,
        });
    }
    if constraint.allows_register() {
        return Ok(CLS_GR64);
    }
    Err(format!(
        "inline asm constraint '{}' for a value of type {ty}",
        constraint.codes
    ))
}

/// An input made once the operation exists ([`Selector::register_input`]).
enum Deferred {
    /// An `i1`, zero-extended to the whole register.
    Boolean(ValueId),
    /// A float or double in a general-purpose register, or an integer in an XMM one, moved there by
    /// the opcode.
    Move(Opcode, ValueId),
    /// A byte in a high-byte register, shifted to its place in the enclosing one: transfers to a
    /// fixed register copy all of it, and no `movb` to AH can read a register that needs REX.
    HighByte(ValueId),
    /// An integer zero-extended from the first width to the second, for a wider tied register.
    Extended(ValueId, u32, u32),
}

/// Whether a register constraint is a general-purpose register or their class.
fn uses_gpr(constraint: &Type) -> bool {
    match constraint {
        Type::Register(fixed) => CLS_GR64.contains(fixed.register),
        Type::Class(class) => class.class == CLS_GR64,
        _ => false,
    }
}

/// Whether a register constraint is a high-byte register.
fn is_high_byte(constraint: &Type) -> bool {
    matches!(constraint, Type::Register(fixed) if fixed.subregister == Some(sub_8bit_hi))
}

/// Whether a register constraint is a named XMM register for an integer or a pointer.
fn is_integer_in_xmm(constraint: &Type, ty: &LlvmType) -> bool {
    matches!(constraint, Type::Register(fixed) if CLS_VR128X.contains(fixed.register))
        && !is_vector(ty)
}

/// The instruction behind the template that takes an output out of its register, if it needs one
/// (Python `_output_move`).
fn output_move(constraint: &Type, ty: &LlvmType) -> Result<Option<Opcode>> {
    if uses_gpr(constraint) && gpr_float(ty)? {
        return Ok(Some(if *ty == LlvmType::Float {
            MOVDI2PDIrr
        } else {
            MOV64toPQIrr
        }));
    }
    if is_high_byte(constraint) {
        return Ok(Some(SHR32ri));
    }
    if is_integer_in_xmm(constraint, ty) {
        return Ok(Some(if bits_of(ty)? == 32 {
            MOVPDI2DIrr
        } else {
            MOVPQIto64rr
        }));
    }
    Ok(None)
}

fn result_constraint(constraint: &Constraint, ty: &LlvmType) -> Result<Type> {
    let bits = bits_of(ty)?;
    if let Some(register) = constraint.register {
        return Ok(Type::Register(FixedRegister {
            early_clobber: constraint.early_clobber,
            ..fixed(register, ty)?
        }));
    }
    let class = register_class(constraint, ty)?;
    let mut result = ClassConstraint::new(class);
    result.early_clobber = constraint.early_clobber;
    if class == CLS_GR64 {
        result.subregister = width_sub_register(bits);
    }
    Ok(Type::Class(result))
}

fn operand_constraint(constraint: &Constraint, ty: &LlvmType) -> Result<Type> {
    let bits = bits_of(ty)?;
    if let Some(register) = constraint.register {
        return Ok(Type::Register(fixed(register, ty)?));
    }
    let class = register_class(constraint, ty)?;
    let mut operand = ClassConstraint::new(class);
    if class == CLS_GR64 {
        operand.subregister = width_sub_register(bits);
    }
    Ok(Type::Class(operand))
}

impl Selector<'_> {
    /// A register input: a byte for a high-byte register is shifted there, an `i1` is zero-extended
    /// to the whole register, and a float or double in a general-purpose register or an integer in
    /// an XMM one is moved there bitwise, which the caller does once the operation exists
    /// (`deferred`, Python's `_register_input`).
    fn register_input(
        &self,
        argument: ValueId,
        ty: &LlvmType,
        constraint: &Type,
        deferred: &mut Vec<Deferred>,
    ) -> Result<Input> {
        if is_high_byte(constraint) {
            deferred.push(Deferred::HighByte(argument));
            return Ok(Input::Empty);
        }
        if *ty == LlvmType::Integer(1) {
            deferred.push(Deferred::Boolean(argument));
            return Ok(Input::Empty);
        }
        if uses_gpr(constraint) && gpr_float(ty)? {
            let opcode = if *ty == LlvmType::Float {
                MOVPDI2DIrr
            } else {
                MOVPQIto64rr
            };
            deferred.push(Deferred::Move(opcode, argument));
            return Ok(Input::Empty);
        }
        if is_integer_in_xmm(constraint, ty) {
            let opcode = if bits_of(ty)? == 32 {
                MOVDI2PDIrr
            } else {
                MOV64toPQIrr
            };
            deferred.push(Deferred::Move(opcode, argument));
            return Ok(Input::Empty);
        }
        Ok(self.input_of(argument))
    }

    /// An input in the register of the output `output` of type `result` (Python's `_tied_input`):
    /// its constraint and value. Where the widths differ, the result gets the register of the wider
    /// one.
    fn tied_input(
        &self,
        argument: ValueId,
        ty: &LlvmType,
        output: &AsmOperand,
        result: &mut Type,
        deferred: &mut Vec<Deferred>,
    ) -> Result<(Type, Input)> {
        let bits = bits_of(ty)?;
        if bits != output.bits {
            if !uses_gpr(result)
                || !matches!(ty, LlvmType::Integer(_) | LlvmType::Pointer { .. })
                || is_high_byte(result)
                || output.bits > 64
            {
                return Err("inline asm tied registers have different widths".into());
            }
            // The tie holds the whole input even if the result only names its low part. A q
            // modifier can read the high half in the template. LLVM prints both operands at the
            // output width by default.
            let width = width_sub_register(bits.max(output.bits));
            match result {
                Type::Register(fixed) => fixed.subregister = width,
                Type::Class(class) => class.subregister = width,
                _ => {}
            }
        }
        let constraint = match &*result {
            Type::Register(fixed) => Type::Register(FixedRegister {
                early_clobber: false,
                ..*fixed
            }),
            Type::Class(class) => {
                let mut operand = ClassConstraint::new(class.class);
                operand.subregister = class.subregister;
                Type::Class(operand)
            }
            _ => return Err("an output without a register constraint".into()),
        };
        let input = if bits < output.bits {
            let from_bits = if *ty == LlvmType::Integer(1) { 1 } else { bits };
            deferred.push(Deferred::Extended(argument, from_bits, output.bits.max(32)));
            Input::Empty
        } else {
            self.register_input(argument, ty, &constraint, deferred)?
        };
        Ok((constraint, input))
    }

    /// A byte shifted to or from the high-byte position of its register (Python's
    /// `_shift_high_byte`).
    fn shift_high_byte(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        value: ValueId,
    ) -> Result<ValueId> {
        let input = self.input_of(value);
        Ok(self
            .build(
                MachineBuilder::new(opcode, block)
                    .imm("src2", 8)
                    .reg("src1", input),
            )?
            .result("dst"))
    }

    /// A symbol or block label, with a constant addend where permitted: for a block label only
    /// with `allow_block_offset`.
    fn symbolic_immediate(
        &self,
        value: ValueId,
        bits: u32,
        allow_block_offset: bool,
    ) -> Option<AsmOperand> {
        let mut value = value;
        if bits == 64 && matchers::matches(self.cx, value, &[GenericOp::Ptrtoint]) {
            let op = matchers::defining_op(self.cx, value)?;
            let [input] = matchers::data_inputs(self.cx, op)[..] else {
                return None;
            };
            value = input;
        }
        let mut offset = 0i64;
        while matchers::matches(self.cx, value, &[GenericOp::PtrAdd]) {
            let op = matchers::defining_op(self.cx, value)?;
            let [base, addend] = matchers::data_inputs(self.cx, op)[..] else {
                return None;
            };
            let amount = i64::try_from(matchers::int_constant(self.cx, addend)?).ok()?;
            offset += amount;
            value = base;
        }
        let symbol = if let Some(name) = matchers::global_symbol(self.cx, value) {
            name.clone()
        } else {
            if offset != 0 && !allow_block_offset {
                return None;
            }
            let source = matchers::source(self.cx, value)?;
            let Some(DataValue::String(text)) = source.attributes.get("constant") else {
                return None;
            };
            text.to_text()
                .trim()
                .strip_prefix("ptr ")
                .filter(|t| t.starts_with("blockaddress("))?
                .into()
        };
        let mut entry = AsmOperand::new(AsmOperandKind::Symbol, offset, bits);
        entry.symbol = Some(symbol);
        Some(entry)
    }

    pub(super) fn select_inline_asm_state(&mut self, call: OperationId) -> Result<Selected> {
        Ok(self.select_inline_asm(call, false)?.0)
    }

    pub(super) fn select_inline_asm_value(&mut self, call: OperationId) -> Result<Selected> {
        match self.select_inline_asm(call, false)?.1 {
            Some(value) => Ok(Selected::Value(value)),
            None => Err("an inline asm without a value was asked for one".into()),
        }
    }

    /// The width of the memory an indirect operand names, from its `elementtype`, which only
    /// matters to a modifier-less register print.
    fn element_bits(&self, call: OperationId, position: usize) -> u32 {
        let Some(view) = matchers::call_view(self.cx, call) else {
            return 64;
        };
        for attribute in view
            .argument_attributes
            .get(position)
            .map(Vec::as_slice)
            .unwrap_or(&[])
        {
            let DataValue::Constructor(_, fields) = attribute else {
                continue;
            };
            let field = |name: &str| fields.iter().find(|(k, _)| k == name).map(|(_, v)| v);
            if field("name") == Some(&DataValue::String("elementtype".into()))
                && let Some(DataValue::Type(Type::Llvm(text))) = field("argument")
            {
                return bits_of(&LlvmType::from_mir_text(text)).unwrap_or(64);
            }
        }
        64
    }

    /// The state after the assembly, and its result where it has one output; several are the
    /// parts of the call's struct. With `branch`, `INLINEASM_BR` for a `callbr`, whose edges its
    /// caller adds.
    fn select_inline_asm(
        &mut self,
        call: OperationId,
        branch: bool,
    ) -> Result<(Selected, Option<ValueId>)> {
        if let Some(&state) = self.state_map.get(&call) {
            let result = matchers::call_view(self.cx, call).and(
                self.cx
                    .operation(call)
                    .results()
                    .iter()
                    .copied()
                    .find(|&r| self.cx.value(r).ty != Type::State),
            );
            return Ok((state, result.and_then(|r| self.value_map.get(&r).copied())));
        }
        let record = matchers::asm_record(self.cx, call)
            .ok_or("an inline asm without its record")?
            .clone();
        if record.can_unwind {
            return Err("inline asm that may unwind".into());
        }
        let constraints = parse_constraints(
            crate::llvm_ir::keywords::decode_keyword(
                &record.constraints,
                "inline asm constraint string",
            )
            .map_err(|error| error.to_string())?,
        )?;
        let direct_outputs = constraints
            .operands
            .iter()
            .filter(|c| c.output && !c.indirect)
            .count();
        let arguments = matchers::call_arguments(self.cx, call);
        let view = matchers::call_view(self.cx, call).ok_or("an inline asm without its record")?;
        let Type::Llvm(text) = view.function_type else {
            return Err("an inline asm without its function type".into());
        };
        let LlvmType::Function {
            result: return_type,
            ..
        } = LlvmType::from_mir_text(text)
        else {
            return Err("an inline asm without its function type".into());
        };
        let return_type = return_type.resolved().into_owned();
        let output_types: Vec<LlvmType> = match direct_outputs {
            0 => Vec::new(),
            1 => vec![return_type],
            count => match &return_type {
                LlvmType::Struct { fields, .. } if fields.len() == count => fields.clone(),
                _ => return Err("inline asm outputs do not match its result type".into()),
            },
        };
        let block = self.parent(call);
        let state_input = self.state_input(call);

        // The operands and results after the state, as constraints, to build the operation.
        let opcode = if branch { INLINEASM_BR } else { INLINEASM };
        let mut builder = MachineBuilder::new(opcode, block)
            .state(Input::Later(state_input))
            .value(
                "template",
                PropValue::Template(record.asm_string.as_slice().into()),
            )
            .value("clobbers", PropValue::Clobbers(constraints.clobbers));
        let mut entries: Vec<AsmOperand> = Vec::new();
        let mut ties: Vec<(i64, i64)> = Vec::new();
        let mut result_types: Vec<Type> = Vec::new();
        let mut operand_count = 0i64;
        // The operands in named registers.
        let mut fixed_inputs: Vec<(i64, Register)> = Vec::new();
        let mut outputs = output_types.iter();
        let mut inputs = arguments.iter().copied().enumerate();
        let mut deferred: Vec<Deferred> = Vec::new();
        let mut output_moves: Vec<(usize, Opcode)> = Vec::new();
        // The indirect destinations' edges follow the default one.
        let call_block = self.cx.operation(call).block.expect("a placed call");
        let mut labels = 1..if branch {
            self.cx.block(call_block).outgoing().len()
        } else {
            1
        };
        for constraint in &constraints.operands {
            if constraint.label {
                let edge_index = labels
                    .next()
                    .ok_or("inline asm label without a destination")?;
                entries.push(AsmOperand::new(AsmOperandKind::Label, edge_index as i64, 0));
                continue;
            }
            if let Some(register) = constraint.register {
                check_named_register(&self.policy.features, register)?;
            }
            if constraint.output && !constraint.indirect {
                let ty = outputs.next().ok_or("fewer output types than outputs")?;
                let (constraint_type, kind) = if constraint.condition.is_none() {
                    (result_constraint(constraint, ty)?, AsmOperandKind::Result)
                } else {
                    if !matches!(ty, LlvmType::Integer(_)) {
                        return Err("inline asm flag output requires an integer".into());
                    }
                    let mut result = ClassConstraint::new(CLS_GR64);
                    result.subregister = width_sub_register(bits_of(ty)?);
                    (Type::Class(result), AsmOperandKind::FlagOutput)
                };
                let after = output_move(&constraint_type, ty)?;
                if branch && (kind == AsmOperandKind::FlagOutput || after.is_some()) {
                    return Err("asm goto output that needs code behind it".into());
                }
                if let Some(opcode) = after {
                    output_moves.push((result_types.len(), opcode));
                }
                result_types.push(constraint_type);
                let index = result_types.len() as i64;
                let mut entry = AsmOperand::new(kind, index, bits_of(ty)?);
                entry.condition = constraint.condition;
                entries.push(entry);
                continue;
            }
            let (position, argument) = inputs.next().ok_or("fewer arguments than inputs")?;
            let ty = matchers::value_type(self.cx, argument);
            if constraint.indirect {
                if constraint.register.is_some() {
                    return Err("inline asm indirect named register constraint".into());
                }
                if !constraint.codes.is_empty() && !constraint.allows_memory() {
                    return Err(format!("inline asm constraint *{}", constraint.codes));
                }
                operand_count += 1;
                builder = builder.extra_operand(
                    Type::Class(ClassConstraint::new(CLS_GR64)),
                    self.input_of(argument),
                );
                let bits = self.element_bits(call, position);
                entries.push(AsmOperand::new(AsmOperandKind::Memory, operand_count, bits));
                continue;
            }
            if let Some(tied) = constraint.tied {
                let output = entries
                    .get(tied)
                    .ok_or("inline asm input tied to a later operand")?
                    .clone();
                match output.kind {
                    // The same memory, which holds the input's value, as LLVM has it.
                    AsmOperandKind::Memory => entries.push(output),
                    AsmOperandKind::Result => {
                        operand_count += 1;
                        let (operand_type, input) = self.tied_input(
                            argument,
                            &ty,
                            &output,
                            &mut result_types[output.index as usize - 1],
                            &mut deferred,
                        )?;
                        match &result_types[output.index as usize - 1] {
                            Type::Register(fixed) => {
                                if fixed.early_clobber {
                                    if ties.iter().any(|&(_, result)| result == output.index) {
                                        return Err(
                                            "multiple inputs tied to a named early-clobber \
                                                    output"
                                                .into(),
                                        );
                                    }
                                    ties.push((operand_count, output.index));
                                }
                                fixed_inputs.push((operand_count, fixed.register));
                            }
                            _ => ties.push((operand_count, output.index)),
                        }
                        builder = builder.extra_operand(operand_type, input);
                        entries.push(AsmOperand::new(
                            AsmOperandKind::Operand,
                            operand_count,
                            output.bits,
                        ));
                    }
                    _ => return Err("inline asm input tied to a non-register output".into()),
                }
                continue;
            }
            if constraint.symbolic {
                let symbol = self
                    .symbolic_immediate(argument, bits_of(&ty)?, false)
                    .ok_or("inline asm constraint ^Ws requires a symbol or block label")?;
                entries.push(symbol);
                continue;
            }
            if constraint.allows_immediate() {
                if let Some(value) = matchers::int_constant(self.cx, argument).cloned() {
                    let index =
                        i64::try_from(&value).map_err(|_| "an immediate that does not fit")?;
                    entries.push(AsmOperand::new(
                        AsmOperandKind::Immediate,
                        index,
                        bits_of(&ty)?,
                    ));
                    continue;
                }
                if constraint.codes.contains('i') {
                    if matchers::is_null_pointer(self.cx, argument) {
                        entries.push(AsmOperand::new(AsmOperandKind::Immediate, 0, bits_of(&ty)?));
                        continue;
                    }
                    if let Some(symbol) = self.symbolic_immediate(argument, bits_of(&ty)?, true) {
                        entries.push(symbol);
                        continue;
                    }
                }
            }
            if constraint.codes.contains('p') {
                if !matches!(ty, LlvmType::Pointer { .. } | LlvmType::Integer(64)) {
                    return Err("inline asm address operand requires a pointer-sized value".into());
                }
                operand_count += 1;
                builder = builder.extra_operand(
                    Type::Class(ClassConstraint::new(CLS_GR64)),
                    self.input_of(argument),
                );
                entries.push(AsmOperand::new(AsmOperandKind::Address, operand_count, 64));
                continue;
            }
            if constraint.register.is_none()
                && !(constraint.allows_register() || constraint.allows_vector())
            {
                // A memory operand of a value, which would need a slot to hold it.
                return Err(format!("inline asm constraint '{}'", constraint.codes));
            }
            let constraint_type = operand_constraint(constraint, &ty)?;
            operand_count += 1;
            let input = self.register_input(argument, &ty, &constraint_type, &mut deferred)?;
            if let Type::Register(fixed) = &constraint_type {
                fixed_inputs.push((operand_count, fixed.register));
            }
            builder = builder.extra_operand(constraint_type, input);
            entries.push(AsmOperand::new(
                AsmOperandKind::Operand,
                operand_count,
                bits_of(&ty)?,
            ));
        }
        if labels.next().is_some() {
            return Err("asm goto destination without a label constraint".into());
        }
        for (index, ty) in result_types.iter().enumerate() {
            let Type::Register(output) = ty else { continue };
            if !output.early_clobber {
                continue;
            }
            let tied = ties
                .iter()
                .find(|&&(_, result)| result == index as i64 + 1)
                .map(|&(operand, _)| operand);
            if fixed_inputs.iter().any(|&(operand, register)| {
                Some(operand) != tied && register.units().intersects(&output.register.units())
            }) {
                return Err("named early-clobber output overlaps an untied named input".into());
            }
        }
        // A wider input tied to a result has widened it.
        for (index, ty) in result_types.into_iter().enumerate() {
            builder = builder.extra_result(&format!("asm{}", index + 1), ty);
        }
        builder = builder.value(
            "asm",
            PropValue::Asm(AsmOperands {
                entries,
                ties,
                intel_dialect: record.intel_dialect,
            }),
        );
        let built = self.build(builder)?;
        let mut results: Vec<ValueId> = self.cx.operation(built.op).results()[1..].to_vec();
        // Python moves an output out of its register as it adds the result.
        for (index, opcode) in output_moves {
            results[index] = if opcode == SHR32ri {
                self.shift_high_byte(block, opcode, results[index])?
            } else {
                self.register_move(block, opcode, results[index])?
            };
        }
        // Python extends, shifts or moves an input as it adds the operand, after making the
        // operation.
        for (&operand, input) in built.empty.iter().zip(deferred) {
            let value = match input {
                Deferred::Boolean(argument) => self.zero_extended_to(block, argument, 1, 64)?,
                Deferred::Move(opcode, argument) => self.register_move(block, opcode, argument)?,
                Deferred::HighByte(argument) => self.shift_high_byte(block, SHL32ri, argument)?,
                Deferred::Extended(argument, from_bits, to_bits) => {
                    self.extended(block, argument, from_bits, to_bits, false)?
                }
            };
            self.cx.set_operand(operand, Some(value));
        }

        let state = Selected::Value(built.state().expect("an inline asm's state"));
        self.map_state(call, state);
        if results.len() > 1 {
            let source = matchers::result_value(self.cx, call);
            self.aggregate_parts.insert(source, results);
            return Ok((state, None));
        }
        if let Some(&result) = results.first() {
            let source = matchers::result_value(self.cx, call);
            self.map_value(source, result);
            return Ok((state, Some(result)));
        }
        Ok((state, None))
    }

    /// A `callbr`: `INLINEASM_BR` with an edge to each destination, in the call's order, all of
    /// them passed the state behind the template.
    pub(super) fn select_asm_goto(&mut self, call: OperationId) -> Result<Selected> {
        if let Some(&known) = self.state_map.get(&call) {
            return Ok(known);
        }
        let (state, _result) = self.select_inline_asm(call, true)?;
        let Selected::Value(state_value) = state else {
            return Err("an asm goto makes a state".into());
        };
        let source_block = self.cx.operation(call).block.expect("a placed call");
        let block = self.parent(call);
        for edge in self.cx.block(source_block).outgoing().to_vec() {
            let dest = self.cx.edge(edge).dest;
            let values = self.edge_values(source_block, dest)?;
            self.jump_target_with(source_block, dest, None, state_value, &values)?;
        }
        crate::mir::copy_successor_probabilities(self.cx, source_block, block);
        let terminator = self
            .cx
            .block(block)
            .terminator()
            .ok_or("an asm goto without its terminator")?;
        self.asm_gotos.push(terminator);
        Ok(state)
    }

    pub(super) fn asm_goto_value(&mut self, call: OperationId) -> Result<Selected> {
        self.select_asm_goto(call)?;
        let result = matchers::result_value(self.cx, call);
        let value = *self
            .value_map
            .get(&result)
            .ok_or("an asm goto made no value")?;
        Ok(Selected::Value(value))
    }

    /// Hand the results of each `INLINEASM_BR` to its successors.
    ///
    /// A successor the terminator alone enters takes each result as an argument, and the reads
    /// past the terminator's own edges read those, through arguments where paths from several
    /// successors meet. The results then live on the edges only: nothing has to store or copy
    /// them in a block of one destination for the others.
    pub(super) fn pass_asm_goto_results(&mut self) {
        for operation in std::mem::take(&mut self.asm_gotos) {
            let results: Vec<ValueId> = self
                .cx
                .operation(operation)
                .results()
                .iter()
                .copied()
                .filter(|&r| matches!(self.cx.value(r).ty, Type::Register(_) | Type::Class(_)))
                .collect();
            if !results.is_empty() {
                let block = self
                    .cx
                    .operation(operation)
                    .block
                    .expect("a placed asm goto");
                self.pass_results(block, &results);
            }
        }
    }

    fn pass_results(&mut self, block: crate::ir::BlockId, results: &[ValueId]) {
        let mut construct = crate::ir::ssa_construction::SSAConstruct::new_sealed();
        let types: Vec<Type> = results
            .iter()
            .map(|&r| argument_type(&self.cx.value(r).ty))
            .collect();
        for (index, &result) in results.iter().enumerate() {
            construct.write(block, index, result);
        }
        for edge in self.cx.block(block).outgoing().to_vec() {
            let dest = self.cx.edge(edge).dest;
            if self.cx.block(dest).incoming().len() != 1 {
                continue;
            }
            for (index, &result) in results.iter().enumerate() {
                let argument = self.cx.add_argument(dest, types[index].clone());
                self.cx
                    .add_operand(crate::ir::OperandOwner::Edge(edge), Some(result));
                construct.write(dest, index, argument);
            }
        }
        for (index, &result) in results.iter().enumerate() {
            for use_ in self.cx.value(result).uses().to_vec() {
                let user_block = match self.cx.operand(use_).owner {
                    crate::ir::OperandOwner::Edge(edge) => {
                        let source = self.cx.edge(edge).source;
                        if source == block {
                            continue;
                        }
                        source
                    }
                    crate::ir::OperandOwner::Operation(owner) => {
                        let user = self.cx.operation(owner).block.expect("a placed user");
                        assert_ne!(user, block);
                        user
                    }
                };
                let value = construct.read(self.cx, user_block, index, types[index].clone());
                self.cx.set_operand(use_, Some(value));
            }
        }
    }
}

/// The type of an argument that takes a result of type `ty`, without its tie or early clobber.
fn argument_type(ty: &Type) -> Type {
    match ty {
        Type::Register(fixed) => Type::Register(FixedRegister {
            register: fixed.register,
            subregister: fixed.subregister,
            early_clobber: false,
        }),
        Type::Class(class) => {
            let mut argument = ClassConstraint::new(class.class);
            argument.subregister = class.subregister;
            Type::Class(argument)
        }
        other => other.clone(),
    }
}
