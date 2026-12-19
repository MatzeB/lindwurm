//! Longest SSA dependency through the enclosing loop header exactly once.
use crate::graph::loops::{LoopId, LoopInfo};
use crate::hash::HashMap;
use crate::ir::{BlockId, OperationId, ValueId, ValueProducer};
use crate::mir::{Context, GenericOp, Type};

#[derive(Clone, Copy)]
pub struct FloatLatencies {
    pub add: u32,
    pub multiply: u32,
    pub fused: u32,
}

pub fn operation_latency(code: crate::ir::OpId, latencies: FloatLatencies) -> u32 {
    if code == GenericOp::Fadd.id() || code == GenericOp::Fsub.id() {
        latencies.add
    } else if code == GenericOp::Fmul.id() {
        latencies.multiply
    } else if code == GenericOp::Fma.id() {
        latencies.fused
    } else if code == GenericOp::Fdiv.id() || code == GenericOp::Frem.id() {
        13
    } else {
        1
    }
}

#[derive(Debug)]
pub struct WalkLimitError;

struct Walk<'a> {
    context: &'a Context,
    loops: &'a LoopInfo<BlockId>,
    region: LoopId,
    start: OperationId,
    latencies: FloatLatencies,
    longest: HashMap<(ValueId, bool), Option<u32>>,
}

impl Walk<'_> {
    fn in_loop(&self, block: BlockId, region: LoopId) -> bool {
        let mut inner = self.loops.node_to_loop.get(&block).copied();
        while let Some(id) = inner {
            if id == region {
                return true;
            }
            inner = self.loops.loops[id.0].parent;
        }
        false
    }

    fn follow(&self, source: BlockId, dest: BlockId, passed: bool) -> Option<bool> {
        if !self.in_loop(source, self.region) {
            return None;
        }
        if dest == self.loops.header(self.region) {
            return (!passed).then_some(true);
        }
        // Count an inner loop as a single pass.
        if let Some(&inner) = self.loops.node_to_loop.get(&dest)
            && self.loops.header(inner) == dest
            && self.in_loop(source, inner)
        {
            return None;
        }
        Some(passed)
    }

    fn visit(&mut self, value: ValueId, passed: bool) -> Result<Option<u32>, WalkLimitError> {
        let c = self.context;
        let v = c.value(value);
        if v.owner == ValueProducer::Operation(self.start) {
            return Ok(passed.then_some(0));
        }
        let key = (value, passed);
        if let Some(&n) = self.longest.get(&key) {
            return Ok(n);
        }
        if self.longest.len() >= 400 {
            return Err(WalkLimitError);
        }
        // Break cycles in irreducible loops.
        self.longest.insert(key, None);
        let mut best = None;
        match v.owner {
            ValueProducer::Block(block) => {
                for &edge in c.block(block).incoming() {
                    let edge = c.edge(edge);
                    if let Some(after) = self.follow(edge.source, edge.dest, passed)
                        && let Some(arg) = c.operand(edge.operands()[v.number()]).value
                    {
                        best = best.max(self.visit(arg, after)?);
                    }
                }
            }
            ValueProducer::Operation(op) => {
                if let Some(block) = c.operation(op).block
                    && self.in_loop(block, self.region)
                {
                    let code = c.opcode(op);
                    let delay = operation_latency(code, self.latencies);
                    for &operand in c.operation(op).operands() {
                        if let Some(input) = c.operand(operand).value
                            && c.value(input).ty != Type::State
                        {
                            best = best.max(self.visit(input, passed)?.map(|n| n + delay));
                        }
                    }
                }
            }
        }
        self.longest.insert(key, best);
        Ok(best)
    }
}

/// A walk exceeding the limit also gives no estimate.
pub fn cycles_around_loop(
    context: &Context,
    loops: &LoopInfo<BlockId>,
    start: OperationId,
    end: ValueId,
    latencies: FloatLatencies,
) -> Option<u32> {
    recurrence_cycles(context, loops, start, end, latencies)
        .ok()
        .flatten()
}

/// Distinguish a walk past the limit from an operand without a recurrence.
pub fn recurrence_cycles(
    context: &Context,
    loops: &LoopInfo<BlockId>,
    start: OperationId,
    end: ValueId,
    latencies: FloatLatencies,
) -> Result<Option<u32>, WalkLimitError> {
    let Some(&region) = context
        .operation(start)
        .block
        .and_then(|b| loops.node_to_loop.get(&b))
    else {
        return Ok(None);
    };
    if loops.loops[region.0].depth == 0 {
        return Ok(None);
    }
    Walk {
        context,
        loops,
        region,
        start,
        latencies,
        longest: HashMap::default(),
    }
    .visit(end, false)
}
