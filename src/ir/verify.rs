use super::*;
use super::{FastMap, FastSet};
use crate::bytes::ByteStrExt;
use crate::graph::dominance::compute_dominator_tree;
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
}
impl Default for VerifyOptions {
    fn default() -> Self {
        Self {
            allow_empty_exit: true,
            scheduled: false,
            check_dominance: true,
        }
    }
}
fn error(errors: &mut Vec<VerifyError>, context: &str, message: impl Into<String>) {
    errors.push(VerifyError {
        context: context.to_string(),
        message: message.into(),
    });
}
impl<T, B> Context<T, B> {
    /// Checks structure, def/use links, edge arity, terminators and SSA dominance.
    /// Dialects additionally check types and opcode-specific constraints.
    pub fn verify_region(&self, region: RegionId, options: VerifyOptions) -> Vec<VerifyError> {
        let blocks = self.region(region).blocks();
        let mut errors = Vec::new();
        let mut attached_values = FastSet::default();
        let mut attached_list: Vec<ValueId> = Vec::new();
        let mut attached_operands = FastSet::default();
        let mut positions = FastMap::default();
        for (bi, &b) in blocks.iter().enumerate() {
            let block = self.block(b);
            if block.parent != region {
                error(&mut errors, "region", "block has wrong parent");
            }
            let ctx = format!("block ^{}", block.label.escaped());
            for (i, &v) in block.arguments.iter().enumerate() {
                let value = self.value(v);
                if attached_values.insert(v) {
                    attached_list.push(v);
                }
                if value.owner != ValueProducer::Block(b) || value.number != i {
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
            for (oi, &o) in block.operations.iter().enumerate() {
                let op = self.operation(o);
                let ctx =
                    LazyStr::new(|| format!("{ctx}, operation {}", self.op_name(op.name).name));
                positions.insert(o, oi);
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
                    if attached_values.insert(v) {
                        attached_list.push(v);
                    }
                    let value = self.value(v);
                    if value.owner != ValueProducer::Operation(o) || value.number != i {
                        error(&mut errors, &ctx, "bad result owner or number");
                    }
                }
                for (i, &id) in op.operands.iter().enumerate() {
                    attached_operands.insert(id);
                    self.verify_operand(id, OperandOwner::Operation(o), i, &ctx, &mut errors);
                }
            }
            for &e in &block.outs {
                let edge = self.edge(e);
                if edge.source != b || block.outs.iter().filter(|&&id| id == e).count() != 1 {
                    error(&mut errors, &ctx, "bad outgoing edge link");
                }
                if self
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
                    attached_operands.insert(id);
                    self.verify_operand(
                        id,
                        OperandOwner::Edge(e),
                        i,
                        &LazyStr::new(|| ctx.clone()),
                        &mut errors,
                    );
                }
            }
            for &e in &block.ins {
                let edge = self.edge(e);
                if edge.dest != b
                    || block.ins.iter().filter(|&&id| id == e).count() != 1
                    || self
                        .block(edge.source)
                        .outs
                        .iter()
                        .filter(|&&id| id == e)
                        .count()
                        != 1
                {
                    error(&mut errors, &ctx, "bad incoming edge link");
                }
            }
        }
        // Check both directions, including detached values that may still have users: every use
        // is a distinct operand of its value, and every operand of an attached value is listed.
        let mut listed = FastSet::default();
        for &id in &attached_list {
            let (i, v) = (id.0, self.value(id));
            for &u in &v.uses {
                if !listed.insert(u)
                    || self
                        .operands
                        .get(u.0)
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
            if self.operand(id).value.is_some() && !listed.contains(&id) {
                error(
                    &mut errors,
                    &format!("operand {}", id.0),
                    "operand missing or repeated in use list",
                );
            }
            if let Some(v) = self.operand(id).value
                && !attached_values.contains(&v)
            {
                error(
                    &mut errors,
                    &format!("operand {}", id.0),
                    "definition is detached",
                );
            }
        }
        if !options.check_dominance || !errors.is_empty() || blocks.is_empty() {
            return errors;
        }
        let dom =
            compute_dominator_tree(blocks[0], |b| self.predecessors(b), |b| self.successors(b));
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
                let ctx = format!(
                    "block ^{}, operand {}",
                    block.label.escaped(),
                    operand.number
                );
                if !dom.is_reachable(def) || !dom.dominates(def, b) {
                    error(&mut errors, &ctx, "definition does not dominate use");
                    continue;
                }
                if options.scheduled
                    && def == b
                    && let (ValueProducer::Operation(producer), OperandOwner::Operation(user)) =
                        (self.value(v).owner, operand.owner)
                    && positions[&producer] >= positions[&user]
                {
                    error(&mut errors, &ctx, "scheduled use precedes definition");
                }
            }
        }
        errors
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
        if operand.owner != owner || operand.number != number {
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
