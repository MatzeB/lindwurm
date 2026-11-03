//! `x86_insert_vzeroupper` (Python `x86/vzeroupper.py`).
use crate::mir::{Context, MIFunction};

pub fn x86_insert_vzeroupper(_cx: &mut Context, _function: &mut MIFunction) -> Result<(), String> {
    Err("x86_insert_vzeroupper is not ported yet".into())
}
