//! Shared pointer sums folded into latency-critical loads of their block (Python's
//! `latency_address_folds` in `x86/isel/_isel_address.py`).
//!
//! `here = base + 4 * index` that feeds both a load in a loop and a register use, such as a block
//! argument, is protected and kept in a register, so the load waits for its LEA. Folding the sum
//! into the load takes the LEA off the load's path while the LEA stays for the register uses, as
//! LLVM's block-local selection does. That pays only where the load's latency matters: the load
//! is in a loop, its block not cold, and its result reaches the block's branch or a value the
//! loop carries. The sum's register uses must be on edges or in other blocks; one of its inputs
//! must vary in the loop and one stay live anyway, and none may be a carried value the sum
//! replaces, so that folding keeps at most one more register live, and that only within the
//! block. Stores never take part: nothing waits for their address.
use super::Selector;
use super::address::call_address_operand;
use crate::graph::loops::{LoopId, LoopInfo};
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::branch_probability::successor_weights;
use crate::mir::{Context, GenericOp, Type};
use crate::x86::instructions::traits;
use std::collections::VecDeque;

/// An edge into a block is cold below this share of its source's successors.
const COLD_EDGE: f64 = 1.0 / 16.0;
/// The values a search for a latency-critical use visits at most.
const CRITICAL_SEARCH_LIMIT: usize = 64;

fn opcode(cx: &Context, operation: OperationId) -> Option<GenericOp> {
    GenericOp::from_id(cx.opcode(operation))
}

/// The sums with a variable offset that the address `pointer` is made of in `block`: the pointer
/// itself or the base it adds constants to.
fn shared_sums(cx: &Context, mut pointer: ValueId, block: BlockId) -> Vec<ValueId> {
    let mut sums = Vec::new();
    for _ in 0..8 {
        let Some(operation) = matchers::defining_op(cx, pointer) else {
            break;
        };
        if opcode(cx, operation) != Some(GenericOp::PtrAdd) {
            break;
        }
        let inputs = matchers::data_inputs(cx, operation);
        let (base, offset) = (inputs[0], inputs[1]);
        if matchers::int_constant(cx, offset).is_none() {
            if cx.operation(operation).block == Some(block) {
                sums.push(pointer);
            }
            break;
        }
        pointer = base;
    }
    sums
}

/// Whether the select tests a direct integer comparison of the load.
fn select_compares_load(cx: &Context, select: OperationId, load: OperationId) -> bool {
    if opcode(cx, select) != Some(GenericOp::Select)
        || matches!(
            matchers::generic(cx, select),
            crate::mir::generic::GenericProps::Select(s) if s.unpredictable
        )
    {
        return false;
    }
    let condition = matchers::operand_value(cx, cx.operation(select).operands()[0]);
    matchers::defining_op(cx, condition).is_some_and(|condition| {
        opcode(cx, condition) == Some(GenericOp::Icmp)
            && matchers::data_inputs(cx, condition).contains(&matchers::result_value(cx, load))
    })
}

/// Whether the pointer `value` is needed in a register only on its edges and in other blocks
/// than `load`'s: there the LEA can run beside the loads. A register use in the block, such as a
/// stored or compared pointer, would turn an in-place ADD into a LEA and a copy. A select
/// controlled by this load's comparison can use an edge-local LEA when CMOV conversion splits the
/// block.
fn registers_elsewhere(cx: &Context, value: ValueId, load: OperationId) -> bool {
    let block = cx.operation(load).block.expect("a placed load");
    for &use_ in cx.value(value).uses() {
        let OperandOwner::Operation(user) = cx.operand(use_).owner else {
            continue;
        };
        if cx.operation(user).block != Some(block) {
            continue;
        }
        let number = cx.operand(use_).number();
        let name = opcode(cx, user);
        if (name == Some(GenericOp::Load) && number == 0)
            || (name == Some(GenericOp::Store) && number == 1)
            || call_address_operand(cx, user) == Some(number)
        {
            continue;
        }
        if (number == 1 || number == 2) && select_compares_load(cx, user, load) {
            continue;
        }
        let offset = || matchers::operand_value(cx, cx.operation(user).operands()[1]);
        if !(name == Some(GenericOp::PtrAdd)
            && number == 0
            && matchers::int_constant(cx, offset()).is_some()
            && registers_elsewhere(cx, matchers::result_value(cx, user), load))
        {
            return false;
        }
    }
    true
}

/// Open the base of a conditional pointer advance already folded into its comparison.
/// Independent LEAs let CMOV conversion sink each address into the arm that needs it.
pub(super) fn selected_displacement_base(
    cx: &Context,
    operation: OperationId,
    latency_folds: &HashMap<OperationId, HashSet<ValueId>>,
) -> HashSet<ValueId> {
    let inputs = matchers::data_inputs(cx, operation);
    let (base, offset) = (inputs[0], inputs[1]);
    let mut open = HashSet::default();
    if latency_folds.is_empty() || matchers::int_constant(cx, offset).is_none() {
        return open;
    }
    let result = matchers::result_value(cx, operation);
    let block = cx.operation(operation).block;
    for &use_ in cx.value(base).uses() {
        let OperandOwner::Operation(load) = cx.operand(use_).owner else {
            continue;
        };
        if !latency_folds
            .get(&load)
            .is_some_and(|sums| sums.contains(&base))
        {
            continue;
        }
        let readers = cx.value(result).uses();
        if !readers.is_empty()
            && readers.iter().all(|&reader| {
                let number = cx.operand(reader).number();
                matches!(cx.operand(reader).owner, OperandOwner::Operation(user)
                    if cx.operation(user).block == block
                        && (number == 1 || number == 2)
                        && select_compares_load(cx, user, load))
            })
        {
            open.insert(base);
            return open;
        }
    }
    open
}

/// Whether `block` is in `loop_id` or a loop inside it.
fn in_loop(loops: &LoopInfo<BlockId>, block: Option<BlockId>, loop_id: LoopId) -> bool {
    let mut current = block.and_then(|b| loops.node_to_loop.get(&b).copied());
    let depth = loops.loops[loop_id.0].depth;
    while let Some(id) = current {
        if loops.loops[id.0].depth < depth {
            break;
        }
        if id == loop_id {
            return true;
        }
        current = loops.loops[id.0].parent;
    }
    false
}

/// Whether folding the sum `value` keeps at most one more register live, and that only up to
/// the loads: one input varies in `loop_id`, one stays live anyway, invariant in the loop or
/// read elsewhere, and none is replaced by the sum. A sum of invariants belongs before the loop;
/// two inputs that die at the sum would both live on; a carried pointer that the sum advances in
/// place dies at the sum whatever its other uses. The index is looked at through the scaling the
/// address absorbs.
fn inputs_stay_local(
    cx: &Context,
    value: ValueId,
    loop_id: LoopId,
    loops: &LoopInfo<BlockId>,
) -> bool {
    let operation = matchers::defining_op(cx, value).expect("a pointer sum");
    let mut inputs = matchers::data_inputs(cx, operation);
    if let Some(scaling) = matchers::defining_op(cx, inputs[1])
        && matches!(opcode(cx, scaling), Some(GenericOp::Shl | GenericOp::Mul))
        && cx.value(inputs[1]).uses().len() == 1
    {
        let factors = matchers::data_inputs(cx, scaling);
        let (mut lhs, rhs) = (factors[0], factors[1]);
        if matchers::int_constant(cx, lhs).is_some() {
            lhs = rhs;
        }
        inputs[1] = lhs;
    }
    let variable = |input: ValueId| matchers::int_constant(cx, input).is_none();
    let varying: Vec<ValueId> = inputs
        .iter()
        .copied()
        .filter(|&input| variable(input) && in_loop(loops, cx.value_block(input), loop_id))
        .collect();
    if varying.is_empty()
        || !inputs.iter().any(|&input| {
            variable(input) && (!varying.contains(&input) || cx.value(input).uses().len() > 1)
        })
    {
        return false;
    }
    let carried: HashSet<ValueId> = varying
        .into_iter()
        .filter(|&input| matchers::defining_op(cx, input).is_none())
        .collect();
    carried.is_empty() || !passes_to(cx, value, &carried, loop_id, loops)
}

/// Whether `value` is passed on, through edges and block arguments of `loop_id` alone, to one of
/// the block `arguments`.
fn passes_to(
    cx: &Context,
    value: ValueId,
    arguments: &HashSet<ValueId>,
    loop_id: LoopId,
    loops: &LoopInfo<BlockId>,
) -> bool {
    let mut pending = vec![value];
    let mut visited = HashSet::from_iter([value]);
    while let Some(current) = pending.pop() {
        for &use_ in cx.value(current).uses() {
            let OperandOwner::Edge(edge) = cx.operand(use_).owner else {
                continue;
            };
            let dest = cx.edge(edge).dest;
            let argument = cx.block(dest).arguments()[cx.operand(use_).number()];
            if arguments.contains(&argument) {
                return true;
            }
            if visited.contains(&argument) || !in_loop(loops, Some(dest), loop_id) {
                continue;
            }
            if visited.len() >= CRITICAL_SEARCH_LIMIT {
                return true;
            }
            visited.insert(argument);
            pending.push(argument);
        }
    }
    false
}

/// Whether every edge into `block` is a rare one of its source's: a local estimate,
/// profile-aware, that needs no frequency solve.
fn cold(cx: &Context, block: BlockId, loops: &LoopInfo<BlockId>, exit: BlockId) -> bool {
    let incoming = cx.block(block).incoming();
    for &edge in incoming {
        let source = cx.edge(edge).source;
        let outs = cx.block(source).outgoing();
        if outs.len() < 2 {
            return false;
        }
        let weights = successor_weights(cx, loops, source, exit);
        let into: u64 = weights
            .iter()
            .zip(outs)
            .filter(|&(_, &out)| cx.edge(out).dest == block)
            .map(|(&weight, _)| weight)
            .sum();
        let share = into as f64 / weights.iter().sum::<u64>() as f64;
        if share >= COLD_EDGE {
            return false;
        }
    }
    !incoming.is_empty()
}

/// Whether `value` reaches the conditional branch of `block` through its data operations, or a
/// block argument of a header of a loop around `block` through those of the loop: the loaded
/// value then delays the branch's resolution or the next iteration. Calls end the search.
fn feeds_critical_use(
    cx: &Context,
    value: ValueId,
    block: BlockId,
    loop_id: LoopId,
    loops: &LoopInfo<BlockId>,
) -> bool {
    let mut headers = HashSet::default();
    let mut current = Some(loop_id);
    while let Some(id) = current {
        if loops.loops[id.0].depth == 0 {
            break;
        }
        headers.insert(loops.header(id));
        current = loops.loops[id.0].parent;
    }
    let terminator = cx.block(block).terminator();
    // Breadth first: the nearest uses decide before the limit does.
    let mut pending = VecDeque::from([value]);
    let mut visited = HashSet::from_iter([value]);
    while let Some(current) = pending.pop_front() {
        for &use_ in cx.value(current).uses() {
            match cx.operand(use_).owner {
                OperandOwner::Edge(edge) => {
                    let dest = cx.edge(edge).dest;
                    if headers.contains(&dest) {
                        return true;
                    }
                    let argument = cx.block(dest).arguments()[cx.operand(use_).number()];
                    if !visited.contains(&argument) && in_loop(loops, Some(dest), loop_id) {
                        if visited.len() >= CRITICAL_SEARCH_LIMIT {
                            return false;
                        }
                        visited.insert(argument);
                        pending.push_back(argument);
                    }
                }
                OperandOwner::Operation(user) => {
                    if Some(user) == terminator {
                        if cx.block(block).outgoing().len() > 1 {
                            return true;
                        }
                        continue;
                    }
                    let user_block = cx.operation(user).block;
                    if user_block != Some(block) && !in_loop(loops, user_block, loop_id) {
                        continue;
                    }
                    if crate::x86::extension_analysis::opcode_of(cx, user)
                        .is_some_and(|op| op.info().has_trait(traits::IS_CALL))
                    {
                        continue;
                    }
                    for &result in cx.operation(user).results() {
                        if visited.contains(&result) || cx.value(result).ty == Type::State {
                            continue;
                        }
                        if visited.len() >= CRITICAL_SEARCH_LIMIT {
                            return false;
                        }
                        visited.insert(result);
                        pending.push_back(result);
                    }
                }
            }
        }
    }
    false
}

impl Selector<'_> {
    /// The loads that take shared pointer sums of their block into their address, by the sums
    /// (see the module documentation).
    pub(super) fn latency_address_folds(&mut self) -> HashMap<OperationId, HashSet<ValueId>> {
        let mut result = HashMap::default();
        let blocks = self.source.blocks(self.cx).to_vec();
        let exit = self.source.exit(self.cx).expect("a source exit block");
        for block in blocks {
            for operation in self.cx.block(block).operations().to_vec() {
                if opcode(self.cx, operation) != Some(GenericOp::Load) {
                    continue;
                }
                let pointer =
                    matchers::operand_value(self.cx, self.cx.operation(operation).operands()[0]);
                let candidates = shared_sums(self.cx, pointer, block);
                if candidates.is_empty() {
                    continue;
                }
                self.source_loops();
                let cx = &*self.cx;
                let loops = &self.loops.as_ref().expect("loops").info;
                let Some(&loop_id) = loops.node_to_loop.get(&block) else {
                    continue;
                };
                if loops.loops[loop_id.0].depth == 0 {
                    continue;
                }
                let sums: HashSet<ValueId> = candidates
                    .into_iter()
                    .filter(|&value| {
                        (self.protected.contains(&value) || cx.value(value).uses().len() > 1)
                            && registers_elsewhere(cx, value, operation)
                            && inputs_stay_local(cx, value, loop_id, loops)
                    })
                    .collect();
                if !sums.is_empty()
                    && !cold(cx, block, loops, exit)
                    && feeds_critical_use(
                        cx,
                        matchers::result_value(cx, operation),
                        block,
                        loop_id,
                        loops,
                    )
                {
                    result.insert(operation, sums);
                }
            }
        }
        result
    }
}
