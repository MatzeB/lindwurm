//! Balance reassociable floating-point sums and products after contraction.
//! Prefer a shorter loop recurrence, then an earlier result. Avoid extra
//! registers when the floating-point pipes already limit the loop.
use super::generic_rewrite::{Cx, ensure_loops};
use super::recurrences::{FloatLatencies, operation_latency, recurrence_cycles};
use super::rewrite::{builder::replace_pure, matchers as g};
use super::simplify::context::{FLAG_NINF, FLAG_NNAN, FLAG_NSZ, FLAG_REASSOC};
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId};
use crate::mir::{
    Context, GenericOp, GenericProps, LlvmType, Type,
    generic::{BinOp, Flags},
};
use std::cmp::Reverse;
use std::collections::BinaryHeap;

/// (mask of eligible pipes, cycles held) for add, multiply and FMA.
pub type Ports = [&'static [(u32, u32)]; 3];
const MAX_OPERANDS: usize = 16;
const NEEDED_FLAGS: u32 = FLAG_REASSOC | FLAG_NSZ;
const LOAD: u32 = 5;

fn flags(c: &Context, op: OperationId) -> u32 {
    let GenericProps::BinOp(p) = g::generic(c, op) else {
        unreachable!()
    };
    p.flags.0
}

fn is_float(c: &Context, v: ValueId) -> bool {
    if c.value(v).ty == Type::State {
        return false;
    }
    let ty = g::value_type(c, v);
    let element = match &ty {
        LlvmType::Vector { element, .. } => element.as_ref(),
        _ => &ty,
    };
    matches!(element, LlvmType::Float | LlvmType::Double)
}

fn is_balanceable(c: &Context, op: OperationId) -> bool {
    let code = c.opcode(op);
    (code == GenericOp::Fadd.id() || code == GenericOp::Fmul.id())
        && flags(c, op) & NEEDED_FLAGS == NEEDED_FLAGS
        && is_float(c, g::result_value(c, op))
}

fn next_link(c: &Context, op: OperationId) -> Option<OperationId> {
    let &[only] = c.value(g::result_value(c, op)).uses() else {
        return None;
    };
    let OperandOwner::Operation(user) = c.operand(only).owner else {
        return None;
    };
    (c.opcode(user) == c.opcode(op)
        && c.operation(user).block == c.operation(op).block
        && is_balanceable(c, user))
    .then_some(user)
}

struct Chain {
    root: OperationId,
    // Reader before definitions, so dead links can be discarded in order.
    links: Vec<OperationId>,
    // Left to right with depth in the original tree.
    operands: Vec<(ValueId, u32)>,
}
fn collect(c: &Context, root: OperationId) -> Chain {
    let mut chain = Chain {
        root,
        links: vec![root],
        operands: Vec::new(),
    };
    let inputs = |op, depth| {
        g::data_inputs(c, op)
            .into_iter()
            .rev()
            .map(move |v| (v, depth))
    };
    let mut pending: Vec<_> = inputs(root, 1).collect();
    while let Some((value, depth)) = pending.pop() {
        if let Some(link) = g::defining_op(c, value)
            && is_balanceable(c, link)
            && next_link(c, link).is_some()
        {
            chain.links.push(link);
            pending.extend(inputs(link, depth + 1));
        } else {
            chain.operands.push((value, depth))
        }
    }
    chain
}

fn stays_at_its_reader(c: &Context, value: ValueId, block: BlockId) -> bool {
    let Some(op) = g::defining_op(c, value).filter(|&op| c.operation(op).block == Some(block))
    else {
        return false;
    };
    if c.opcode(op) == GenericOp::Load.id() {
        return c.value(value).uses().len() == 1;
    }
    c.operation(op).operands().iter().any(|&o| {
        c.operand(o)
            .value
            .is_some_and(|v| c.value(v).ty == Type::State)
    })
}

struct Balancer {
    latencies: FloatLatencies,
    ports: Ports,
    registers: i32,
    ready: HashMap<ValueId, u32>,
}

impl Balancer {
    fn ready_at(&mut self, c: &Context, value: ValueId, block: BlockId) -> u32 {
        let mut pending = vec![value];
        while let Some(&current) = pending.last() {
            if self.ready.contains_key(&current) {
                pending.pop();
                continue;
            }
            let Some(owner) =
                g::defining_op(c, current).filter(|&op| c.operation(op).block == Some(block))
            else {
                self.ready.insert(current, 0);
                continue;
            };
            let inputs = g::data_inputs(c, owner);
            let n = pending.len();
            pending.extend(
                inputs
                    .iter()
                    .filter(|v| !self.ready.contains_key(*v))
                    .copied(),
            );
            if pending.len() != n {
                continue;
            }
            let own = if inputs.is_empty() {
                0
            } else if c.opcode(owner) == GenericOp::Load.id() {
                LOAD
            } else {
                operation_latency(c.opcode(owner), self.latencies)
            };
            self.ready.insert(
                current,
                own + inputs.iter().map(|v| self.ready[v]).max().unwrap_or(0),
            );
        }
        self.ready[&value]
    }

    fn balance(&mut self, cx: Cx<'_, '_>, chain: Chain) -> bool {
        let root = chain.root;
        let block = cx.block_of(root);
        if !(3..=MAX_OPERANDS).contains(&chain.operands.len())
            || chain
                .operands
                .iter()
                .any(|&(v, _)| stays_at_its_reader(cx.context, v, block))
        {
            return false;
        }
        ensure_loops(cx);
        let loops = cx.extra.loops.as_ref().unwrap();
        let c = &*cx.context;
        let step = operation_latency(c.opcode(root), self.latencies);
        // A walk past the limit must leave the ready cache untouched.
        let Ok(cycles) = chain
            .operands
            .iter()
            .map(|&(v, _)| recurrence_cycles(c, loops, root, v, self.latencies))
            .collect::<Result<Vec<_>, _>>()
        else {
            return false;
        };
        let mut times = Vec::new();
        let mut heap = BinaryHeap::new();
        let mut carried = Vec::new();
        let mut old_recurrence = 0;
        for (n, (&(v, depth), cycles)) in chain.operands.iter().zip(cycles).enumerate() {
            let time = self.ready_at(c, v, block);
            times.push(time);
            if let Some(cycles) = cycles {
                carried.push((cycles, n));
                old_recurrence = old_recurrence.max(cycles + depth * step);
            } else {
                heap.push(Reverse((time, n)));
            }
        }
        // Join the earliest operands first, breaking ties by creation order.
        let mut joins = Vec::new();
        while heap.len() > 1 {
            let Reverse((_, first)) = heap.pop().unwrap();
            let Reverse((time, second)) = heap.pop().unwrap();
            heap.push(Reverse((time + step, times.len() + joins.len())));
            joins.push((first, second));
        }
        // Put the longest recurrence nearest the root.
        carried.sort_unstable();
        let mut recurrence = 0;
        let (mut end, mut top) = if let Some(Reverse(pair)) = heap.pop() {
            pair
        } else {
            let (cycles, n) = carried.remove(0);
            recurrence = cycles + step * carried.len() as u32;
            (times[n], n)
        };
        for (position, &(cycles, n)) in carried.iter().enumerate() {
            joins.push((top, n));
            top = times.len() + joins.len() - 1;
            end = end.max(times[n]) + step;
            recurrence = recurrence.max(cycles + step * (carried.len() - position) as u32);
        }
        let old_end = self.ready_at(c, g::result_value(c, root), block);
        if (recurrence, end) >= (old_recurrence, old_end) {
            return false;
        }
        if recurrence < old_recurrence {
            if self.busy_cycles(c, block) >= old_recurrence {
                return false;
            }
        } else if pressure(c, block, &chain) >= self.registers {
            return false;
        }
        rebuild(cx, block, &chain, &joins);
        self.ready.clear();
        true
    }

    fn busy_cycles(&self, c: &Context, block: BlockId) -> u32 {
        let mut counts = [0; 3];
        for &op in c.block(block).operations() {
            let code = c.opcode(op);
            if code == GenericOp::Fadd.id() || code == GenericOp::Fsub.id() {
                counts[0] += 1
            } else if code == GenericOp::Fmul.id() {
                counts[1] += 1
            } else if code == GenericOp::Fma.id() {
                counts[2] += 1
            }
        }
        busy_cycles(self.ports, counts)
    }
}

// Count live floating-point values from the first operand through the root.
fn pressure(c: &Context, block: BlockId, chain: &Chain) -> i32 {
    let ops = c.block(block).operations();
    let positions: HashMap<_, _> = ops.iter().enumerate().map(|(n, &op)| (op, n)).collect();
    let position = |v| g::defining_op(c, v).and_then(|op| positions.get(&op).copied());
    let first = chain
        .operands
        .iter()
        .filter_map(|&(v, _)| position(v))
        .min()
        .unwrap_or(0);
    let mut change = vec![0; ops.len() + 1];
    let mut seen = HashSet::default();
    for &op in ops {
        let op = c.operation(op);
        for v in op
            .operands()
            .iter()
            .filter_map(|&o| c.operand(o).value)
            .chain(op.results().iter().copied())
        {
            if !seen.insert(v) || !is_float(c, v) {
                continue;
            }
            let start = position(v).unwrap_or(0);
            let mut end = start;
            for &u in c.value(v).uses() {
                if let OperandOwner::Operation(user) = c.operand(u).owner
                    && let Some(&n) = positions.get(&user)
                {
                    end = end.max(n);
                } else {
                    end = ops.len();
                    break;
                }
            }
            change[start] += 1;
            change[end] -= 1;
        }
    }
    let mut most = 0;
    let mut alive = 0;
    for (n, delta) in change[..=positions[&chain.root]].iter().enumerate() {
        alive += delta;
        if n >= first {
            most = most.max(alive)
        }
    }
    most
}

fn rebuild(cx: Cx<'_, '_>, block: BlockId, chain: &Chain, joins: &[(usize, usize)]) {
    let root = chain.root;
    let code = if cx.context.opcode(root) == GenericOp::Fadd.id() {
        GenericOp::Fadd
    } else {
        GenericOp::Fmul
    };
    let ty = g::value_type(cx.context, g::result_value(cx.context, root));
    // nnan and ninf described intermediate results that are gone.
    let common = chain
        .links
        .iter()
        .fold(!(FLAG_NNAN | FLAG_NINF), |bits, &op| {
            bits & flags(cx.context, op)
        });
    let mut values: Vec<_> = chain.operands.iter().map(|&(v, _)| v).collect();
    for &(left, right) in joins {
        values.push(cx.build_value(
            block,
            code,
            &ty,
            &[values[left], values[right]],
            BinOp {
                flags: Flags(common),
                ..Default::default()
            },
        ));
    }
    replace_pure(cx.context, root, *values.last().unwrap());
    for &link in &chain.links[1..] {
        if cx
            .context
            .value(g::result_value(cx.context, link))
            .uses()
            .is_empty()
        {
            cx.context.invalidate_operation(link);
        }
    }
}

/// Work restricted to any union of pipes takes at least the total number
/// of occupied cycles divided by the number of pipes in that union.
fn busy_cycles(ports: Ports, counts: [u32; 3]) -> u32 {
    let mut work = HashMap::default();
    for (uses, count) in ports.into_iter().zip(counts) {
        if count != 0 {
            for &(mask, cycles) in uses {
                *work.entry(mask).or_insert(0u32) += count * cycles;
            }
        }
    }
    let mut unions = HashSet::default();
    unions.insert(0u32);
    for &mask in work.keys() {
        let more: Vec<_> = unions.iter().map(|u| u | mask).collect();
        unions.extend(more);
    }
    unions
        .into_iter()
        .filter(|&u| u != 0)
        .map(|u| {
            let total: u32 = work
                .iter()
                .filter(|&(&mask, _)| mask & !u == 0)
                .map(|(_, n)| n)
                .sum();
            total.div_ceil(u.count_ones())
        })
        .max()
        .unwrap_or(0)
}

pub fn balance_sums(
    cx: Cx<'_, '_>,
    latencies: FloatLatencies,
    ports: Ports,
    registers: i32,
) -> bool {
    if !cx.function.blocks(cx.context).iter().any(|&block| {
        cx.context
            .block(block)
            .operations()
            .iter()
            .any(|&op| is_balanceable(cx.context, op))
    }) {
        return false;
    }
    crate::mir::definition_order::sort_into_definition_order(cx.context, cx.function);
    let mut balancer = Balancer {
        latencies,
        ports,
        registers,
        ready: HashMap::default(),
    };
    let mut changed = false;
    for block in cx.function.blocks(cx.context).to_vec() {
        let roots: Vec<_> = cx
            .context
            .block(block)
            .operations()
            .iter()
            .copied()
            .filter(|&op| is_balanceable(cx.context, op) && next_link(cx.context, op).is_none())
            .collect();
        balancer.ready.clear();
        for root in roots {
            let chain = collect(cx.context, root);
            changed |= balancer.balance(cx, chain);
        }
    }
    changed
}
