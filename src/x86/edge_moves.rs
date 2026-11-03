//! `hoist_edge_moves` (Python `scheduler/edge_moves.py`).
use crate::mir::{Context, MIFunction};

/// `adjacency`: the macro-fusion policy when the CPU fuses (Python's `should_schedule_adjacent`).
pub fn hoist_edge_moves(
    _cx: &mut Context,
    _function: &MIFunction,
    _adjacency: Option<&dyn Fn(&Context, crate::ir::OperationId, crate::ir::OperationId) -> bool>,
) -> Result<(), String> {
    Err("hoist_edge_moves is not ported yet".into())
}
