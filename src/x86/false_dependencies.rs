//! `x86_break_false_dependencies` (Python `x86/false_dependencies.py` and
//! `scheduler/false_dependencies.py`).
use crate::mir::{Context, MIFunction};

pub fn x86_break_false_dependencies(_cx: &mut Context, _function: &mut MIFunction) -> Result<(), String> {
    Err("x86_break_false_dependencies is not ported yet".into())
}
