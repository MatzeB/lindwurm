//! `x86_late_combine` (Python `x86/late_combine.py`, with `regalloc/post_regalloc_liveness.py`).
use crate::mir::{Context, MIFunction};
use crate::x86::policy::X86Policy;

pub fn x86_late_combine(_cx: &mut Context, _function: &mut MIFunction, _policy: &X86Policy) -> Result<(), String> {
    Err("x86_late_combine is not ported yet".into())
}
