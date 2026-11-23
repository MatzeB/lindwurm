//! Loops of the source function, for the choices that depend on where a value is read (Python's
//! `_source_loops`, `_loop_calls`, `_flags_pin_into_loop`).
use super::Selector;
use crate::graph::loops::{LoopId, LoopInfo, Member, compute_loopinfo};
use crate::ir::{BlockId, ValueId};
use crate::mir::GenericOp;
use std::collections::HashMap;

pub struct SourceLoops {
    pub info: LoopInfo<BlockId>,
    calls: HashMap<usize, bool>,
}

impl Selector<'_> {
    /// The loops of the source function, computed on first use.
    pub fn source_loops(&mut self) -> &mut SourceLoops {
        if self.loops.is_none() {
            let cx = &*self.cx;
            let blocks = self.source.blocks(cx);
            let successors = |b: BlockId| -> Vec<BlockId> {
                cx.block(b)
                    .outgoing()
                    .iter()
                    .map(|&e| cx.edge(e).dest)
                    .collect()
            };
            let mut predecessors: HashMap<BlockId, Vec<BlockId>> = HashMap::new();
            for &block in blocks {
                for successor in successors(block) {
                    predecessors.entry(successor).or_default().push(block);
                }
            }
            let entry = blocks[0];
            let info = compute_loopinfo(
                entry,
                |b| predecessors.get(&b).cloned().unwrap_or_default(),
                successors,
            );
            self.loops = Some(SourceLoops {
                info,
                calls: HashMap::new(),
            });
        }
        self.loops.as_mut().expect("loops")
    }

    /// Whether `loop_id` or a loop inside it calls a function: a value live across it then needs
    /// a callee-saved register or a stack slot.
    pub fn loop_calls(&mut self, loop_id: LoopId) -> bool {
        if let Some(&known) = self.source_loops().calls.get(&loop_id.0) {
            return known;
        }
        let members = self.source_loops().info.loops[loop_id.0].members.clone();
        let mut calls = false;
        for member in members {
            calls = calls
                || match member {
                    Member::Loop(inner) => self.loop_calls(inner),
                    Member::Node(block) => self.cx.block(block).operations().iter().any(|&o| {
                        matches!(
                            GenericOp::from_id(self.cx.opcode(o)),
                            Some(GenericOp::Call | GenericOp::Invoke)
                        )
                    }),
                };
        }
        self.source_loops().calls.insert(loop_id.0, calls);
        calls
    }

    /// Whether a reader in `block` of the flags of the instruction computing `value` would pin
    /// that instruction into a loop it is computed in front of: placement puts it with the reader
    /// of its flags, and every iteration would repeat it.
    pub fn flags_pin_into_loop(&mut self, value: ValueId, block: BlockId) -> bool {
        let Some(source_block) = self.cx.value_block(value) else {
            return false;
        };
        if self.block_map.get(&source_block) == Some(&block) {
            return false;
        }
        let reader =
            self.cx
                .value(value)
                .uses()
                .iter()
                .find_map(|&u| match self.cx.operand(u).owner {
                    crate::ir::OperandOwner::Operation(user) => {
                        let user_block = self.cx.operation(user).block?;
                        (self.block_map.get(&user_block) == Some(&block)).then_some(user_block)
                    }
                    _ => None,
                });
        let Some(reader) = reader else { return false };
        let loops = &self.source_loops().info;
        let reader_loop = loops.node_to_loop.get(&reader).copied();
        let mut current = loops.node_to_loop.get(&source_block).copied();
        // Unless some loop holds the reader and not the definition, the reader's loop is the
        // definition's or one around it.
        while let Some(id) = current {
            if Some(id) == reader_loop {
                break;
            }
            current = loops.loops[id.0].parent;
        }
        reader_loop.is_some() && current.is_none()
    }
}
