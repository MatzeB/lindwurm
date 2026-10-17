//! Constant-stride recurrence analysis over linked LLVM values.
use crate::graph::loops::{LoopId, compute_loopinfo};
use crate::llvm_ir::{
    BlockId, FunctionId, InstructionId, InstructionOperands, IntegerConstantFold, IntegerValue,
    IrError, Module, Opcode, OperandId, Type, ValueId, ValueKind,
};
use std::collections::HashSet;

/// A two-input integer PHI with an add/sub update in a unique loop latch.
/// Handles are snapshots; recompute after editing the loop. The step is signed
/// and normalized to `bits`, describing modular arithmetic, not a no-wrap or
/// termination proof. Start and update remain the original graph values.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LinkedAffineRecurrence {
    pub header: BlockId,
    pub preheader: BlockId,
    pub latch: BlockId,
    pub phi: InstructionId,
    pub update: InstructionId,
    pub bits: u32,
    pub start: ValueId,
    pub step: IntegerValue,
}

fn input(module: &Module, slot: OperandId) -> Result<ValueId, IrError> {
    module.operand(slot)?.value.ok_or(IrError::BrokenLink)
}

/// Recognize reachable, reducible constant-stride recurrences without reading
/// names or instruction text. A preheader must have exactly one outgoing edge;
/// the header must have one outside predecessor and one latch. Nonmatching
/// PHIs, symbolic/poison strides, and non-latch updates are skipped. Unlinked
/// operands needed by the analysis are errors. No IR or use lists are changed.
pub fn analyze_affine_recurrences(
    module: &Module,
    function: FunctionId,
) -> Result<Vec<LinkedAffineRecurrence>, IrError> {
    analyze_affine_recurrences_impl(module, function, true)
}

// The countdown planner can accept a unique outside predecessor before it
// becomes a dedicated preheader. The public analysis retains its stricter
// contract; in this internal mode `preheader` denotes that predecessor.
pub(super) fn analyze_affine_recurrences_impl(
    module: &Module,
    function: FunctionId,
    require_preheader: bool,
) -> Result<Vec<LinkedAffineRecurrence>, IrError> {
    let cfg = module.control_flow_graph(function)?;
    let Some(entry) = cfg.entry() else {
        return Ok(Vec::new());
    };
    if !cfg.predecessors(entry)?.is_empty() {
        return Err(IrError::InvalidEntryBlock);
    }
    let dominance = cfg.dominator_tree().unwrap();
    let loops = compute_loopinfo(
        entry,
        |block| cfg.predecessors(block).unwrap().to_vec(),
        |block| cfg.successors(block).unwrap().to_vec(),
    );
    let mut result = Vec::new();
    for index in 1..loops.loops.len() {
        let id = LoopId(index);
        let header = loops.header(id);
        let members: HashSet<_> = loops.nodes_in(id).into_iter().collect();
        if members
            .iter()
            .any(|&block| !dominance.dominates(header, block))
        {
            continue;
        }
        let (inside, outside): (HashSet<_>, HashSet<_>) = cfg
            .predecessors(header)?
            .iter()
            .copied()
            .partition(|block| members.contains(block));
        if inside.len() != 1 || outside.len() != 1 {
            continue;
        }
        let latch = *inside.iter().next().unwrap();
        let preheader = *outside.iter().next().unwrap();
        if require_preheader && cfg.successors(preheader)? != [header] {
            continue;
        }
        for &phi in module.block(header)?.instructions() {
            let instruction = module.instruction(phi)?;
            if instruction.opcode != Opcode::Phi {
                break;
            }
            let phi_value = instruction.result.ok_or(IrError::InvalidPhi)?;
            let Type::Integer(bits) = module.value(phi_value)?.ty else {
                continue;
            };
            let inputs = instruction.phi_incomings().ok_or(IrError::InvalidPhi)?;
            if inputs.len() != 2 {
                continue;
            }
            let mut start = None;
            let mut backedge = None;
            for incoming in inputs {
                let value = input(module, incoming.value)?;
                match module.value(input(module, incoming.predecessor)?)?.kind {
                    ValueKind::Block(block) if block == preheader => start = Some(value),
                    ValueKind::Block(block) if block == latch => backedge = Some(value),
                    _ => {}
                }
            }
            let (Some(start), Some(backedge)) = (start, backedge) else {
                continue;
            };
            let ValueKind::Instruction(update) = module.value(backedge)?.kind else {
                continue;
            };
            let update_instruction = module.instruction(update)?;
            if update_instruction.parent != latch
                || module.value(backedge)?.ty != Type::Integer(bits)
                || !matches!(update_instruction.opcode, Opcode::Add | Opcode::Sub)
            {
                continue;
            }
            let Some(InstructionOperands::Binary { lhs, rhs }) = update_instruction.operand_roles()
            else {
                continue;
            };
            let (left, right) = (input(module, lhs)?, input(module, rhs)?);
            let stride = if left == phi_value {
                right
            } else if update_instruction.opcode == Opcode::Add && right == phi_value {
                left
            } else {
                continue;
            };
            if module.value(stride)?.kind != ValueKind::Constant {
                continue;
            }
            let IntegerConstantFold::Value(mut step) = module.fold_integer_constant(stride)? else {
                continue;
            };
            if update_instruction.opcode == Opcode::Sub {
                step = IntegerValue::from_bigint(&-step.to_bigint())
                    .normalized_to_bits(bits)
                    .ok_or(IrError::InvalidType)?;
            }
            result.push(LinkedAffineRecurrence {
                header,
                preheader,
                latch,
                phi,
                update,
                bits,
                start,
                step,
            });
        }
    }
    Ok(result)
}
