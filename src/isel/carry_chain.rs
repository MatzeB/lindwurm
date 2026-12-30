//! Find carry links that can be scheduled together.
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::{Context, GenericOp, Type};

fn is_carry_operation(cx: &crate::mir::Context, operation: OperationId) -> bool {
    matches!(
        GenericOp::from_id(cx.opcode(operation)),
        Some(GenericOp::AddCarry | GenericOp::SubBorrow)
    )
}

/// The values the operands of `operation` read.
fn operand_values(cx: &crate::mir::Context, operation: OperationId) -> Vec<ValueId> {
    cx.operation(operation)
        .operands()
        .iter()
        .filter_map(|&operand| cx.operand(operand).value)
        .collect()
}

fn owner_in(cx: &crate::mir::Context, value: ValueId, link: OperationId) -> Option<OperationId> {
    match cx.value(value).owner {
        ValueProducer::Operation(owner)
            if cx.operation(owner).block == cx.operation(link).block =>
        {
            Some(owner)
        }
        _ => None,
    }
}

/// Whether the first link needs this call to have returned.
fn needed_before(cx: &crate::mir::Context, producer: OperationId, call: OperationId) -> bool {
    let mut pending = operand_values(cx, producer);
    let mut seen = HashSet::default();
    while seen.len() < 64 {
        let Some(value) = pending.pop() else {
            break;
        };
        let Some(owner) = owner_in(cx, value, call) else {
            continue;
        };
        if owner == call {
            return true;
        }
        if seen.insert(owner) {
            pending.extend(operand_values(cx, owner));
        }
    }
    false
}

/// Longest local path, or -1 if a call may lie on it. Selection builds a separate
/// function, so these depths stay valid for the rest of the source block.
fn record_depths(cx: &Context, block: BlockId, depths: &mut HashMap<OperationId, i64>) {
    let order = crate::mir::definition_order::definition_order(cx, &[block]);
    for &op in &order[&block] {
        let mut depth = 0;
        if matches!(
            GenericOp::from_id(cx.opcode(op)),
            Some(GenericOp::Call | GenericOp::InlineAsmCall)
        ) {
            depth = -1;
        } else {
            for &operand in cx.operation(op).operands() {
                let Some(owner) = cx.operand(operand).value.and_then(|v| owner_in(cx, v, op))
                else {
                    continue;
                };
                let parent = depths[&owner];
                if parent < 0 {
                    depth = -1;
                    break;
                }
                depth = depth.max(parent + 1);
            }
        }
        depths.insert(op, depth);
    }
}

/// Check that computing operands or crossing an effect needn't clobber CF.
fn chain_can_schedule(
    cx: &Context,
    standing: &HashMap<OperationId, Option<ValueId>>,
    depths: &mut HashMap<OperationId, i64>,
    producer: OperationId,
    link: OperationId,
) -> bool {
    debug_assert_eq!(cx.operation(producer).block, cx.operation(link).block);
    let limit = depths.get(&producer).copied().unwrap_or(0);
    let mut pending: Vec<ValueId> = matchers::data_inputs(cx, link)[..2]
        .iter()
        .copied()
        .filter(|&value| cx.value(value).owner != ValueProducer::Operation(producer))
        .collect();
    let before = standing.get(&producer).copied().flatten();
    let after = standing.get(&link).copied().flatten();
    if let Some(after) = after {
        pending.push(after);
    }
    let mut seen = HashSet::default();
    while let Some(value) = pending.pop() {
        if Some(value) == before || seen.contains(&value) {
            continue;
        }
        let Some(owner) = owner_in(cx, value, link) else {
            continue;
        };
        if owner == producer {
            return false;
        }
        // Never prune a path that needs the separate needed_before check.
        if limit > 0 && (0..limit).contains(&depths[&owner]) {
            continue;
        }
        if seen.len() == 64 {
            if !depths.contains_key(&producer) {
                record_depths(
                    cx,
                    cx.operation(link).block.expect("a placed carry link"),
                    depths,
                );
                return chain_can_schedule(cx, standing, depths, producer, link);
            }
            return false;
        }
        seen.insert(value);
        if matches!(
            GenericOp::from_id(cx.opcode(owner)),
            Some(GenericOp::Call | GenericOp::InlineAsmCall)
        ) {
            if !needed_before(cx, producer, owner) {
                return false;
            }
            // A call both links need runs before either of them.
            continue;
        }
        let state = cx.value(value).ty == Type::State;
        pending.extend(
            operand_values(cx, owner)
                .into_iter()
                .filter(|&input| !state || cx.value(input).ty == Type::State),
        );
    }
    true
}

/// The link whose carry out `link` takes as input, if it can.
pub(crate) fn chained_carry(
    cx: &Context,
    standing: &HashMap<OperationId, Option<ValueId>>,
    depths: &mut HashMap<OperationId, i64>,
    carry: ValueId,
    link: OperationId,
) -> Option<OperationId> {
    let ValueProducer::Operation(producer) = cx.value(carry).owner else {
        return None;
    };
    let number = cx
        .operation(producer)
        .results()
        .iter()
        .position(|&r| r == carry);
    if !(is_carry_operation(cx, producer)
        && number == Some(1)
        && cx.operation(producer).block == cx.operation(link).block)
    {
        return None;
    }
    // Aggregate extraction and comparison simplification may leave the now-unused byte
    // extension of an intrinsic's carry in the graph.
    let mut live_uses = 0;
    for &using in cx.value(carry).uses() {
        if let OperandOwner::Operation(owner) = cx.operand(using).owner
            && cx.opcode(owner) == GenericOp::Zext.id()
            && cx.value(cx.operation(owner).results()[0]).uses().is_empty()
        {
            continue;
        }
        live_uses += 1;
        if live_uses > 1 {
            return None;
        }
    }
    chain_can_schedule(cx, standing, depths, producer, link).then_some(producer)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mir::{MIFunction, new_context};

    #[test]
    fn exhausted_carry_search_retries_once_and_never_prunes_calls() {
        let mut cx = new_context();
        let function = MIFunction::new(&mut cx, "carry");
        let block = cx.add_block(function.body, "start", Default::default());
        let x = cx.add_argument(block, Type::int(64));
        let mut add = |kind: GenericOp, a, b| {
            let op = cx.add_operation(block, kind.id(), ());
            for value in [a, b] {
                cx.add_operand(OperandOwner::Operation(op), Some(value));
            }
            (op, cx.add_result(op, Type::int(64)))
        };
        let (shallow, _) = add(GenericOp::AddCarry, x, x);
        let mut product = x;
        for _ in 0..65 {
            product = add(GenericOp::Mul, product, x).1;
        }
        let (deep, _) = add(GenericOp::AddCarry, product, x);
        let (link, _) = add(GenericOp::AddCarry, x, product);
        let call = add(GenericOp::Call, x, x).1;
        let (path, result) = add(GenericOp::Add, call, x);
        let (after_call, _) = add(GenericOp::AddCarry, result, product);

        let standing = HashMap::default();
        let mut depths = HashMap::default();
        assert!(!chain_can_schedule(
            &cx,
            &standing,
            &mut depths,
            shallow,
            link
        ));
        assert_eq!(depths[&shallow], 0);
        assert_eq!(depths[&deep], 65);
        assert!(chain_can_schedule(&cx, &standing, &mut depths, deep, link));
        depths.clear();
        assert!(!chain_can_schedule(
            &cx,
            &standing,
            &mut depths,
            deep,
            after_call
        ));
        assert_eq!(depths[&path], -1);
    }
}
