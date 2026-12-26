//! Lazy SSA construction with block sealing, explicit edge operands and trivial-argument removal.
//! Attach reads to IR operands before sealing, or read again afterwards to get the canonical ID.
//! Never change a sealed block's predecessors or remove arguments externally during construction.
//!
//! Where all edges and all blocks' final writes are known before the first read,
//! [`SSAConstruct::new_sealed`] has every block sealed from the start, so that the construction
//! touches only the blocks it reads, writes or walks through. Where reads come before the last
//! write, [`SSAConstruct::seal_all`] declares the same once the writes are done. Where all
//! variables are written in the same blocks, [`SSAConstruct::share_definitions`] finds once which
//! of them reaches each block, and reads go there instead of walking every block between for each
//! variable.
use super::*;
use crate::hash::{HashMap, HashSet};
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
    /// Whether blocks are sealed when they are first seen.
    sealed: bool,
    blocks: HashMap<BlockId, BlockValues>,
    /// The keys of `blocks` in the order they were first seen: that of sealing them all.
    seen: Vec<BlockId>,
    /// Per block, the one whose last values it starts with: itself where it needs arguments
    /// ([`Self::share_definitions`]).
    sources: HashMap<BlockId, BlockId>,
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
    /// A construction with every block sealed when it is first seen (Python's `sealed=True`).
    pub fn new_sealed() -> Self {
        Self {
            sealed: true,
            ..Self::default()
        }
    }
    /// The state of `block`, made on first use.
    fn block_values(&mut self, block: BlockId) -> &mut BlockValues {
        self.blocks.entry(block).or_insert_with(|| {
            self.seen.push(block);
            BlockValues {
                sealed: self.sealed,
                ..BlockValues::default()
            }
        })
    }
    /// Declare that every variable is written in all of `definitions` and nowhere else, and that
    /// reads come from `readers` only.
    ///
    /// Then a block that one definition reaches on all paths starts with what that block leaves
    /// behind, and only the blocks where different ones meet need arguments, for every variable
    /// alike. Find both for the blocks between, in one walk back from the readers.
    pub fn share_definitions<T, B, O>(
        &mut self,
        context: &Context<T, B, O>,
        definitions: &HashSet<BlockId>,
        readers: &[BlockId],
    ) {
        // Predecessors first, but for back edges.
        let mut order: Vec<BlockId> = Vec::new();
        let mut seen: HashSet<BlockId> = HashSet::default();
        let mut stack: Vec<(BlockId, bool)> = Vec::new();
        for &reader in readers {
            stack.push((reader, false));
            while let Some((block, expanded)) = stack.pop() {
                if expanded {
                    order.push(block);
                    continue;
                }
                if !seen.insert(block) {
                    continue;
                }
                stack.push((block, true));
                for &edge in context.block(block).incoming() {
                    let source = context.edge(edge).source;
                    if !definitions.contains(&source) && !seen.contains(&source) {
                        stack.push((source, false));
                    }
                }
            }
        }
        let mut changed = true;
        while changed {
            changed = false;
            for &block in &order {
                let before = self.sources.get(&block).copied();
                if before == Some(block) {
                    continue;
                }
                let mut reaching: Option<BlockId> = None;
                for &edge in context.block(block).incoming() {
                    let mut source = context.edge(edge).source;
                    if !definitions.contains(&source) {
                        // None for a back edge not reached yet.
                        let Some(&known) = self.sources.get(&source) else {
                            continue;
                        };
                        source = known;
                    }
                    if reaching.is_none() {
                        reaching = Some(source);
                    } else if reaching != Some(source) {
                        reaching = Some(block);
                        break;
                    }
                }
                let reaching = match reaching {
                    Some(reaching) => reaching,
                    None if context.block(block).incoming().is_empty() => block,
                    None => continue,
                };
                if before != Some(reaching) {
                    self.sources.insert(block, reaching);
                    changed = true;
                }
            }
        }
    }
    /// The complete arguments that construction has made and kept, in the order of their ids.
    pub fn arguments(&self) -> Vec<ValueId> {
        let mut arguments: Vec<ValueId> = self.incoming.keys().copied().collect();
        arguments.sort_unstable();
        arguments
    }
    /// Whether a read of `block`'s entry version waits for the block to be sealed.
    pub fn has_pending_reads(&self, block: BlockId) -> bool {
        self.blocks
            .get(&block)
            .is_some_and(|values| !values.incomplete.is_empty())
    }
    /// Whether the construction has touched `block`.
    pub fn has_seen(&self, block: BlockId) -> bool {
        self.blocks.contains_key(&block)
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
        self.block_values(block).values.insert(index, value);
    }
    fn pad_edges<T, B, O>(context: &mut Context<T, B, O>, block: BlockId) {
        let count = context.block(block).arguments().len();
        for i in 0..context.block(block).incoming().len() {
            let e = context.block(block).incoming()[i];
            assert!(context.edge(e).operands().len() <= count);
            while context.edge(e).operands().len() < count {
                context.add_operand(OperandOwner::Edge(e), None);
            }
        }
    }
    fn read_inner<T: Clone, B, O>(
        &mut self,
        context: &mut Context<T, B, O>,
        mut block: BlockId,
        index: usize,
        ty: T,
    ) -> ValueId {
        let mut bv = self.block_values(block);
        let mut known = bv.values.get(&index).copied();
        while known.is_none() && bv.sealed {
            let source = match self.sources.get(&block) {
                Some(&source) if source != block => source,
                _ => break,
            };
            block = source;
            bv = self.block_values(block);
            known = bv.values.get(&index).copied();
        }
        if let Some(v) = known {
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
    pub fn read<T: Clone, B, O>(
        &mut self,
        context: &mut Context<T, B, O>,
        block: BlockId,
        index: usize,
        ty: T,
    ) -> ValueId {
        let value = self.read_inner(context, block, index, ty);
        self.drain(context);
        self.canonical(value)
    }
    pub fn seal_predecessors<T: Clone, B, O>(
        &mut self,
        context: &mut Context<T, B, O>,
        block: BlockId,
    ) {
        let bv = self.block_values(block);
        if bv.sealed {
            return;
        }
        bv.sealed = true;
        Self::pad_edges(context, block);
        let incomplete = std::mem::take(&mut bv.incomplete);
        self.pending.extend(incomplete);
        self.drain(context);
    }
    /// Seal every block of the region, those not seen yet as they are. The use lists the trivial
    /// arguments leave are written back once, at the end: a chain of arguments that become trivial
    /// from its end moves the uses gathered so far at each step.
    pub fn seal_all<T: Clone, B, O>(&mut self, context: &mut Context<T, B, O>) {
        self.sealed = true;
        assert!(self.uses.is_none(), "seal_all inside drain");
        self.uses = Some(super::deferred_uses::DeferredUses::new());
        for block in self.seen.clone() {
            self.seal_predecessors(context, block);
        }
        self.uses.take().unwrap().finish(context);
        self.check_incoming(context);
    }
    /// Dev builds: the incoming counts are those of the edges.
    fn check_incoming<T, B, O>(&self, context: &Context<T, B, O>) {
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
                    .operand(context.edge(e).operands()[context.value(arg).number()])
                    .value
                    .unwrap();
                if value != arg {
                    *scanned.entry(value).or_default() += 1;
                }
            }
            assert_eq!(&scanned, counts, "stale incoming counts");
        }
    }
    fn drain<T: Clone, B, O>(&mut self, context: &mut Context<T, B, O>) {
        if self.uses.is_some() {
            self.drain_inner(context);
        } else {
            self.uses = Some(super::deferred_uses::DeferredUses::new());
            self.drain_inner(context);
            self.uses.take().unwrap().finish(context);
            self.check_incoming(context);
        }
    }
    fn drain_inner<T: Clone, B, O>(&mut self, context: &mut Context<T, B, O>) {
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
                let operand = context.edge(e).operands()[context.value(arg).number()];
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
            let number = context.value(arg).number();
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
