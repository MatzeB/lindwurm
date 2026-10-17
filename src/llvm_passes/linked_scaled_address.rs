//! Scaled-address strength reduction over prepared byte GEPs.
use super::{LinkedAffineRecurrence, analyze_affine_recurrences};
use crate::llvm_ir::{
    BlockId, FunctionId, IcmpPredicate, InstructionData, InstructionOperands, IntegerConstantFold,
    IntegerFlags, IrError, Module, Opcode, OperandId, Type, ValueId, ValueKind,
};

fn input(module: &Module, slot: OperandId) -> Result<ValueId, IrError> {
    module.operand(slot)?.value.ok_or(IrError::BrokenLink)
}

/// Replace the power-of-two multiply feeding a scalar byte GEP in a simple
/// count-up memory loop with a shift. Run scalar GEP preparation separately.
/// Supports i16/i32/i64 loads and stores, including memory properties retained
/// on their original instructions. All instruction/result/operand identities
/// survive. Mul no-wrap facts are dropped (a poison refinement), and the exit
/// equality is commuted to match the Python LSR form. Nonmatching loops are
/// unchanged; both boundaries verify the module. This is an x86 LSR subpass.
/// Rewriting the multiply retains dbg/annotation and drops its other metadata.
/// Existing dedicated preheaders and surrounding code are preserved. Every
/// eligible recurrence is considered; returns whether any loop was reduced.
pub fn reduce_scaled_address_loop(
    module: &mut Module,
    function: FunctionId,
) -> Result<bool, IrError> {
    run(module, function, None)
}

/// Apply scaled-address reduction only to the selected loop header.
pub fn reduce_scaled_address_in_loop(
    module: &mut Module,
    header: BlockId,
) -> Result<bool, IrError> {
    let function = module.block(header)?.parent;
    run(module, function, Some(header))
}

fn run(
    module: &mut Module,
    function: FunctionId,
    header: Option<BlockId>,
) -> Result<bool, IrError> {
    module.function(function)?;
    module.verify()?;
    let recurrences = analyze_affine_recurrences(module, function)?;
    let mut changed = false;
    for recurrence in recurrences
        .iter()
        .filter(|r| header.is_none_or(|h| r.header == h))
    {
        changed |= reduce_recurrence(module, function, recurrence)?;
    }
    module.verify()?;
    Ok(changed)
}

fn reduce_recurrence(
    module: &mut Module,
    function: FunctionId,
    recurrence: &LinkedAffineRecurrence,
) -> Result<bool, IrError> {
    let header = recurrence.header;
    if recurrence.latch != header || recurrence.step.to_bigint() != 1.into() {
        return Ok(false);
    }
    if module.value(recurrence.start)?.kind != ValueKind::Constant
        || !matches!(module.fold_integer_constant(recurrence.start)?, IntegerConstantFold::Value(n) if n.to_bigint() == 0.into())
    {
        return Ok(false);
    }
    let [phi, scale, gep, access, next, stop, branch] = *module.block(header)?.instructions()
    else {
        return Ok(false);
    };
    if recurrence.phi != phi || recurrence.update != next {
        return Ok(false);
    }
    let index = module.instruction(phi)?.result.ok_or(IrError::BrokenLink)?;
    let next_value = module
        .instruction(next)?
        .result
        .ok_or(IrError::BrokenLink)?;
    let scale_instruction = module.instruction(scale)?;
    let Some(InstructionOperands::Binary { lhs, rhs }) = scale_instruction.operand_roles() else {
        return Ok(false);
    };
    if scale_instruction.opcode != Opcode::Mul {
        return Ok(false);
    }
    let (left, right) = (input(module, lhs)?, input(module, rhs)?);
    let stride = if left == index {
        right
    } else if right == index {
        left
    } else {
        return Ok(false);
    };
    if module.value(stride)?.kind != ValueKind::Constant {
        return Ok(false);
    }
    let IntegerConstantFold::Value(factor) = module.fold_integer_constant(stride)? else {
        return Ok(false);
    };
    let scale_value = scale_instruction.result.ok_or(IrError::BrokenLink)?;
    let gep_instruction = module.instruction(gep)?;
    let Some(operands) = gep_instruction.gep_operands() else {
        return Ok(false);
    };
    let Some(properties) = gep_instruction.gep_properties() else {
        return Ok(false);
    };
    if properties.source_element_type != Type::Integer(8)
        || operands.indices.len() != 1
        || input(module, operands.indices[0])? != scale_value
    {
        return Ok(false);
    }
    let address = gep_instruction.result.ok_or(IrError::BrokenLink)?;
    let access_instruction = module.instruction(access)?;
    let (access_address, access_type) = match access_instruction.operand_roles() {
        Some(InstructionOperands::Load { address }) => (
            address,
            &module
                .value(access_instruction.result.ok_or(IrError::BrokenLink)?)?
                .ty,
        ),
        Some(InstructionOperands::Store { value, address }) => {
            (address, &module.value(input(module, value)?)?.ty)
        }
        _ => return Ok(false),
    };
    let shift = match access_type {
        Type::Integer(16) => 1,
        Type::Integer(32) => 2,
        Type::Integer(64) => 3,
        _ => return Ok(false),
    };
    if input(module, access_address)? != address || factor.to_bigint() != (1_u32 << shift).into() {
        return Ok(false);
    }
    let stop_instruction = module.instruction(stop)?;
    let Some(InstructionOperands::Binary { lhs, rhs }) = stop_instruction.operand_roles() else {
        return Ok(false);
    };
    if stop_instruction.icmp_predicate() != Some(IcmpPredicate::Eq)
        || input(module, lhs)? != next_value
        || !matches!(module.value(input(module, rhs)?)?.kind, ValueKind::Argument { function: owner, .. } if owner == function)
    {
        return Ok(false);
    }
    let stop_value = stop_instruction.result.ok_or(IrError::BrokenLink)?;
    let Some(crate::llvm_ir::BranchOperands::Conditional {
        condition,
        false_destination,
        ..
    }) = module.instruction(branch)?.branch_operands()
    else {
        return Ok(false);
    };
    if input(module, condition)? != stop_value
        || input(module, false_destination)? != module.block(header)?.value
    {
        return Ok(false);
    }
    let amount = module.add_literal_constant(Type::Integer(recurrence.bits), &shift.to_string())?;
    module.rewrite_instruction(
        scale,
        Opcode::Shl,
        InstructionData::IntegerArithmetic(IntegerFlags::default()),
        &[index, amount],
    )?;
    module.swap_comparison_operands(stop)?;
    Ok(true)
}
