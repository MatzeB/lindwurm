//! Demand-driven liveness for a small set of assigned registers (Python
//! `regalloc/post_regalloc_liveness.py`, `RegisterLivenessQuery`).
//!
//! Search forward to the first read or write of each requested register unit. Block transfer
//! summaries and completed queries are cached, not SSA live sets. Instruction queries retain a
//! backward cursor, reset when blocks change. Requires scheduled, correctly allocated MIR.
//! Rebuild after mutation unless it preserves the cached boundary and cursor facts for tracked
//! units.
use crate::hash::HashMap;

use crate::ir::{BlockId, OperationId};
use crate::mir::Context;
use crate::x86::access::value_of_operand;
use crate::x86::edge_moves::step_backward;
use crate::x86::regalloc::support::assigned_register;
use crate::x86::registers::{Register, RegisterUnits};
use crate::x86::schedule::normal::clobbered_register_units;

fn and(a: RegisterUnits, b: RegisterUnits) -> RegisterUnits {
    let mut result = a;
    for (x, y) in result.0.iter_mut().zip(&b.0) {
        *x &= y;
    }
    result
}

pub struct RegisterLivenessQuery {
    units: RegisterUnits,
    summaries: HashMap<BlockId, (RegisterUnits, RegisterUnits)>,
    edges: HashMap<BlockId, RegisterUnits>,
    exits: HashMap<BlockId, RegisterUnits>,
    live_in: HashMap<BlockId, RegisterUnits>,
    dead_in: HashMap<BlockId, RegisterUnits>,
    cursor_block: Option<BlockId>,
    cursor_index: usize,
    cursor_length: usize,
    cursor_live: RegisterUnits,
}

impl RegisterLivenessQuery {
    pub fn new(registers: impl IntoIterator<Item = Register>) -> Self {
        let mut units = RegisterUnits::EMPTY;
        for register in registers {
            units.insert(&register.units());
        }
        Self {
            units,
            summaries: HashMap::default(),
            edges: HashMap::default(),
            exits: HashMap::default(),
            live_in: HashMap::default(),
            dead_in: HashMap::default(),
            cursor_block: None,
            cursor_index: 0,
            cursor_length: 0,
            cursor_live: RegisterUnits::EMPTY,
        }
    }

    fn edge_reads(&mut self, cx: &Context, block: BlockId) -> RegisterUnits {
        if let Some(&known) = self.edges.get(&block) {
            return known;
        }
        let mut reads = RegisterUnits::EMPTY;
        for &edge in cx.block(block).outgoing() {
            for &operand in cx.edge(edge).operands() {
                if let Some(register) = assigned_register(cx, value_of_operand(cx, operand)) {
                    reads.insert(&register.units());
                }
            }
        }
        let reads = and(reads, self.units);
        self.edges.insert(block, reads);
        reads
    }

    /// Units read before any write, and units untouched by this block.
    fn summary(&mut self, cx: &Context, block: BlockId) -> (RegisterUnits, RegisterUnits) {
        if let Some(&known) = self.summaries.get(&block) {
            return known;
        }
        let mut pending = self.units;
        let mut reads = RegisterUnits::EMPTY;
        // Edge transfers read sources at predecessor exit, then define the destination
        // arguments. Their assignments need not be identical.
        for &argument in cx.block(block).arguments() {
            if let Some(register) = assigned_register(cx, argument) {
                pending = pending.without(&register.units());
            }
        }
        for &operation in cx.block(block).operations() {
            if pending.is_empty() {
                break;
            }
            // Read before writes/clobbers, including tied inputs and call args.
            for &operand in cx.operation(operation).operands() {
                if let Some(register) = assigned_register(cx, value_of_operand(cx, operand)) {
                    reads.insert(&and(register.units(), pending));
                }
            }
            pending = pending.without(&reads);
            for &result in cx.operation(operation).results() {
                if let Some(register) = assigned_register(cx, result) {
                    pending = pending.without(&register.units());
                }
            }
            pending = pending.without(&clobbered_register_units(cx, operation));
        }
        if !pending.is_empty() {
            let edge = self.edge_reads(cx, block);
            reads.insert(&and(edge, pending));
        }
        pending = pending.without(&reads);
        let result = (reads, pending);
        self.summaries.insert(block, result);
        result
    }

    /// Propagate witnesses back along the untouched paths just searched.
    fn remember_live(
        &mut self,
        mut pending: Vec<(BlockId, RegisterUnits)>,
        parents: &HashMap<BlockId, Vec<(BlockId, RegisterUnits)>>,
    ) {
        let mut visited: HashMap<BlockId, RegisterUnits> = HashMap::default();
        while let Some((block, units)) = pending.pop() {
            let units = units.without(visited.get(&block).unwrap_or(&RegisterUnits::EMPTY));
            if units.is_empty() {
                continue;
            }
            visited
                .entry(block)
                .or_insert(RegisterUnits::EMPTY)
                .insert(&units);
            self.live_in
                .entry(block)
                .or_insert(RegisterUnits::EMPTY)
                .insert(&units);
            if let Some(list) = parents.get(&block) {
                for &(parent, passed) in list {
                    let inherited = and(units, passed);
                    if !inherited.is_empty() {
                        pending.push((parent, inherited));
                    }
                }
            }
        }
    }

    /// Requested units needed after the terminator, including edge reads.
    ///
    /// A read on any path proves liveness. Writes stop that path; cycles with no reads prove
    /// nothing. Stop all searching for a unit once it is live.
    pub fn live_out(&mut self, cx: &Context, block: BlockId) -> RegisterUnits {
        if let Some(&known) = self.exits.get(&block) {
            return known;
        }
        let mut live = self.edge_reads(cx, block);
        let remaining = self.units.without(&live);
        let mut pending: Vec<(BlockId, RegisterUnits)> = if remaining.is_empty() {
            Vec::new()
        } else {
            cx.block(block)
                .outgoing()
                .iter()
                .map(|&edge| (cx.edge(edge).dest, remaining))
                .collect()
        };
        let mut visited: HashMap<BlockId, RegisterUnits> = HashMap::default();
        let mut visit_order: Vec<BlockId> = Vec::new();
        let mut parents: HashMap<BlockId, Vec<(BlockId, RegisterUnits)>> = HashMap::default();
        let mut witnesses: Vec<(BlockId, RegisterUnits)> = Vec::new();
        while !pending.is_empty() && live != self.units {
            let (current, units) = pending.pop().unwrap();
            let seen = visited
                .get(&current)
                .copied()
                .unwrap_or(RegisterUnits::EMPTY);
            let mut units = units.without(&live).without(&seen);
            if units.is_empty() {
                continue;
            }
            if !visited.contains_key(&current) {
                visit_order.push(current);
            }
            visited
                .entry(current)
                .or_insert(RegisterUnits::EMPTY)
                .insert(&units);
            let found = and(
                self.live_in
                    .get(&current)
                    .copied()
                    .unwrap_or(RegisterUnits::EMPTY),
                units,
            );
            units = units.without(&found).without(
                &self
                    .dead_in
                    .get(&current)
                    .copied()
                    .unwrap_or(RegisterUnits::EMPTY),
            );
            if !found.is_empty() {
                live.insert(&found);
                witnesses.push((current, found));
            }
            if units.is_empty() {
                continue;
            }
            let (reads, passthrough) = self.summary(cx, current);
            let found = and(reads, units);
            if !found.is_empty() {
                live.insert(&found);
                witnesses.push((current, found));
            }
            units = and(units, passthrough);
            if !units.is_empty() {
                for &edge in cx.block(current).outgoing() {
                    let dest = cx.edge(edge).dest;
                    parents.entry(dest).or_default().push((current, units));
                    pending.push((dest, units));
                }
            }
        }
        self.remember_live(witnesses, &parents);
        // Only exhausted searches prove deadness. Finding a read on another branch says
        // nothing about units skipped by the global early exit.
        let dead = self.units.without(&live);
        for current in visit_order {
            let proven = and(visited[&current], dead);
            if !proven.is_empty() {
                self.dead_in
                    .entry(current)
                    .or_insert(RegisterUnits::EMPTY)
                    .insert(&proven);
            }
        }
        self.exits.insert(block, live);
        live
    }

    /// Forget local scan progress, retaining cached block-boundary facts.
    pub fn reset_cursor(&mut self) {
        self.cursor_block = None;
    }

    fn start_cursor(&mut self, cx: &Context, block: BlockId) {
        self.cursor_block = Some(block);
        self.cursor_index = cx.block(block).operations().len();
        self.cursor_length = self.cursor_index;
        self.cursor_live = self.live_out(cx, block);
    }

    fn scan_to(&mut self, cx: &Context, operation: OperationId) -> Option<RegisterUnits> {
        let block = cx.operation(operation).block.expect("a placed operation");
        let operations = cx.block(block).operations();
        while self.cursor_index > 0 {
            let current = operations[self.cursor_index - 1];
            if current == operation {
                // Keep the cursor after this operation: the next query must step across its
                // replacement if the caller rewrites it.
                return Some(self.cursor_live);
            }
            self.cursor_live = and(step_backward(cx, current, self.cursor_live), self.units);
            self.cursor_index -= 1;
        }
        None
    }

    /// Requested units live immediately after an instruction.
    ///
    /// Reverse-order queries share one backward scan; repeated queries at the same point do no
    /// work. Changing blocks or their instruction count restarts from `live_out`. Queries
    /// within one block must follow reverse schedule order; call `reset_cursor` to start
    /// another scan.
    pub fn live_after(&mut self, cx: &Context, operation: OperationId) -> RegisterUnits {
        let block = cx.operation(operation).block.expect("a placed operation");
        if Some(block) != self.cursor_block
            || cx.block(block).operations().len() != self.cursor_length
        {
            self.start_cursor(cx, block);
        }
        self.scan_to(cx, operation)
            .expect("instruction queries require reverse schedule order within a block; call reset_cursor() to start a fresh scan")
    }
}
