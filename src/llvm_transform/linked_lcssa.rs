//! Loop-closed SSA construction for strength reduction (Python's `form_lcssa` in
//! `llvm_transform/loop_simplify.py`).
use crate::llvm_ir::{
    BlockId, FastMathFlags, InstructionData, InstructionId, IrError, Module, Opcode, OperandId,
    OperandOwner, Type, ValueId, ValueKind,
};

struct ExitPlan {
    exit: BlockId,
    predecessors: Vec<BlockId>,
    uses: Vec<OperandId>,
}

/// A value's exit PHIs, one per exit that dominates some of its uses outside the loop.
struct ValuePlan {
    value: ValueId,
    exits: Vec<ExitPlan>,
}

fn exit_phi(
    module: &mut Module,
    value: ValueId,
    exit: &ExitPlan,
) -> Result<InstructionId, IrError> {
    let anchor = module.block(exit.exit)?.instructions()[0];
    let mut operands = Vec::new();
    for &predecessor in &exit.predecessors {
        operands.extend([value, module.block(predecessor)?.value]);
    }
    // Python names it after the value, which may have no name.
    let name = [module.name(value)?.unwrap_or_default(), b".lcssa"].concat();

    module.insert_instruction_with_operands_before(
        anchor,
        Opcode::Phi,
        Some((module.value(value)?.ty.clone(), Some(name.into()))),
        InstructionData::Phi(FastMathFlags::default()),
        &operands,
    )
}

/// Close the uses outside the loop of `header` of the values its blocks define, as Python's
/// `form_lcssa` (`llvm_transform/loop_simplify.py`) does: one PHI per value in each dedicated exit
/// that dominates some of its uses, which then read the PHI. PHI uses occur on predecessor edges;
/// metadata/debug and unreachable uses are left alone, and tokens are excluded, as required by
/// LLVM's LCSSA convention. A use that no such exit dominates declines, so that strength reduction
/// leaves the loop alone, as does escaping metadata or swifterror storage.
///
/// None means no edits; all decline checks precede mutation. The input and completed output
/// undergo module verification. Returns the PHIs added.
pub fn form_lcssa(
    module: &mut Module,
    header: BlockId,
) -> Result<Option<Vec<InstructionId>>, IrError> {
    let function = module.block(header)?.parent;
    crate::llvm_transform::verify_between_passes(module)?;
    let loops = module.loop_info(function)?;
    let Some(natural) = loops.loop_for_header(header)? else {
        return Ok(None);
    };
    let cfg = loops.control_flow_graph();
    let dominance = loops.dominance_info();
    let tree = dominance.dominator_tree().unwrap();
    // Python's order: the loop's blocks as the function has them, and the exits as their
    // successors come up. The phis get their names in the order they are made.
    let ordered: Vec<BlockId> = module
        .function(function)?
        .blocks()
        .iter()
        .copied()
        .filter(|&block| natural.contains(block))
        .collect();
    let mut exits: Vec<BlockId> = Vec::new();
    for &block in &ordered {
        for &successor in cfg.successors(block)? {
            if !natural.contains(successor) && !exits.contains(&successor) {
                exits.push(successor);
            }
        }
    }
    let mut plans = Vec::new();
    for &block in &ordered {
        for &id in module.block(block)?.instructions() {
            let Some(value) = module.instruction(id)?.result else {
                continue;
            };
            if module.value(value)?.ty == Type::Token {
                continue;
            }
            let mut uses = Vec::new();
            for use_ in module.value_uses(value)? {
                let OperandOwner::Instruction(user) = use_.owner else {
                    continue;
                };
                let user = module.instruction(user)?;
                let use_block = if user.opcode == Opcode::Phi {
                    let slot = *user
                        .operands()
                        .get(use_.index | 1)
                        .ok_or(IrError::InvalidPhi)?;
                    let predecessor = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                    let ValueKind::Block(block) = module.value(predecessor)?.kind else {
                        return Err(IrError::InvalidPhi);
                    };
                    block
                } else {
                    user.parent
                };
                if !natural.contains(use_block) && tree.is_reachable(use_block) {
                    uses.push((use_.operand, use_block));
                }
            }
            if uses.is_empty() {
                continue;
            }
            if module.value(value)?.ty == Type::Metadata || module.is_swift_error_value(value)? {
                return Ok(None);
            }
            // The exits the value is available at: it dominates them and reaches them on every
            // edge from the loop.
            let mut boundaries = Vec::new();
            for &exit in &exits {
                if !tree.dominates(block, exit) {
                    continue;
                }
                let mut available = true;
                for &source in cfg.predecessors(exit)? {
                    if !natural.contains(source) {
                        continue;
                    }
                    for (edge, &target) in cfg.successors(source)?.iter().enumerate() {
                        if target == exit
                            && !dominance.value_available_on_edge(value, source, edge)?
                        {
                            available = false;
                        }
                    }
                }
                if available {
                    boundaries.push(exit);
                }
            }
            let mut direct: Vec<ExitPlan> = Vec::new();
            for &(slot, use_block) in &uses {
                let exit = boundaries.iter().copied().find(|&exit| {
                    tree.dominates(exit, use_block)
                        && cfg
                            .predecessors(exit)
                            .unwrap()
                            .iter()
                            .all(|&b| natural.contains(b))
                });
                let Some(exit) = exit else {
                    return Ok(None);
                };
                if let Some(plan) = direct.iter_mut().find(|plan| plan.exit == exit) {
                    plan.uses.push(slot);
                } else {
                    direct.push(ExitPlan {
                        exit,
                        predecessors: cfg.predecessors(exit)?.to_vec(),
                        uses: vec![slot],
                    });
                }
            }
            plans.push(ValuePlan {
                value,
                exits: direct,
            });
        }
    }
    let mut added = Vec::new();
    for ValuePlan { value, exits } in plans {
        for exit in exits {
            let phi = exit_phi(module, value, &exit)?;
            let replacement = module.instruction(phi)?.result.unwrap();
            module.set_operands(
                &exit
                    .uses
                    .into_iter()
                    .map(|slot| (slot, replacement))
                    .collect::<Vec<_>>(),
            )?;
            added.push(phi);
        }
    }
    crate::llvm_transform::verify_between_passes(module)?;
    if module.loop_info(function)?.is_lcssa_form(header)? != Some(true) {
        return Err(IrError::InvalidLcssa);
    }
    Ok(Some(added))
}
