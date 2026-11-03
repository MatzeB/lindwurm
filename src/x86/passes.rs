//! Small structural passes on x86 machine MIR (Python `x86/passes.py`).

use crate::ir::BlockId;
use crate::mir::{BlockProperties, Context, MIFunction};
use crate::x86::instructions::{ControlFlow, JMP_1};

/// Whether the block ends in a jump to a `blockaddress`: an indirect jump no jump table
/// dispatches (Python `is_block_address_branch`).
fn is_block_address_branch(context: &Context, block: BlockId) -> bool {
    let Some(&terminator) = context.block(block).operations().last() else { return false };
    let Some(opcode) = crate::mir::x86_instructions::instruction_of(context, context.operation(terminator).name)
    else {
        return false;
    };
    opcode.info().control_flow == ControlFlow::Indirect && context.block(block).properties.jump_table.is_none()
}

/// Put a block on the edge `edge`, named for its ends; the label of a `blockaddress` goes along
/// where the source jumps to one.
fn split_edge(context: &mut Context, function: &MIFunction, edge: crate::ir::EdgeId) -> BlockId {
    let (source, target) = (context.edge(edge).source, context.edge(edge).dest);
    let stem = format!("{}_{}", context.block(source).label, context.block(target).label);
    let mut label = stem.clone();
    let mut counter = 0;
    let taken: std::collections::HashSet<String> =
        function.blocks(context).iter().map(|&b| context.block(b).label.clone()).collect();
    while taken.contains(&label) {
        label = format!("{stem}.{counter}");
        counter += 1;
    }
    let moves_address = context.block(target).properties.block_address.is_some() && is_block_address_branch(context, source);
    let block = context.split_edge(edge, label, BlockProperties::default());
    if moves_address {
        let address = context.block_properties_mut(target).block_address.take();
        context.block_properties_mut(block).block_address = address;
    }
    block
}

/// Give every critical edge its own block, and every normal invoke edge that carries values:
/// edge copies run before their source terminator, so a copy into a caller-saved register has to
/// run after the call's clobbers. The new blocks jump on.
pub fn split_critical_edges(context: &mut Context, function: &MIFunction) {
    let mut blocks: Vec<BlockId> = Vec::new();
    for edge in context.critical_edges(function.body) {
        blocks.push(split_edge(context, function, edge));
    }
    for block in function.blocks(context).to_vec() {
        let Some(&terminator) = context.block(block).operations().last() else { continue };
        let Some(opcode) = crate::mir::x86_instructions::instruction_of(context, context.operation(terminator).name)
        else {
            continue;
        };
        if opcode.info().control_flow == ControlFlow::Invoke {
            let first = context.block(block).outgoing()[0];
            if !context.edge(first).operands().is_empty() {
                blocks.push(split_edge(context, function, first));
            }
        }
    }
    for block in blocks {
        crate::x86::builder::MachineBuilder::new(JMP_1, block).build(context).expect("a jump");
    }
}
