use super::*;
use crate::graph::dominance::{DominatorTree, compute_dominator_tree};
use std::fmt;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VerifyError {
    pub context: String,
    pub message: String,
}
impl fmt::Display for VerifyError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}: {}", self.context, self.message)
    }
}
#[derive(Clone, Copy, Debug)]
pub struct VerifyOptions {
    /// llparse uses an empty trailing pseudo-exit block for function results.
    pub allow_empty_exit: bool,
    /// Unscheduled MIR may use a definition later in the same block.
    pub scheduled: bool,
    pub check_dominance: bool,
    /// Ask first whether a piece is certainly right, and check it only where it is not
    /// (`mir/verify_quick.rs`). The errors are the same without.
    pub ask_first: bool,
}
impl Default for VerifyOptions {
    fn default() -> Self {
        Self {
            allow_empty_exit: true,
            scheduled: false,
            check_dominance: true,
            ask_first: true,
        }
    }
}
fn error(errors: &mut Vec<VerifyError>, context: &str, message: impl Into<String>) {
    errors.push(VerifyError {
        context: context.to_string(),
        message: message.into(),
    });
}
impl<T, B, O> Context<T, B, O> {
    /// Checks structure, def/use links, edge arity, terminators and SSA dominance.
    /// Dialects additionally check types and opcode-specific constraints.
    pub fn verify_region(&self, region: RegionId, options: VerifyOptions) -> Vec<VerifyError> {
        self.verify_region_with_dominance(
            region,
            options,
            || {
                let entry = self.region(region).blocks()[0];
                Ok(std::rc::Rc::new(compute_dominator_tree(
                    entry,
                    |b| self.predecessors(b),
                    |b| self.successors(b),
                )))
            },
            |_, _, _, _, _| None,
        )
    }

    /// A dialect can restrict the edges on which a result is available.
    /// Check this per use, even when block dominance is already known.
    pub(crate) fn verify_region_with_dominance(
        &self,
        region: RegionId,
        options: VerifyOptions,
        dominance: impl FnOnce() -> Result<std::rc::Rc<DominatorTree<BlockId>>, String>,
        check: impl Fn(
            &DominatorTree<BlockId>,
            BlockId,
            BlockId,
            ValueId,
            OperandOwner,
        ) -> Option<&'static str>,
    ) -> Vec<VerifyError> {
        let blocks = self.region(region).blocks();
        let mut errors = Vec::new();
        // Values, operands and operations by their number in the context.
        let mut attached_values = vec![false; self.values.len()];
        let mut attached_list: Vec<ValueId> = Vec::new();
        let mut attached_operands: Vec<OperandId> = Vec::new();
        let mut positions = vec![0; self.operations.len()];
        let links = options.ask_first.then(|| self.edge_links(blocks));
        let linked = |e: EdgeId| {
            links
                .as_ref()
                .is_some_and(|links| links[e.index()] == (1, 1))
        };
        for (bi, &b) in blocks.iter().enumerate() {
            let block = self.block(b);
            if block.parent != region {
                error(&mut errors, "region", "block has wrong parent");
            }
            let ctx = LazyStr::new(|| format!("Block ^{}", block.label.to_text()));
            for (i, &v) in block.arguments.iter().enumerate() {
                let value = self.value(v);
                if !std::mem::replace(&mut attached_values[v.index()], true) {
                    attached_list.push(v);
                }
                if value.owner != ValueProducer::Block(b) || value.number() != i {
                    error(&mut errors, &ctx, "bad block argument owner or number");
                }
            }
            let exit =
                options.allow_empty_exit && bi + 1 == blocks.len() && block.operations.is_empty();
            if block.operations.is_empty() && !exit {
                error(&mut errors, &ctx, "block has no terminator");
            }
            if exit && !block.outs.is_empty() {
                error(&mut errors, &ctx, "empty exit block has successors");
            }
            let mut sorted = block.operations.clone();
            sorted.sort_unstable();
            for same in sorted.chunk_by(|a, b| a == b) {
                if let [first, _, ..] = same {
                    let name = &self.op_name(self.operation(*first).name).name;
                    error(
                        &mut errors,
                        &ctx,
                        format!("operation {name} is listed {} times", same.len()),
                    );
                }
            }
            for (oi, &o) in block.operations.iter().enumerate() {
                let op = self.operation(o);
                let ctx =
                    LazyStr::new(|| format!("{}: Operation {}", &*ctx, self.op_name(op.name)));
                positions[o.index()] = oi;
                if op.block != Some(b) {
                    error(&mut errors, &ctx, "bad operation block link");
                }
                if self.op_has_trait(op.name, &Trait::Terminator)
                    != (oi + 1 == block.operations.len())
                {
                    error(
                        &mut errors,
                        &ctx,
                        "terminator must be last, and last operation must terminate",
                    );
                }
                for (i, &v) in op.results.iter().enumerate() {
                    if !std::mem::replace(&mut attached_values[v.index()], true) {
                        attached_list.push(v);
                    }
                    let value = self.value(v);
                    if value.owner != ValueProducer::Operation(o) || value.number() != i {
                        error(&mut errors, &ctx, "bad result owner or number");
                    }
                }
                for (i, &id) in op.operands.iter().enumerate() {
                    attached_operands.push(id);
                    self.verify_operand(id, OperandOwner::Operation(o), i, &ctx, &mut errors);
                }
            }
            for &e in &block.outs {
                let edge = self.edge(e);
                if edge.source != b
                    || !linked(e) && block.outs.iter().filter(|&&id| id == e).count() != 1
                {
                    error(&mut errors, &ctx, "bad outgoing edge link");
                }
                if !linked(e)
                    && self
                        .block(edge.dest)
                        .ins
                        .iter()
                        .filter(|&&id| id == e)
                        .count()
                        != 1
                {
                    error(&mut errors, &ctx, "edge missing or repeated in destination");
                }
                if edge.operands.len() != self.block(edge.dest).arguments.len() {
                    error(
                        &mut errors,
                        &ctx,
                        "edge operand count differs from destination argument count",
                    );
                }
                for (i, &id) in edge.operands.iter().enumerate() {
                    attached_operands.push(id);
                    self.verify_operand(id, OperandOwner::Edge(e), i, &ctx, &mut errors);
                }
            }
            for &e in &block.ins {
                let edge = self.edge(e);
                if edge.dest != b
                    || !linked(e)
                        && (block.ins.iter().filter(|&&id| id == e).count() != 1
                            || self
                                .block(edge.source)
                                .outs
                                .iter()
                                .filter(|&&id| id == e)
                                .count()
                                != 1)
                {
                    error(&mut errors, &ctx, "bad incoming edge link");
                }
            }
        }
        // Check both directions, including detached values that may still have users: every use
        // is a distinct operand of its value, and every operand of an attached value is listed.
        let mut listed = vec![false; self.operands.len()];
        for &id in &attached_list {
            let (i, v) = (id.index(), self.value(id));
            for &u in &v.uses {
                if listed
                    .get_mut(u.index())
                    .is_none_or(|listed| std::mem::replace(listed, true))
                    || self
                        .operands
                        .get(u.index())
                        .and_then(Option::as_ref)
                        .is_none_or(|op| op.value != Some(id))
                {
                    error(
                        &mut errors,
                        &format!("value {i}"),
                        "stale, repeated, or disconnected use",
                    );
                }
            }
        }
        for &id in &attached_operands {
            if self.operand(id).value.is_some() && !listed[id.index()] {
                error(
                    &mut errors,
                    &format!("operand {}", id.index()),
                    "operand missing or repeated in use list",
                );
            }
            if let Some(v) = self.operand(id).value
                && !attached_values[v.index()]
            {
                error(
                    &mut errors,
                    &format!("operand {}", id.index()),
                    "definition is detached",
                );
            }
        }
        if !options.check_dominance || !errors.is_empty() || blocks.is_empty() {
            return errors;
        }
        let dom = match dominance() {
            Ok(tree) => tree,
            Err(message) => {
                error(&mut errors, "function", message);
                return errors;
            }
        };
        // Per block, the last one whose reads it was shown to dominate: a block reads many values
        // of few others.
        let mut shown = vec![None; self.block_data.len()];
        // Iterate in stable IR order for reproducible diagnostics.
        for &b in blocks {
            if !dom.is_reachable(b) {
                continue;
            }
            let block = self.block(b);
            let uses = block
                .operations
                .iter()
                .flat_map(|&o| self.operation(o).operands.iter().copied())
                .chain(
                    block
                        .outs
                        .iter()
                        .flat_map(|&e| self.edge(e).operands.iter().copied()),
                );
            for id in uses {
                let operand = self.operand(id);
                let v = operand.value.unwrap();
                let def = self.value_block(v).unwrap();
                let ctx = LazyStr::new(|| {
                    let label = block.label.to_text();
                    match operand.owner {
                        OperandOwner::Operation(op) => format!(
                            "Block ^{label}: Operation {}: OpOperand {}",
                            self.operation_name(op),
                            operand.number()
                        ),
                        OperandOwner::Edge(_) => {
                            format!("Block ^{label}: BlockEdge operand {}", operand.number())
                        }
                    }
                });
                if let Some(message) = check(&dom, def, b, v, operand.owner) {
                    error(&mut errors, &ctx, message);
                }
                if def != b && shown[def.index()] != Some(b) {
                    if !dom.is_reachable(def) || !dom.dominates(def, b) {
                        error(&mut errors, &ctx, "definition does not dominate use");
                        continue;
                    }
                    shown[def.index()] = Some(b);
                }
                if options.scheduled
                    && def == b
                    && let (ValueProducer::Operation(producer), OperandOwner::Operation(user)) =
                        (self.value(v).owner, operand.owner)
                    && positions[producer.index()] >= positions[user.index()]
                {
                    error(&mut errors, &ctx, "scheduled use precedes definition");
                }
            }
        }
        errors
    }
    /// Per edge, how often the region has it among the outgoing edges of its source and among the
    /// incoming ones of its destination. To look for each edge in both lists takes n^2 steps for a
    /// switch with n edges.
    pub(crate) fn edge_links(&self, blocks: &[BlockId]) -> Vec<(u32, u32)> {
        let mut links = vec![(0, 0); self.edges.len()];
        for &b in blocks {
            let block = self.block(b);
            for &e in &block.outs {
                if self.edge(e).source == b {
                    links[e.index()].0 += 1;
                }
            }
            for &e in &block.ins {
                if self.edge(e).dest == b {
                    links[e.index()].1 += 1;
                }
            }
        }
        links
    }
    fn verify_operand(
        &self,
        id: OperandId,
        owner: OperandOwner,
        number: usize,
        ctx: &LazyStr<impl Fn() -> String>,
        errors: &mut Vec<VerifyError>,
    ) {
        let operand = self.operand(id);
        if operand.owner != owner || operand.number() != number {
            error(errors, ctx, "bad operand owner or number");
        }
        if operand.value.is_none() {
            error(errors, ctx, "operand value is unresolved");
        }
    }
}

/// A context string made only if an error asks for it: checks run on every operation of every
/// pass, and errors are rare.
pub struct LazyStr<F: Fn() -> String> {
    make: F,
    text: std::cell::OnceCell<String>,
}

impl<F: Fn() -> String> LazyStr<F> {
    pub fn new(make: F) -> Self {
        LazyStr {
            make,
            text: std::cell::OnceCell::new(),
        }
    }
}

impl<F: Fn() -> String> std::ops::Deref for LazyStr<F> {
    type Target = str;
    fn deref(&self) -> &str {
        self.text.get_or_init(&self.make)
    }
}
