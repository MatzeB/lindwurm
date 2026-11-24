//! Target-aware offset extraction and grouping of exact operand fixups.
use super::{
    lsr_policy::{StrengthReductionPolicy, always_foldable},
    lsr_registers::{Register, Registers},
    lsr_uses::{ClassifiedCounterUse, UseKind, validate_snapshot},
    recurrence::{LoopRecurrences, RecurrenceError},
};
use crate::llvm_ir::{BlockId, InstructionId, IrError, OperandId, Type, ValueId};
use std::collections::HashMap;
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Fixup {
    pub user: InstructionId,
    pub operand: ValueId,
    /// The first operand slot of `user` that reads `operand`.
    pub slot: OperandId,
    /// Every slot of `user` that reads `operand`, `slot` first: one fixup stands for them all,
    /// as Python's `Fixup(user, operand)` does, and the rewrite replaces each.
    pub slots: Vec<OperandId>,
    pub post_increment: bool,
    pub offset: i64,
    pub fully_outside_loop: bool,
}
impl Fixup {
    /// The fixup once per slot, for the rewrite of each.
    pub fn per_slot(&self) -> impl Iterator<Item = Fixup> + '_ {
        self.slots.iter().map(|&slot| Fixup {
            slot,
            slots: vec![slot],
            ..self.clone()
        })
    }
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FixupGroup {
    pub expression: Register,
    pub kind: UseKind,
    pub access: Option<Type>,
    pub fixups: Vec<Fixup>,
    pub min_offset: i64,
    pub max_offset: i64,
    pub all_fixups_outside_loop: bool,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FixupGroups {
    pub header: BlockId,
    pub groups: Vec<FixupGroup>,
}
pub fn group_fixups(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    uses: &[ClassifiedCounterUse],
    policy: &impl StrengthReductionPolicy,
) -> Result<FixupGroups, RecurrenceError> {
    let module = analysis.module();
    if analysis.loop_info().loop_for_header(header)?.is_none() {
        return Err(RecurrenceError::InvalidLoop(header));
    }
    let mut groups: Vec<FixupGroup> = Vec::new();
    let mut map = HashMap::new();
    for use_ in uses {
        if use_.header != header {
            return Err(RecurrenceError::InvalidLoop(use_.header));
        }
        validate_snapshot(analysis, header, &use_.counter_use)?;
        if use_
            .operands
            .iter()
            .map(|operand| operand.slot)
            .collect::<Vec<_>>()
            != use_.counter_use.slots
        {
            return Err(IrError::BrokenLink.into());
        }
        let (immediate, without) =
            Registers::new(analysis, header)?.extract_immediate(&use_.expression)?;
        // One fixup for the user and the operand, whatever number of slots reads it (Python's
        // `CounterUse`): an address use where one of them is the address of an access, and
        // outside the loop where all of them are.
        let Some(operand) = use_
            .operands
            .iter()
            .find(|operand| operand.access.is_some())
            .or(use_.operands.first())
        else {
            continue;
        };
        let fully_outside_loop = use_.operands.iter().all(|o| o.fully_outside_loop);
        {
            let fold = always_foldable(
                policy,
                module,
                operand.kind,
                operand.access.as_ref(),
                None,
                immediate,
                true,
            )?;
            let (offset, expression) = if fold {
                (immediate, without.clone())
            } else {
                (0, use_.expression.clone())
            };
            let key = (expression.clone(), operand.kind);
            let mut index = map.get(&key).copied();
            if let Some(existing) = index
                && !reconcile(
                    policy,
                    module,
                    &mut groups[existing],
                    operand.access.as_ref(),
                    offset,
                    true,
                )?
            {
                index = None;
            }
            let index = match index {
                Some(index) => index,
                None => {
                    let index = groups.len();
                    map.insert(key, index);
                    groups.push(FixupGroup {
                        expression,
                        kind: operand.kind,
                        access: operand.access.clone(),
                        fixups: Vec::new(),
                        min_offset: offset,
                        max_offset: offset,
                        all_fixups_outside_loop: true,
                    });
                    index
                }
            };
            let group = &mut groups[index];
            group.all_fixups_outside_loop &= fully_outside_loop;
            group.fixups.push(Fixup {
                user: use_.counter_use.user,
                operand: use_.counter_use.operand,
                slot: use_.counter_use.slots[0],
                slots: use_.counter_use.slots.clone(),
                post_increment: use_.counter_use.post_increment,
                offset,
                fully_outside_loop,
            });
        }
    }
    Ok(FixupGroups { header, groups })
}
/// Python's `_reconcile_new_offset`: widen the group's offsets to take in `offset`,
/// where the target folds the whole span.
pub(super) fn reconcile(
    policy: &impl StrengthReductionPolicy,
    module: &crate::llvm_ir::Module,
    group: &mut FixupGroup,
    access: Option<&Type>,
    offset: i64,
    has_base_reg: bool,
) -> Result<bool, RecurrenceError> {
    let new_access = if group.kind == UseKind::Address && group.access.as_ref() != access {
        None
    } else {
        access.cloned()
    };
    let span = if offset < group.min_offset {
        group.max_offset.checked_sub(offset)
    } else if offset > group.max_offset {
        offset.checked_sub(group.min_offset)
    } else {
        Some(0)
    };
    let Some(span) = span else {
        return Ok(false);
    };
    if span != 0
        && !always_foldable(
            policy,
            module,
            group.kind,
            new_access.as_ref(),
            None,
            span,
            has_base_reg,
        )?
    {
        return Ok(false);
    }
    group.min_offset = group.min_offset.min(offset);
    group.max_offset = group.max_offset.max(offset);
    group.access = new_access;
    Ok(true)
}
