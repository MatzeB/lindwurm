//! Loop-closed SSA construction using value uses and dominance.
use crate::graph::loops::{LoopId, compute_loopinfo};
use crate::llvm_ir::{
    BlockId, FastMathFlags, InstructionData, InstructionId, IrError, Module, Opcode, OperandId,
    OperandOwner, Type, ValueId, ValueKind,
};
use std::collections::HashSet;

struct ExitPlan {
    value: ValueId,
    exit: BlockId,
    predecessors: Vec<BlockId>,
    uses: Vec<OperandId>,
}

/// Put the reachable natural loop identified by `header` into loop-closed SSA.
/// Each ordinary escaping use must be dominated by a loop exit that is itself
/// dominated by the producer. PHI uses occur on their incoming edges; existing
/// exit PHIs already close those uses. Selected exits must have only loop
/// predecessors. Unreachable uses, metadata and debug
/// records are left alone. Original handles and CFG remain unchanged.
///
/// Returns the added exit PHIs, or None without mutation if the header is not a
/// natural loop or a use needs more general SSA reconstruction. Escaping token,
/// and metadata results currently also decline. Plans are checked before
/// mutation. Input and completed output undergo module verification.
pub fn form_lcssa(
    module: &mut Module,
    header: BlockId,
) -> Result<Option<Vec<InstructionId>>, IrError> {
    let function = module.block(header)?.parent;
    module.verify()?;
    let cfg = module.control_flow_graph(function)?;
    let Some(entry) = cfg.entry() else {
        return Ok(None);
    };
    let loops = compute_loopinfo(
        entry,
        |b| cfg.predecessors(b).unwrap().to_vec(),
        |b| cfg.successors(b).unwrap().to_vec(),
    );
    let Some(id) = (1..loops.loops.len())
        .map(LoopId)
        .find(|&id| loops.header(id) == header)
    else {
        return Ok(None);
    };
    let members: HashSet<_> = loops.nodes_in(id).into_iter().collect();
    let dominance = cfg.dominance_info()?;
    let tree = dominance.dominator_tree().unwrap();
    if members.iter().any(|&block| !tree.dominates(header, block)) {
        return Ok(None);
    }
    let ordered: Vec<_> = cfg
        .blocks()
        .iter()
        .copied()
        .filter(|b| members.contains(b))
        .collect();
    let mut exits = Vec::new();
    for &block in &ordered {
        for &target in cfg.successors(block)? {
            if !members.contains(&target) && !exits.contains(&target) {
                exits.push(target);
            }
        }
    }
    let mut plans: Vec<ExitPlan> = Vec::new();
    for block in ordered {
        for &id in module.block(block)?.instructions() {
            let instruction = module.instruction(id)?;
            let Some(value) = instruction.result else {
                continue;
            };
            let first_plan = plans.len();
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
                if members.contains(&use_block) || !tree.is_reachable(use_block) {
                    continue;
                }
                if matches!(module.value(value)?.ty, Type::Token | Type::Metadata) {
                    return Ok(None);
                }
                let Some(exit) = exits
                    .iter()
                    .copied()
                    .find(|&exit| tree.dominates(block, exit) && tree.dominates(exit, use_block))
                else {
                    return Ok(None);
                };
                if cfg
                    .predecessors(exit)?
                    .iter()
                    .any(|block| !members.contains(block))
                {
                    return Ok(None);
                }
                if let Some(plan) = plans[first_plan..].iter_mut().find(|p| p.exit == exit) {
                    plan.uses.push(use_.operand);
                } else {
                    for &predecessor in cfg.predecessors(exit)? {
                        for (edge, &target) in cfg.successors(predecessor)?.iter().enumerate() {
                            if target == exit
                                && !dominance.value_available_on_edge(value, predecessor, edge)?
                            {
                                return Ok(None);
                            }
                        }
                    }
                    plans.push(ExitPlan {
                        value,
                        exit,
                        predecessors: cfg.predecessors(exit)?.to_vec(),
                        uses: vec![use_.operand],
                    });
                }
            }
        }
    }
    let mut added = Vec::new();
    for plan in plans {
        let anchor = module.block(plan.exit)?.instructions()[0];
        let mut operands = Vec::new();
        for predecessor in plan.predecessors {
            operands.extend([plan.value, module.block(predecessor)?.value]);
        }
        let phi = module.insert_instruction_with_operands_before(
            anchor,
            Opcode::Phi,
            Some((module.value(plan.value)?.ty.clone(), None)),
            InstructionData::Phi(FastMathFlags::default()),
            &operands,
        )?;
        let replacement = module.instruction(phi)?.result.unwrap();
        module.set_operands(
            &plan
                .uses
                .into_iter()
                .map(|slot| (slot, replacement))
                .collect::<Vec<_>>(),
        )?;
        added.push(phi);
    }
    module.verify()?;
    Ok(Some(added))
}
