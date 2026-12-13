//! Materialize switch plans as generic MIR before scalar legalization (Python's
//! `isel/lower_switch.py`).
//!
//! The planner only borrows the CFG while choosing a strategy. Each chosen plan immediately
//! becomes real blocks and edge arguments, including state. A bit test and a bounded jump-table
//! dispatch remain explicit operations for target selection. Unreachable blocks are removed after
//! all switches have been materialized. The materializer supports scalar selectors and integer
//! results up to 64 bits, with 32/64-bit comparison words. A selector narrower than 32 bits whose
//! cases lie closer together as unsigned values is zero-extended before planning, as
//! CodeGenPrepare's optimizeSwitchType does.
use crate::isel::generic_build::build;

use super::branch_conditions::{set_successor_probabilities, successor_probabilities};
use super::rewrite::builder::Const;
use super::rewrite::{RewriteContext, matchers};
use super::switch::{
    Action, Index, ResultExpression, Strategy, SwitchFacts, SwitchLoweringPolicy, Test, Transfer,
    plan_switch, py_sum, signed, signed_range, span,
};
use crate::graph::branch_probability::{DENOMINATOR, probabilities_from_masses};
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::generic_build::build_iconst;
use crate::mir::generic::Cast;
use crate::mir::generic::{Fields, Predicate};
use crate::mir::{BlockProperties, GenericOp, LlvmType, Type};
use num_bigint::BigInt;
use num_traits::{One, ToPrimitive};
use std::rc::Rc;

type R<T> = Result<T, String>;

/// Selector values as inclusive signed intervals, sorted and disjoint.
type Reach = Vec<(i128, i128)>;

fn intersect(reach: &Reach, low: i128, high: i128) -> Reach {
    reach
        .iter()
        .filter(|&&(start, end)| start <= high && end >= low)
        .map(|&(start, end)| (start.max(low), end.min(high)))
        .collect()
}

fn subtract(reach: &Reach, low: i128, high: i128) -> Reach {
    let mut result = Vec::new();
    for &(start, end) in reach {
        if end < low || start > high {
            result.push((start, end));
            continue;
        }
        if start < low {
            result.push((start, low - 1));
        }
        if end > high {
            result.push((high + 1, end));
        }
    }
    result
}

/// How likely each selector value is, from the switch's probabilities: a case value its edge's
/// probability, the default's spread evenly over the other values, as the planner's costs see it.
struct Masses {
    low: i128,
    high: i128,
    keys: Vec<i128>,
    weights: HashMap<i128, f64>,
    density: f64,
}

impl Masses {
    fn mass(&self, reach: &Reach) -> f64 {
        let mut total = 0.0f64;
        for &(start, end) in reach {
            let first = self.keys.partition_point(|&k| k < start);
            let last = self.keys.partition_point(|&k| k <= end);
            total += py_sum(self.keys[first..last].iter().map(|k| self.weights[k]));
            total += self.density * (span(start, end).wrapping_sub((last - first) as u128) as f64);
        }
        total
    }

    /// An index's values, wrapping at the selector width as the subtraction does.
    fn index_range(&self, index: &Index) -> Vec<(i128, i128)> {
        let end = index.base + (index.size - 1);
        if end <= self.high {
            return vec![(index.base, end)];
        }
        let span = self.high - self.low + 1;
        vec![(index.base, self.high), (self.low, end - span)]
    }
}

struct Switch {
    root: BlockId,
    state: ValueId,
    selector: ValueId,
    width: u32,
    names: HashSet<crate::bytes::ByteString>,
    /// The selector's width where it was zero-extended to `width`: case values are then its
    /// unsigned values. Zero for a sign-extended selector.
    zero_extended_bits: u32,
    masses: Option<Masses>,
    /// The switch's probabilities came from `!prof` weights, and so do the new branches'.
    profiled: bool,
}

fn int_type(bits: u32) -> LlvmType {
    LlvmType::Integer(bits)
}

/// The constant of `bits` bits holding `value`, signed except that an i1 holds 0 or 1.
fn constant<X>(cx: &mut RewriteContext<'_, X>, bits: u32, value: &BigInt) -> ValueId {
    let modulus = BigInt::one() << bits;
    let mut value = ((value % &modulus) + &modulus) % &modulus;
    if bits > 1 && value >= (&modulus >> 1) {
        value -= modulus;
    }
    build_iconst(cx.context, cx.function, int_type(bits), value)
}

fn cast<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    value: ValueId,
    bits: u32,
) -> R<ValueId> {
    let LlvmType::Integer(width) = cx.value_type(value) else {
        return Err("an integer".into());
    };
    if width == bits {
        return Ok(value);
    }
    let op = if width < bits {
        GenericOp::Zext
    } else {
        GenericOp::Trunc
    };
    let created = cx.build_value(
        block,
        op,
        int_type(bits),
        &[value],
        crate::mir::generic::generic_properties(op, Fields::new()).expect("a well-formed record"),
    );
    Ok(created)
}

fn binary<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    op: GenericOp,
    value: ValueId,
    rhs: &BigInt,
) -> R<ValueId> {
    let LlvmType::Integer(bits) = cx.value_type(value) else {
        return Err("an integer".into());
    };
    let constant = constant(cx, bits, rhs);
    let created = cx.build_value(
        block,
        op,
        int_type(bits),
        &[value, constant],
        crate::mir::generic::generic_properties(op, Fields::new()).expect("a well-formed record"),
    );
    Ok(created)
}

/// A signed case value as the extended selector holds it.
fn case_value(ctx: &Switch, value: i128) -> BigInt {
    if ctx.zero_extended_bits != 0 {
        BigInt::from(value) & ((BigInt::one() << ctx.zero_extended_bits) - 1)
    } else {
        BigInt::from(value)
    }
}

fn index_value<X>(
    cx: &mut RewriteContext<'_, X>,
    ctx: &Switch,
    block: BlockId,
    index: &Index,
) -> R<ValueId> {
    if index.base == 0 {
        return Ok(ctx.selector);
    }
    binary(
        cx,
        block,
        GenericOp::Sub,
        ctx.selector,
        &case_value(ctx, index.base),
    )
}

fn same_sign(index: &Index) -> bool {
    (index.base < 0) == (index.base + (index.size - 1) < 0)
}

/// Whether a plan works on the zero-extended selector: it orders no values (`LessThan` is signed)
/// and no range or table runs from negative to non-negative values, which zero extension pulls
/// apart. SelectionDAG zero-extends the selector of its range checks and tables the same way, and
/// a load then extends as it is: `movzwl` rather than `movswl`.
fn zero_extends(node: &Rc<Strategy>) -> bool {
    let mut pending = vec![node.clone()];
    while let Some(node) = pending.pop() {
        match &*node {
            Strategy::If { test, yes, no } => {
                match test {
                    Test::LessThan(_) => return false,
                    Test::InRange(index) if !same_sign(index) => return false,
                    _ => {}
                }
                pending.push(yes.clone());
                pending.push(no.clone());
            }
            Strategy::JumpTable { index, miss, .. }
            | Strategy::BitTests { index, miss, .. }
            | Strategy::ComputeValues { index, miss, .. } => {
                if !same_sign(index) {
                    return false;
                }
                pending.push(miss.clone());
            }
            Strategy::Action(_) => {}
        }
    }
    true
}

fn compare<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    value: ValueId,
    rhs: &BigInt,
    pred: Predicate,
) -> R<ValueId> {
    let LlvmType::Integer(bits) = cx.value_type(value) else {
        return Err("an integer".into());
    };
    let constant = constant(cx, bits, rhs);
    let created = cx.build_value(
        block,
        GenericOp::Icmp,
        int_type(1),
        &[value, constant],
        crate::mir::generic::Compare::new(pred),
    );
    Ok(created)
}

fn bit_test<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    mask: &BigInt,
    index: ValueId,
    size: i128,
) -> R<ValueId> {
    assert!(0 < size && size <= 64);
    let bits = if size <= 32 { 32 } else { 64 };
    let index = cast(cx, block, index, bits)?;
    let constant = constant(cx, bits, mask);
    let created = cx.build_value(
        block,
        GenericOp::BitTest,
        int_type(1),
        &[constant, index],
        crate::mir::generic::Plain,
    );
    Ok(created)
}

fn state_of<X>(cx: &RewriteContext<'_, X>, ctx: &Switch, block: BlockId) -> ValueId {
    if block == ctx.root {
        ctx.state
    } else {
        cx.context.block(block).arguments()[0]
    }
}

fn child<X>(cx: &mut RewriteContext<'_, X>, ctx: &mut Switch) -> BlockId {
    let mut number = ctx.names.len();
    let name = loop {
        let name = crate::bytes::ByteString::from(format!("switch{number}"));
        if !ctx.names.contains(&name) {
            break name;
        }
        number += 1;
    };
    ctx.names.insert(name.clone());
    let blocks = cx.blocks();
    let last = *blocks.last().expect("blocks");
    let block = cx
        .context
        .add_block(cx.function.body, name, BlockProperties::default());
    cx.context.add_argument(block, Type::State);
    cx.move_block_before(block, last);
    block
}

/// Branch to two new blocks, which the selector values in `yes_reach` and `no_reach` get to.
fn branch<X>(
    cx: &mut RewriteContext<'_, X>,
    ctx: &mut Switch,
    block: BlockId,
    condition: ValueId,
    yes_reach: &Reach,
    no_reach: &Reach,
) -> R<(BlockId, BlockId)> {
    let yes = child(cx, ctx);
    let no = child(cx, ctx);
    build(
        cx.context,
        block,
        GenericOp::Br,
        &[condition],
        crate::mir::generic::Branch::new(),
    );
    let state = state_of(cx, ctx, block);
    cx.context.add_successor(block, yes, &[state]);
    cx.context.add_successor(block, no, &[state]);
    if let Some(masses) = &ctx.masses {
        let probabilities =
            probabilities_from_masses(&[masses.mass(yes_reach), masses.mass(no_reach)]);
        set_successor_probabilities(
            cx.context,
            block,
            probabilities.into_iter().map(|p| p as u32).collect(),
            ctx.profiled,
        );
    }
    Ok((yes, no))
}

/// The values of `reach` within `ranges`, and the others.
fn split(reach: &Reach, ranges: &[(i128, i128)]) -> (Reach, Reach) {
    let mut inside: Reach = Vec::new();
    let mut outside = reach.clone();
    for &(low, high) in ranges {
        inside.extend(intersect(reach, low, high));
        outside = subtract(&outside, low, high);
    }
    inside.sort();
    (inside, outside)
}

/// The selector values whose bit is set in a mask over the index.
fn mask_values(index: &Index, mask: &BigInt) -> Vec<(i128, i128)> {
    (0..index.size)
        .filter(|&bit| ((mask >> bit as u32) & BigInt::one()) == BigInt::one())
        .map(|bit| (index.base + bit, index.base + bit))
        .collect()
}

fn expression<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    expr: &ResultExpression,
    index: ValueId,
    size: i128,
) -> R<ValueId> {
    if let ResultExpression::Constant { result_type, value } = expr {
        let LlvmType::Integer(bits) = result_type else {
            return Err("floating-point results are not supported".into());
        };
        let constant = constant(cx, *bits, value);
        return Ok(constant);
    }
    let index = cast(cx, block, index, 64)?;
    match expr {
        ResultExpression::Affine {
            bits,
            multiplier,
            offset,
        } => {
            let value = binary(cx, block, GenericOp::Mul, index, multiplier)?;
            let value = binary(cx, block, GenericOp::Add, value, offset)?;
            cast(cx, block, value, *bits)
        }
        ResultExpression::Packed {
            bits,
            element_bits,
            data,
            ..
        } => {
            let count = binary(
                cx,
                block,
                GenericOp::Mul,
                index,
                &BigInt::from(*element_bits),
            )?;
            let constant = constant(cx, 64, data);
            // Packed lookups only reach shifts smaller than the packed word.
            let value = cx.build_value(
                block,
                GenericOp::Lshr,
                int_type(64),
                &[constant, count],
                crate::mir::generic::BinOp::new(),
            );
            let masked = binary(
                cx,
                block,
                GenericOp::And,
                value,
                &((BigInt::one() << *element_bits) - 1),
            )?;
            cast(cx, block, masked, *bits)
        }
        ResultExpression::Select {
            bits,
            mask,
            if_set,
            if_clear,
            ..
        } => {
            let condition = bit_test(cx, block, mask, index, size)?;
            let constant1 = constant(cx, *bits, if_set);
            let constant2 = constant(cx, *bits, if_clear);
            let selected = cx.build_value(
                block,
                GenericOp::Select,
                int_type(*bits),
                &[condition, constant1, constant2],
                crate::mir::generic::Select::new(),
            );
            Ok(selected)
        }
        _ => Err("Switch result tables are not enabled".into()),
    }
}

fn transfer<X>(cx: &mut RewriteContext<'_, X>, ctx: &Switch, block: BlockId, action: &Transfer) {
    let mut values = vec![state_of(cx, ctx, block)];
    values.extend(action.incoming.iter().map(|&(_, v)| v));
    assert_eq!(
        values.len(),
        cx.context.block(action.destination).arguments().len()
    );
    cx.context.add_successor(block, action.destination, &values);
}

fn jump_table<X>(
    cx: &mut RewriteContext<'_, X>,
    ctx: &Switch,
    block: BlockId,
    entries: &[Action],
    base: i128,
    index: ValueId,
    reach: &Reach,
) -> R<()> {
    let filler = entries
        .iter()
        .find_map(|a| match a {
            Action::Transfer(t) => Some(t.clone()),
            _ => None,
        })
        .ok_or("a transfer")?;
    let mut actions: Vec<Transfer> = Vec::new();
    let mut slots: Vec<usize> = Vec::new();
    let mut masses: Vec<f64> = Vec::new();
    for (position, action) in entries.iter().enumerate() {
        let action = match action {
            Action::Unreachable => filler.clone(),
            Action::Transfer(t) => t.clone(),
        };
        let slot = match actions.iter().position(|a| *a == action) {
            Some(slot) => slot,
            None => {
                actions.push(action.clone());
                masses.push(0.0);
                transfer(cx, ctx, block, &action);
                actions.len() - 1
            }
        };
        slots.push(slot);
        if let Some(m) = &ctx.masses {
            let value = base + position as i128;
            masses[slot] += m.mass(&intersect(reach, value, value));
        }
    }
    let index = cast(cx, block, index, 64)?;
    cx.context.block_properties_mut(block).jump_table = Some(crate::mir::JumpTable {
        key: block.index(),
        entries: slots,
    });
    build(
        cx.context,
        block,
        GenericOp::JumpTable,
        &[index],
        crate::mir::generic::Plain,
    );
    if ctx.masses.is_some() && masses.len() > 1 {
        let probabilities = probabilities_from_masses(&masses);
        set_successor_probabilities(
            cx.context,
            block,
            probabilities.into_iter().map(|p| p as u32).collect(),
            ctx.profiled,
        );
    }
    Ok(())
}

/// `reach` is what selector values get here, for the probabilities.
fn materialize<X>(
    cx: &mut RewriteContext<'_, X>,
    ctx: &mut Switch,
    mut block: BlockId,
    node: &Strategy,
    mut reach: Reach,
) -> R<()> {
    match node {
        Strategy::Action(Action::Unreachable) => {
            let state = state_of(cx, ctx, block);
            build(
                cx.context,
                block,
                GenericOp::Unreachable,
                &[state],
                crate::mir::generic::Plain,
            );
            return Ok(());
        }
        Strategy::Action(Action::Transfer(action)) => {
            transfer(cx, ctx, block, action);
            build(
                cx.context,
                block,
                GenericOp::Br,
                &[],
                crate::mir::generic::Branch::new(),
            );
            return Ok(());
        }
        Strategy::If { test, yes, no } => {
            let (condition, yes_reach, no_reach) = match test {
                Test::Equal(value) | Test::LessThan(value) => {
                    let equal = matches!(test, Test::Equal(_));
                    let condition = compare(
                        cx,
                        block,
                        ctx.selector,
                        &case_value(ctx, *value),
                        if equal { Predicate::Eq } else { Predicate::Slt },
                    )?;
                    let (y, n) = if equal {
                        split(&reach, &[(*value, *value)])
                    } else {
                        split(&reach, &[(signed_range(ctx.width).0, *value - 1)])
                    };
                    (condition, y, n)
                }
                Test::InRange(index) => {
                    let value = index_value(cx, ctx, block, index)?;
                    let condition = compare(
                        cx,
                        block,
                        value,
                        &BigInt::from(index.size - 1),
                        Predicate::Ule,
                    )?;
                    let ranges = ctx
                        .masses
                        .as_ref()
                        .map_or(Vec::new(), |m| m.index_range(index));
                    let (y, n) = split(&reach, &ranges);
                    (condition, y, n)
                }
            };
            let (yes_block, no_block) = branch(cx, ctx, block, condition, &yes_reach, &no_reach)?;
            materialize(cx, ctx, yes_block, yes, yes_reach)?;
            materialize(cx, ctx, no_block, no, no_reach)?;
            return Ok(());
        }
        _ => {}
    }
    let (index_info, miss, range_check) = match node {
        Strategy::JumpTable {
            index,
            miss,
            range_check,
            ..
        }
        | Strategy::BitTests {
            index,
            miss,
            range_check,
            ..
        }
        | Strategy::ComputeValues {
            index,
            miss,
            range_check,
            ..
        } => (*index, miss.clone(), *range_check),
        _ => unreachable!(),
    };
    let index = index_value(cx, ctx, block, &index_info)?;
    if range_check.required() {
        let condition = compare(
            cx,
            block,
            index,
            &BigInt::from(index_info.size - 1),
            Predicate::Ule,
        )?;
        let ranges = ctx
            .masses
            .as_ref()
            .map_or(Vec::new(), |m| m.index_range(&index_info));
        let (inside, outside) = split(&reach, &ranges);
        let (hit, missed) = branch(cx, ctx, block, condition, &inside, &outside)?;
        block = hit;
        materialize(cx, ctx, missed, &miss, outside)?;
        reach = inside;
    }
    match node {
        Strategy::JumpTable { entries, .. } => {
            return jump_table(cx, ctx, block, entries, index_info.base, index, &reach);
        }
        Strategy::BitTests {
            masks, exhaustive, ..
        } => {
            for (i, (mask, action)) in masks.iter().enumerate() {
                if *exhaustive && i == masks.len() - 1 {
                    return materialize(cx, ctx, block, &Strategy::Action(action.clone()), reach);
                }
                let (hit, rest) = split(&reach, &mask_values(&index_info, mask));
                reach = rest;
                let condition = bit_test(cx, block, mask, index, index_info.size)?;
                let (yes, no) = branch(cx, ctx, block, condition, &hit, &reach)?;
                materialize(cx, ctx, yes, &Strategy::Action(action.clone()), hit)?;
                block = no;
            }
            return materialize(cx, ctx, block, &miss, reach);
        }
        Strategy::ComputeValues {
            destination,
            expressions,
            valid_mask,
            ..
        } => {
            if let Some(valid_mask) = valid_mask {
                let (valid, invalid) = split(&reach, &mask_values(&index_info, valid_mask));
                let condition = bit_test(cx, block, valid_mask, index, index_info.size)?;
                let (hit, missed) = branch(cx, ctx, block, condition, &valid, &invalid)?;
                block = hit;
                materialize(cx, ctx, missed, &miss, invalid)?;
            }
            let mut values = Vec::new();
            for expr in expressions {
                values.push(expression(cx, block, expr, index, index_info.size)?);
            }
            assert_eq!(
                values.len() + 1,
                cx.context.block(*destination).arguments().len()
            );
            let mut arguments = vec![state_of(cx, ctx, block)];
            arguments.extend(values);
            cx.context.add_successor(block, *destination, &arguments);
            build(
                cx.context,
                block,
                GenericOp::Br,
                &[],
                crate::mir::generic::Branch::new(),
            );
        }
        _ => unreachable!(),
    }
    Ok(())
}

/// Case weights for the planner and value masses for the new branches, from the probabilities of
/// the switch's edges: slot 0 is the default, then one per case. The selector holds values from
/// `low` to `high`.
fn switch_masses<X>(
    cx: &RewriteContext<'_, X>,
    switch: OperationId,
    bits: u32,
    low: i128,
    high: i128,
) -> Option<(SwitchFacts, Masses)> {
    let block = cx.block_of(switch);
    let probabilities = successor_probabilities(cx.context, block)?;
    let mut weights: HashMap<i128, f64> = HashMap::default();
    let operands = cx.context.operation(switch).operands().to_vec();
    for (&operand, &numerator) in operands[1..].iter().zip(&probabilities[1..]) {
        let value =
            matchers::int_constant(cx.context, matchers::operand_value(cx.context, operand))?;
        weights.insert(
            signed(value, bits),
            f64::from(numerator) / DENOMINATOR as f64,
        );
    }
    let default = f64::from(probabilities[0]) / DENOMINATOR as f64;
    let others = span(low, high).wrapping_sub(weights.len() as u128);
    let mut keys: Vec<i128> = weights.keys().copied().collect();
    keys.sort();
    let facts = SwitchFacts {
        lower_bound: low,
        upper_bound: high,
        case_weights: keys.iter().map(|k| (*k, weights[k])).collect(),
        default_weight: default,
    };
    let masses = Masses {
        low,
        high,
        keys,
        weights,
        density: if others != 0 {
            default / others as f64
        } else {
            0.0
        },
    };
    Some((facts, masses))
}

/// Whether the case values of a switch on `bits` lie closer together as unsigned values than as
/// signed ones.
fn unsigned_spans_less<X>(cx: &RewriteContext<'_, X>, switch: OperationId, bits: u32) -> bool {
    let operands = cx.context.operation(switch).operands();
    let values: Vec<i128> = operands[1..]
        .iter()
        .filter_map(|&o| matchers::int_constant(cx.context, matchers::operand_value(cx.context, o)))
        .filter_map(|v| (v & &((BigInt::one() << bits) - BigInt::one())).to_i128())
        .collect();
    if values.is_empty() {
        return false;
    }
    let signed: Vec<i128> = values
        .iter()
        .map(|&v| {
            if v >> (bits - 1) != 0 {
                v - (1i128 << bits)
            } else {
                v
            }
        })
        .collect();
    let (max, min) = (values.iter().max().unwrap(), values.iter().min().unwrap());
    let (smax, smin) = (signed.iter().max().unwrap(), signed.iter().min().unwrap());
    max - min < smax - smin
}

/// Switch on the zero-extension of the selector to `width` bits, with the case values extended
/// alike: what CodeGenPrepare's optimizeSwitchType does before SelectionDAG plans the switch.
/// Returns the new case values, which only the switch reads.
fn zero_extend_selector<X>(
    cx: &mut RewriteContext<'_, X>,
    switch: OperationId,
    bits: u32,
    width: u32,
) -> R<Vec<ValueId>> {
    let wide = int_type(width);
    let operands = cx.context.operation(switch).operands().to_vec();
    let selector = matchers::operand_value(cx.context, operands[0]);
    let block = cx.block_of(switch);
    let extended = cx.build_value(block, GenericOp::Zext, &wide, &[selector], Cast::new());
    cx.context.set_operand(operands[0], Some(extended));
    let mut cases = Vec::new();
    let _block = cx.block_of(switch);
    for &operand in &operands[1..] {
        let integer =
            matchers::int_constant(cx.context, matchers::operand_value(cx.context, operand))
                .ok_or("a constant case")?
                .clone();
        let masked = integer & ((BigInt::one() << bits) - 1);
        let case = crate::isel::generic_build::build_constant(
            cx.context,
            cx.function,
            &Const::Int(wide.clone(), masked),
        );
        cx.context.set_operand(operand, Some(case));
        cases.push(case);
    }
    Ok(cases)
}

fn remove_unreachable<X>(cx: &mut RewriteContext<'_, X>) {
    let mut reachable: HashSet<BlockId> = HashSet::default();
    let mut pending: Vec<BlockId> = cx.function.entry(cx.context).into_iter().collect();
    while let Some(block) = pending.pop() {
        if !reachable.insert(block) {
            continue;
        }
        pending.extend(cx.context.successors(block));
    }
    reachable.extend(cx.function.exit(cx.context));
    let dead: Vec<BlockId> = cx
        .blocks()
        .into_iter()
        .filter(|b| !reachable.contains(b))
        .collect();
    // Detach all uses in the dead subgraph before dropping its definitions.
    for &block in &dead {
        for edge in cx.context.block(block).outgoing().to_vec() {
            cx.context.remove_edge(edge);
        }
        for operation in cx.context.block(block).operations().to_vec() {
            for operand in cx.context.operation(operation).operands().to_vec() {
                cx.context.set_operand(operand, None);
            }
        }
    }
    for &block in &dead {
        for operation in cx.context.block(block).operations().to_vec() {
            cx.context.invalidate_operation(operation);
        }
        cx.context.remove_block(block);
    }
}

/// Expand each switch immediately; leave only the actual, reachable CFG.
pub fn lower_switches<X>(cx: &mut RewriteContext<'_, X>, policy: &SwitchLoweringPolicy) -> R<bool> {
    let switches: Vec<OperationId> = cx
        .blocks()
        .into_iter()
        .flat_map(|b| cx.context.block(b).operations().to_vec())
        .filter(|&op| cx.context.opcode(op) == GenericOp::Switch.id())
        .collect();
    let mut names: HashSet<crate::bytes::ByteString> = cx
        .blocks()
        .into_iter()
        .map(|b| cx.context.block(b).label.clone())
        .collect();
    for switch in &switches {
        let switch = *switch;
        let selector =
            matchers::operand_value(cx.context, cx.context.operation(switch).operands()[0]);
        let LlvmType::Integer(mut bits) = cx.value_type(selector) else {
            return Err("Switch materialization requires integer widths 1 through 128".into());
        };
        if !(1..=128).contains(&bits) {
            return Err("Switch materialization requires integer widths 1 through 128".into());
        }
        let (mut low, mut high) = signed_range(bits);
        let mut cases: Vec<ValueId> = Vec::new();
        if 1 < bits && bits < 32 && unsigned_spans_less(cx, switch, bits) {
            cases = zero_extend_selector(cx, switch, bits, 32)?;
            (low, high) = (0, (1i128 << bits) - 1);
            bits = 32;
        }
        let (facts, masses) = match switch_masses(cx, switch, bits, low, high) {
            Some((facts, masses)) => (facts, Some(masses)),
            None => (
                SwitchFacts {
                    lower_bound: low,
                    upper_bound: high,
                    case_weights: Vec::new(),
                    default_weight: 1.0,
                },
                None,
            ),
        };
        // Wide selectors retain their high bits in comparisons. The table, packed-value and
        // bit-test paths assume a native integer index.
        let wide = (bits > 64).then(|| SwitchLoweringPolicy {
            allow_jump_tables: false,
            allow_bit_tests: false,
            allow_value_tables: false,
            allow_packed_values: false,
            allow_affine_values: false,
            ..policy.clone()
        });
        let policy = wide.as_ref().unwrap_or(policy);
        let plan = plan_switch(cx.context, switch, policy, &facts, &cx.layout)?;
        let block = cx.block_of(switch);
        let first = cx.context.block(block).outgoing()[0];
        let state = matchers::operand_value(cx.context, cx.context.edge(first).operands()[0]);
        let mut ctx = Switch {
            root: block,
            state,
            selector: plan.selector,
            width: if plan.bits <= 32 {
                32
            } else {
                plan.bits.max(64)
            },
            names: std::mem::take(&mut names),
            zero_extended_bits: 0,
            masses,
            profiled: super::branch_conditions::has_profiled_probabilities(cx.context, block),
        };
        crate::mir::set_successor_probabilities(cx.context, block, None, false);
        for edge in cx.context.block(block).outgoing().to_vec() {
            cx.context.remove_edge(edge);
        }
        cx.context.invalidate_operation(switch);
        for case in cases {
            if cx.context.value(case).uses().is_empty()
                && let Some(op) = matchers::defining_op(cx.context, case)
            {
                cx.context.invalidate_operation(op);
            }
        }
        if plan.bits < ctx.width {
            let mut extension = GenericOp::Sext;
            if zero_extends(&plan.root) {
                extension = GenericOp::Zext;
                ctx.zero_extended_bits = plan.bits;
            }
            ctx.selector = cx.build_value(
                block,
                extension,
                int_type(ctx.width),
                &[ctx.selector],
                crate::mir::generic::generic_properties(extension, Fields::new())
                    .expect("a well-formed record"),
            );
        }
        materialize(cx, &mut ctx, block, &plan.root, vec![(low, high)])?;
        names = ctx.names;
    }
    if !switches.is_empty() {
        remove_unreachable(cx);
        crate::isel::infinite_loops::end_infinite_loops(cx.context, cx.function);
    }
    Ok(!switches.is_empty())
}
