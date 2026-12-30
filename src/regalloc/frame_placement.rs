//! Dominated blocks and register repair for shrink-wrapped frames.
use crate::graph::dominance::DominatorTree;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperandId, OperandOwner, ValueId};
use crate::mir::{Context, FixedRegister, MIFunction, Type};
use crate::x86::access::block_of;
use crate::x86::regalloc::support::assigned_register;
use crate::x86::registers::Register;

/// The blocks `block` dominates, in function order.
pub fn dominated(
    cx: &Context,
    function: &MIFunction,
    dominators: &DominatorTree<BlockId>,
    block: BlockId,
) -> Vec<BlockId> {
    function
        .blocks(cx)
        .iter()
        .copied()
        .filter(|&other| dominators.is_reachable(other) && dominators.dominates(block, other))
        .collect()
}

pub(crate) fn fixed(register: Register) -> Type {
    Type::Register(FixedRegister {
        register,
        subregister: None,
        early_clobber: false,
    })
}

/// The SSA values of one register around a shrink-wrapped frame: the entry's value, `body` inside
/// `region`, what a teardown leaves at the end of a block (`at_end`), and block arguments where
/// those meet (Braun et al., simple and efficient SSA construction). The predecessors are walked
/// with an explicit stack, so that a deep graph of joins does not exhaust the call stack.
pub(crate) struct RegisterValues<'a> {
    register: Register,
    body: ValueId,
    region: &'a HashSet<BlockId>,
    pub(crate) at_end: HashMap<BlockId, ValueId>,
    at_entry: HashMap<BlockId, ValueId>,
}

impl<'a> RegisterValues<'a> {
    pub(crate) fn new(
        cx: &Context,
        function: &MIFunction,
        region: &'a HashSet<BlockId>,
        entry: ValueId,
        body: ValueId,
    ) -> Self {
        let mut at_entry = HashMap::default();
        at_entry.insert(function.entry(cx).expect("an entry block"), entry);
        Self {
            register: assigned_register(cx, entry).expect("an assigned register"),
            body,
            region,
            at_end: HashMap::default(),
            at_entry,
        }
    }

    /// The value at the end of `block` if it is known without a walk.
    fn known_end(&self, block: BlockId) -> Option<ValueId> {
        if let Some(&restored) = self.at_end.get(&block) {
            return Some(restored);
        }
        if self.region.contains(&block) {
            Some(self.body)
        } else {
            self.at_entry.get(&block).copied()
        }
    }

    fn at_end_of(&mut self, cx: &mut Context, block: BlockId) -> ValueId {
        match self.known_end(block) {
            Some(known) => known,
            None => self.at_entry_of(cx, block),
        }
    }

    pub(crate) fn at_entry_of(&mut self, cx: &mut Context, block: BlockId) -> ValueId {
        if let Some(&known) = self.at_entry.get(&block) {
            return known;
        }
        // Visit predecessors in edge order. A join publishes its argument before the walk
        // follows its edges, so a backedge can read it.
        let mut pending: Vec<(BlockId, Vec<ValueId>)> = vec![(block, Vec::new())];
        while let Some((current, incoming)) = pending.last_mut() {
            let current = *current;
            let edges = cx.block(current).incoming().to_vec();
            if edges.len() != 1 && !self.at_entry.contains_key(&current) {
                let argument = cx.add_argument(current, fixed(self.register));
                self.at_entry.insert(current, argument);
            }
            if incoming.len() < edges.len() {
                let source = cx.edge(edges[incoming.len()]).source;
                match self.known_end(source) {
                    Some(value) => incoming.push(value),
                    None => pending.push((source, Vec::new())),
                }
                continue;
            }
            let (_, incoming) = pending.pop().expect("a pending block");
            if edges.len() == 1 {
                self.at_entry.insert(current, incoming[0]);
                continue;
            }
            let argument = self.at_entry[&current];
            for (&edge, &value) in edges.iter().zip(&incoming) {
                cx.add_operand(OperandOwner::Edge(edge), Some(value));
            }
            let mut others = incoming.iter().copied().filter(|&value| value != argument);
            if let Some(value) = others.next()
                && others.all(|other| other == value)
            {
                // Every non-self edge brings the same value.
                self.replace_argument(cx, argument, value);
            }
        }
        self.at_entry[&block]
    }

    fn replace_argument(&mut self, cx: &mut Context, argument: ValueId, value: ValueId) {
        for use_ in cx.value(argument).uses().to_vec() {
            cx.set_operand(use_, Some(value));
        }
        for known in self.at_entry.values_mut() {
            if *known == argument {
                *known = value;
            }
        }
        cx.remove_block_argument(argument);
    }

    /// Point `uses`, which read the entry's value, to the value where each is.
    pub(crate) fn rename(&mut self, cx: &mut Context, uses: &[OperandId]) {
        for &use_ in uses {
            let value = match cx.operand(use_).owner {
                OperandOwner::Edge(edge) => {
                    let source = cx.edge(edge).source;
                    self.at_end_of(cx, source)
                }
                OperandOwner::Operation(owner) => {
                    let block = block_of(cx, owner);
                    if self.region.contains(&block) {
                        self.body
                    } else {
                        self.at_entry_of(cx, block)
                    }
                }
            };
            cx.set_operand(use_, Some(value));
        }
    }
}
