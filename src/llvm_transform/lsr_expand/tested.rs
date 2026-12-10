//! Invariants made non-poison by a strictly dominating conditional branch.
use super::expressions::{NodeId, Nodes};
use super::*;
use crate::llvm_analysis::recurrence::{Expression, LoopRecurrences};
use crate::llvm_ir::BranchOperands;

/// A capture-time non-poison witness; valid only after `guard`. The scheduler
/// must still check read phase, dominance, and source availability.
#[derive(Clone, Copy)]
pub(super) struct GuardedSource {
    pub value: ValueId,
    pub guard: BlockId,
}

pub(super) struct TestedInvariant {
    header: BlockId,
    expression: Expression,
    value: ValueId,
    guard: BlockId,
}

/// Collect while the analysis still borrows the unmodified source graph.
/// Direct icmp operands propagate poison to the branch. A freeze, select, or
/// other intervening condition is not sufficient evidence for its operands.
///
/// With `only`, just the branches above that loop's header count: Python's expander belongs to
/// the loop being rewritten and remembers the values tested on the way to it
/// (`_remember_tested_invariants`), not those tested on the way to other loops of the function.
pub(super) fn capture(
    analysis: &mut LoopRecurrences<'_>,
    only: Option<BlockId>,
) -> Result<Vec<TestedInvariant>, ExpansionError> {
    let module = analysis.module();
    let loops = analysis.loop_info();
    let Some(tree) = loops.dominance_info().dominator_tree() else {
        return Ok(vec![]);
    };
    let mut candidates = vec![];
    for natural in loops.loops() {
        let header = natural.header();
        if !tree.is_reachable(header) || only.is_some_and(|only| only != header) {
            continue;
        }
        let mut block = tree.immediate_dominator(header);
        while let Some(guard) = block {
            block = tree.immediate_dominator(guard);
            let branch = *module
                .block(guard)?
                .instructions()
                .last()
                .ok_or(IrError::BrokenLink)?;
            let Some(BranchOperands::Conditional { condition, .. }) =
                module.instruction(branch)?.branch_operands()
            else {
                continue;
            };
            let condition = module
                .operand(condition)?
                .value
                .ok_or(IrError::BrokenLink)?;
            let ValueKind::Instruction(compare) = module.value(condition)?.kind else {
                continue;
            };
            let compare = module.instruction(compare)?;
            if compare.opcode != Opcode::ICmp {
                continue;
            }
            for &operand in compare.operands() {
                let value = module.operand(operand)?.value.ok_or(IrError::BrokenLink)?;
                let ValueKind::Instruction(source) = module.value(value)?.kind else {
                    continue;
                };
                if natural.contains(module.instruction(source)?.parent)
                    || analysis
                        .expressions()
                        .type_bits(module.value_type(value)?)?
                        .is_none()
                {
                    continue;
                }
                candidates.push((header, value, guard));
            }
        }
    }
    let mut result = vec![];
    let mut seen = HashSet::default();
    for (header, value, guard) in candidates {
        if !seen.insert((header, value, guard)) {
            continue;
        }
        if let Some(expression) = analysis.describe(header, value)?
            && analysis.is_loop_invariant(header, &expression)?
        {
            result.push(TestedInvariant {
                header,
                expression,
                value,
                guard,
            });
        }
    }
    Ok(result)
}

pub(super) fn index(
    inputs: &ExpansionInputs,
    nodes: &mut Nodes,
    emitter: &InstructionEmitter<'_, '_>,
) -> Result<HashMap<NodeId, Vec<GuardedSource>>, ExpansionError> {
    let mut result: HashMap<NodeId, Vec<GuardedSource>> = HashMap::default();
    for candidate in &inputs.tested {
        let root = match nodes.project(
            &candidate.expression,
            candidate.header,
            &inputs.data,
            emitter,
        ) {
            Ok(root) => root,
            Err(
                ExpansionError::PointerIndexWidth { .. }
                | ExpansionError::NonIntegralPointer(_)
                | ExpansionError::NonCanonicalLoop(_),
            ) => continue,
            Err(error) => return Err(error),
        };
        // Recurrence reads can reuse a consumed source only when its choices
        // are stable. The scheduler separately checks the requested phase and
        // actual placement, so a current read never supplies a post read.
        if nodes.contains_counter(root)
            && !super::chain_definedness::stable(emitter.module, candidate.value)?
        {
            continue;
        }
        result.entry(root).or_default().push(GuardedSource {
            value: candidate.value,
            guard: candidate.guard,
        });
    }
    Ok(result)
}
