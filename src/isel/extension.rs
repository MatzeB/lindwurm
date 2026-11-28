//! What a register holds above the bits a value needs (Python `isel/extension.py`).
//!
//! An [`Extension`] `{ bits, kind, width }` says that bits `bits` to `width - 1` of the register
//! are zero or copies of bit `bits - 1`. No fact means nothing is known. [`KnownExtensions`]
//! computes the facts of a value on demand and caches them; which instruction leaves which facts
//! is the target's rule for operation results. A cache is only valid while the operations and
//! the CFG it looked at stay the same.

use crate::hash::{HashMap, HashSet};
use crate::ir::{ValueId, ValueProducer};
use crate::mir::Context;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ExtensionKind {
    Zero,
    Sign,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Extension {
    pub bits: u32,
    pub kind: ExtensionKind,
    pub width: u32,
}

impl Extension {
    pub fn new(bits: u32, kind: ExtensionKind, width: u32) -> Self {
        Self { bits, kind, width }
    }

    /// Whether this fact makes the bits from `bits` up to `width` zero or copies of bit
    /// `bits - 1`, as `kind` asks.
    pub fn implies(&self, bits: u32, kind: ExtensionKind, width: u32) -> bool {
        if self.width < width {
            return false;
        }
        if kind == ExtensionKind::Zero {
            return self.kind == ExtensionKind::Zero && self.bits <= bits;
        }
        // Zero from `b` bits is sign from any wider width: bit `b` is zero and so is everything
        // above.
        if self.kind == ExtensionKind::Zero {
            return self.bits < bits;
        }
        self.bits <= bits
    }
}

fn meet_one(a: Extension, b: Extension) -> Option<Extension> {
    let width = a.width.min(b.width);
    let (bits, kind) = if a.kind == b.kind {
        (a.bits.max(b.bits), a.kind)
    } else {
        let (zero, sign) = if a.kind == ExtensionKind::Zero {
            (a, b)
        } else {
            (b, a)
        };
        ((zero.bits + 1).max(sign.bits), ExtensionKind::Sign)
    };
    (bits < width).then_some(Extension { bits, kind, width })
}

/// The facts that hold for a value that is either `a` or `b`.
pub fn meet(a: &[Extension], b: &[Extension]) -> Vec<Extension> {
    let mut result = Vec::new();
    for &fact_a in a {
        for &fact_b in b {
            if let Some(fact) = meet_one(fact_a, fact_b)
                && !result.contains(&fact)
            {
                result.push(fact);
            }
        }
    }
    result
}

/// Whether every fact in `wanted` follows from one in `facts`.
pub fn implies_all(facts: &[Extension], wanted: &[Extension]) -> bool {
    wanted.iter().all(|want| {
        facts
            .iter()
            .any(|fact| fact.implies(want.bits, want.kind, want.width))
    })
}

/// The target's facts about the result of an operation; it may ask `known` about the operands.
pub type ExtensionRule = fn(&Context, ValueId, &mut KnownExtensions) -> Vec<Extension>;

pub struct KnownExtensions {
    rule: ExtensionRule,
    infer_block_arguments: bool,
    /// Transparent cycles of block arguments carry the facts of their entering definitions; an
    /// unseeded cycle establishes nothing. Off, the facts stop at cycles, which preserves the
    /// value boundaries of preallocation.
    infer_argument_cycles: bool,
    cache: HashMap<ValueId, Vec<Extension>>,
    pending: HashSet<ValueId>,
}

impl KnownExtensions {
    pub fn new(rule: ExtensionRule) -> Self {
        Self {
            rule,
            infer_block_arguments: true,
            infer_argument_cycles: false,
            cache: HashMap::default(),
            pending: HashSet::default(),
        }
    }

    /// Follow cycles of block arguments too (`infer_argument_cycles`).
    pub fn with_argument_cycles(mut self) -> Self {
        self.infer_argument_cycles = true;
        self
    }

    /// Whether bits `bits` to `width - 1` of `value`'s register are known to be zero or copies
    /// of bit `bits - 1`, as `kind` asks.
    pub fn is_extended(
        &mut self,
        context: &Context,
        value: ValueId,
        bits: u32,
        kind: ExtensionKind,
        width: u32,
    ) -> bool {
        self.facts(context, value)
            .iter()
            .any(|fact| fact.implies(bits, kind, width))
    }

    pub fn facts(&mut self, context: &Context, value: ValueId) -> Vec<Extension> {
        if let Some(cached) = self.cache.get(&value) {
            return cached.clone();
        }
        if self.pending.contains(&value) {
            // A cycle through block arguments: assume nothing.
            return Vec::new();
        }
        self.pending.insert(value);
        let result = match context.value(value).owner {
            ValueProducer::Operation(_) => (self.rule)(context, value, self),
            ValueProducer::Block(_) => self.block_argument(context, value),
        };
        self.pending.remove(&value);
        self.cache.insert(value, result.clone());
        result
    }

    fn block_argument(&mut self, context: &Context, argument: ValueId) -> Vec<Extension> {
        if !self.infer_block_arguments {
            return Vec::new();
        }
        if self.infer_argument_cycles {
            return self.argument_graph(context, argument);
        }
        let ValueProducer::Block(block) = context.value(argument).owner else {
            return Vec::new();
        };
        let number = context
            .block(block)
            .arguments()
            .iter()
            .position(|&a| a == argument)
            .expect("an argument");
        let edges = context.block(block).incoming().to_vec();
        if edges.is_empty() {
            return Vec::new();
        }
        let mut result: Option<Vec<Extension>> = None;
        for edge in edges {
            let Some(&operand) = context.edge(edge).operands().get(number) else {
                return Vec::new();
            };
            // Not selected yet.
            let Some(incoming) = context.operand(operand).value else {
                return Vec::new();
            };
            let facts = self.facts(context, incoming);
            let merged = match &result {
                None => facts,
                Some(previous) => meet(previous, &facts),
            };
            if merged.is_empty() {
                return Vec::new();
            }
            result = Some(merged);
        }
        result.unwrap_or_default()
    }

    /// Follow forwarding arguments together: a backedge does not erase a fact established by
    /// every definition entering their cycle. Stop at operations, whose transfer rules establish
    /// or weaken register facts.
    fn argument_graph(&mut self, context: &Context, argument: ValueId) -> Vec<Extension> {
        let mut pending = vec![argument];
        let mut seen: HashSet<ValueId> = HashSet::default();
        let mut parents: HashMap<ValueId, HashSet<ValueId>> = HashMap::default();
        let mut anchored: HashSet<ValueId> = HashSet::default();
        let mut result: Option<Vec<Extension>> = None;
        while let Some(current) = pending.pop() {
            if !seen.insert(current) {
                continue;
            }
            let ValueProducer::Block(block) = context.value(current).owner else {
                panic!("a block argument");
            };
            let number = context
                .block(block)
                .arguments()
                .iter()
                .position(|&a| a == current)
                .expect("an argument");
            let edges = context.block(block).incoming().to_vec();
            if edges.is_empty() {
                return Vec::new();
            }
            for edge in edges {
                let Some(&operand) = context.edge(edge).operands().get(number) else {
                    return Vec::new();
                };
                // Not selected yet.
                let Some(incoming) = context.operand(operand).value else {
                    return Vec::new();
                };
                let cached = self.cache.get(&incoming).cloned();
                if matches!(context.value(incoming).owner, ValueProducer::Block(_))
                    && cached.is_none()
                {
                    parents.entry(incoming).or_default().insert(current);
                    pending.push(incoming);
                    continue;
                }
                let facts = match cached {
                    Some(cached) => cached,
                    None => self.facts(context, incoming),
                };
                let merged = match &result {
                    None => facts,
                    Some(previous) => meet(previous, &facts),
                };
                if merged.is_empty() {
                    return Vec::new();
                }
                result = Some(merged);
                anchored.insert(current);
            }
        }

        // Every contributing component needs a path to a real definition. A separate unseeded
        // cycle cannot borrow another input's guarantee.
        let mut pending: Vec<ValueId> = anchored.iter().copied().collect();
        while let Some(value) = pending.pop() {
            for &parent in parents.get(&value).into_iter().flatten() {
                if anchored.insert(parent) {
                    pending.push(parent);
                }
            }
        }
        if anchored != seen {
            return Vec::new();
        }
        result.unwrap_or_default()
    }
}
