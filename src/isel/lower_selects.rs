//! Expose conditional pure computations in unscheduled generic MIR (Python's
//! `isel/lower_selects.py`).
//!
//! Target policy selects profitable exclusive arm slices. Splitting follows SSA users and
//! unconditional suffix effects, forwards the state dependencies crossing the split, but not
//! reads of the arbitrary state, which order nothing, and retains outgoing edges (including loop
//! backedges) on the merge. Where the policy accepts them (`siblings`), the block's other selects
//! on the same condition go along with a diamond as further arguments of its merge (`siblings()`):
//! the branch has resolved their condition already. Run before ABI materialization and
//! scalar operation legalization.
//!
//! (Blocks with a jump table are not handled: jump tables are not in the Rust MIR yet.)
use super::rewrite::{RewriteContext, matchers};
use crate::hash::HashSet;
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::generic_build::build;
use crate::mir::generic::GenericProps;
use crate::mir::generic::{Branch, Plain};
use crate::mir::state::{is_arbitrary, join_states, state_operand, state_result};
use crate::mir::{Context, GenericOp, LlvmType, Type};
use std::collections::VecDeque;

const SINKABLE: [GenericOp; 20] = [
    GenericOp::Fadd,
    GenericOp::Fsub,
    GenericOp::Fmul,
    GenericOp::Fdiv,
    GenericOp::Fneg,
    GenericOp::Fpext,
    GenericOp::Fptrunc,
    GenericOp::Add,
    GenericOp::Sub,
    GenericOp::Mul,
    GenericOp::And,
    GenericOp::Or,
    GenericOp::Xor,
    GenericOp::Shl,
    GenericOp::Lshr,
    GenericOp::Ashr,
    GenericOp::Sext,
    GenericOp::Zext,
    GenericOp::Trunc,
    GenericOp::Bitcast,
];

/// Whether the arms' slices are worth a diamond: the select and the operations of the true and
/// false slice.
pub type Profitable = dyn Fn(&Context, OperationId, &[OperationId], &[OperationId]) -> bool;

/// Whether a select may go along with the diamond of another one on its condition.
pub type AcceptSibling = dyn Fn(&Context, OperationId) -> bool;

pub struct SelectLoweringPolicy<'a> {
    pub profitable: &'a Profitable,
    pub max_diamonds: usize,
    pub max_slice_size: usize,
    /// The share of its profile's weights, in percent, that one side of a select has to exceed
    /// for a branch, LLVM's `-predictable-branch-threshold`; None keeps profiled selects.
    pub predictable_percent: Option<u64>,
    pub max_predictable: usize,
    /// Whether a select whose arm is a load only it reads becomes a branch with the load in that
    /// arm.
    pub load_arms: bool,
    /// Which other selects of the block on the same condition a diamond takes along as arguments
    /// of its merge (`siblings()`); None for none.
    pub siblings: Option<&'a AcceptSibling>,
}

impl<'a> SelectLoweringPolicy<'a> {
    pub fn new(profitable: &'a Profitable) -> Self {
        Self {
            profitable,
            max_diamonds: 32,
            max_slice_size: 32,
            predictable_percent: None,
            max_predictable: 256,
            load_arms: false,
            siblings: None,
        }
    }
}

/// The arm a profile all but never takes, 1 or 2, where the select's own weights give the other
/// one more than `percent` of them.
fn predictable(context: &Context, select: OperationId, percent: Option<u64>) -> Option<usize> {
    let GenericProps::Select(properties) = matchers::generic(context, select) else {
        return None;
    };
    let (Some(percent), true, Some(probabilities)) = (
        percent,
        properties.profiled,
        properties.probabilities.as_deref(),
    ) else {
        return None;
    };
    let total: i128 = probabilities.iter().map(|&p| i128::from(p)).sum();
    let most = i128::from(*probabilities.iter().max()?);
    if most * 100 <= i128::from(percent) * total {
        return None;
    }
    Some(if probabilities[0] < probabilities[1] {
        1
    } else {
        2
    })
}

fn operand_value_at(context: &Context, op: OperationId, index: usize) -> ValueId {
    matchers::operand_value(context, context.operation(op).operands()[index])
}

/// The operations only the arm `arm` (1 true, 2 false) of the select uses, bottom up reversed.
pub fn arm_slice(
    context: &Context,
    select: OperationId,
    arm: usize,
    limit: usize,
) -> Vec<OperationId> {
    let mut selected: HashSet<OperationId> = HashSet::default();
    let mut result: Vec<OperationId> = Vec::new();
    let mut pending = VecDeque::from([operand_value_at(context, select, arm)]);
    let block = context.operation(select).block;
    while result.len() < limit {
        let Some(value) = pending.pop_front() else {
            break;
        };
        let ValueProducer::Operation(operation) = context.value(value).owner else {
            continue;
        };
        if selected.contains(&operation) || context.operation(operation).block != block {
            continue;
        }
        if !SINKABLE.iter().any(|o| o.id() == context.opcode(operation))
            || context.operation(operation).results().len() != 1
        {
            continue;
        }
        let only_used_by_slice =
            context
                .value(value)
                .uses()
                .iter()
                .all(|&u| match context.operand(u).owner {
                    OperandOwner::Operation(owner) => {
                        selected.contains(&owner)
                            || (owner == select && context.operand(u).number() == arm)
                    }
                    OperandOwner::Edge(_) => false,
                });
        if !only_used_by_slice {
            continue;
        }
        selected.insert(operation);
        result.push(operation);
        pending.extend(
            context
                .operation(operation)
                .operands()
                .iter()
                .filter_map(|&o| context.operand(o).value),
        );
    }
    result.reverse();
    result
}

/// The operations of `block` that `roots` read, directly or through others of the block, states
/// included.
fn read_in_block(
    context: &Context,
    roots: impl IntoIterator<Item = OperationId>,
    block: BlockId,
) -> HashSet<OperationId> {
    let mut read: HashSet<OperationId> = HashSet::default();
    let mut work: Vec<OperationId> = roots.into_iter().collect();
    while let Some(operation) = work.pop() {
        for &operand in context.operation(operation).operands() {
            let Some(value) = context.operand(operand).value else {
                continue;
            };
            if let ValueProducer::Operation(definition) = context.value(value).owner
                && context.operation(definition).block == Some(block)
                && read.insert(definition)
            {
                work.push(definition);
            }
        }
    }
    read
}

/// Add to `selected` what reads `roots` in their block, directly or through others of it.
fn add_readers(
    context: &Context,
    selected: &mut HashSet<OperationId>,
    roots: impl IntoIterator<Item = OperationId>,
) {
    let mut pending: Vec<OperationId> = roots.into_iter().collect();
    while let Some(operation) = pending.pop() {
        let block = context.operation(operation).block;
        for &result in context.operation(operation).results() {
            for &use_ in context.value(result).uses() {
                if let OperandOwner::Operation(user) = context.operand(use_).owner
                    && context.operation(user).block == block
                    && selected.insert(user)
                {
                    pending.push(user);
                }
            }
        }
    }
}

/// What goes behind the merge: the readers of the select, and the effects of its block that are
/// ordered with neither side.
///
/// What the select reads stays in front of the branch, states included, and so does what its
/// readers are ordered behind: a call in front of a store of the selected value. An effect that
/// neither the select nor its readers wait for, such as an independent load, must still execute
/// on both paths but need not remain in the diamond prefix, where it can extend its result's
/// lifetime and split the comparison/branch pair. The lists say nothing about which side such
/// an effect stood on.
fn dependent_operations(
    context: &Context,
    select: OperationId,
    siblings: &[OperationId],
) -> HashSet<OperationId> {
    use crate::ir::Trait;
    let block = context.operation(select).block.expect("a placed select");
    let roots = || std::iter::once(select).chain(siblings.iter().copied());
    let required = read_in_block(context, roots(), block);
    let mut readers: HashSet<OperationId> = HashSet::default();
    add_readers(context, &mut readers, roots());
    let awaited = read_in_block(context, readers.iter().copied(), block);
    let terminator = context.block(block).terminator();
    let effects: Vec<OperationId> = context
        .block(block)
        .operations()
        .iter()
        .copied()
        .filter(|&operation| {
            operation != select
                && Some(operation) != terminator
                && !required.contains(&operation)
                && !readers.contains(&operation)
                && !awaited.contains(&operation)
                && !context.has_trait(operation, &Trait::NoCode)
                && !context.has_trait(operation, &Trait::Unscheduled)
                && context
                    .operation(operation)
                    .results()
                    .iter()
                    .copied()
                    .chain(
                        context
                            .operation(operation)
                            .operands()
                            .iter()
                            .filter_map(|&o| context.operand(o).value),
                    )
                    .any(|v| context.value(v).ty == Type::State)
        })
        .collect();
    let mut selected: HashSet<OperationId> = readers;
    selected.extend(terminator);
    selected.extend(effects.iter().copied());
    add_readers(context, &mut selected, effects);
    for root in roots() {
        selected.remove(&root);
    }
    selected
}

/// Whether `select` reads or feeds another select, as one lane of a scalarized reduction does: a
/// branch per lane would mispredict where the moves only wait.
fn in_select_chain(context: &Context, select: OperationId) -> bool {
    let is_select = |op: OperationId| context.opcode(op) == GenericOp::Select.id();
    context.operation(select).operands()[1..]
        .iter()
        .any(|&operand| {
            matches!(
                context.value(matchers::operand_value(context, operand)).owner,
                ValueProducer::Operation(op) if is_select(op)
            )
        })
        || context
            .value(context.operation(select).results()[0])
            .uses()
            .iter()
            .any(|&use_| {
                matches!(context.operand(use_).owner, OperandOwner::Operation(user) if is_select(user))
            })
}

/// The other selects of `select`'s block on the same condition that its diamond can take along as
/// merge arguments.
///
/// Their arm values stay in front of the branch, as what the slices compute has no other reader,
/// and no select may read another, directly or through operations of the block. With `load_arms`, a
/// select with an arm that is a load only it reads stays for a branch of its own, which moves the
/// load into its arm: taken along, the load would run in front of the branch on every path.
fn siblings(
    context: &Context,
    select: OperationId,
    slices: [&[OperationId]; 2],
    policy: &SelectLoweringPolicy<'_>,
) -> Vec<OperationId> {
    let Some(accept) = policy.siblings else {
        return Vec::new();
    };
    let block = context.operation(select).block.expect("a placed select");
    let condition = operand_value_at(context, select, 0);
    let found: Vec<OperationId> = context
        .block(block)
        .operations()
        .iter()
        .copied()
        .filter(|&operation| {
            if operation == select
                || context.opcode(operation) != GenericOp::Select.id()
                || operand_value_at(context, operation, 0) != condition
            {
                return false;
            }
            let result = context.operation(operation).results()[0];
            !context.value(result).uses().is_empty()
                && !matches!(
                    matchers::generic(context, operation),
                    GenericProps::Select(s) if s.unpredictable
                )
                && !matches!(
                    matchers::value_type(context, result),
                    LlvmType::Vector { .. }
                )
                && !in_select_chain(context, operation)
                && accept(context, operation)
                && (!policy.load_arms
                    || [1, 2]
                        .iter()
                        .all(|&arm| arm_load(context, operation, arm).is_none()))
        })
        .collect();
    if found.is_empty() {
        return found;
    }
    // No select reads another, nor what the slices compute from it.
    let roots = std::iter::once(select).chain(found.iter().copied());
    let read = read_in_block(
        context,
        roots.chain(slices.into_iter().flatten().copied()),
        block,
    );
    found
        .into_iter()
        .filter(|sibling| {
            !read.contains(sibling) && !read_in_block(context, [*sibling], block).contains(&select)
        })
        .collect()
}

/// The load that `select`'s `arm` is, if only the select reads it, in the select's block, and it is
/// neither volatile nor atomic.
fn arm_load(context: &Context, select: OperationId, arm: usize) -> Option<OperationId> {
    let value = operand_value_at(context, select, arm);
    let ValueProducer::Operation(load) = context.value(value).owner else {
        return None;
    };
    (context.operation(load).block == context.operation(select).block
        && crate::isel::unread_loads::unordered_load(context, load)
        && context.value(value).uses().len() == 1)
        .then_some(load)
}

/// Whether the state of `load` is passed on only to what goes behind the merge (`moved`), directly,
/// through state joins of the block or over its edges.
fn goes_into_arm(context: &Context, load: OperationId, moved: &HashSet<OperationId>) -> bool {
    let block = context.operation(load).block;
    let mut pending = vec![state_result(context, load)];
    while let Some(state) = pending.pop() {
        for &use_ in context.value(state).uses() {
            match context.operand(use_).owner {
                OperandOwner::Edge(edge) => {
                    if Some(context.edge(edge).source) != block {
                        return false;
                    }
                }
                OperandOwner::Operation(user) => {
                    if context.operation(user).block == block
                        && context.opcode(user) == GenericOp::StateJoin.id()
                    {
                        pending.push(context.operation(user).results()[0]);
                    } else if !moved.contains(&user) {
                        return false;
                    }
                }
            }
        }
    }
    true
}

/// For each arm of `select` the load that can go into it, or None, and what then goes behind the
/// merge; None where neither arm is such a load. Finding what moves reads the whole block, so it is
/// left to the selects that have a load to move.
fn load_arms(
    context: &Context,
    select: OperationId,
) -> Option<([Option<OperationId>; 2], HashSet<OperationId>)> {
    let loads = [1, 2].map(|arm| arm_load(context, select, arm));
    if loads.iter().all(Option::is_none) || in_select_chain(context, select) {
        return None;
    }
    let moved = dependent_operations(context, select, &[]);
    let loads = loads.map(|load| load.filter(|&load| goes_into_arm(context, load, &moved)));
    loads.iter().any(Option::is_some).then_some((loads, moved))
}

fn move_to_end(context: &mut Context, operation: OperationId, block: BlockId) {
    crate::isel::rewrite::builder::move_to_block(context, operation, block);
}

/// Make the diamond of `select`, an arm for each nonempty slice. With two empty ones the arm
/// `rare` gets an empty block, so that the two edges do not join the same blocks. `moved` goes
/// behind the merge (`dependent_operations()`). `loads` are loads of the slices (`load_arms()`):
/// each reads its arm's state and passes on its own. `siblings` become further arguments of the
/// merge (`siblings()`).
#[allow(clippy::too_many_arguments)] // As Python has them.
fn lower<X>(
    cx: &mut RewriteContext<'_, X>,
    select: OperationId,
    slices: [&[OperationId]; 2],
    moved: &HashSet<OperationId>,
    rare: Option<usize>,
    loads: &[OperationId],
    siblings: &[OperationId],
) -> Result<(), String> {
    let block = cx.block_of(select);
    for &load in loads {
        // Only the arm runs it: in front of the branch, and behind the merge on the other path,
        // nothing waits for it.
        let result = state_result(cx.context, load);
        let input = cx
            .context
            .operand(state_operand(cx.context, load))
            .value
            .expect("a state input");
        cx.context.replace_uses_with(result, Some(input));
    }
    let merge = cx.new_block("select.end");
    let select_result = cx.result(select);
    let result_type = cx.context.value(select_result).ty.clone();
    let result = cx.context.add_argument(merge, result_type);
    let sibling_results: Vec<(ValueId, ValueId)> = siblings
        .iter()
        .map(|&sibling| {
            let old = cx.result(sibling);
            let ty = cx.context.value(old).ty.clone();
            (old, cx.context.add_argument(merge, ty))
        })
        .collect();
    cx.context
        .move_operations_where(block, merge, |operation| moved.contains(&operation));
    crate::mir::move_successor_probabilities(cx.context, block, merge);
    for edge in cx.context.block(block).outgoing().to_vec() {
        cx.context.set_edge_source(edge, merge);
    }
    if let Some(table) = cx.context.block_properties_mut(block).take_jump_table() {
        cx.context.block_properties_mut(merge).jump_table = Some(table);
    }
    // Consolidate state crossing the split. All remaining prefix effects stay unconditional,
    // and every suffix effect depends on the chosen arm's state. What reads the arbitrary state
    // is ordered after nothing and stays so: a division by a constant writes no state, so must
    // read no real one.
    let mut boundary_uses = Vec::new();
    let mut candidates: Vec<crate::ir::OperandId> = Vec::new();
    for &operation in cx.context.block(merge).operations() {
        candidates.extend(cx.context.operation(operation).operands());
    }
    for &edge in cx.context.block(merge).outgoing() {
        candidates.extend(cx.context.edge(edge).operands());
    }
    for operand in candidates {
        let Some(value) = cx.context.operand(operand).value else {
            continue;
        };
        let from_moved = matches!(
            cx.context.value(value).owner,
            ValueProducer::Operation(op) if moved.contains(&op)
        );
        if cx.context.value(value).ty == Type::State
            && !is_arbitrary(cx.context, value)
            && !from_moved
        {
            boundary_uses.push(operand);
        }
    }
    let boundary_values: Vec<ValueId> = boundary_uses
        .iter()
        .map(|&u| cx.context.operand(u).value.unwrap())
        .collect();
    let entry_state = cx.context.block(block).arguments()[0];
    let state = join_states(cx.context, block, &boundary_values, Some(entry_state));
    let merge_state = cx.context.block(merge).arguments()[0];
    for use_ in boundary_uses {
        cx.context.set_operand(use_, Some(merge_state));
    }
    let inputs = matchers::data_inputs(cx.context, select);
    let [mut condition, true_value, false_value] = inputs[..] else {
        return Err("a select takes three values".into());
    };
    let mut destinations: Vec<BlockId> = Vec::new();
    let mut arms: Vec<BlockId> = Vec::new();
    let empty = slices[0].is_empty() && slices[1].is_empty();
    for (((number, suffix), instructions), value) in [(1, "select.true"), (2, "select.false")]
        .into_iter()
        .zip(slices)
        .zip([true_value, false_value])
    {
        if instructions.is_empty() && !(empty && rare == Some(number)) {
            destinations.push(merge);
            continue;
        }
        let arm = cx.new_block(suffix);
        if !instructions.is_empty() {
            // What the arm computes stays conditional; the copies of an empty one may go in
            // front of the branch where that pays.
            cx.context.block_properties_mut(arm).no_edge_hoist = true;
        }
        arms.push(arm);
        destinations.push(arm);
        for &instruction in instructions {
            move_to_end(cx.context, instruction, arm);
        }
        build(cx.context, arm, GenericOp::Br, &[], Branch::new());
        let mut arm_state = cx.context.block(arm).arguments()[0];
        for &load in loads {
            if cx.context.operation(load).block == Some(arm) {
                // After everything in front of the branch, which it was either ordered after or
                // independent of.
                let operand = state_operand(cx.context, load);
                cx.context.set_operand(operand, Some(arm_state));
                arm_state = state_result(cx.context, load);
            }
        }
        let mut values = vec![arm_state, value];
        values.extend(
            siblings
                .iter()
                .map(|&sibling| operand_value_at(cx.context, sibling, number)),
        );
        cx.context.add_successor(arm, merge, &values);
    }
    if !matchers::matches(cx.context, condition, &[GenericOp::Freeze]) {
        condition = cx.build_value(
            block,
            GenericOp::Freeze,
            LlvmType::Integer(1),
            &[condition],
            Plain,
        );
    }
    build(
        cx.context,
        block,
        GenericOp::Br,
        &[condition],
        Branch::new(),
    );
    for ((number, &destination), value) in (1..).zip(&destinations).zip([true_value, false_value]) {
        let mut values = vec![state];
        if destination == merge {
            values.push(value);
            values.extend(
                siblings
                    .iter()
                    .map(|&sibling| operand_value_at(cx.context, sibling, number)),
            );
        }
        cx.context.add_successor(block, destination, &values);
    }
    // What llvm2mir found for a branch on the select's condition.
    let probabilities = matchers::select_probabilities(cx.context, select)
        .map(|p| p.iter().map(|&x| x as u32).collect::<Vec<u32>>());
    let profiled = probabilities.is_some()
        && matches!(matchers::generic(cx.context, select),
            crate::mir::GenericProps::Select(s) if s.profiled);
    crate::mir::set_successor_probabilities(cx.context, block, probabilities, profiled);
    cx.context.replace_uses_with(select_result, Some(result));
    cx.context.copy_value_name(select_result, result);
    cx.context.invalidate_operation(select);
    for (&sibling, (old, new)) in siblings.iter().zip(sibling_results) {
        cx.context.replace_uses_with(old, Some(new));
        cx.context.copy_value_name(old, new);
        cx.context.invalidate_operation(sibling);
    }
    let mut previous = block;
    for new in arms.into_iter().chain([merge]) {
        cx.context.move_block_after(new, previous);
        previous = new;
    }
    Ok(())
}

/// Make bounded, profitable diamonds while retaining SSA and explicit state.
pub fn lower_selects<X>(cx: &mut RewriteContext<'_, X>, policy: &SelectLoweringPolicy<'_>) -> bool {
    if policy.max_diamonds == 0 || policy.max_slice_size == 0 {
        return false;
    }
    let mut joins: HashSet<BlockId> = HashSet::default();
    for block in cx.blocks() {
        if cx.context.block(block).properties.no_edge_hoist {
            joins.extend(
                cx.context
                    .block(block)
                    .outgoing()
                    .iter()
                    .map(|&e| cx.context.edge(e).dest),
            );
        }
    }
    let mut remaining = policy.max_diamonds.saturating_sub(joins.len());
    let mut predictable_left =
        if policy.predictable_percent.is_some_and(|p| p != 0) || policy.load_arms {
            policy.max_predictable
        } else {
            0
        };
    if remaining == 0 && predictable_left == 0 {
        return false;
    }
    if !cx.blocks().into_iter().any(|block| {
        cx.context
            .block(block)
            .operations()
            .iter()
            .any(|&op| cx.context.opcode(op) == GenericOp::Select.id())
    }) {
        return false;
    }
    // The selects are taken while the budget lasts, and what stands behind one goes behind
    // its diamond: both follow the definition order.
    crate::mir::definition_order::sort_into_definition_order(cx.context, cx.function);
    let mut changed = false;
    let candidates: Vec<OperationId> = cx
        .blocks()
        .into_iter()
        .flat_map(|b| cx.context.block(b).operations().to_vec())
        .filter(|&op| cx.context.opcode(op) == GenericOp::Select.id())
        .collect();
    let mut taken: HashSet<OperationId> = HashSet::default();
    for select in candidates {
        if remaining == 0 && predictable_left == 0 {
            break;
        }
        if taken.contains(&select) {
            continue;
        }
        let context = &*cx.context;
        let inputs = matchers::data_inputs(context, select);
        let [condition, true_value, false_value] = inputs[..] else {
            panic!("a select takes three values");
        };
        let result = cx.result(select);
        let unpredictable = matches!(
            matchers::generic(context, select),
            GenericProps::Select(s) if s.unpredictable
        );
        if context.value(result).uses().is_empty()
            || matchers::value_type(context, condition) != LlvmType::Integer(1)
            || matchers::matches(
                context,
                condition,
                &[
                    GenericOp::Constant,
                    GenericOp::Iconst,
                    GenericOp::Undef,
                    GenericOp::Poison,
                ],
            )
            || matches!(
                matchers::value_type(context, result),
                LlvmType::Vector { .. }
            )
            || true_value == false_value
            || unpredictable
        {
            continue;
        }
        let true_slice = arm_slice(context, select, 1, policy.max_slice_size);
        let false_slice = arm_slice(context, select, 2, policy.max_slice_size);
        let rare = predictable(context, select, policy.predictable_percent);
        let found = if policy.load_arms
            && predictable_left > 0
            && matchers::value_type(context, result) != LlvmType::Integer(1)
        {
            load_arms(context, select)
        } else {
            None
        };
        if let Some((loads, mut moved)) = found {
            let slices = loads.map(|load| load.into_iter().collect::<Vec<_>>());
            let slices = [&slices[0][..], &slices[1][..]];
            let loads: Vec<OperationId> = loads.into_iter().flatten().collect();
            let mut siblings = siblings(context, select, slices, policy);
            if !siblings.is_empty() {
                // What a sibling reads stays in front of the branch, and an effect it waits for
                // with it: a load that goes into an arm must still be ordered with nothing that
                // stays.
                let with_siblings = dependent_operations(context, select, &siblings);
                if loads
                    .iter()
                    .all(|&load| goes_into_arm(context, load, &with_siblings))
                {
                    moved = with_siblings;
                } else {
                    siblings.clear();
                }
            }
            taken.extend(siblings.iter().copied());
            lower(cx, select, slices, &moved, None, &loads, &siblings).expect("a diamond");
            predictable_left -= 1;
            changed = true;
        } else if rare.is_some()
            && predictable_left > 0
            && matchers::value_type(context, result) != LlvmType::Integer(1)
        {
            let slices = [&true_slice[..], &false_slice[..]];
            let siblings = siblings(context, select, slices, policy);
            let moved = dependent_operations(context, select, &siblings);
            taken.extend(siblings.iter().copied());
            lower(cx, select, slices, &moved, rare, &[], &siblings).expect("a diamond");
            predictable_left -= 1;
            changed = true;
        } else if remaining > 0
            && (!true_slice.is_empty() || !false_slice.is_empty())
            && (policy.profitable)(context, select, &true_slice, &false_slice)
        {
            let slices = [&true_slice[..], &false_slice[..]];
            let siblings = siblings(context, select, slices, policy);
            let moved = dependent_operations(context, select, &siblings);
            taken.extend(siblings.iter().copied());
            lower(cx, select, slices, &moved, None, &[], &siblings).expect("a diamond");
            remaining -= 1;
            changed = true;
        }
    }
    changed
}
