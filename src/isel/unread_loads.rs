//! Remove loads whose value nothing reads, before instruction selection (Python's
//! `isel/unread_loads.py`).
//!
//! Deletes every generic load that is neither volatile nor atomic and whose value no operation
//! with an effect needs, together with whatever only such loads and dead operations read; the
//! state users of a deleted load take the state it read. This is LLVM's DAGCombiner deleting a
//! load whose value is unused (visitLOAD). It runs after vector legalization, which splits a
//! wide load into a load per register or lane whatever its users read.
use super::rewrite::matchers;
use crate::ir::OperationId;
use crate::mir::generic::GenericProps;
use crate::mir::{Context, GenericOp, MIFunction};

/// A load that may go when its value is unread: neither volatile nor atomic.
pub fn unordered_load(context: &Context, operation: OperationId) -> bool {
    context.opcode(operation) == GenericOp::Load.id()
        && matches!(
            matchers::generic(context, operation),
            GenericProps::Load(load) if !load.volatile && load.ordering.is_none()
        )
}

/// Remove the unread loads of generic MIR; return whether MIR changed.
pub fn remove_unread_loads(context: &mut Context, function: &MIFunction) -> bool {
    crate::mir::dead_code::remove_dead_code_with(context, function, Some(&unordered_load))
}
