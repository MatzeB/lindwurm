//! `layout_blocks` (Python `scheduler/block_layout.py`, called from `x86/passes.py` with the policy
//! loop alignment and `x86_calls_itself`).
use crate::mir::{Context, MIFunction};
use crate::x86::policy::X86Policy;

pub fn layout_blocks(_cx: &mut Context, _function: &mut MIFunction, _policy: &X86Policy) -> Result<(), String> {
    Err("layout_blocks is not ported yet".into())
}
