//! The x86 bindings of the register allocator's analyses (Python's `x86/regalloc_analyses.py`):
//! the pressure banks of `x86_pressure_banks()` and the copy classes of `copy_register_class()`,
//! which the allocator hands its own lookahead. The target-neutral analyses
//! (`x86::regalloc::analyses`) go into the driver's `ANALYSES` as they are.

use crate::mir::notes::Notes;
use crate::mir::{Context, MIFunction};
use crate::x86::policy::X86Policy;
use crate::x86::regalloc::analyses::{flow_notes, pressure_notes};
use crate::x86::regalloc::hooks::copy_register_class;
use crate::x86::schedule::pressure::x86_pressure_banks;

/// `regalloc.pressure`: the demand of each bank at each instruction.
pub fn x86_pressure_notes(
    context: &Context,
    function: &MIFunction,
    policy: &X86Policy,
) -> Result<Notes, String> {
    pressure_notes(
        context,
        function,
        &x86_pressure_banks(context, function, policy),
    )
}

/// `regalloc.flow`: the lookahead with the allocator's copy classes.
pub fn x86_flow_notes(context: &Context, function: &MIFunction) -> Result<Notes, String> {
    flow_notes(context, function, &copy_register_class)
}
