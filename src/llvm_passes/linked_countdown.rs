//! The simple countdown strength reduction, using only typed graph operations.
use super::linked_recurrence::{AffineRecurrence, analyze_affine_recurrences_impl};
use crate::llvm_ir::{
    BlockId, BranchOperands, FunctionId, IcmpPredicate, InstructionData, InstructionId,
    IntegerConstantFold, IntegerFlags, IrError, Module, Opcode, OperandOwner, Type, ValueId,
    ValueKind,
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

/// Reduce distance-expression loops and otherwise unused integer induction
/// recurrences with direct equality/inequality exit tests to countdowns.
/// Direct tests support nonzero/invariant starts and arbitrary nonzero constant
/// strides, with modular subtraction for the initial distance and negated step.
/// A comparison already against zero remains unchanged.
/// The update/test can share the header or occupy a separate latch. Block
/// layout after the entry is immaterial. Calls retain their identity/properties.
/// Existing preheaders, unrelated blocks and multiple loops are supported.
/// A branching/switch predecessor gets a dedicated preheader after complete
/// pattern checks. Side paths and exit code remain intact.
/// The PHI, update, comparison and branch retain their handles and parent blocks.
/// The distance-expression case erases its redundant subtraction. Direct
/// tests may insert an initial subtraction in the preheader. Uses of the original
/// induction values outside this pattern, arithmetic flags, and attachments
/// on changed instructions are conservatively skipped. Other loop shapes are
/// left unchanged. Returns whether any loop was reduced. This is a native
/// subpass, not the full x86 LSR pipeline.
pub fn reduce_simple_countdown(module: &mut Module, function: FunctionId) -> Result<bool, IrError> {
    run(module, function, None)
}

/// Apply the countdown subpass only to the selected loop header.
pub fn reduce_simple_countdown_in_loop(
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
    let recurrences = analyze_affine_recurrences_impl(module, function, false)?;
    let mut changed = false;
    for recurrence in recurrences
        .iter()
        .filter(|r| header.is_none_or(|h| r.header == h))
    {
        changed |= reduce_recurrence(module, function, recurrence)?
            || reduce_direct_comparison(module, function, recurrence)?;
    }
    module.verify()?;
    Ok(changed)
}

fn reduce_recurrence(
    module: &mut Module,
    function: FunctionId,
    recurrence: &AffineRecurrence,
) -> Result<bool, IrError> {
    let (header, latch) = (recurrence.header, recurrence.latch);
    let predecessor = recurrence.preheader;
    if recurrence.step.to_bigint() != 1.into() {
        return Ok(false);
    }
    let successors = module.successors(predecessor)?;
    let split = match successors.as_slice() {
        [target] if *target == header => None,
        _ => {
            let terminator = *module.block(predecessor)?.instructions().last().unwrap();
            if !matches!(
                module.instruction(terminator)?.opcode,
                Opcode::Br | Opcode::Switch
            ) {
                return Ok(false);
            }
            let Some(edge) = successors.iter().position(|&target| target == header) else {
                return Ok(false);
            };
            Some(edge)
        }
    };
    let body = module.block(header)?.instructions();
    if body.len() < if header == latch { 6 } else { 4 } {
        return Ok(false);
    }
    let (phi, distance) = (body[0], body[1]);
    let tail = if header == latch {
        &body[body.len() - 3..]
    } else {
        if module.successors(header)? != [latch] {
            return Ok(false);
        }
        module.block(latch)?.instructions()
    };
    let [update, stop, branch] = *tail else {
        return Ok(false);
    };
    let call_end = body.len() - if header == latch { 3 } else { 1 };
    let calls = body[2..call_end].to_vec();
    if recurrence.phi != phi || recurrence.update != update {
        return Ok(false);
    }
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
    let distance_inputs = values(module, distance)?;
    let [limit, counter] = *distance_inputs.as_slice() else {
        return Ok(false);
    };
    if counter != phi_value
        || !matches!(module.value(limit)?.kind, ValueKind::Argument { function: owner, .. } if owner == function)
    {
        return Ok(false);
    }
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
    let ValueKind::Block(exit) = module.value(resolve(true_destination)?)?.kind else {
        return Ok(false);
    };
    if resolve(condition)? != stop_value
        || resolve(false_destination)? != module.block(header)?.value
        || [header, latch].contains(&exit)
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
    let preheader = if let Some(edge) = split {
        let preheader = module.split_edge(predecessor, edge, None)?;
        module.move_block_before(preheader, header)?;
        preheader
    } else {
        predecessor
    };
    let ty = Type::Integer(recurrence.bits);
    let minus_one = module.add_literal_constant(ty.clone(), "-1")?;
    let zero = module.add_literal_constant(ty, "0")?;
    module.set_phi_incomings(phi, &[(next_value, latch), (limit, preheader)])?;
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
    Ok(true)
}

/// A recurrence used only by its update and equality test needs no distance
/// expression to become a countdown. At every iteration, d = limit - old_i
/// modulo 2^bits, so d_next = d - step and old_next == limit iff d_next == 0.
/// This does not assume termination, no overflow or an invertible stride.
fn reduce_direct_comparison(
    module: &mut Module,
    function: FunctionId,
    recurrence: &AffineRecurrence,
) -> Result<bool, IrError> {
    let (phi, update) = (recurrence.phi, recurrence.update);
    let (header, latch, predecessor) = (recurrence.header, recurrence.latch, recurrence.preheader);
    if recurrence.step.to_bigint() == 0.into()
        || module.instruction(update)?.integer_flags() != Some(IntegerFlags::default())
    {
        return Ok(false);
    }
    let index = module.instruction(phi)?.result.ok_or(IrError::BrokenLink)?;
    let next = module
        .instruction(update)?
        .result
        .ok_or(IrError::BrokenLink)?;
    if !only_users(module, index, &[update])? {
        return Ok(false);
    }
    let branch = *module
        .block(latch)?
        .instructions()
        .last()
        .ok_or(IrError::BrokenLink)?;
    let Some(BranchOperands::Conditional {
        condition,
        true_destination,
        false_destination,
    }) = module.instruction(branch)?.branch_operands()
    else {
        return Ok(false);
    };
    let input = |slot| module.operand(slot)?.value.ok_or(IrError::BrokenLink);
    let condition = input(condition)?;
    let ValueKind::Instruction(compare) = module.value(condition)?.kind else {
        return Ok(false);
    };
    let instruction = module.instruction(compare)?;
    if instruction.parent != latch
        || instruction.icmp_properties().is_none_or(|p| {
            p.samesign || !matches!(p.predicate, IcmpPredicate::Eq | IcmpPredicate::Ne)
        })
        || !only_users(module, next, &[phi, compare])?
        || !only_users(module, condition, &[branch])?
    {
        return Ok(false);
    }
    let operands = values(module, compare)?;
    let [left, right] = *operands.as_slice() else {
        return Ok(false);
    };
    let limit = if left == next {
        right
    } else if right == next {
        left
    } else {
        return Ok(false);
    };
    // A compare against zero is already in the desired form. In particular,
    // do not reverse an already rewritten recurrence on the next pass run.
    let literal = |value| -> Result<Option<crate::llvm_ir::IntegerValue>, IrError> {
        if module.value(value)?.kind != ValueKind::Constant {
            return Ok(None);
        }
        Ok(match module.fold_integer_constant(value)? {
            IntegerConstantFold::Value(n) => Some(n),
            _ => None,
        })
    };
    let limit_literal = literal(limit)?;
    let start_literal = literal(recurrence.start)?;
    if limit_literal
        .as_ref()
        .is_some_and(|n| n.to_bigint() == 0.into())
        || module.value(limit)?.kind == ValueKind::Constant && limit_literal.is_none()
        || module.value(recurrence.start)?.kind == ValueKind::Constant && start_literal.is_none()
    {
        return Ok(false);
    }
    if [phi, update, compare]
        .iter()
        .any(|&id| !module.instruction(id).unwrap().metadata().is_empty())
    {
        return Ok(false);
    }
    let true_value = input(true_destination)?;
    let false_value = input(false_destination)?;
    let label = module.block(header)?.value;
    let exit = if true_value == label && false_value != label {
        false_value
    } else if false_value == label && true_value != label {
        true_value
    } else {
        return Ok(false);
    };
    let ValueKind::Block(exit) = module.value(exit)?.kind else {
        return Ok(false);
    };
    let loops = module.loop_info(function)?;
    let Some(natural) = loops.loops().iter().find(|l| l.header() == header) else {
        return Ok(false);
    };
    if natural.contains(exit) {
        return Ok(false);
    }
    let successors = module.successors(predecessor)?;
    let Some(edge) = successors.iter().position(|&b| b == header) else {
        return Ok(false);
    };
    let anchor = *module
        .block(predecessor)?
        .instructions()
        .last()
        .ok_or(IrError::BrokenLink)?;
    if !matches!(
        module.instruction(anchor)?.opcode,
        Opcode::Br | Opcode::Switch
    ) {
        return Ok(false);
    }
    let dominance = module.dominance_info(function)?;
    if !dominance.value_available_on_edge(limit, predecessor, edge)?
        || !dominance.value_available_on_edge(recurrence.start, predecessor, edge)?
    {
        return Ok(false);
    }
    // All decline checks precede allocation or CFG edits. Split a branching
    // predecessor only after validating the entire rewrite, and compute the
    // initial distance on the actual entry path rather than bypass paths.
    let preheader = if successors == [header] {
        predecessor
    } else {
        let block = module.split_edge(predecessor, edge, None)?;
        module.move_block_before(block, header)?;
        block
    };
    let ty = Type::Integer(recurrence.bits);
    let zero = module.add_literal_constant(ty.clone(), "0")?;
    let initial = if start_literal
        .as_ref()
        .is_some_and(|n| n.to_bigint() == 0.into())
    {
        limit
    } else if limit == recurrence.start {
        zero
    } else if let (Some(limit), Some(start)) = (limit_literal, start_literal) {
        module.add_literal_constant(
            ty.clone(),
            &(limit.to_bigint() - start.to_bigint()).to_string(),
        )?
    } else {
        let anchor = *module.block(preheader)?.instructions().last().unwrap();
        let difference = module.insert_instruction_with_operands_before(
            anchor,
            Opcode::Sub,
            Some((ty.clone(), None)),
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            &[limit, recurrence.start],
        )?;
        module.instruction(difference)?.result.unwrap()
    };
    let step = module.add_literal_constant(ty, &(-recurrence.step.to_bigint()).to_string())?;
    module.set_phi_incomings(phi, &[(next, latch), (initial, preheader)])?;
    module.rewrite_instruction(
        update,
        Opcode::Add,
        InstructionData::IntegerArithmetic(IntegerFlags::default()),
        &[index, step],
    )?;
    let properties = module.instruction(compare)?.data().clone();
    module.rewrite_instruction(compare, Opcode::ICmp, properties, &[next, zero])?;
    Ok(true)
}
