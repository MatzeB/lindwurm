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
struct OrderedSelect {
    signed: bool,
    greater: ValueId,
    lesser: ValueId,
    greater_arm: ValueId,
    lesser_arm: ValueId,
}
/// Orient the condition as greater[=]lesser, retaining its true/false arms.
fn greater_arms(module: &Module, select: InstructionId) -> Result<Option<OrderedSelect>, IrError> {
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
    let [left, right] = compare.operands() else {
        return Err(IrError::InvalidOperandCount);
    };
    let (left, right) = (input(module, *left)?, input(module, *right)?);
    let (yes, no) = (input(module, true_value)?, input(module, false_value)?);
    Ok(match predicate {
        Sgt | Sge => Some(OrderedSelect {
            signed: true,
            greater: left,
            lesser: right,
            greater_arm: yes,
            lesser_arm: no,
        }),
        Ugt | Uge => Some(OrderedSelect {
            signed: false,
            greater: left,
            lesser: right,
            greater_arm: yes,
            lesser_arm: no,
        }),
        Slt | Sle => Some(OrderedSelect {
            signed: true,
            greater: right,
            lesser: left,
            greater_arm: yes,
            lesser_arm: no,
        }),
        Ult | Ule => Some(OrderedSelect {
            signed: false,
            greater: right,
            lesser: left,
            greater_arm: yes,
            lesser_arm: no,
        }),
        _ => None,
    })
}
fn plus_one(
    module: &Module,
    value: ValueId,
    base: ValueId,
) -> Result<Option<InstructionId>, IrError> {
    let Some(id) = instruction(module, value)? else {
        return Ok(None);
    };
    let add = module.instruction(id)?;
    if add.opcode != Opcode::Add {
        return Ok(None);
    }
    let [a, b] = add.operands() else {
        return Err(IrError::InvalidOperandCount);
    };
    let (a, b) = (input(module, *a)?, input(module, *b)?);
    Ok(
        ((a == base && constant(module, b, 1)?) || (b == base && constant(module, a, 1)?))
            .then_some(id),
    )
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
    let (counter, value) = if is_select(right)? {
        (left, right)
    } else if is_select(left)? {
        (right, left)
    } else {
        return Ok(None);
    };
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
    let Some(OrderedSelect {
        signed,
        greater,
        lesser,
        greater_arm,
        lesser_arm,
    }) = greater_arms(module, select)?
    else {
        return Ok(None);
    };
    let direct = greater_arm == greater && lesser_arm == lesser;
    let matched = if direct && constant(module, greater, 1)? {
        Some((if signed { Slt } else { Ult }, lesser))
    } else if direct && constant(module, lesser, 1)? {
        Some((if signed { Slt } else { Ult }, greater))
    } else if signed {
        // 1+smax(0,n): select n>=0 ? n+1 : 1 (strict
        // predicates are also valid: both arms equal one at n==0).
        let pair = if constant(module, lesser, 0)? && constant(module, lesser_arm, 1)? {
            Some((greater, greater_arm))
        } else if constant(module, greater, 0)? && constant(module, greater_arm, 1)? {
            Some((lesser, lesser_arm))
        } else {
            None
        };
        if let Some((bound, shifted)) = pair {
            if let Some(add) = plus_one(module, shifted, bound)? {
                let expression = analysis.describe(header, bound)?;
                let no_wrap = if module
                    .instruction(add)?
                    .integer_flags()
                    .is_some_and(|f| f.nsw)
                {
                    true
                } else if let Some(expression) = expression {
                    analysis
                        .expression_range(header, &expression, true, 0)?
                        .is_some_and(|range| {
                            range.high < (BigInt::from(1) << (recurrence.start.bits() - 1)) - 1
                        })
                } else {
                    false
                };
                no_wrap.then_some((Sle, bound))
            } else {
                None
            }
        } else {
            None
        }
    } else {
        None
    };
    let Some((mut predicate, bound)) = matched else {
        return Ok(None);
    };
    let Some(expression) = analysis.describe(header, bound)? else {
        return Ok(None);
    };
    if !analysis.is_loop_invariant(header, &expression)? {
        return Ok(None);
    }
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

/// Simplify maximum/select exit bounds for a unit counter starting at one.
/// Every rewritten test dominates the unique latch, exits on equality, and
/// uses an invariant bound. The signed offset form additionally requires n+1
/// not to wrap on defined source executions. This proves the counter cannot
/// pass its target before the test, rather than inferring it from modular SCEV.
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
        if !natural.contains(block) || !tree.is_reachable(block) || !tree.dominates(block, latch) {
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
