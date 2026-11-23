//! What the register allocator's analyses say about the printed MIR, for
//! `--print-analysis=regalloc.NAME` (the same names, and lines, as Python's
//! `regalloc/analyses.py`). Each is a function of the MIR alone, so the allocator can be compared
//! with Python's analysis by analysis.

use crate::ir::Trait;
use crate::mir::notes::{NoteItem, Notes};
use crate::mir::state::is_arbitrary;
use crate::mir::value_names;
use crate::mir::{Context, MIFunction};
use crate::x86::policy::X86Policy;
use crate::x86::schedule::pressure::{
    LiveValues, compute_liveness, instruction_pressure, x86_pressure_banks,
};

pub const NAMES: [&str; 10] = [
    "regalloc.liveness",
    "regalloc.pressure",
    "regalloc.loops",
    "regalloc.flow",
    "regalloc.state",
    "cfg.frequency",
    "cfg.dominators",
    "cfg.postdominators",
    "x86.unwind.cfi_rows",
    "x86.lsda.exception_table",
];

/// The notes of the analysis `name` about `function`.
pub fn run(
    name: &str,
    context: &Context,
    function: &MIFunction,
    policy: &X86Policy,
) -> Option<Notes> {
    Some(match name {
        "regalloc.liveness" => liveness_notes(context, function),
        "regalloc.pressure" => pressure_notes(context, function, policy),
        "regalloc.loops" => loops_notes(context, function),
        "regalloc.flow" => flow_notes(context, function),
        "regalloc.state" => state_notes(context, function),
        "cfg.frequency" => crate::mir::cfg_analyses::frequency_notes(context, function),
        "cfg.dominators" => crate::mir::cfg_analyses::dominator_notes(context, function),
        "cfg.postdominators" => crate::mir::cfg_analyses::postdominator_notes(context, function),
        "x86.unwind.cfi_rows" => crate::x86::emit::unwind::cfi_notes(context, function)
            .unwrap_or_else(|error| {
                let mut notes = Notes::default();
                if let Some(entry) = function.entry(context) {
                    notes.add(NoteItem::Block(entry), format!("error: {error}"));
                }
                notes
            }),
        "x86.lsda.exception_table" => {
            crate::x86::emit::lsda::exception_table_notes(context, function)
        }
        _ => return None,
    })
}

fn names_of(
    names: &std::collections::HashMap<crate::ir::ValueId, String>,
    values: &LiveValues,
) -> String {
    values
        .iter()
        .map(|v| names[&v].as_str())
        .collect::<Vec<_>>()
        .join(" ")
}

/// The values live into and out of each block, in the order the sparse liveness found them.
fn liveness_notes(context: &Context, function: &MIFunction) -> Notes {
    let mut notes = Notes::default();
    let names = value_names(context, function);
    let liveness = compute_liveness(context, function);
    for &block in function.blocks(context) {
        let info = &liveness[&block];
        notes.add(
            NoteItem::Block(block),
            format!("in {}", names_of(&names, &info.live_in)).trim_end(),
        );
        notes.add(
            NoteItem::Block(block),
            format!("out {}", names_of(&names, &info.live_out)).trim_end(),
        );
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
                    .map(|(bank, name)| {
                        format!(
                            "{name}={}",
                            instruction_pressure(context, bank, operation, &live.order)
                        )
                    })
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

fn units_text(units: &crate::x86::registers::RegisterUnits) -> String {
    let mut digits = String::new();
    for limb in units.0.iter().rev() {
        if digits.is_empty() {
            if *limb != 0 {
                digits.push_str(&format!("{limb:x}"));
            }
        } else {
            digits.push_str(&format!("{limb:016x}"));
        }
    }
    format!("0x{}", if digits.is_empty() { "0" } else { &digits })
}

fn summary_text(summary: &crate::x86::regalloc::flow::Summary) -> String {
    let hints: Vec<String> = summary
        .hints
        .iter()
        .map(|h| format!("{}:{:.6}:{}", h.register.name(), h.weight, h.distance))
        .collect();
    format!(
        "distance={} weight={:.6} clobber={} affinity={} before={} hints=[{}]",
        summary.distance(),
        summary.use_weight,
        units_text(&summary.may_clobber),
        units_text(&summary.affinity_clobbers),
        units_text(&summary.local_before_use),
        hints.join(",")
    )
}

fn loops_and_frequencies(
    context: &Context,
    function: &MIFunction,
) -> (
    std::rc::Rc<crate::graph::loops::LoopInfo<crate::ir::BlockId>>,
    std::rc::Rc<crate::graph::block_frequency::BlockFrequencyInfo<crate::ir::BlockId>>,
) {
    let entry = function.entry(context).expect("an entry block");
    let loops = std::rc::Rc::new(crate::graph::loops::compute_loopinfo(
        entry,
        |b| context.predecessors(b),
        |b| context.successors(b),
    ));
    let probabilities =
        crate::mir::branch_probability::mir_branch_probabilities(context, function, &loops);
    let frequencies = std::rc::Rc::new(crate::graph::block_frequency::compute_block_frequencies(
        &loops,
        &probabilities,
    ));
    (loops, frequencies)
}

/// The loop depth of each block, whether it heads its loop, and its block frequency.
fn loops_notes(context: &Context, function: &MIFunction) -> Notes {
    let mut notes = Notes::default();
    let (loops, frequencies) = loops_and_frequencies(context, function);
    for &block in function.blocks(context) {
        let loop_id = loops.node_to_loop.get(&block).copied();
        let depth = loop_id.map_or(0, |l| loops.loops[l.0].depth);
        let header =
            loop_id.is_some_and(|l| loops.loops[l.0].depth > 0 && loops.header(l) == block);
        notes.add(
            NoteItem::Block(block),
            format!(
                "depth {depth}{} frequency {:.6}",
                if header { " header" } else { "" },
                frequencies.frequency(block)
            ),
        );
    }
    notes
}

/// What the allocator's lookahead says about each block argument at the top of its block and each
/// register result where it is defined.
fn flow_notes(context: &Context, function: &MIFunction) -> Notes {
    use crate::mir::Type;
    let mut notes = Notes::default();
    let names = value_names(context, function);
    let (loops, frequencies) = loops_and_frequencies(context, function);
    let liveness = compute_liveness(context, function);
    let flow = std::rc::Rc::new(crate::x86::regalloc::flow::compute_flow(
        context,
        function,
        &liveness,
        loops,
        Some(frequencies),
        Some(&|cx, v| crate::x86::regalloc::hooks::copy_register_class(cx, v)),
    ));
    let has_register = |v| matches!(context.value(v).ty, Type::Class(_) | Type::Register(_));
    for &block in function.blocks(context) {
        let mut cursor = flow.cursor(block);
        for &argument in context.block(block).arguments() {
            if has_register(argument) {
                notes.add(
                    NoteItem::Block(block),
                    format!(
                        "{}: {}",
                        names[&argument],
                        summary_text(&cursor.lookahead(argument))
                    ),
                );
            }
        }
        for &operation in context.block(block).operations() {
            cursor.move_to(operation);
            for &result in context.operation(operation).results() {
                if has_register(result) {
                    notes.add(
                        NoteItem::Operation(operation),
                        format!(
                            "{}: {}",
                            names[&result],
                            summary_text(&cursor.lookahead(result))
                        ),
                    );
                }
            }
        }
    }
    notes
}

/// The register of each block argument and of each value live into and out of each block.
fn state_notes(context: &Context, function: &MIFunction) -> Notes {
    let mut notes = Notes::default();
    let names = value_names(context, function);
    let liveness = compute_liveness(context, function);
    let registers = |values: &mut dyn Iterator<Item = crate::ir::ValueId>| -> String {
        values
            .map(|v| {
                let register = crate::x86::regalloc::alloc::assigned_register(context, v);
                format!("{}:{}", names[&v], register.map_or("-", |r| r.name()))
            })
            .collect::<Vec<_>>()
            .join(" ")
    };
    for &block in function.blocks(context) {
        let info = &liveness[&block];
        let args = registers(&mut context.block(block).arguments().iter().copied());
        notes.add(NoteItem::Block(block), format!("args {args}").trim_end());
        notes.add(
            NoteItem::Block(block),
            format!("in {}", registers(&mut info.live_in.iter())).trim_end(),
        );
        notes.add(
            NoteItem::Block(block),
            format!("out {}", registers(&mut info.live_out.iter())).trim_end(),
        );
    }
    notes
}
