//! Align the entry of a small function the profile enters very often (Python
//! `x86/entry_alignment.py`).
//!
//! `x86_align_hot_entry` raises the preferred alignment of a `hot_entry` function's declaration
//! (`prefalign`, which emission honours) to 32 or 64 bytes where the code its entries run lies
//! within that many bytes of its start: the blocks from the entry to the last one that runs on at
//! least half of the entries. Such code then never crosses a 64-byte line, which on Intel's recent
//! cores costs a cycle each time a fetch block straddles one. Nothing executes the padding in
//! front of a function, so a misjudged size costs code size only.
//!
//! Byte sizes are not known before emission; as for small loops, instructions count about four
//! bytes each. A preferred alignment the function already has, from the front end or an
//! attribute, stays, and so does a default of 1 (optimizing for size). Runs last before emission,
//! after every pass that adds or removes code.

use crate::graph::block_frequency::compute_block_frequencies;
use crate::graph::loops::compute_loopinfo;
use crate::ir::BlockId;
use crate::mir::branch_probability::mir_branch_probabilities;
use crate::mir::generic::{GenericOp, GenericTrait};
use crate::mir::{Context, FunctionProperty, MIFunction};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::{ControlFlow, traits};

/// A block runs on the hot path when it runs at least this share of entries.
const HOT_SHARE: f64 = 0.5;
/// Instructions per alignment, at about four bytes each.
const INSTRUCTIONS: [(usize, u64); 2] = [(8, 32), (16, 64)];

/// How many instructions emission writes for `block`, as emission does: a jump to the next block
/// is none, a conditional branch neither of whose targets follows is two.
fn emitted_instructions(cx: &Context, block: BlockId, next_block: Option<BlockId>) -> usize {
    let terminator = cx.block(block).terminator();
    let mut count = 0;
    for &operation in cx.block(block).operations() {
        let Some(opcode) = opcode_of(cx, operation) else {
            // Python counts the generic operations that are MIR operations too, unless they emit
            // nothing: `arbitrary_state`, which has no NO_CODE there, counts (TODO_PYTHON.md).
            if let Some(generic) = GenericOp::from_id(cx.opcode(operation))
                && generic.has_trait(GenericTrait::MiOperation)
                && !generic.has_trait(GenericTrait::NoCode)
            {
                count += 1;
            }
            continue;
        };
        let info = opcode.info();
        if info.has_trait(traits::NO_CODE) {
            continue;
        }
        if Some(operation) == terminator {
            let targets: Vec<BlockId> = cx
                .block(block)
                .outgoing()
                .iter()
                .map(|&edge| cx.edge(edge).dest)
                .collect();
            match info.control_flow {
                ControlFlow::Jump | ControlFlow::Always => {
                    count += usize::from(Some(targets[0]) != next_block);
                    continue;
                }
                ControlFlow::Conditional => {
                    count += if next_block.is_some_and(|next| targets.contains(&next)) {
                        1
                    } else {
                        2
                    };
                    continue;
                }
                _ => {}
            }
        }
        count += 1;
    }
    count
}

/// The alignment that keeps the code `function`'s entries run within one line, or None where that
/// code is too large or holds an aligned block (Python `hot_entry_alignment`).
pub fn hot_entry_alignment(cx: &Context, function: &MIFunction) -> Option<u64> {
    let exit = function.exit(cx);
    let blocks: Vec<BlockId> = function
        .blocks(cx)
        .iter()
        .copied()
        .filter(|&block| Some(block) != exit)
        .collect();
    let entry_block = function.entry(cx).expect("an entry block");
    let loops = compute_loopinfo(
        entry_block,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    );
    let frequencies =
        compute_block_frequencies(&loops, &mir_branch_probabilities(cx, function, &loops));
    let entry = frequencies.frequency(blocks[0]);
    let last = (0..blocks.len())
        .rev()
        .find(|&index| frequencies.frequency(blocks[index]) >= HOT_SHARE * entry)
        .expect("the entry runs on every entry");
    if blocks[1..=last]
        .iter()
        .any(|&block| cx.block(block).properties.alignment > 1)
    {
        return None;
    }
    let count: usize = (0..=last)
        .map(|index| emitted_instructions(cx, blocks[index], blocks.get(index + 1).copied()))
        .sum();
    INSTRUCTIONS
        .iter()
        .find(|&&(limit, _)| count <= limit)
        .map(|&(_, alignment)| alignment)
}

/// Raise the preferred alignment of a small `hot_entry` function to keep the code its entries
/// run within a 64-byte line (Python `x86_align_hot_entry`).
pub fn x86_align_hot_entry(
    module: &mut crate::mir::Module,
    function: usize,
    default: u64,
) -> Result<(), String> {
    let (cx, mir_function) = (&module.contexts[function], &module.functions[function]);
    if !mir_function
        .properties
        .contains(&FunctionProperty::HotEntry)
        || default <= 1
    {
        return Ok(());
    }
    let Some(data) = module.data.as_mut() else {
        return Ok(());
    };
    let Some(value) = data.named_global(mir_function.name.as_bytes()) else {
        return Ok(());
    };
    let Ok(value) = data.value(value) else {
        return Ok(());
    };
    let crate::llvm_ir::ValueKind::Function(id) = value.kind else {
        return Ok(());
    };
    let mut properties = data
        .function(id)
        .map_err(|error| error.to_string())?
        .properties()
        .clone();
    if properties.preferred_alignment.is_some_and(|p| p != 0) {
        return Ok(());
    }
    if let Some(alignment) = hot_entry_alignment(cx, mir_function)
        && alignment > default.max(properties.alignment.unwrap_or(0))
    {
        properties.preferred_alignment = Some(alignment);
        data.set_function_properties(id, properties)
            .map_err(|error| error.to_string())?;
    }
    Ok(())
}
