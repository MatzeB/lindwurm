//! `x86_reconstruct_stack_contents` (Python `x86/stack_ssa.py` and `regalloc/stack_ssa.py`).
use crate::mir::{Context, MIFunction};

pub fn x86_reconstruct_stack_contents(_cx: &mut Context, _function: &mut MIFunction) -> Result<(), String> {
    Err("x86_reconstruct_stack_contents is not ported yet".into())
}
