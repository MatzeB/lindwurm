//! Lazy SSA construction with block sealing, explicit edge operands and trivial-argument removal.
//! Attach reads to IR operands before sealing, or read again afterwards to get the canonical ID.
//! Never change a sealed block's predecessors or remove arguments externally during construction.
use super::*;
use crate::hash::HashMap;
use std::collections::VecDeque;

#[derive(Default, Debug)]
struct BlockValues {
    values: HashMap<usize, ValueId>,
    incomplete: Vec<(ValueId, usize)>,
    sealed: bool,
}
/// The arguments a value's uses on edges feed, with the number of uses, by first use.
#[derive(Default, Debug)]
struct Fed {
    order: Vec<ValueId>,
    counts: HashMap<ValueId, usize>,
}
impl Fed {
    fn add(&mut self, user: ValueId, count: usize) {
        let entry = self.counts.entry(user).or_insert(0);
        if *entry == 0 {
            self.order.push(user);
        }
        *entry += count;
    }
}
#[derive(Default, Debug)]
pub struct SSAConstruct {
    blocks: HashMap<BlockId, BlockValues>,
    pending: VecDeque<(ValueId, usize)>,
    simplify: VecDeque<ValueId>,
    replacements: HashMap<ValueId, ValueId>,
    /// Per complete argument, its incoming values other than itself, with the number of edges
    /// that pass each: what deciding whether it is trivial reads, instead of its edges. Its keys
    /// are the complete arguments.
    incoming: HashMap<ValueId, HashMap<ValueId, usize>>,
    /// Per value, the arguments its uses on edges set here feed, with the number of such uses,
    /// in the order of the first of them in its use list: the users a replacement looks at.
    feeds: HashMap<ValueId, Fed>,
    /// The use lists the replacements change, kept aside while they do (`DeferredUses`): for
    /// one `drain`, or for all of [`Self::seal_all`].
    uses: Option<super::deferred_uses::DeferredUses>,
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
        for i in 0..context.block(block).incoming().len() {
            let e = context.block(block).incoming()[i];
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
    /// Seal `blocks` in order. The use lists the trivial arguments leave are written back once,
    /// at the end: a chain of arguments that become trivial from its end moves the uses gathered
    /// so far at each step. Between the seals nothing else may change the context.
    pub fn seal_all<T: Clone, B>(&mut self, context: &mut Context<T, B>, blocks: &[BlockId]) {
        assert!(self.uses.is_none(), "seal_all inside drain");
        self.uses = Some(super::deferred_uses::DeferredUses::new());
        for &block in blocks {
            self.seal_predecessors(context, block);
        }
        self.uses.take().unwrap().finish(context);
        self.check_incoming(context);
    }
    /// Dev builds: the incoming counts are those of the edges.
    fn check_incoming<T, B>(&self, context: &Context<T, B>) {
        if !cfg!(debug_assertions) {
            return;
        }
        for (&arg, counts) in &self.incoming {
            let ValueProducer::Block(block) = context.value(arg).owner else {
                unreachable!()
            };
            let mut scanned: HashMap<ValueId, usize> = HashMap::default();
            for &e in context.block(block).incoming() {
                let value = context
                    .operand(context.edge(e).operands()[context.value(arg).number])
                    .value
                    .unwrap();
                if value != arg {
                    *scanned.entry(value).or_default() += 1;
                }
            }
            assert_eq!(&scanned, counts, "stale incoming counts");
        }
    }
    fn drain<T: Clone, B>(&mut self, context: &mut Context<T, B>) {
        if self.uses.is_some() {
            self.drain_inner(context);
        } else {
            self.uses = Some(super::deferred_uses::DeferredUses::new());
            self.drain_inner(context);
            self.uses.take().unwrap().finish(context);
            self.check_incoming(context);
        }
    }
    fn drain_inner<T: Clone, B>(&mut self, context: &mut Context<T, B>) {
        while let Some((arg, index)) = self.pending.pop_front() {
            let ValueProducer::Block(block) = context.value(arg).owner else {
                unreachable!()
            };
            let mut counts: HashMap<ValueId, usize> = HashMap::default();
            for i in 0..context.block(block).incoming().len() {
                let e = context.block(block).incoming()[i];
                let pred = context.edge(e).source;
                let ty = context.value(arg).ty.clone();
                let value = self.read_inner(context, pred, index, ty);
                let operand = context.edge(e).operands()[context.value(arg).number];
                let uses = self.uses.as_mut().unwrap();
                if uses.keeps(value) {
                    uses.push(value, operand);
                } else {
                    context.set_operand(operand, Some(value));
                }
                self.feeds.entry(value).or_default().add(arg, 1);
                if value != arg {
                    *counts.entry(value).or_default() += 1;
                }
            }
            self.incoming.insert(arg, counts);
            self.simplify.push_back(arg);
        }
        while let Some(arg) = self.simplify.pop_front() {
            if !self.incoming.contains_key(&arg) {
                continue;
            }
            let counts = &self.incoming[&arg];
            let same = match counts.keys().next() {
                Some(&value) if counts.len() == 1 => value,
                _ => continue,
            };
            // The arguments its uses on edges feed, in the order of the first such use.
            let fed = self.feeds.remove(&arg).unwrap_or_default();
            // Arguments already replaced are fed no more.
            let fed: Vec<(ValueId, usize)> = fed
                .order
                .iter()
                .filter(|&&user| user != arg && !self.replacements.contains_key(&user))
                .map(|&user| (user, fed.counts[&user]))
                .collect();
            let users: Vec<ValueId> = fed
                .iter()
                .map(|&(user, _)| user)
                .filter(|user| self.incoming.contains_key(user))
                .collect();
            for &(user, count) in &fed {
                if let Some(counts) = self.incoming.get_mut(&user) {
                    let left = counts.get_mut(&arg).expect("counted");
                    *left -= count;
                    if *left == 0 {
                        counts.remove(&arg);
                    }
                    if same != user {
                        *counts.entry(same).or_default() += count;
                    }
                }
            }
            // Its uses go behind those of `same`.
            let into = self.feeds.entry(same).or_default();
            for &(user, count) in &fed {
                into.add(user, count);
            }
            let uses = self.uses.as_mut().unwrap();
            uses.replace(context, arg, same);
            let ValueProducer::Block(block) = context.value(arg).owner else {
                unreachable!()
            };
            let number = context.value(arg).number;
            for &e in context.block(block).incoming() {
                uses.remove(context.edge(e).operands()[number]);
            }
            context.remove_block_argument(arg);
            self.incoming.remove(&arg);
            self.replacements.insert(arg, same);
            self.simplify.extend(users);
        }
    }
}
