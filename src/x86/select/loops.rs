//! Loops of the source function, for the choices that depend on where a value is read (Python's
//! `_source_loops`, `_loop_calls`, `_flags_pin_into_loop`).
use super::Selector;
use crate::graph::loops::{LoopId, LoopInfo, Member, compute_loopinfo};
use crate::hash::HashMap;
use crate::ir::{BlockId, ValueId};
use crate::mir::GenericOp;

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
            let mut predecessors: HashMap<BlockId, Vec<BlockId>> = HashMap::default();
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
                calls: HashMap::default(),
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

impl Selector<'_> {
    fn loop_contains(info: &LoopInfo<BlockId>, outer: LoopId, inner: Option<LoopId>) -> bool {
        let mut current = inner;
        while let Some(id) = current {
            if id == outer {
                return true;
            }
            current = info.loops[id.0].parent;
        }
        false
    }

    /// A genuinely updated loop argument in a small local index tree (Python
    /// `_loop_carried_address_index`).
    fn loop_carried_address_index(
        &mut self,
        index: ValueId,
        block: BlockId,
        loop_id: LoopId,
    ) -> bool {
        use crate::ir::ValueProducer;
        self.source_loops();
        let mut pending = vec![index];
        let mut seen: crate::hash::HashSet<ValueId> = crate::hash::HashSet::default();
        while !pending.is_empty() && seen.len() < 16 {
            let value = pending.pop().expect("pending");
            if !seen.insert(value) {
                continue;
            }
            match self.cx.value(value).owner {
                ValueProducer::Block(owner) if owner == block => {
                    let number = self.cx.value(value).number();
                    let edges = self.cx.block(block).incoming().to_vec();
                    let info = &self.loops.as_ref().expect("loops").info;
                    for edge in edges {
                        let source = self.cx.edge(edge).source;
                        let inside = Self::loop_contains(
                            info,
                            loop_id,
                            info.node_to_loop.get(&source).copied(),
                        );
                        if inside
                            && crate::isel::rewrite::matchers::operand_value(
                                self.cx,
                                self.cx.edge(edge).operands()[number],
                            ) != value
                        {
                            return true;
                        }
                    }
                }
                ValueProducer::Operation(owner)
                    if self.cx.operation(owner).block == Some(block)
                        && [
                            GenericOp::Add,
                            GenericOp::Sub,
                            GenericOp::Mul,
                            GenericOp::And,
                            GenericOp::Or,
                            GenericOp::Xor,
                            GenericOp::Shl,
                            GenericOp::Zext,
                            GenericOp::Sext,
                            GenericOp::Trunc,
                        ]
                        .iter()
                        .any(|op| op.id() == self.cx.opcode(owner)) =>
                {
                    pending.extend(crate::isel::rewrite::matchers::data_inputs(self.cx, owner));
                }
                _ => {}
            }
        }
        false
    }

    /// Fold an indexed probe whose computed pointer only escapes at loop exits (Python
    /// `_fold_loop_exit_address`): opening the local load's root lets placement delay the sum
    /// until an exit, without carrying another pointer through the back edge.
    pub(super) fn fold_loop_exit_address(
        &mut self,
        load: crate::ir::OperationId,
        pointer: ValueId,
    ) -> bool {
        use crate::ir::OperandOwner;
        use crate::isel::rewrite::matchers;
        if !matchers::matches(self.cx, pointer, &[GenericOp::PtrAdd]) {
            return false;
        }
        let addition = matchers::defining_op(self.cx, pointer).expect("a ptr_add");
        let block = self.cx.operation(load).block.expect("a placed load");
        if self.cx.operation(addition).block != Some(block) {
            return false;
        }
        let parts = matchers::data_inputs(self.cx, addition);
        let (base, offset) = (parts[0], parts[1]);
        if self.cx.value_block(base) == Some(block)
            || matchers::int_constant(self.cx, offset).is_some()
        {
            return false;
        }
        let base_block = self.cx.value_block(base);
        self.source_loops();
        let (loop_id, base_inside) = {
            let info = &self.loops.as_ref().expect("loops").info;
            let Some(&loop_id) = info.node_to_loop.get(&block) else {
                return false;
            };
            if info.loops[loop_id.0].depth == 0 {
                return false;
            }
            let base_loop = base_block.and_then(|b| info.node_to_loop.get(&b).copied());
            (loop_id, Self::loop_contains(info, loop_id, base_loop))
        };
        if base_inside || !self.loop_carried_address_index(offset, block, loop_id) {
            return false;
        }
        let mut exits = false;
        for &use_ in self.cx.value(pointer).uses().to_vec().iter() {
            match self.cx.operand(use_).owner {
                OperandOwner::Operation(user) => {
                    if self.cx.opcode(user) != GenericOp::Load.id()
                        || self.cx.operand(use_).number() != 0
                        || self.cx.operation(user).block != Some(block)
                    {
                        return false;
                    }
                }
                OperandOwner::Edge(edge) => {
                    let dest = self.cx.edge(edge).dest;
                    let info = &self.loops.as_ref().expect("loops").info;
                    if Self::loop_contains(info, loop_id, info.node_to_loop.get(&dest).copied()) {
                        return false;
                    }
                    exits = true;
                }
            }
        }
        exits
    }
}
