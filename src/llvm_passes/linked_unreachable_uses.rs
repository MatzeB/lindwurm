//! Remove unreachable counter dependencies before strength-reduction planning.
use crate::llvm_analysis::{
    iv_users::collect_counter_uses,
    recurrence::{LoopRecurrences, RecurrenceError},
};
use crate::llvm_ir::{BlockId, Constant, DataLayout, IrError, Module};

/// Replace counter operands which cannot execute with same-typed poison. PHI
/// reachability is checked on each incoming edge, preserving reachable slots
/// even when they read the same SSA value as an unreachable incoming pair.
///
/// Collection and reachability use one immutable native graph snapshot. All
/// replacements commit in one verified operand transaction. No CFG edits or DCE
/// occur here; interned poison constants may remain on a failed commit. Rebuild
/// analyses after a successful change. Invalid loops fail before any mutation.
pub fn poison_unreachable_counter_uses(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
) -> Result<usize, RecurrenceError> {
    crate::llvm_passes::verify_between_passes(module)?;
    let function = module.block(header)?.parent;
    let mut analysis = LoopRecurrences::new(module, function, layout)?;
    let uses = collect_counter_uses(&mut analysis, header)?;
    let dominance = analysis.loop_info().dominance_info();
    let tree = dominance.dominator_tree().ok_or(IrError::BrokenLink)?;
    let mut unreachable = Vec::new();
    for use_ in uses.uses {
        let user = module.instruction(use_.user)?;
        for slot in use_.slots {
            if !tree.is_reachable(user.parent)
                || !tree.is_reachable(module.operand_use_block(slot)?)
            {
                unreachable.push((slot, module.value(use_.operand)?.ty.clone()));
            }
        }
    }
    drop(analysis);
    let mut assignments = Vec::with_capacity(unreachable.len());
    for (slot, ty) in unreachable {
        assignments.push((slot, module.add_constant_value(ty, Constant::Poison)?));
    }
    if !assignments.is_empty() {
        module.set_function_operands_and_verify(function, &assignments)?;
    }
    Ok(assignments.len())
}
