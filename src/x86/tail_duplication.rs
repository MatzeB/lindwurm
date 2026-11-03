//! After-allocation tail duplication (Python `scheduler/tail_duplication.py`, `x86/passes.py`):
//! `x86_duplicate_return_blocks` (the second one, with registers assigned) and
//! `x86_duplicate_jump_targets`.
use crate::mir::{Context, MIFunction};

pub fn duplicate_return_blocks_allocated(_cx: &mut Context, _function: &mut MIFunction, _limit: usize) -> Result<(), String> {
    Err("x86_duplicate_return_blocks (after allocation) is not ported yet".into())
}

pub fn duplicate_jump_targets(_cx: &mut Context, _function: &mut MIFunction, _limit: usize) -> Result<(), String> {
    Err("x86_duplicate_jump_targets is not ported yet".into())
}
