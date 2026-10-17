//! The simple countdown strength reduction, using only typed graph operations.
use super::analyze_affine_recurrences;
use crate::llvm_ir::{
    BranchOperands, FunctionId, IcmpPredicate, InstructionData, InstructionId, IntegerConstantFold,
    IntegerFlags, IrError, Module, Opcode, OperandOwner, Type, ValueId, ValueKind,
};

fn values(module: &Module, instruction: InstructionId) -> Result<Vec<ValueId>, IrError> {
    module
        .instruction(instruction)?
        .operands()
        .iter()
        .map(|&slot| module.operand(slot)?.value.ok_or(IrError::BrokenLink))
        .collect()
}

fn only_users(module: &Module, value: ValueId, allowed: &[InstructionId]) -> Result<bool, IrError> {
    Ok(module
        .value_users(value)?
        .iter()
        .all(|owner| matches!(owner, OperandOwner::Instruction(id) if allowed.contains(id))))
}

/// Reduce the three-block `i=0; distance=n-i; i++; if i==n exit` loop
/// to a countdown. Calls consuming distance keep their identity/properties;
/// the PHI, update, comparison and branch retain their handles and positions.
/// Only the redundant distance instruction is erased. Uses of the original
/// induction values outside this pattern, arithmetic flags, and attachments
/// on changed instructions are conservatively skipped. Other loop shapes are
/// left unchanged. This is a native subpass, not the full x86 LSR pipeline.
pub fn reduce_simple_countdown(module: &mut Module, function: FunctionId) -> Result<bool, IrError> {
    module.function(function)?;
    module.verify()?;
    let data = module.function(function)?;
    let [entry, header, exit] = *data.blocks() else {
        return Ok(false);
    };
    let [limit] = *data.arguments() else {
        return Ok(false);
    };
    let entry_body = module.block(entry)?.instructions();
    let exit_body = module.block(exit)?.instructions();
    if entry_body.len() != 1
        || exit_body.len() != 1
        || module.instruction(exit_body[0])?.opcode != Opcode::Ret
        || !module.instruction(exit_body[0])?.operands().is_empty()
    {
        return Ok(false);
    }
    let body = module.block(header)?.instructions();
    if body.len() < 6 {
        return Ok(false);
    }
    let (phi, distance) = (body[0], body[1]);
    let (update, stop, branch) = (
        body[body.len() - 3],
        body[body.len() - 2],
        body[body.len() - 1],
    );
    let calls = body[2..body.len() - 3].to_vec();
    let Some(recurrence) = analyze_affine_recurrences(module, function)?
        .into_iter()
        .find(|r| {
            r.phi == phi
                && r.update == update
                && r.header == header
                && r.latch == header
                && r.preheader == entry
                && r.step.to_bigint() == 1.into()
        })
    else {
        return Ok(false);
    };
    if module.value(recurrence.start)?.kind != ValueKind::Constant
        || !matches!(module.fold_integer_constant(recurrence.start)?, IntegerConstantFold::Value(n) if n.to_bigint() == 0.into())
    {
        return Ok(false);
    }
    let phi_value = module.instruction(phi)?.result.ok_or(IrError::BrokenLink)?;
    let next_value = module
        .instruction(update)?
        .result
        .ok_or(IrError::BrokenLink)?;
    let distance_value = match module.instruction(distance)?.result {
        Some(v) => v,
        None => return Ok(false),
    };
    let stop_value = match module.instruction(stop)?.result {
        Some(v) => v,
        None => return Ok(false),
    };
    if module.instruction(distance)?.opcode != Opcode::Sub
        || values(module, distance)? != [limit, phi_value]
        || module.instruction(update)?.integer_flags() != Some(IntegerFlags::default())
        || module.instruction(distance)?.integer_flags() != Some(IntegerFlags::default())
        || module
            .instruction(stop)?
            .icmp_properties()
            .is_none_or(|p| p.predicate != IcmpPredicate::Eq || p.samesign)
        || values(module, stop)? != [next_value, limit]
        || !only_users(module, phi_value, &[distance, update])?
        || !only_users(module, next_value, &[phi, stop])?
        || !only_users(module, distance_value, &calls)?
        || !only_users(module, stop_value, &[branch])?
    {
        return Ok(false);
    }
    for id in [phi, distance, update, stop] {
        if !module.instruction(id)?.metadata().is_empty() {
            return Ok(false);
        }
    }
    let Some(BranchOperands::Conditional {
        condition,
        true_destination,
        false_destination,
    }) = module.instruction(branch)?.branch_operands()
    else {
        return Ok(false);
    };
    let resolve = |slot| module.operand(slot)?.value.ok_or(IrError::BrokenLink);
    if resolve(condition)? != stop_value
        || resolve(true_destination)? != module.block(exit)?.value
        || resolve(false_destination)? != module.block(header)?.value
    {
        return Ok(false);
    }
    for &call in &calls {
        let instruction = module.instruction(call)?;
        let Some(operands) = instruction.call_operands() else {
            return Ok(false);
        };
        if instruction.opcode != Opcode::Call
            || instruction.result.is_some()
            || operands.arguments.len() != 1
            || resolve(operands.arguments[0])? != distance_value
        {
            return Ok(false);
        }
    }
    // Every changed value's users were checked before any mutation. Arithmetic
    // is modular: at each loop iteration the replacement PHI equals n-old_i.
    let ty = Type::Integer(recurrence.bits);
    let minus_one = module.add_literal_constant(ty.clone(), "-1")?;
    let zero = module.add_literal_constant(ty, "0")?;
    module.set_phi_incomings(phi, &[(next_value, header), (limit, entry)])?;
    module.rewrite_instruction(
        update,
        Opcode::Add,
        InstructionData::IntegerArithmetic(IntegerFlags::default()),
        &[phi_value, minus_one],
    )?;
    module.replace_all_uses(distance_value, phi_value)?;
    let compare = module.instruction(stop)?.data().clone();
    module.rewrite_instruction(stop, Opcode::ICmp, compare, &[next_value, zero])?;
    module.erase_instruction(distance)?;
    module.verify()?;
    Ok(true)
}
