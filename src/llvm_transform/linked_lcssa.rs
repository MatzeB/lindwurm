//! Loop-closed SSA construction using linked uses and general SSA repair.
use crate::llvm_ir::{
    BlockId, FastMathFlags, InstructionData, InstructionId, IrError, Module, Opcode, OperandId,
    OperandOwner, Type, ValueId, ValueKind,
};
use std::collections::{HashMap, HashSet};

struct ExitPlan {
    exit: BlockId,
    predecessors: Vec<BlockId>,
    uses: Vec<OperandId>,
}

enum ValuePlan {
    Direct {
        value: ValueId,
        exits: Vec<ExitPlan>,
    },
    Reconstruct {
        value: ValueId,
        exits: Vec<ExitPlan>,
        uses: Vec<(OperandId, BlockId)>,
    },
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
    let name = format!("{}.lcssa", module.name(value)?.unwrap_or_default());
    module.insert_instruction_with_operands_before(
        anchor,
        Opcode::Phi,
        Some((module.value(value)?.ty.clone(), Some(name.into()))),
        InstructionData::Phi(FastMathFlags::default()),
        &operands,
    )
}

/// Close ordinary reachable uses of the selected natural loop's results.
/// PHI uses occur on predecessor edges; existing loop-edge exit PHIs already
/// close those uses. Metadata/debug and unreachable uses are left alone.
///
/// Dedicated exits dominating uses retain the Python-compatible direct path.
/// Other cases construct exit boundaries and use native SSA reconstruction for
/// downstream merges and outside predecessors of non-dedicated exits. All
/// added exit and reconstruction PHIs are returned as cleanup candidates.
/// Original handles and CFG remain unchanged. This establishes LCSSA for the
/// selected loop; it does not recursively close newly introduced values in
/// other loops. Tokens are excluded, as required by LLVM's LCSSA convention.
/// Escaping metadata, swifterror storage and unavailable boundary values may decline.
/// None means no edits; all decline checks precede mutation. The input and
/// completed output undergo module verification.
pub fn form_lcssa(
    module: &mut Module,
    header: BlockId,
) -> Result<Option<Vec<InstructionId>>, IrError> {
    form_lcssa_with(module, header, true)
}

/// `form_lcssa` restricted to what Python's `form_lcssa` does: one PHI per
/// value in a dedicated exit dominating its uses. A use that would need a
/// merge of several exits declines, so strength reduction leaves such a loop
/// alone as Python does.
pub fn form_direct_lcssa(
    module: &mut Module,
    header: BlockId,
) -> Result<Option<Vec<InstructionId>>, IrError> {
    form_lcssa_with(module, header, false)
}

fn form_lcssa_with(
    module: &mut Module,
    header: BlockId,
    reconstruct: bool,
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
    let members: HashSet<_> = natural.blocks().iter().copied().collect();
    let reachable: HashSet<_> = tree.preorder.iter().copied().collect();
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
            // Only loop-edge inputs need the original result. Outside inputs
            // will be rewritten through exit definitions and SSA repair.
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
            let mut complete = true;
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
                    complete = false;
                    break;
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
            if complete {
                plans.push(ValuePlan::Direct {
                    value,
                    exits: direct,
                });
            } else {
                if !reconstruct || boundaries.is_empty() {
                    return Ok(None);
                }
                let exits = boundaries
                    .into_iter()
                    .map(|exit| {
                        Ok(ExitPlan {
                            exit,
                            predecessors: cfg.predecessors(exit)?.to_vec(),
                            uses: Vec::new(),
                        })
                    })
                    .collect::<Result<Vec<_>, IrError>>()?;
                plans.push(ValuePlan::Reconstruct { value, exits, uses });
            }
        }
    }
    let mut added = Vec::new();
    for plan in plans {
        match plan {
            ValuePlan::Direct { value, exits } => {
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
            ValuePlan::Reconstruct {
                value,
                exits,
                mut uses,
            } => {
                let ty = module.value(value)?.ty.clone();
                let mut definitions = Vec::new();
                let mut by_exit = HashMap::new();
                for exit in exits {
                    let phi = exit_phi(module, value, &exit)?;
                    let result = module.instruction(phi)?.result.unwrap();
                    definitions.push((exit.exit, result));
                    by_exit.insert(exit.exit, result);
                    for incoming in module.instruction(phi)?.phi_incomings().unwrap() {
                        let predecessor = module.operand(incoming.predecessor)?.value.unwrap();
                        let ValueKind::Block(block) = module.value(predecessor)?.kind else {
                            unreachable!()
                        };
                        if !members.contains(&block) && reachable.contains(&block) {
                            uses.push((incoming.value, block));
                        }
                    }
                    added.push(phi);
                }
                let mut direct = Vec::new();
                let mut reconstruct = Vec::new();
                for (slot, block) in uses {
                    if let Some(&value) = by_exit.get(&block) {
                        direct.push((slot, value));
                    } else {
                        reconstruct.push(slot);
                    }
                }
                // Exit-local ordinary uses must read the boundary PHI itself,
                // rather than the helper's value before its end definition.
                module.set_operands(&direct)?;
                if !reconstruct.is_empty() {
                    added.extend(module.repair_ssa_uses(
                        function,
                        ty,
                        &definitions,
                        &reconstruct,
                    )?);
                }
            }
        }
    }
    crate::llvm_transform::verify_between_passes(module)?;
    if module.loop_info(function)?.is_lcssa_form(header)? != Some(true) {
        return Err(IrError::InvalidLcssa);
    }
    Ok(Some(added))
}
