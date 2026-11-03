//! Scaled-address strength reduction over prepared byte GEPs.
use super::{AffineRecurrence, analyze_affine_recurrences};
use crate::llvm_ir::{
    BlockId, FunctionId, IcmpPredicate, InstructionData, InstructionId, IntegerConstantFold,
    IntegerFlags, IrError, Module, Opcode, OperandId, OperandOwner, Type, ValueId, ValueKind,
};
use std::collections::HashSet;

fn input(module: &Module, slot: OperandId) -> Result<ValueId, IrError> {
    module.operand(slot)?.value.ok_or(IrError::BrokenLink)
}

/// Replace power-of-two integer multiplies feeding scalar byte GEPs with shifts.
/// Run scalar GEP preparation separately. Matches affine induction values and
/// integer casts through def-use links, independent of start, stride, exit test,
/// instruction positions and latch layout. Loads and stores may have any legal
/// value type; byte-offset equivalence is independent of access width.
/// Recurrences need a dedicated preheader.
/// All instruction/result/operand identities and memory properties survive.
/// Mul no-wrap facts are dropped (a poison refinement); dbg/annotation survive
/// while other multiply metadata is dropped. Recognized equality exit tests
/// are commuted to match Python's LSR form. Nonmatching values stay unchanged.
/// Both boundaries verify the module; this is not the general x86 cost solver.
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

/// Find a matching memory use by operand roles, not instruction positions.
fn has_address_use(module: &Module, result: ValueId) -> Result<bool, IrError> {
    for owner in module.value_users(result)? {
        let OperandOwner::Instruction(gep) = owner else {
            continue;
        };
        let instruction = module.instruction(gep)?;
        let (Some(operands), Some(properties)) =
            (instruction.gep_operands(), instruction.gep_properties())
        else {
            continue;
        };
        if properties.source_element_type != Type::Integer(8)
            || operands.indices.len() != 1
            || input(module, operands.indices[0])? != result
        {
            continue;
        }
        let address = instruction.result.ok_or(IrError::BrokenLink)?;
        for owner in module.value_users(address)? {
            let OperandOwner::Instruction(id) = owner else {
                continue;
            };
            let access = module.instruction(id)?;
            let pointer = match access.operand_roles() {
                Some(crate::llvm_ir::InstructionOperands::Load { address })
                | Some(crate::llvm_ir::InstructionOperands::Store { address, .. }) => address,
                _ => continue,
            };
            if input(module, pointer)? == address {
                return Ok(true);
            }
        }
    }
    Ok(false)
}

fn run(
    module: &mut Module,
    function: FunctionId,
    header: Option<BlockId>,
) -> Result<bool, IrError> {
    module.function(function)?;
    crate::llvm_passes::verify_between_passes(module)?;
    let recurrences = analyze_affine_recurrences(module, function)?;
    let loops = module.loop_info(function)?;
    let mut plans = Vec::new();
    let mut selected = HashSet::new();
    let mut comparisons = Vec::new();
    let mut selected_comparisons = HashSet::new();
    for recurrence in recurrences
        .iter()
        .filter(|r| header.is_none_or(|h| r.header == h))
    {
        let mut indices = vec![
            module
                .instruction(recurrence.phi)?
                .result
                .ok_or(IrError::BrokenLink)?,
        ];
        let mut seen = HashSet::new();
        let mut changed = false;
        while let Some(index) = indices.pop() {
            if !seen.insert(index) {
                continue;
            }
            for owner in module.value_users(index)? {
                let OperandOwner::Instruction(id) = owner else {
                    continue;
                };
                let instruction = module.instruction(id)?;
                // A scoped call must not process another loop's instructions.
                if loops
                    .innermost_loop(instruction.parent)?
                    .is_none_or(|l| l.header() != recurrence.header)
                {
                    continue;
                }
                if matches!(
                    instruction.opcode,
                    Opcode::Trunc | Opcode::SExt | Opcode::ZExt | Opcode::BitCast
                ) && matches!(
                    module
                        .value(instruction.result.ok_or(IrError::BrokenLink)?)?
                        .ty,
                    Type::Integer(_)
                ) {
                    indices.push(instruction.result.unwrap());
                    continue;
                }
                if instruction.opcode != Opcode::Mul {
                    continue;
                }
                let left = input(module, instruction.operands()[0])?;
                let right = input(module, instruction.operands()[1])?;
                let scale = if left == index {
                    right
                } else if right == index {
                    left
                } else {
                    continue;
                };
                if module.value(scale)?.kind != ValueKind::Constant {
                    continue;
                }
                let IntegerConstantFold::Value(value) = module.fold_integer_constant(scale)? else {
                    continue;
                };
                let Type::Integer(bits) = module.value(index)?.ty else {
                    continue;
                };
                let mut raw = value.to_bigint();
                if raw < 0.into() {
                    // Only i2/i3/i4 sign-bit scales can encode unsigned 2/4/8.
                    // Larger negative integers cannot match these scale factors.
                    if bits > 4 {
                        continue;
                    }
                    raw += num_bigint::BigInt::from(1_u8) << bits;
                }
                let shift = if raw == 2.into() {
                    1
                } else if raw == 4.into() {
                    2
                } else if raw == 8.into() {
                    3
                } else {
                    continue;
                };
                if shift >= bits
                    || !has_address_use(module, instruction.result.ok_or(IrError::BrokenLink)?)?
                {
                    continue;
                }
                changed = true;
                if selected.insert(id) {
                    plans.push((id, index, bits, shift));
                }
            }
        }
        if changed
            && let Some(compare) = equality_exit(module, function, recurrence)?
            && selected_comparisons.insert(compare)
        {
            comparisons.push(compare);
        }
    }
    if plans.is_empty() {
        return Ok(false);
    }
    for (id, index, bits, shift) in plans {
        let amount = module.add_integer_constant(Type::Integer(bits), shift)?;
        module.rewrite_instruction(
            id,
            Opcode::Shl,
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            &[index, amount],
        )?;
    }
    for compare in comparisons {
        module.swap_comparison_operands(compare)?;
    }
    crate::llvm_passes::verify_between_passes(module)?;
    Ok(true)
}

/// Preserve the original Python-compatible equality operand convention without
/// imposing that exit shape on address matching. A comparison swaps at most
/// once even when several address scales depend on the same recurrence.
fn equality_exit(
    module: &Module,
    function: FunctionId,
    r: &AffineRecurrence,
) -> Result<Option<InstructionId>, IrError> {
    let next = module
        .instruction(r.update)?
        .result
        .ok_or(IrError::BrokenLink)?;
    let branch = *module
        .block(r.latch)?
        .instructions()
        .last()
        .ok_or(IrError::BrokenLink)?;
    let Some(crate::llvm_ir::BranchOperands::Conditional {
        condition,
        false_destination,
        ..
    }) = module.instruction(branch)?.branch_operands()
    else {
        return Ok(None);
    };
    if input(module, false_destination)? != module.block(r.header)?.value {
        return Ok(None);
    }
    let ValueKind::Instruction(compare) = module.value(input(module, condition)?)?.kind else {
        return Ok(None);
    };
    let instruction = module.instruction(compare)?;
    if instruction.icmp_predicate() != Some(IcmpPredicate::Eq)
        || input(module, instruction.operands()[0])? != next
        || !matches!(module.value(input(module,instruction.operands()[1])?)?.kind, ValueKind::Argument {function: owner,..} if owner==function)
    {
        return Ok(None);
    }
    Ok(Some(compare))
}
