//! What the register allocator's analyses say about the printed MIR, for
//! `--print-analysis=regalloc.NAME` (the same names, and lines, as Python's
//! `regalloc/analyses.py`). Each is a function of the MIR alone, so the allocator can be compared
//! with Python's analysis by analysis.

use crate::ir::Trait;
use crate::mir::notes::{NoteItem, Notes};
use crate::mir::value_names;
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, MIFunction};
use crate::x86::policy::X86Policy;
use crate::x86::schedule::pressure::{LiveValues, compute_liveness, instruction_pressure, x86_pressure_banks};

pub const NAMES: [&str; 2] = ["regalloc.liveness", "regalloc.pressure"];

/// The notes of the analysis `name` about `function`.
pub fn run(name: &str, context: &Context, function: &MIFunction, policy: &X86Policy) -> Option<Notes> {
    Some(match name {
        "regalloc.liveness" => liveness_notes(context, function),
        "regalloc.pressure" => pressure_notes(context, function, policy),
        _ => return None,
    })
}

fn names_of(names: &std::collections::HashMap<crate::ir::ValueId, String>, values: &LiveValues) -> String {
    values.iter().map(|v| names[&v].as_str()).collect::<Vec<_>>().join(" ")
}

/// The values live into and out of each block, in the order the sparse liveness found them.
fn liveness_notes(context: &Context, function: &MIFunction) -> Notes {
    let mut notes = Notes::default();
    let names = value_names(context, function);
    let liveness = compute_liveness(context, function);
    for &block in function.blocks(context) {
        let info = &liveness[&block];
        notes.add(NoteItem::Block(block), format!("in {}", names_of(&names, &info.live_in)).trim_end());
        notes.add(NoteItem::Block(block), format!("out {}", names_of(&names, &info.live_out)).trim_end());
    }
    notes
}

/// The register demand of the GPR and XMM banks at each instruction, as `instruction_pressure`
/// counts it with the values live after it. Needs scheduled MIR before allocation.
fn pressure_notes(context: &Context, function: &MIFunction, policy: &X86Policy) -> Notes {
    let mut notes = Notes::default();
    let banks = x86_pressure_banks(context, function, policy);
    let liveness = compute_liveness(context, function);
    for &block in function.blocks(context) {
        let mut live = liveness[&block].live_out.clone();
        for &operation in context.block(block).operations().iter().rev() {
            if !context.has_trait(operation, &Trait::Unscheduled) {
                let counts: Vec<String> = banks
                    .iter()
                    .zip(["GPR", "XMM"])
                    .map(|(bank, name)| format!("{name}={}", instruction_pressure(context, bank, operation, &live.order)))
                    .collect();
                notes.add(NoteItem::Operation(operation), counts.join(" "));
            }
            step_backward(context, operation, &mut live);
        }
    }
    notes
}

/// What is live before `operation` given what is live after it.
fn step_backward(context: &Context, operation: crate::ir::OperationId, live: &mut LiveValues) {
    for &result in context.operation(operation).results() {
        live.remove(result);
    }
    for &operand in context.operation(operation).operands() {
        let value = crate::x86::access::value_of_operand(context, operand);
        // An ARBITRARY value is never live.
        if !is_arbitrary(context, value) {
            live.insert(value);
        }
    }
}
