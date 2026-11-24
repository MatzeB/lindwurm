//! Native discovery of operand uses presented to IV-chain construction.
use super::{
    lsr_scev::modeled,
    recurrence::{Expression, LoopRecurrences, RecurrenceError},
};
use crate::llvm_ir::{
    BlockId, InstructionId, IrError, Module, Opcode, OperandId, ValueId, ValueKind,
};
use std::collections::{HashMap, HashSet};
mod grouping;
pub use grouping::{Chain, ChainBase, ChainCollection, ChainIncrement, MAX_CHAINS, collect_chains};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ChainUseKind {
    Body,
    LatchPhi,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ChainUse {
    pub kind: ChainUseKind,
    pub user: InstructionId,
    pub operand: ValueId,
    /// Exact value slots, including repeated occurrences of one operand.
    pub slots: Vec<OperandId>,
    /// One truncation is looked through, matching the reference getWideOperand.
    pub wide_operand: ValueId,
    pub expression: Expression,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ChainUseInventory {
    pub header: BlockId,
    pub latch: BlockId,
    /// Header-to-latch immediate-dominator path, in execution order. Every
    /// backedge execution crosses these blocks; an early exit may skip them.
    pub path: Vec<BlockId>,
    /// Processed terminal users, including ones with no eligible operand.
    pub body_users: Vec<InstructionId>,
    pub uses: Vec<ChainUse>,
}

/// Discover IV-chain operands among processed counter users on the path to a
/// unique latch, followed by the header PHIs' incoming latch value slots.
/// Ordinary uses require a progressing recurrence and a terminal/unmodeled
/// user. Described producers are skipped using the shared SCEV operand boundary.
/// Repeated operands produce one record with all exact slots in operand order.
///
/// Returns None when the loop has no unique latch. Foreign/cross-function
/// processed handles and invalid headers are errors. No graph mutation occurs;
/// expressions belong to this analysis arena. Recollect counter users and this
/// inventory after graph edits. This discovers inputs to chain construction;
/// it does not group chains, decide profitability, suppress fixups or rewrite.
pub fn collect_chain_uses(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    processed: &HashSet<InstructionId>,
) -> Result<Option<ChainUseInventory>, RecurrenceError> {
    let module = analysis.module();
    for &id in processed {
        if module.block(module.instruction(id)?.parent)?.parent != analysis.function() {
            return Err(IrError::CrossFunction.into());
        }
    }
    let natural = analysis
        .loop_info()
        .loop_for_header(header)?
        .ok_or(RecurrenceError::InvalidLoop(header))?;
    let Some(latch) = natural.latch() else {
        return Ok(None);
    };
    let tree = analysis
        .loop_info()
        .dominance_info()
        .dominator_tree()
        .ok_or(IrError::BrokenLink)?;
    // Python walks the dominators of the latch up to the header; where the header does not
    // dominate the latch (an irreducible cycle), up to the entry, and then adds the header.
    let mut path = Vec::new();
    let mut block = Some(latch);
    while let Some(current) = block.filter(|&current| current != header) {
        path.push(current);
        block = tree.immediate_dominator(current);
    }
    path.push(header);
    path.reverse();
    let mut uses = Vec::new();
    let mut body_users = Vec::new();
    for &block in &path {
        for &user in module.block(block)?.instructions() {
            let instruction = module.instruction(user)?;
            if instruction.opcode == Opcode::Phi
                || !processed.contains(&user)
                || scev_described(analysis, header, user)?
            {
                continue;
            }
            body_users.push(user);
            let mut groups: Vec<(ValueId, Vec<OperandId>)> = Vec::new();
            let mut indices = HashMap::new();
            for (index, &slot) in instruction.operands().iter().enumerate() {
                let data = module.operand(slot)?;
                if data.owner != crate::llvm_ir::OperandOwner::Instruction(user)
                    || data.index != index
                {
                    return Err(IrError::BrokenLink.into());
                }
                let operand = data.value.ok_or(IrError::BrokenLink)?;
                if !matches!(module.value(operand)?.kind, ValueKind::Instruction(_)) {
                    continue;
                }
                let group = *indices.entry(operand).or_insert_with(|| {
                    groups.push((operand, Vec::new()));
                    groups.len() - 1
                });
                groups[group].1.push(slot);
            }
            for (operand, slots) in groups {
                let Some(description) = analysis.describe(header, operand)? else {
                    continue;
                };
                if description.has_zero_step() {
                    continue;
                }
                if let Some(use_) =
                    chain_use(analysis, header, ChainUseKind::Body, user, operand, slots)?
                {
                    uses.push(use_);
                }
            }
        }
    }
    for &user in module.block(header)?.instructions() {
        let phi = module.instruction(user)?;
        if phi.opcode != Opcode::Phi {
            break;
        }
        let value = phi.result.ok_or(IrError::InvalidPhi)?;
        if analysis.expressions().value_bits(value)?.is_none() {
            continue;
        }
        for pair in phi.phi_incomings().ok_or(IrError::InvalidPhi)? {
            if module.operand(pair.predecessor)?.value != Some(module.block(latch)?.value) {
                continue;
            }
            let operand = module
                .operand(pair.value)?
                .value
                .ok_or(IrError::BrokenLink)?;
            if matches!(module.value(operand)?.kind, ValueKind::Instruction(_))
                && let Some(use_) = chain_use(
                    analysis,
                    header,
                    ChainUseKind::LatchPhi,
                    user,
                    operand,
                    vec![pair.value],
                )?
            {
                uses.push(use_);
            }
        }
    }
    Ok(Some(ChainUseInventory {
        header,
        latch,
        path,
        body_users,
        uses,
    }))
}

fn chain_use(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    kind: ChainUseKind,
    user: InstructionId,
    operand: ValueId,
    slots: Vec<OperandId>,
) -> Result<Option<ChainUse>, RecurrenceError> {
    let wide_operand = wide_operand(analysis.module(), operand)?;
    Ok(analysis
        .describe(header, wide_operand)?
        .map(|expression| ChainUse {
            kind,
            user,
            operand,
            slots,
            wide_operand,
            expression,
        }))
}

fn scev_described(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    user: InstructionId,
) -> Result<bool, RecurrenceError> {
    let instruction = analysis.module().instruction(user)?;
    let Some(value) = instruction.result else {
        return Ok(false);
    };
    if analysis.expressions().value_bits(value)?.is_none() {
        return Ok(false);
    }
    let description = analysis.describe_any(header, value)?;
    let opaque = match description {
        None => true,
        Some(expression) if expression.has_zero_step() => match expression.base {
            Some(base) => base == value,
            None => analysis.expressions_mut().unknown(value)?.as_ref() == Some(&expression.start),
        },
        _ => false,
    };
    Ok(!opaque || (instruction.opcode != Opcode::Phi && modeled(analysis.module(), user)?))
}

pub(crate) fn wide_operand(module: &Module, value: ValueId) -> Result<ValueId, RecurrenceError> {
    Ok(match module.value(value)?.kind {
        ValueKind::Instruction(id) if module.instruction(id)?.opcode == Opcode::Trunc => {
            let slot = *module
                .instruction(id)?
                .operands()
                .first()
                .ok_or(IrError::BrokenLink)?;
            module.operand(slot)?.value.ok_or(IrError::BrokenLink)?
        }
        _ => value,
    })
}
