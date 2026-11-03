//! `x86_layout_frame` (Python `x86/frame.py`, with `regalloc/stack_coloring.py`,
//! `regalloc/stack_lifetimes.py` and `regalloc/liveness_query.py`).
use crate::mir::{Context, MIFunction};
use crate::x86::policy::X86Policy;

pub fn x86_layout_frame(
    _cx: &mut Context,
    _function: &mut MIFunction,
    _policy: &X86Policy,
    _stack_coloring: bool,
) -> Result<(), String> {
    Err("x86_layout_frame is not ported yet".into())
}
