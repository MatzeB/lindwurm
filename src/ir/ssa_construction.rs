//! Lazy SSA construction with block sealing, explicit edge operands and trivial-argument removal.
//! Attach reads to IR operands before sealing, or read again afterwards to get the canonical ID.
//! Never change a sealed block's predecessors or remove arguments externally during construction.
use super::*;
use crate::hash::{HashMap, HashSet};
use std::collections::VecDeque;

#[derive(Default, Debug)]
struct BlockValues {
    values: HashMap<usize, ValueId>,
    incomplete: Vec<(ValueId, usize)>,
    sealed: bool,
}
#[derive(Default, Debug)]
pub struct SSAConstruct {
    blocks: HashMap<BlockId, BlockValues>,
    pending: VecDeque<(ValueId, usize)>,
    simplify: VecDeque<ValueId>,
    complete: HashSet<ValueId>,
    replacements: HashMap<ValueId, ValueId>,
}
impl SSAConstruct {
    pub fn new() -> Self {
        Self::default()
    }
    fn canonical(&mut self, mut value: ValueId) -> ValueId {
        let mut path = Vec::new();
        while let Some(&next) = self.replacements.get(&value) {
            path.push(value);
            value = next;
        }
        for old in path {
            self.replacements.insert(old, value);
        }
        value
    }
    pub fn write(&mut self, block: BlockId, index: usize, value: ValueId) {
        let value = self.canonical(value);
        self.blocks
            .entry(block)
            .or_default()
            .values
            .insert(index, value);
    }
    fn pad_edges<T, B>(context: &mut Context<T, B>, block: BlockId) {
        let count = context.block(block).arguments().len();
        for e in context.block(block).incoming().to_vec() {
            assert!(context.edge(e).operands().len() <= count);
            while context.edge(e).operands().len() < count {
                context.add_operand(OperandOwner::Edge(e), None);
            }
        }
    }
    fn read_inner<T: Clone, B>(
        &mut self,
        context: &mut Context<T, B>,
        block: BlockId,
        index: usize,
        ty: T,
    ) -> ValueId {
        if let Some(&v) = self.blocks.entry(block).or_default().values.get(&index) {
            let v = self.canonical(v);
            self.blocks.get_mut(&block).unwrap().values.insert(index, v);
            return v;
        }
        let arg = context.add_argument(block, ty);
        Self::pad_edges(context, block);
        let bv = self.blocks.get_mut(&block).unwrap();
        bv.values.insert(index, arg);
        if bv.sealed {
            self.pending.push_back((arg, index));
        } else {
            bv.incomplete.push((arg, index));
        }
        arg
    }
    pub fn read<T: Clone, B>(
        &mut self,
        context: &mut Context<T, B>,
        block: BlockId,
        index: usize,
        ty: T,
    ) -> ValueId {
        let value = self.read_inner(context, block, index, ty);
        self.drain(context);
        self.canonical(value)
    }
    pub fn seal_predecessors<T: Clone, B>(&mut self, context: &mut Context<T, B>, block: BlockId) {
        let bv = self.blocks.entry(block).or_default();
        if bv.sealed {
            return;
        }
        bv.sealed = true;
        Self::pad_edges(context, block);
        self.pending.extend(std::mem::take(&mut bv.incomplete));
        self.drain(context);
    }
    fn drain<T: Clone, B>(&mut self, context: &mut Context<T, B>) {
        while let Some((arg, index)) = self.pending.pop_front() {
            let ValueProducer::Block(block) = context.value(arg).owner else {
                unreachable!()
            };
            for e in context.block(block).incoming().to_vec() {
                let pred = context.edge(e).source;
                let ty = context.value(arg).ty.clone();
                let value = self.read_inner(context, pred, index, ty);
                let operand = context.edge(e).operands()[context.value(arg).number];
                context.set_operand(operand, Some(value));
            }
            self.complete.insert(arg);
            self.simplify.push_back(arg);
        }
        while let Some(arg) = self.simplify.pop_front() {
            if !self.complete.contains(&arg) {
                continue;
            }
            let ValueProducer::Block(block) = context.value(arg).owner else {
                unreachable!()
            };
            let mut same = None;
            let mut different = false;
            for &e in context.block(block).incoming() {
                let value = context
                    .operand(context.edge(e).operands()[context.value(arg).number])
                    .value
                    .unwrap();
                if value == arg {
                    continue;
                }
                if let Some(previous) = same {
                    if previous != value {
                        different = true;
                        break;
                    }
                } else {
                    same = Some(value);
                }
            }
            if different {
                continue;
            }
            let Some(same) = same else {
                continue;
            };
            let mut users = Vec::new();
            for &u in context.value(arg).uses() {
                let operand = context.operand(u);
                if let OperandOwner::Edge(e) = operand.owner {
                    let user = context.block(context.edge(e).dest).arguments()[operand.number];
                    if user != arg && self.complete.contains(&user) && !users.contains(&user) {
                        users.push(user);
                    }
                }
            }
            context.replace_uses_with(arg, Some(same));
            context.remove_block_argument(arg);
            self.replacements.insert(arg, same);
            self.complete.remove(&arg);
            self.simplify.extend(users);
        }
    }
}
