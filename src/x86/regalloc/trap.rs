//! What ends a block that control never leaves (Python `x86/trap.py`).
//!
//! Selection makes an LLVM `unreachable` one of four terminators without edges:
//!
//! ```text
//!                           no unwind tables    unwind tables
//! emits nothing             `UNREACHABLE`       `UNREACHABLE_KEEP`
//! emits `ud2`               `TRAP`              `TRAP_KEEP`
//! ```
//!
//! As llc does, it emits nothing unless `llvm.trap` comes before it or
//! `X86Policy::trap_unreachable` asks for the trap: what precedes an `unreachable` is nearly
//! always a call that does not return. On Mach-O anything but such a call gets the trap, also as
//! in llc. See doc/x86_isel.md, "Unreachable", for what follows the call then.
//!
//! The two with `_KEEP` keep the caller's values recoverable (doc/x86_unwind.md). Their block has
//! no edge to the exit, yet an exception thrown by a noreturn call before it unwinds through the
//! function and has to find the caller's values of the callee-saved registers there, and a
//! debugger or profiler stopping anywhere on the way reads them from the rows too. The terminator
//! reads them, so they stay alive up to it, as a prologue's saves keep them for LLVM; it needs
//! none of them back in its register, since it never runs.
//!
//! Its operands are one GR64 operand per callee-saved register, in `PUSH_ORDER`'s order: a value
//! in some register satisfies one as it is. A value the allocator has spilled is not reloaded
//! for it: the allocator folds the operand, as it folds a reload into a memory form
//! ([`fold_trap`]). The folded trap reads the slot in that operand's place, which then reads
//! ARBITRARY.
//!
//! Python's `TrapProperties` also record the operands folded and the slots they read, for
//! `--check-regalloc` and `x86/stack_ssa.py`. The instruction's property layout (the generated
//! table's) has no such fields; a caller that needs them keeps the pairs itself.
use crate::hash::HashMap;

use crate::ir::OperationId;
use crate::isel::rewrite::builder::insert_before;
use crate::mir::x86_instructions::instruction_op;
use crate::mir::{Context, MIFunction, OperationProperties, add_mi_operand};
use crate::x86::access::{block_of, operand_value};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::{Opcode, TRAP_KEEP, UNREACHABLE_KEEP};
use crate::x86::registers::CLS_GR64;

use super::hooks::{Folded, SlotId};
use super::support::new_arbitrary;
use crate::x86::operands::PropValue;

/// Those that read the caller's values of the callee-saved registers.
pub const KEEPING: [Opcode; 2] = [TRAP_KEEP, UNREACHABLE_KEEP];

/// The terminator reading `slot` in place of operand `index`, for the allocator's reload folding;
/// every operand stays where it is. Returns the new trap and, for every operand but `index`, its
/// (unchanged) position; the slot is recorded in the properties.
pub fn fold_trap(
    cx: &mut Context,
    function: &MIFunction,
    operation: OperationId,
    index: usize,
    slot: SlotId,
) -> Folded {
    let opcode = opcode_of(cx, operation)
        .filter(|opcode| KEEPING.contains(opcode))
        .expect("a terminator that keeps values");
    let block = block_of(cx, operation);
    let name = instruction_op(cx, opcode);
    let mut properties = OperationProperties::machine(opcode);
    // The operands folded into slots and the slot each now reads instead.
    let mut folded = match cx
        .operation(operation)
        .properties::<OperationProperties>()
        .and_then(|p| p.fields().first())
    {
        Some(PropValue::TrapSlots(slots)) => slots.clone(),
        _ => Vec::new(),
    };
    folded.push((index, function.stack_objects[slot.0].name.clone()));
    properties.fields_mut()[0] = PropValue::TrapSlots(folded);
    let replacement = cx.add_operation(block, name, properties);
    let constraints = cx
        .operation(operation)
        .properties::<OperationProperties>()
        .expect("MIR properties")
        .operand_constraints
        .clone();
    // `position` also picks the operation's operand.
    #[allow(clippy::needless_range_loop)]
    for position in 0..cx.operation(operation).operands().len() {
        let constraint = constraints[position]
            .clone()
            .expect("a constrained operand");
        let value = if position == index {
            new_arbitrary(cx, block, CLS_GR64, Some(operation))
        } else {
            operand_value(cx, operation, position)
        };
        add_mi_operand(cx, replacement, Some(value), Some(constraint));
    }
    for result in cx.operation(operation).results().to_vec() {
        cx.transfer_result(result, replacement);
    }
    insert_before(cx, operation, replacement);
    cx.invalidate_operation(operation);
    let operands = cx.operation(replacement).operands().len();
    (
        replacement,
        (0..operands)
            .filter(|&position| position != index)
            .map(|p| (p, p))
            .collect::<HashMap<_, _>>(),
    )
}
