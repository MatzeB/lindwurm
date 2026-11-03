//! `x86_prologue_epilogue` (Python `x86/prologue_epilogue.py` and `x86/callee_saves.py`).
use crate::mir::{Context, MIFunction};
use crate::x86::policy::X86Policy;

pub fn x86_prologue_epilogue(_cx: &mut Context, _function: &mut MIFunction, _policy: &X86Policy) -> Result<(), String> {
    Err("x86_prologue_epilogue is not ported yet".into())
}
