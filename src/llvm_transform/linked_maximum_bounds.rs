//! Recover relational exit tests hidden by rotated-loop maximum bounds.
use super::ExitPreparationError;
use crate::llvm_analysis::recurrence::{LoopRecurrences, RecurrenceError};
use crate::llvm_ir::{
    BlockId, BranchOperands, Constant, DataLayout, IcmpPredicate, IcmpProperties, InstructionData,
    InstructionId, InstructionOperands, IrError, Module, Opcode, OperandId, ValueId, ValueKind,
};
use num_bigint::BigInt;

/// A rewritten comparison retains its identity and result users. `select` is a
/// preparation snapshot and may have been erased once its last use disappeared.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MaximumBoundRewrite {
    pub condition: InstructionId,
    pub select: InstructionId,
    pub counter: ValueId,
    pub bound: ValueId,
    pub predicate: IcmpPredicate,
}
fn input(module: &Module, slot: OperandId) -> Result<ValueId, IrError> {
    module.operand(slot)?.value.ok_or(IrError::BrokenLink)
}
fn instruction(module: &Module, value: ValueId) -> Result<Option<InstructionId>, IrError> {
    Ok(match module.value(value)?.kind {
        ValueKind::Instruction(id) => Some(id),
        _ => None,
    })
}
fn constant(module: &Module, value: ValueId, number: i64) -> Result<bool, IrError> {
    Ok(
        matches!(&module.value(value)?.constant, Some(Constant::Integer(value)) if value.to_bigint() == BigInt::from(number)),
    )
}
/// Python's `_select_maximum`: `select (icmp a, b), a, b` as a maximum, whether it is signed,
/// and its operands with a constant first, as SCEV orders them.
fn select_maximum(
    module: &Module,
    select: InstructionId,
) -> Result<Option<(bool, ValueId, ValueId)>, IrError> {
    use IcmpPredicate::*;
    let Some(InstructionOperands::Select {
        condition,
        true_value,
        false_value,
    }) = module.instruction(select)?.operand_roles()
    else {
        return Ok(None);
    };
    let Some(compare) = instruction(module, input(module, condition)?)? else {
        return Ok(None);
    };
    let compare = module.instruction(compare)?;
    let Some(predicate) = compare.icmp_predicate() else {
        return Ok(None);
    };
    let [lhs, rhs] = compare.operands() else {
        return Err(IrError::InvalidOperandCount);
    };
    let (lhs, rhs) = (input(module, *lhs)?, input(module, *rhs)?);
    let (yes, no) = (input(module, true_value)?, input(module, false_value)?);
    let signed = match predicate {
        Sgt | Sge | Slt | Sle => true,
        Ugt | Uge | Ult | Ule => false,
        _ => return Ok(None),
    };
    let greater = matches!(predicate, Sgt | Sge | Ugt | Uge);
    if !(if greater {
        yes == lhs && no == rhs
    } else {
        yes == rhs && no == lhs
    }) {
        return Ok(None);
    }
    let lhs_constant = matches!(module.value(lhs)?.constant, Some(Constant::Integer(_)));
    Ok(Some(if lhs_constant {
        (signed, lhs, rhs)
    } else {
        (signed, rhs, lhs)
    }))
}
fn plan(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    condition: InstructionId,
    loop_blocks: &std::collections::HashSet<BlockId>,
) -> Result<Option<MaximumBoundRewrite>, ExitPreparationError> {
    use IcmpPredicate::*;
    let module = analysis.module();
    let compare = module.instruction(condition)?;
    let Some(original @ (Eq | Ne)) = compare.icmp_predicate() else {
        return Ok(None);
    };
    let [left, right] = compare.operands() else {
        return Err(IrError::InvalidOperandCount.into());
    };
    let (left, right) = (input(module, *left)?, input(module, *right)?);
    let is_select = |value| -> Result<bool, IrError> {
        let Some(id) = instruction(module, value)? else {
            return Ok(false);
        };
        Ok(module.instruction(id)?.opcode == Opcode::Select)
    };
    // Python's `_optimize_max` takes the select as the compare's second operand only.
    if !is_select(right)? {
        return Ok(None);
    }
    let (counter, value) = (left, right);
    let Some(select) = instruction(module, value)? else {
        return Ok(None);
    };
    if module.instruction(select)?.opcode != Opcode::Select
        || module.ordinary_uses(value)?.len() != 1
        // The trip count is invariant in the loop, so the select must be defined before it.
        || loop_blocks.contains(&module.instruction(select)?.parent)
    {
        return Ok(None);
    }
    let Some(recurrence) = analysis.describe(header, counter)? else {
        return Ok(None);
    };
    if recurrence.base.is_some()
        || !recurrence.start.is_constant()
        || !recurrence.step.is_constant()
        || recurrence.start.constant().to_bigint() != BigInt::from(1)
        || recurrence.step.constant().to_bigint() != BigInt::from(1)
    {
        return Ok(None);
    }
    let Some((signed, low, bound)) = select_maximum(module, select)? else {
        return Ok(None);
    };
    // Python's form `1 + smax(0, n)` needs a select arm `n + 1`, which `_select_maximum`
    // never leaves (its arms are the compared values), so only `max(1, n)` remains.
    if !constant(module, low, 1)? {
        return Ok(None);
    }
    let mut predicate = if signed { Slt } else { Ult };
    if original == Eq {
        predicate = predicate.inverse();
    }
    Ok(Some(MaximumBoundRewrite {
        condition,
        select,
        counter,
        bound,
        predicate,
    }))
}

/// Python's `_optimize_max` (LLVM's `OptimizeMax()`): an exit test `i == max(1, n)` of a
/// counter {1,+,1}, the select defined before the loop and second in the compare, becomes
/// `i < n` where the equal edge leaves the loop, in any exiting block of a loop whose latch
/// exits.
///
/// Source/output verify; each comparison rewrite preserves result/operand
/// identities and drops stale flags/metadata. Successful earlier rewrites
/// survive a later error. Only newly unused selects/condition compares are
/// erased; unrelated instructions are left to the pipeline's DCE.
pub fn simplify_lsr_maximum_bounds(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
) -> Result<Vec<MaximumBoundRewrite>, ExitPreparationError> {
    crate::llvm_transform::verify_between_passes(module)?;
    let function = module.block(header)?.parent;
    let loops = module.loop_info(function)?;
    let natural = loops
        .loop_for_header(header)?
        .ok_or(RecurrenceError::InvalidLoop(header))?;
    let Some(latch) = natural.latch() else {
        return Ok(vec![]);
    };
    if !loops
        .control_flow_graph()
        .successors(latch)?
        .iter()
        .any(|&b| !natural.contains(b))
    {
        return Ok(vec![]);
    }
    let tree = loops
        .dominance_info()
        .dominator_tree()
        .ok_or(IrError::BrokenLink)?;
    let mut candidates = vec![];
    let loop_blocks: std::collections::HashSet<BlockId> = module
        .function(function)?
        .blocks()
        .iter()
        .copied()
        .filter(|&b| natural.contains(b))
        .collect();
    for &block in module.function(function)?.blocks() {
        // As in Python, the exiting block need not dominate the latch.
        if !natural.contains(block) || !tree.is_reachable(block) {
            continue;
        }
        let &branch = module
            .block(block)?
            .instructions()
            .last()
            .ok_or(IrError::BrokenLink)?;
        let Some(BranchOperands::Conditional {
            condition,
            true_destination,
            false_destination,
        }) = module.instruction(branch)?.branch_operands()
        else {
            continue;
        };
        let Some(condition) = instruction(module, input(module, condition)?)? else {
            continue;
        };
        let Some(predicate @ (IcmpPredicate::Eq | IcmpPredicate::Ne)) =
            module.instruction(condition)?.icmp_predicate()
        else {
            continue;
        };
        let destination = |slot| -> Result<BlockId, IrError> {
            match module.value(input(module, slot)?)?.kind {
                ValueKind::Block(b) => Ok(b),
                _ => Err(IrError::BrokenLink),
            }
        };
        let equal = destination(if predicate == IcmpPredicate::Eq {
            true_destination
        } else {
            false_destination
        })?;
        let unequal = destination(if predicate == IcmpPredicate::Eq {
            false_destination
        } else {
            true_destination
        })?;
        if !natural.contains(equal) && natural.contains(unequal) && !candidates.contains(&condition)
        {
            candidates.push(condition);
        }
    }
    drop(loops);
    let mut rewritten = vec![];
    for condition in candidates {
        let mut analysis = super::loop_analysis::open(module, function, layout)?;
        let Some(rewrite) = plan(&mut analysis, header, condition, &loop_blocks)? else {
            continue;
        };
        drop(analysis);
        let select_condition = input(module, module.instruction(rewrite.select)?.operands()[0])?;
        module.rewrite_instruction(
            condition,
            Opcode::ICmp,
            InstructionData::IntegerCompare(Some(IcmpProperties {
                predicate: rewrite.predicate,
                samesign: false,
            })),
            &[rewrite.counter, rewrite.bound],
        )?;
        let select_value = module
            .instruction(rewrite.select)?
            .result
            .ok_or(IrError::BrokenLink)?;
        if module.value(select_value)?.uses().is_empty() {
            module.erase_instruction(rewrite.select)?;
        }
        if module.value(select_condition)?.uses().is_empty()
            && let Some(id) = instruction(module, select_condition)?
        {
            module.erase_instruction(id)?;
        }
        rewritten.push(rewrite);
    }
    crate::llvm_transform::verify_between_passes(module)?;
    Ok(rewritten)
}
