//! Place existing constant-step integer updates at the selected LSR point.
use crate::llvm_ir::{
    BlockId, Constant, InstructionId, IrError, Module, Opcode, OperandOwner, ValueKind,
};

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum IncrementPlacementError {
    Ir(IrError),
    InvalidLoop(BlockId),
    InvalidPosition(InstructionId),
}
impl From<IrError> for IncrementPlacementError {
    fn from(error: IrError) -> Self {
        Self::Ir(error)
    }
}
impl std::fmt::Display for IncrementPlacementError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for IncrementPlacementError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Self::Ir(error) => Some(error),
            _ => None,
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct IncrementPlacementReport {
    pub moved_increments: usize,
}
impl IncrementPlacementReport {
    pub fn changed(&self) -> bool {
        self.moved_increments != 0
    }
}

/// Move direct add/subtract constant-step header-PHI updates across blocks to
/// just before `position`, matching LSR's reused-increment cleanup. Commuted
/// addition is supported; reversed subtraction and other update shapes decline.
/// The point must be an ordinary insertion anchor within this natural loop.
///
/// Add/subtract may speculate poison but have no immediate execution effects.
/// Every use must be an instruction slot dominated by the proposed point;
/// auxiliary users conservatively retain the source placement. Checked motion
/// verifies operand availability, all existing SSA uses and structural legality
/// transactionally. A failed candidate move is declined with exact rollback.
/// CFG, operands, results, flags and attachments stay intact. Earlier successful
/// moves remain on a later error. No unique latch means no candidate moves.
pub fn place_lsr_increments(
    module: &mut Module,
    header: BlockId,
    position: InstructionId,
) -> Result<IncrementPlacementReport, IncrementPlacementError> {
    crate::llvm_transform::verify_between_passes(module)?;
    let function = module.block(header)?.parent;
    let target = module.instruction(position)?;
    if module.block(target.parent)?.parent != function {
        return Err(IrError::CrossFunction.into());
    }
    let loops = module.loop_info(function)?;
    let natural = loops
        .loop_for_header(header)?
        .ok_or(IncrementPlacementError::InvalidLoop(header))?;
    if !natural.contains(target.parent)
        || matches!(
            target.opcode,
            Opcode::Phi
                | Opcode::LandingPad
                | Opcode::CatchPad
                | Opcode::CleanupPad
                | Opcode::CatchSwitch
        )
    {
        return Err(IncrementPlacementError::InvalidPosition(position));
    }
    let Some(latch) = natural.latch() else {
        return Ok(IncrementPlacementReport::default());
    };
    let latch_value = module.block(latch)?.value;
    let phis: Vec<_> = module
        .block(header)?
        .instructions()
        .iter()
        .copied()
        .take_while(|&id| {
            module
                .instruction(id)
                .is_ok_and(|i| i.opcode == Opcode::Phi)
        })
        .collect();
    drop(loops);
    let mut report = IncrementPlacementReport::default();
    for phi in phis {
        let phi = module.instruction(phi)?;
        if phi.operands().len() != 4 {
            continue;
        }
        let value = phi.result.ok_or(IrError::InvalidPhi)?;
        let edge = phi
            .phi_incomings()
            .ok_or(IrError::InvalidPhi)?
            .find(|edge| {
                module
                    .operand(edge.predecessor)
                    .is_ok_and(|o| o.value == Some(latch_value))
            });
        let Some(edge) = edge else { continue };
        let increment = module
            .operand(edge.value)?
            .value
            .ok_or(IrError::BrokenLink)?;
        let ValueKind::Instruction(increment_id) = module.value(increment)?.kind else {
            continue;
        };
        let instruction = module.instruction(increment_id)?;
        if instruction.parent == module.instruction(position)?.parent
            || !matches!(instruction.opcode, Opcode::Add | Opcode::Sub)
        {
            continue;
        }
        let [a, b] = instruction.operands() else {
            return Err(IrError::InvalidOperandCount.into());
        };
        let (a, b) = (
            module.operand(*a)?.value.ok_or(IrError::BrokenLink)?,
            module.operand(*b)?.value.ok_or(IrError::BrokenLink)?,
        );
        let step = if a == value {
            b
        } else if instruction.opcode == Opcode::Add && b == value {
            a
        } else {
            continue;
        };
        if !matches!(
            module.value(step)?.constant,
            Some(Constant::Integer(_) | Constant::Bool(_))
        ) {
            continue;
        }
        let dominance = module.dominance_info(function)?;
        let mut dominates = true;
        for &slot in module.value(increment)?.uses() {
            if !matches!(module.operand(slot)?.owner, OperandOwner::Instruction(_))
                || !dominance.insertion_point_dominates_use(position, slot)?
            {
                dominates = false;
                break;
            }
        }
        drop(dominance);
        if !dominates {
            continue;
        }
        if module
            .move_instruction_before_and_verify_function(increment_id, position)
            .is_ok()
        {
            report.moved_increments += 1;
        }
    }
    crate::llvm_transform::verify_between_passes(module)?;
    Ok(report)
}
