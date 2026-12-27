//! Validate and emit naked bodies without ABI setup or register allocation (Python
//! `x86/naked.py`).

use crate::bytes::ByteStrExt;
use crate::ir::ValueId;
use crate::isel::rewrite::matchers;
use crate::llvm_ir::{self, AttributeKind, FunctionId, Opcode, ValueKind};
use crate::mir::generic::GenericProps;
use crate::mir::state::is_arbitrary;
use crate::mir::{GenericOp, LlvmType, Module};
use crate::x86::inline_asm::{format_immediate, parse_constraints};
use num_bigint::BigInt;
use num_traits::ToPrimitive;

/// Whether the LLVM function has the `naked` attribute, itself or in one of its groups.
pub fn is_naked_function(module: &llvm_ir::Module, function: FunctionId) -> bool {
    let Ok(function) = module.function(function) else {
        return false;
    };
    let naked = |attribute: &llvm_ir::Attribute| {
        matches!(attribute, llvm_ir::Attribute::Flag(AttributeKind::Naked))
    };
    function.attributes().iter().any(naked)
        || function.attribute_groups().iter().any(|&group| {
            module
                .attribute_group(group)
                .is_ok_and(|group| group.attributes.iter().flatten().any(naked))
        })
}

/// Whether a MIR function is naked, by its attributes (Python `X86Policy.naked`).
pub fn is_naked(function: &crate::mir::MIFunction) -> bool {
    function
        .attributes
        .as_deref()
        .is_some_and(|text| text.split_whitespace().any(|a| a == "naked"))
}

/// Check the input before any LLVM operation can be simplified away.
pub fn check_naked_body(module: &llvm_ir::Module, function: FunctionId) -> Result<(), String> {
    let error = |e: llvm_ir::IrError| format!("{e:?}");
    let data = module.function(function).map_err(error)?;
    // Messages show a byte that is no UTF-8 escaped.
    let name = module
        .name(data.value)
        .map_err(error)?
        .unwrap_or_default()
        .escaped();
    if data.blocks().len() != 1 {
        return Err(format!("@{name}: naked function requires one block"));
    }
    if !data.data().is_empty() {
        return Err(format!(
            "@{name}: naked function has a personality, prefix, or prologue"
        ));
    }
    let block = module.block(data.blocks()[0]).map_err(error)?;
    for &instruction in block.instructions() {
        let instruction = module.instruction(instruction).map_err(error)?;
        let values: Vec<Option<llvm_ir::ValueRef<'_>>> = instruction
            .operands()
            .iter()
            .map(|&operand| {
                module
                    .operand(operand)
                    .ok()
                    .and_then(|o| o.value)
                    .and_then(|v| module.value(v).ok())
            })
            .collect();
        if values
            .iter()
            .any(|v| v.is_some_and(|v| matches!(v.kind, ValueKind::Argument { .. })))
        {
            return Err(format!(
                "@{name}: cannot use an argument of a naked function"
            ));
        }
        if matches!(instruction.opcode, Opcode::Ret | Opcode::Unreachable) {
            continue;
        }
        if instruction.opcode == Opcode::Call
            && values
                .first()
                .copied()
                .flatten()
                .is_some_and(|v| matches!(v.kind, ValueKind::InlineAsm(_)))
        {
            continue;
        }
        return Err(format!(
            "@{name}: naked body requires inline asm, ret, or unreachable"
        ));
    }
    Ok(())
}

const TRANSFER: &str = "naked function return requires an ABI register transfer";

/// The move of a constant return value into the return register, if the return passes one.
fn return_constant(module: &Module, index: usize) -> Result<Option<String>, String> {
    let cx = &module.contexts[index];
    let function = &module.functions[index];
    let entry = function.entry(cx).ok_or("a function without blocks")?;
    let edge = cx.block(entry).outgoing()[0];
    let operands = cx.edge(edge).operands();
    if operands.len() == 1 {
        return Ok(None);
    }
    let value: ValueId = matchers::operand_value(cx, operands[1]);
    if is_arbitrary(cx, value) || matchers::is_undef_or_poison(cx, value) {
        return Ok(None);
    }
    let declaration = module
        .data
        .as_ref()
        .and_then(|data| {
            let value = data.named_global(function.name.as_bytes())?;
            match data.value(value).ok()?.kind {
                ValueKind::Function(id) => data.function(id).ok(),
                _ => None,
            }
        })
        .ok_or("a naked function without its declaration")?;
    if declaration.calling_convention != llvm_ir::CallingConvention::C || operands.len() != 2 {
        return Err(TRANSFER.into());
    }
    if matchers::is_null_pointer(cx, value) {
        return Ok(Some("xorl\t%eax, %eax".into()));
    }
    let number = matchers::int_constant(cx, value).cloned();
    let ty = matchers::value_type(cx, value);
    let (Some(mut number), LlvmType::Integer(bits)) = (number, ty) else {
        return Err(TRANSFER.into());
    };
    if bits > 64 {
        return Err(TRANSFER.into());
    }
    // LLVM emits a narrow move in a naked return. A true i1 occupies either bit zero or the
    // sign-extended byte, depending on the ABI.
    if bits == 1 && number != BigInt::from(0) {
        let signed = declaration
            .return_attributes()
            .iter()
            .any(|a| matches!(a, llvm_ir::Attribute::Flag(AttributeKind::SExt)));
        number = BigInt::from(if signed { -1 } else { 1 });
    }
    let number = number.to_i128().ok_or(TRANSFER)?;
    Ok(Some(if number == 0 {
        "xorl\t%eax, %eax".into()
    } else if bits <= 8 {
        format!("movb\t${number}, %al")
    } else if bits <= 16 {
        format!("movw\t${number}, %ax")
    } else if bits <= 32 || (0..1i128 << 32).contains(&number) {
        format!("movl\t${number}, %eax")
    } else {
        let mnemonic = if (-(1i128 << 31)..1i128 << 31).contains(&number) {
            "movq"
        } else {
            "movabsq"
        };
        format!("{mnemonic}\t${number}, %rax")
    }))
}

/// The lines of a naked body: the state-ordered asm templates and the optional bare return.
pub fn naked_body(
    module: &Module,
    index: usize,
    function_number: usize,
) -> Result<Vec<crate::bytes::ByteString>, String> {
    let cx = &module.contexts[index];
    let function = &module.functions[index];
    let blocks = function.blocks(cx);
    if blocks.len() != 2 {
        return Err(format!(
            "@{}: naked function requires one block",
            function.name.escaped()
        ));
    }
    let entry = blocks[0];
    let order = crate::mir::definition_order::definition_order(cx, blocks);
    let mut lines = Vec::new();
    let mut asm_number = 0;
    for &operation in order.get(&entry).map(Vec::as_slice).unwrap_or(&[]) {
        let op = GenericOp::from_id(cx.operation(operation).name);
        match op {
            Some(GenericOp::InlineAsmCall) => {
                let GenericProps::InlineAsmCall(asm) = matchers::generic(cx, operation) else {
                    return Err("an inline asm without its record".into());
                };
                if asm.can_unwind || asm.align_stack || !asm.bundles.is_empty() {
                    return Err("unsupported inline asm options in naked function".into());
                }
                let constraints = parse_constraints(
                    crate::llvm_ir::keywords::decode_keyword(
                        &asm.constraints,
                        "inline asm constraint string",
                    )
                    .map_err(|error| error.to_string())?,
                    None,
                )?;
                let arguments = matchers::call_arguments(cx, operation);
                let literal = || "naked inline asm requires literal or immediate operands";
                if constraints.operands.len() != arguments.len() {
                    return Err(literal().into());
                }
                let mut values = Vec::new();
                for (&argument, constraint) in arguments.iter().zip(&constraints.operands) {
                    let value = matchers::int_constant(cx, argument).and_then(|v| v.to_i128());
                    match value {
                        Some(value)
                            if !constraint.output
                                && !constraint.indirect
                                && constraint.allows_immediate() =>
                        {
                            values.push(value);
                        }
                        _ => return Err(literal().into()),
                    }
                }
                asm_number += 1;
                lines.push("#APP".into());
                let intel = asm.intel_dialect;
                let mut render = |number: usize,
                                  modifier: Option<&str>|
                 -> Result<crate::bytes::ByteString, String> {
                    let Some(&value) = values.get(number) else {
                        return Err(format!("inline asm template refers to operand {number}"));
                    };
                    format_immediate(value, modifier, intel).map(Into::into)
                };
                lines.extend(crate::x86::emit::function::format_inline_asm(
                    &asm.asm_string,
                    &mut render,
                    function_number * 1000 + asm_number,
                    intel,
                )?);
                lines.push("#NO_APP".into());
            }
            Some(GenericOp::Return) => {
                if let Some(line) = return_constant(module, index)? {
                    lines.push(line.into());
                }
                lines.push("retq".into());
            }
            Some(
                GenericOp::Unreachable
                | GenericOp::Iconst
                | GenericOp::Constant
                | GenericOp::Undef
                | GenericOp::Poison,
            ) => {}
            _ => {
                let name = op.map_or_else(
                    || format!("{:?}", cx.operation(operation).name),
                    |op| op.info().spelling.to_string(),
                );
                return Err(format!(
                    "@{}: naked function cannot emit {name}",
                    function.name.escaped()
                ));
            }
        }
    }
    Ok(lines)
}
