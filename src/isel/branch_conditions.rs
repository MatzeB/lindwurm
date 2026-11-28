//! Branch and select on the parts of a logical and/or in generic MIR (Python's
//! `isel/branch_conditions.py`).
//!
//! [`rule_select_condition_chain`], a rewrite rule, rewrites `select (and c1, c2), x, y` into
//! `select c1, (select c2, x, y), y`, and `select (or c1, c2), x, y` into
//! `select c1, x, (select c2, x, y)`: a chain of conditional moves instead of materializing both
//! conditions and combining them. [`split_branch_conditions`] gives a branch on such a condition
//! one branch per part, in new blocks, the way SelectionDAGBuilder::FindMergedConditions() does,
//! where a target's policy does not keep the parts together. Both accept `and`/`or` of `i1` and
//! their logical forms, `select a, b, false` and `select a, true, b`.
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::graph::branch_probability::{HOT_PROBABILITY, probabilities_from_masses};
use crate::graph::loops::{LoopId, LoopInfo, compute_loopinfo};
use crate::ir::{BlockId, EdgeId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::mir::generic::{GenericProps, Predicate};
use crate::mir::{Context, GenericOp, LlvmType, OperationProperties, Type};
use num_bigint::BigInt;

const I1: LlvmType = LlvmType::Integer(1);

/// Definitions that are not instructions in LLVM terms: constants and globals, which transfer
/// puts in the entry block.
const CONSTANTS: [GenericOp; 7] = [
    GenericOp::Iconst,
    GenericOp::Fconst,
    GenericOp::Constant,
    GenericOp::Global,
    GenericOp::ThreadLocal,
    GenericOp::Undef,
    GenericOp::Poison,
];

/// Whether `value` is an `i1` and (true) or or (false), bitwise or logical (LLVM's
/// m_LogicalAnd/m_LogicalOr), with its two parts.
pub fn logical_parts(context: &Context, value: ValueId) -> Option<(bool, ValueId, ValueId)> {
    let ValueProducer::Operation(operation) = context.value(value).owner else {
        return None;
    };
    if matchers::value_type(context, value) != I1 {
        return None;
    }
    let opcode = context.opcode(operation);
    let inputs = matchers::data_inputs(context, operation);
    if opcode == GenericOp::And.id() || opcode == GenericOp::Or.id() {
        let [first, second] = inputs[..] else {
            return None;
        };
        return Some((opcode == GenericOp::And.id(), first, second));
    }
    if opcode == GenericOp::Select.id() {
        let [condition, true_value, false_value] = inputs[..] else {
            return None;
        };
        if matchers::value_type(context, condition) != I1 {
            return None;
        }
        let constant = |v| matchers::int_constant(context, v);
        if constant(false_value).is_some_and(|c| *c == BigInt::from(0)) {
            return Some((true, condition, true_value));
        }
        if constant(true_value).is_some_and(|c| *c == BigInt::from(1) || *c == BigInt::from(-1)) {
            return Some((false, condition, false_value));
        }
    }
    None
}

fn single_use(context: &Context, value: ValueId) -> bool {
    context.value(value).uses().len() == 1
}

/// Turn a select of a scalar integer, pointer or floating-point value on a single-use and/or
/// into a chain of selects, and so the inner selects of that chain whose conditions are and/or
/// as well.
fn split_select<X>(cx: &mut RewriteContext<'_, X>, root: OperationId) -> bool {
    let mut worklist = vec![root];
    let mut changed = false;
    while let Some(select) = worklist.pop() {
        let result = cx.result(select);
        let ty = cx.value_type(result);
        // An i1 select may itself be a logical and/or; rewriting it would only produce another.
        if ty == I1
            || !(matches!(ty, LlvmType::Integer(_) | LlvmType::Pointer { .. })
                || ty == LlvmType::Float
                || ty == LlvmType::Double)
        {
            continue;
        }
        let inputs = matchers::data_inputs(cx.context, select);
        let [condition, true_value, false_value] = inputs[..] else {
            continue;
        };
        let Some((is_and, first, second)) = logical_parts(cx.context, condition) else {
            continue;
        };
        if !single_use(cx.context, condition) {
            continue;
        }
        let inner = cx
            .build(GenericOp::Select)
            .before(select)
            .ty(&ty)
            .operands([second, true_value, false_value])
            .emit()
            .expect("a select");
        split_select_hints(cx.context, select, inner, is_and);
        let operands = cx.context.operation(select).operands().to_vec();
        cx.context.set_operand(operands[0], Some(first));
        let inner_result = cx.result(inner);
        cx.context
            .set_operand(operands[if is_and { 1 } else { 2 }], Some(inner_result));
        let condition_op = matchers::defining_op(cx.context, condition).expect("an operation");
        cx.context.invalidate_operation(condition_op);
        worklist.push(select);
        worklist.push(inner);
        changed = true;
    }
    changed
}

/// Give the selects of a split and/or their shares of what the original knew of its condition,
/// as the branches of a split condition get theirs: `outer` selects on the first part, `inner` on
/// the second.
fn split_select_hints(context: &mut Context, outer: OperationId, inner: OperationId, is_and: bool) {
    let GenericProps::Select(original) = matchers::generic(context, outer).clone() else {
        return;
    };
    let mut first = original.clone();
    let GenericProps::Select(mut second) = matchers::generic(context, inner).clone() else {
        return;
    };
    second.flags = original.flags;
    second.unpredictable = original.unpredictable;
    match original.probabilities.as_deref() {
        Some(probabilities) if probabilities.len() == 2 => {
            let probabilities: Vec<u32> = probabilities.iter().map(|&p| p as u32).collect();
            let part = |position| {
                part_probabilities(&probabilities, is_and, position, 2)
                    .into_iter()
                    .map(i64::from)
                    .collect()
            };
            first.probabilities = Some(part(0));
            second.probabilities = Some(part(1));
            second.profiled = original.profiled;
        }
        _ => {
            first.probabilities = None;
            first.profiled = false;
        }
    }
    for (operation, record) in [(outer, first), (inner, second)] {
        context
            .properties_mut::<OperationProperties>(operation)
            .expect("MIR properties")
            .generic = GenericProps::Select(record);
    }
}

/// Python's `R_SELECT_CONDITION_CHAIN` (combinespec: combine.select.condition-chain; backend,
/// target-dependent).
pub fn rule_select_condition_chain<X: 'static>() -> RewriteRule<X> {
    RewriteRule::new(split_select).on_operations(&[GenericOp::Select])
}

/// Whether a branch on an and/or keeps its parts together, as
/// TargetLowering::getJumpConditionMergingParams() and
/// SelectionDAGBuilder::shouldKeepJumpConditionsTogether() decide it. Only what the right-hand
/// part needs alone counts: at most `base_cost` of it (`latency` per operation) is cheaper to
/// compute than to branch around.
pub struct BranchSplitPolicy {
    pub latency: fn(&Context, OperationId) -> i64,
    pub base_cost: i64,
    pub likely_bias: i64,
    pub unlikely_bias: i64,
    pub and_of_equalities: i64,
    pub split_or_of_equalities: bool,
}

impl BranchSplitPolicy {
    pub fn new(latency: fn(&Context, OperationId) -> i64) -> Self {
        Self {
            latency,
            base_cost: 2,
            likely_bias: 0,
            unlikely_bias: -1,
            and_of_equalities: 1,
            split_or_of_equalities: true,
        }
    }
}

fn is_equality(context: &Context, value: ValueId) -> bool {
    matchers::matches(context, value, &[GenericOp::Icmp])
        && matches!(
            matchers::generic(context, matchers::defining_op(context, value).unwrap()),
            GenericProps::Compare(c) if c.pred == Predicate::Eq
        )
}

/// Which branch edges are hot: from the block's probabilities, else from LLVM's structural
/// heuristics, staying in a loop against leaving it, and not going where only `unreachable`
/// follows.
struct Edges {
    loops: LoopInfo<BlockId>,
}

impl Edges {
    fn new(context: &Context, entry: BlockId) -> Self {
        Self {
            loops: compute_loopinfo(
                entry,
                |b| context.predecessors(b),
                |b| context.successors(b),
            ),
        }
    }

    fn contains(&self, mut inner: Option<LoopId>, target: LoopId, block: BlockId) -> bool {
        let _ = block;
        while let Some(id) = inner {
            if id == target {
                return true;
            }
            inner = self.loops.loops[id.0].parent;
        }
        false
    }

    /// LLVM's `isEdgeHot()`: above 80% probability. A block without probabilities has the
    /// structural part of LLVM's estimate.
    fn hot(&self, context: &Context, block: BlockId, successor: BlockId, other: BlockId) -> bool {
        if let Some(probabilities) = successor_probabilities(context, block) {
            let share: u64 = context
                .block(block)
                .outgoing()
                .iter()
                .zip(&probabilities)
                .filter(|&(&edge, _)| context.edge(edge).dest == successor)
                .map(|(_, &p)| u64::from(p))
                .sum();
            return share > HOT_PROBABILITY;
        }
        let dead_end = |target: BlockId| {
            context
                .block(target)
                .terminator()
                .is_some_and(|t| context.opcode(t) == GenericOp::Unreachable.id())
        };
        if dead_end(other) && !dead_end(successor) {
            return true;
        }
        let loop_id = self.loops.node_to_loop.get(&block).copied();
        let Some(loop_id) = loop_id else {
            return false;
        };
        self.loops.loops[loop_id.0].depth > 0
            && self.contains(
                self.loops.node_to_loop.get(&successor).copied(),
                loop_id,
                successor,
            )
            && !self.contains(self.loops.node_to_loop.get(&other).copied(), loop_id, other)
    }
}

/// The probabilities of the block's terminator.
pub fn successor_probabilities(context: &Context, block: BlockId) -> Option<Vec<u32>> {
    let terminator = context.block(block).terminator()?;
    matchers::properties(context, terminator)
        .successor_probabilities
        .clone()
}

/// Whether the block's probabilities come from `!prof` weights rather than from the static
/// estimate.
pub fn has_profiled_probabilities(context: &Context, block: BlockId) -> bool {
    context
        .block(block)
        .terminator()
        .is_some_and(|terminator| matchers::properties(context, terminator).profiled_probabilities)
}

/// Record one probability per outgoing edge; `profiled` says they come from `!prof` weights.
pub fn set_successor_probabilities(
    context: &mut Context,
    block: BlockId,
    probabilities: Vec<u32>,
    profiled: bool,
) {
    let terminator = context.block(block).terminator().expect("a terminator");
    let properties = context
        .properties_mut::<OperationProperties>(terminator)
        .expect("MIR properties");
    properties.successor_probabilities = Some(probabilities);
    properties.profiled_probabilities = profiled;
}

/// The instruction defining `value`, in LLVM's sense: not a constant.
fn operation_of(context: &Context, value: ValueId) -> Option<OperationId> {
    let ValueProducer::Operation(op) = context.value(value).owner else {
        return None;
    };
    (!CONSTANTS.iter().any(|c| c.id() == context.opcode(op))).then_some(op)
}

/// What a condition depends on: operations, and block arguments, which LLVM would have as phis.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
enum Node {
    Op(OperationId),
    Arg(ValueId),
}

fn node(context: &Context, value: ValueId) -> Option<Node> {
    match context.value(value).owner {
        ValueProducer::Block(_) => {
            (context.value(value).ty != Type::State).then_some(Node::Arg(value))
        }
        ValueProducer::Operation(_) => operation_of(context, value).map(Node::Op),
    }
}

fn inputs(context: &Context, node: Node) -> Vec<ValueId> {
    match node {
        Node::Arg(value) => {
            let ValueProducer::Block(block) = context.value(value).owner else {
                unreachable!("a block argument")
            };
            let number = context.value(value).number;
            context
                .block(block)
                .incoming()
                .iter()
                .map(|&edge| {
                    context
                        .operand(context.edge(edge).operands()[number])
                        .value
                        .expect("an edge value")
                })
                .collect()
        }
        Node::Op(op) => matchers::data_inputs(context, op),
    }
}

/// Data readers of `node`, excluding MIR-only state-chain uses. LLVM loads have no state result;
/// counting its users here would make every chained load look independently necessary and erase
/// its latency cost.
fn users(context: &Context, node: Node) -> Vec<Option<Node>> {
    let uses: Vec<crate::ir::OperandId> = match node {
        Node::Arg(value) => context.value(value).uses().to_vec(),
        Node::Op(op) => context
            .operation(op)
            .results()
            .iter()
            .filter(|&&r| context.value(r).ty != Type::State)
            .flat_map(|&r| context.value(r).uses().to_vec())
            .collect(),
    };
    uses.into_iter()
        .map(|u| match context.operand(u).owner {
            OperandOwner::Operation(op) => Some(Node::Op(op)),
            OperandOwner::Edge(edge) => {
                let dest = context.edge(edge).dest;
                Some(Node::Arg(
                    context.block(dest).arguments()[context.operand(u).number],
                ))
            }
        })
        .collect()
}

/// Collect what `value` depends on through its data inputs, as LLVM's collectInstructionDeps()
/// does through operands, phis included, leaving out what is in `known`; false when that goes
/// too deep.
fn dependencies(
    context: &Context,
    value: ValueId,
    into: &mut Vec<Node>,
    known: Option<&Vec<Node>>,
    depth: usize,
) -> bool {
    if depth >= 6 {
        return false;
    }
    let Some(node) = node(context, value) else {
        return true;
    };
    if into.contains(&node) || known.is_some_and(|k| k.contains(&node)) {
        return true;
    }
    into.push(node);
    inputs(context, node)
        .into_iter()
        .all(|operand| dependencies(context, operand, into, known, depth + 1))
}

fn keep_together(
    context: &Context,
    policy: &BranchSplitPolicy,
    edges: &Edges,
    branch: OperationId,
    is_and: bool,
    first: ValueId,
    second: ValueId,
) -> bool {
    let mut budget = policy.base_cost;
    let equalities = is_equality(context, first) && is_equality(context, second);
    if is_and && equalities {
        budget += policy.and_of_equalities;
    }
    if policy.split_or_of_equalities && !is_and && equalities {
        return false;
    }
    let block = context.operation(branch).block.expect("a placed branch");
    let outs = context.block(block).outgoing();
    let (taken, not_taken) = (context.edge(outs[0]).dest, context.edge(outs[1]).dest);
    // LLVM names the successors the other way round: its "likely" means that the false edge is
    // hot.
    let likely = if edges.hot(context, block, not_taken, taken) {
        Some(true)
    } else if edges.hot(context, block, taken, not_taken) {
        Some(false)
    } else {
        None
    };
    if let Some(likely) = likely {
        if is_and == likely {
            budget += policy.likely_bias;
        } else if policy.unlikely_bias < 0 {
            return false;
        } else {
            budget -= policy.unlikely_bias;
        }
    }
    if budget <= 0 {
        return false;
    }
    let mut first_needs = Vec::new();
    dependencies(context, first, &mut first_needs, None, 0);
    let mut second_needs = Vec::new();
    if !dependencies(context, second, &mut second_needs, Some(&first_needs), 0) {
        return false;
    }
    let condition = matchers::defining_op(
        context,
        matchers::operand_value(context, context.operation(branch).operands()[0]),
    )
    .map(Node::Op);
    // What something else needs as well costs the same either way.
    while let Some(index) = second_needs.iter().position(|&n| {
        users(context, n)
            .into_iter()
            .any(|user| user != condition && !user.is_some_and(|u| second_needs.contains(&u)))
    }) {
        second_needs.remove(index);
    }
    let mut cost = 0;
    for &n in &second_needs {
        if let Node::Op(op) = n {
            cost += (policy.latency)(context, op);
        }
        if cost > budget {
            return false;
        }
    }
    true
}

/// A local part or a comparison whose inputs already dominate this use. LLVM first clones
/// cross-block comparisons in CodeGenPrepare; our SSA selector can branch directly on such a
/// comparison and scheduling repairs flags locally, so that clone is not required. Other
/// external computations retain the same-block restriction; shared logical subtrees remain
/// opaque leaves.
fn available_part(
    context: &Context,
    entry: Option<BlockId>,
    value: ValueId,
    block: BlockId,
) -> bool {
    if let ValueProducer::Block(owner) = context.value(value).owner {
        return owner == block || Some(owner) == entry;
    }
    match operation_of(context, value) {
        None => true,
        Some(op) => {
            context.operation(op).block == Some(block)
                || context.opcode(op) == GenericOp::Icmp.id()
                || context.opcode(op) == GenericOp::Fcmp.id()
        }
    }
}

/// The parts a tree of one kind of and/or in `block` splits into, as FindMergedConditions() walks
/// it; none for a single part.
fn leaves(
    context: &Context,
    entry: Option<BlockId>,
    value: ValueId,
    is_and: bool,
    block: BlockId,
    root: bool,
) -> Option<Vec<ValueId>> {
    let (kind, first, second) = logical_parts(context, value)?;
    if kind != is_and
        || context.value_block(value) != Some(block)
        || (!root && !single_use(context, value))
        || !available_part(context, entry, first, block)
        || !available_part(context, entry, second, block)
    {
        return None;
    }
    let mut result = Vec::new();
    for part in [first, second] {
        match leaves(context, entry, part, is_and, block, false) {
            None => result.push(part),
            Some(inner) => result.extend(inner),
        }
    }
    Some(result)
}

fn comparison_operands(context: &Context, value: ValueId) -> Option<(ValueId, ValueId)> {
    if !matchers::matches(context, value, &[GenericOp::Icmp]) {
        return None;
    }
    let inputs = matchers::data_inputs(context, matchers::defining_op(context, value)?);
    let [a, b] = inputs[..] else { return None };
    Some((a, b))
}

fn predicate_of(context: &Context, value: ValueId) -> Option<Predicate> {
    match matchers::generic(context, matchers::defining_op(context, value)?) {
        GenericProps::Compare(c) => Some(c.pred),
        _ => None,
    }
}

/// SelectionDAGBuilder::ShouldEmitAsBranches() of two parts: comparisons of the same two values
/// fold into one, and `x != null | y != null` into `(x | y) != 0`, as `x == null & y == null`
/// does.
fn folds(context: &Context, is_and: bool, first: ValueId, second: ValueId) -> bool {
    let (Some(a), Some(b)) = (
        comparison_operands(context, first),
        comparison_operands(context, second),
    ) else {
        return false;
    };
    if (a.0 == b.0 && a.1 == b.1) || (a.0 == b.1 && a.1 == b.0) {
        return true;
    }
    let predicate = predicate_of(context, first);
    if predicate != predicate_of(context, second) || a.1 != b.1 {
        return false;
    }
    let zero = a.1;
    if matchers::int_constant(context, zero).is_none_or(|c| *c != BigInt::from(0))
        && !matchers::is_null_pointer(context, zero)
    {
        return false;
    }
    (is_and && predicate == Some(Predicate::Eq)) || (!is_and && predicate == Some(Predicate::Ne))
}

/// combinespec: combine.branch.split-logical-condition (backend, target-dependent).
///
/// Give conditional branches on an and/or one branch per part where `policy` does not keep them
/// together; return whether MIR changed. The parts branch in order, each in a block of its own
/// after the first: an `and` goes to its false destination at the first false part, an `or` to
/// its true destination at the first true one. A comparison only the and/or used, an operation
/// of the branch's block, moves into the block that tests it.
pub fn split_branch_conditions<X>(
    cx: &mut RewriteContext<'_, X>,
    policy: &BranchSplitPolicy,
) -> bool {
    let mut edges: Option<Edges> = None;
    let mut changed = false;
    let entry = cx.function.entry(cx.context);
    for block in cx.blocks() {
        let Some(branch) = cx.context.block(block).terminator() else {
            continue;
        };
        let context = &*cx.context;
        let outs = context.block(block).outgoing();
        if context.opcode(branch) != GenericOp::Br.id()
            || outs.len() != 2
            || matchers::data_inputs(context, branch).len() != 1
        {
            continue;
        }
        let condition = matchers::data_inputs(context, branch)[0];
        let Some((is_and, first, second)) = logical_parts(context, condition) else {
            continue;
        };
        let (taken, not_taken) = (outs[0], outs[1]);
        let edge_state =
            |e: EdgeId| matchers::operand_value(context, context.edge(e).operands()[0]);
        let unpredictable = matches!(
            matchers::generic(context, branch),
            GenericProps::Branch(b) if b.unpredictable
        );
        if context.edge(taken).dest == context.edge(not_taken).dest
            || !single_use(context, condition)
            || edge_state(taken) != edge_state(not_taken)
            || unpredictable
        {
            continue;
        }
        // The comparison's lanes come from one vector: keep the parts together.
        if matchers::matches(context, first, &[GenericOp::ExtractElement])
            && matchers::matches(context, second, &[GenericOp::ExtractElement])
            && matchers::input_value(context, first, 0) == matchers::input_value(context, second, 0)
        {
            continue;
        }
        let edges = edges.get_or_insert_with(|| Edges::new(context, entry.expect("an entry")));
        if keep_together(context, policy, edges, branch, is_and, first, second) {
            continue;
        }
        let Some(leaves) = leaves(context, entry, condition, is_and, block, true) else {
            continue;
        };
        if leaves.len() == 2 && folds(context, is_and, leaves[0], leaves[1]) {
            continue;
        }
        split(cx, block, branch, is_and, &leaves);
        changed = true;
    }
    changed
}

/// The probabilities of the branch on part `position` of `count`, as SelectionDAG's
/// FindMergedConditions() splits them: the parts share the edge each can leave by evenly. For an
/// `and` of two with (pT, pF) the first branch goes on with pT + pF/2 and leaves with pF/2, the
/// second goes on with pT and leaves with pF/2, each normalized.
fn part_probabilities(
    probabilities: &[u32],
    is_and: bool,
    position: usize,
    count: usize,
) -> Vec<u32> {
    let (taken, not_taken) = (f64::from(probabilities[0]), f64::from(probabilities[1]));
    let (last, early) = if is_and {
        (taken, not_taken)
    } else {
        (not_taken, taken)
    };
    let leave = early / count as f64;
    let onward = last + early * (count - position - 1) as f64 / count as f64;
    let masses = if is_and {
        [onward, leave]
    } else {
        [leave, onward]
    };
    probabilities_from_masses(&masses)
        .into_iter()
        .map(|p| p as u32)
        .collect()
}

/// `part`, frozen at the end of `block` (before `branch` if it is there) unless it is known to
/// be defined (Python `_frozen`).
///
/// A branch on undef or poison is undefined behavior, as in LLVM IR, and a combined condition
/// can be defined where a part is not: `and undef, false` is false. A branch on that undef part
/// alone would be undefined where the source branch was not, so each new branch tests its part
/// frozen. Selection drops the freeze.
fn frozen<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    part: ValueId,
    branch: OperationId,
) -> ValueId {
    if crate::isel::generic_rewrite::known_defined(cx, part) {
        return part;
    }
    let i1 = crate::mir::LlvmType::Integer(1);
    let in_block = cx.context.operation(branch).block == Some(block);
    let builder = cx.build(GenericOp::Freeze).ty(&i1).operand(part);
    let builder = if in_block {
        builder.before(branch)
    } else {
        builder.at_end(block)
    };
    let freeze = builder.emit().expect("a freeze");
    cx.result(freeze)
}

fn split<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    branch: OperationId,
    is_and: bool,
    leaves: &[ValueId],
) {
    let outs = cx.context.block(block).outgoing().to_vec();
    let (taken, not_taken) = (outs[0], outs[1]);
    // The edge every part can leave by, and the one only the last part takes.
    let (early, last) = if is_and {
        (not_taken, taken)
    } else {
        (taken, not_taken)
    };
    let probabilities = successor_probabilities(cx.context, block);
    let profiled = has_profiled_probabilities(cx.context, block);

    let label = cx.context.block(block).label.clone();
    let stem = format!(
        "{}.cond.split",
        if label.is_empty() { "block" } else { &label }
    );
    let tests: Vec<BlockId> = leaves[1..].iter().map(|_| cx.new_block(&stem)).collect();
    // The and/or tree goes; its parts are what the branches test.
    let condition = matchers::operand_value(cx.context, cx.context.operation(branch).operands()[0]);
    let branch_operand = cx.context.operation(branch).operands()[0];
    let first = frozen(cx, block, leaves[0], branch);
    cx.context.set_operand(branch_operand, Some(first));
    let mut tree = vec![matchers::defining_op(cx.context, condition).expect("an operation")];
    let mut index = 0;
    while index < tree.len() {
        let node = tree[index];
        index += 1;
        for value in matchers::data_inputs(cx.context, node) {
            if !leaves.contains(&value)
                && let ValueProducer::Operation(op) = cx.context.value(value).owner
                && !tree.contains(&op)
                && logical_parts(cx.context, value).is_some()
            {
                tree.push(op);
            }
        }
    }
    for node in tree {
        if cx
            .context
            .operation(node)
            .results()
            .iter()
            .all(|&r| cx.context.value(r).uses().is_empty())
        {
            cx.context.invalidate_operation(node);
        }
    }
    let state = matchers::operand_value(cx.context, cx.context.edge(early).operands()[0]);
    // Only the last test can take `last`.
    let final_test = *tests.last().expect("a test");
    cx.context.set_edge_source(last, final_test);
    let final_state = cx.context.block(final_test).arguments()[0];
    let last_operand = cx.context.edge(last).operands()[0];
    cx.context.set_operand(last_operand, Some(final_state));
    let mut sources = vec![block];
    sources.extend(&tests);
    for (position, (&source, &leaf)) in sources.iter().zip(leaves).enumerate() {
        if source != block {
            if let Some(operation) = operation_of(cx.context, leaf)
                && cx.context.operation(operation).block == Some(block)
                && (cx.context.opcode(operation) == GenericOp::Icmp.id()
                    || cx.context.opcode(operation) == GenericOp::Fcmp.id())
                && cx
                    .context
                    .operation(operation)
                    .results()
                    .iter()
                    .all(|&r| cx.context.value(r).uses().is_empty())
            {
                crate::isel::rewrite::builder::move_to_block(cx.context, operation, source);
            }
            let part = frozen(cx, source, leaf, branch);
            cx.build(GenericOp::Br)
                .at_end(source)
                .like(branch)
                .operand(part)
                .emit()
                .expect("a branch");
        }
        let source_state = if source == block {
            state
        } else {
            cx.context.block(source).arguments()[0]
        };
        let onward = if position < tests.len() {
            cx.context
                .add_successor(source, tests[position], &[source_state])
        } else {
            last
        };
        let leave = if source == block {
            early
        } else {
            let rest: Vec<ValueId> = cx.context.edge(early).operands()[1..]
                .iter()
                .map(|&o| matchers::operand_value(cx.context, o))
                .collect();
            let mut values = vec![source_state];
            values.extend(rest);
            let dest = cx.context.edge(early).dest;
            cx.context.add_successor(source, dest, &values)
        };
        cx.context.set_outgoing_order(
            source,
            if is_and {
                vec![onward, leave]
            } else {
                vec![leave, onward]
            },
        );
        if let Some(probabilities) = &probabilities {
            set_successor_probabilities(
                cx.context,
                source,
                part_probabilities(probabilities, is_and, position, leaves.len()),
                profiled,
            );
        }
    }
    let mut previous = block;
    for &test in &tests {
        cx.context.move_block_after(test, previous);
        previous = test;
    }
}
