//! Use lists kept aside while a pass replaces values many times over.
//!
//! [`Context::replace_uses_with`] moves the uses of the old value behind those of the new one, one
//! by one. A pass that replaces a chain of values from its end moves every use gathered so far at
//! each step: quadratic in the length of the chain. [`DeferredUses`] keeps the use lists of the
//! values it is given as rings of operands, which one moves onto another and from which one takes
//! a single use in constant time, in the same order as those calls would leave them; [`finish`]
//! writes them back.
//!
//! [`finish`]: DeferredUses::finish
use super::{Context, OperandId, ValueId, ValueProducer};
use crate::hash::{HashMap, HashSet};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
enum Node {
    /// The start of a value's ring.
    Head(ValueId),
    Use(OperandId),
}

/// The use lists of some values, as rings, while their uses move between them.
#[derive(Default, Debug)]
pub struct DeferredUses {
    /// Each node's neighbours: before and after.
    links: HashMap<Node, (Node, Node)>,
    /// The values whose lists are kept here, in the order they came.
    values: Vec<ValueId>,
    kept: HashSet<ValueId>,
}

impl DeferredUses {
    pub fn new() -> Self {
        Self::default()
    }

    /// Keep the use list of `value` here from now on.
    fn keep<T, B, O>(&mut self, cx: &Context<T, B, O>, value: ValueId) {
        if !self.kept.insert(value) {
            return;
        }
        self.values.push(value);
        let nodes: Vec<Node> = std::iter::once(Node::Head(value))
            .chain(
                cx.value(value)
                    .uses()
                    .iter()
                    .map(|&operand| Node::Use(operand)),
            )
            .collect();
        let count = nodes.len();
        for (index, &node) in nodes.iter().enumerate() {
            let before = nodes[(index + count - 1) % count];
            let after = nodes[(index + 1) % count];
            self.links.insert(node, (before, after));
        }
    }

    /// `cx.replace_uses_with(old, Some(new))`, for the use lists: the uses of `old` go behind
    /// those of `new`. The operands themselves are given `new` by [`Self::finish`].
    pub fn replace<T, B, O>(&mut self, cx: &Context<T, B, O>, old: ValueId, new: ValueId) {
        assert_ne!(old, new, "a value replaced by itself");
        self.keep(cx, old);
        self.keep(cx, new);
        let (old_head, new_head) = (Node::Head(old), Node::Head(new));
        let (last_old, first_old) = self.links[&old_head];
        if first_old == old_head {
            return;
        }
        let last_new = self.links[&new_head].0;
        self.links.get_mut(&last_new).unwrap().1 = first_old;
        self.links.get_mut(&first_old).unwrap().0 = last_new;
        self.links.get_mut(&last_old).unwrap().1 = new_head;
        self.links.get_mut(&new_head).unwrap().0 = last_old;
        self.links.insert(old_head, (old_head, old_head));
    }

    /// Whether the use list of `value` is kept here.
    pub fn keeps(&self, value: ValueId) -> bool {
        self.kept.contains(&value)
    }

    /// `cx.set_operand(operand, Some(value))` for an operand that reads nothing yet and a value
    /// whose list is kept here: the use goes at the end. The operand is given `value` by
    /// [`Self::finish`].
    pub fn push(&mut self, value: ValueId, operand: OperandId) {
        assert!(self.kept.contains(&value), "a kept value");
        let head = Node::Head(value);
        let node = Node::Use(operand);
        let last = self.links[&head].0;
        self.links.insert(node, (last, head));
        self.links.get_mut(&last).unwrap().1 = node;
        self.links.get_mut(&head).unwrap().0 = node;
    }

    /// The operand is removed: it leaves the list it is in, if that is kept here. The caller
    /// removes it from the context, whose list for it is replaced by [`Self::finish`].
    pub fn remove(&mut self, operand: OperandId) {
        if let Some((before, after)) = self.links.remove(&Node::Use(operand)) {
            self.links.get_mut(&before).unwrap().1 = after;
            self.links.get_mut(&after).unwrap().0 = before;
        }
    }

    /// Write the lists back: each value's uses in their order, each of them reading it.
    pub fn finish<T, B, O>(self, cx: &mut Context<T, B, O>) {
        for &value in &self.values {
            let head = Node::Head(value);
            let mut uses = Vec::new();
            let mut node = self.links[&head].1;
            while let Node::Use(operand) = node {
                uses.push(operand);
                node = self.links[&node].1;
            }
            cx.set_use_list(value, uses);
        }
    }
}

/// Replace each block argument of `steps` by its value and remove it, in order (Python
/// `ir/mutate.py`'s `replace_block_arguments`).
///
/// The result, use lists and their order included, is that of `cx.replace_uses_with(argument,
/// Some(value))` and `cx.remove_block_argument(argument)` for each step in turn, with the use
/// lists kept aside ([`DeferredUses`]): done one by one, a chain of arguments, each replaced by
/// the next, moves the uses gathered so far again at every step. A step's value is a value of
/// that time: it may be an argument replaced in a later step, but not one replaced before.
pub fn replace_block_arguments<T, B, O>(cx: &mut Context<T, B, O>, steps: &[(ValueId, ValueId)]) {
    let mut uses = DeferredUses::new();
    for &(argument, value) in steps {
        uses.replace(cx, argument, value);
        let ValueProducer::Block(block) = cx.value(argument).owner else {
            panic!("a block argument")
        };
        let number = cx.value(argument).number();
        for &edge in cx.block(block).incoming() {
            uses.remove(cx.edge(edge).operands()[number]);
        }
        cx.remove_block_argument(argument);
    }
    uses.finish(cx);
}
