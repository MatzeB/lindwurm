//! The abnormal edges of a function with returns-twice calls, made on its first MIR (Python's
//! `isel/returns_twice.py`, doc/returns_twice.md).
//!
//! [`add_abnormal_edges`] runs at the end of the transfer, on the unscheduled generic MIR of one
//! function:
//!
//! 1. Each call that returns twice ([`returns_twice`]: `setjmp`, `vfork`) ends its block as an
//!    invoke: what depends on it moves into its new *arrival* block (`split_after()`), which takes
//!    its result as an argument. An `invoke` that returns twice gets its arrival on its normal
//!    edge.
//! 2. Each call that may jump back ([`may_jump_back`]) and that an arrival or the receiver of a
//!    `__builtin_setjmp` reaches ends its block the same way, and every such call, the
//!    returns-twice ones included, gets an edge into the function's one dispatch block, which
//!    leads to each arrival and receiver. An `invoke` takes it behind its landing pad.
//! 3. SSA repair (`Repair`): a value some use of which its definition no longer dominates, now
//!    that the abnormal edges count, is stored into a slot of its own at the end of the block
//!    defining it and loaded at the start of each arrival it is live into that the definition
//!    does not dominate; block arguments at the iterated dominance frontier of those definitions
//!    join them. No block entered abnormally joins: the dispatch block's edges pass nothing but
//!    ARBITRARY values, such as the result of a second return, which the jump sets.
use crate::bytes::ByteStrExt;
use crate::graph::dominance::{DominatorTree, compute_dominator_tree, dominance_frontiers};
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperandId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::generic_build::ResultType;
use crate::isel::rewrite::matchers;
use crate::isel::rewrite::split_block::{BlockNames, split_after};
use crate::llvm_ir::{DataLayout, Module as LlvmModule};
use crate::mir::generic::{Alloca, Arbitrary, Branch, Load, Plain, Store};
use crate::mir::state::{optional_state_result, state_operand};
use crate::mir::{
    BlockProperties, Context, DataValue, GenericOp, GenericProps, LlvmType, MIFunction, Type,
};

/// An abnormal edge is taken at most once per setjmp, a call returns as a rule: the normal
/// edge's numerator over 2^31 and the abnormal one's.
const NORMAL: u32 = (1 << 31) - 1;
const ABNORMAL: u32 = 1;

type Result<T> = std::result::Result<T, String>;

/// Whether a MIR attribute list has the built-in attribute `name`.
fn has(attributes: &[DataValue], name: &str) -> bool {
    attributes.iter().any(|attribute| {
        let DataValue::Constructor(_, fields) = attribute else {
            return false;
        };
        let field = |key: &str| fields.iter().find(|(k, _)| k == key).map(|(_, v)| v);
        field("name") == Some(&DataValue::String(name.into()))
            && field("is_string") != Some(&DataValue::Bool(true))
    })
}

/// The function the `g.global` callee of `call` names, if it does.
fn callee(
    context: &Context,
    data: Option<&LlvmModule>,
    call: OperationId,
) -> Option<crate::llvm_ir::FunctionId> {
    let &operand = context.operation(call).operands().first()?;
    let value = matchers::operand_value(context, operand);
    let name = matchers::global_symbol(context, value)?;
    let data = data?;
    let global = data.named_global(name.as_bytes())?;
    match data.value(global).ok()?.kind {
        crate::llvm_ir::ValueKind::Function(id) => Some(id),
        _ => None,
    }
}

/// Whether `call` or the function its `g.global` callee names has the built-in attribute `name`.
fn call_has(context: &Context, data: Option<&LlvmModule>, call: OperationId, name: &str) -> bool {
    if matchers::call_view(context, call).is_some_and(|view| has(view.attributes, name)) {
        return true;
    }
    let Some(id) = callee(context, data, call) else {
        return false;
    };
    crate::llvm_analysis::branch_probability::function_attributes(data.expect("a module"), id)
        .is_ok_and(|attributes| attributes.iter().any(|a| a.is_flag(name)))
}

/// Whether `operation` is a call that may return twice: one marked `returns_twice`, at the call
/// site or on its callee.
pub fn returns_twice(context: &Context, data: Option<&LlvmModule>, operation: OperationId) -> bool {
    let opcode = context.opcode(operation);
    (opcode == GenericOp::Call.id() || opcode == GenericOp::Invoke.id())
        && call_has(context, data, operation, "returns_twice")
}

/// The returns-twice invoke whose arrival `block` is: the one whose normal edge enters it; None
/// for a receiver.
pub fn arrival_call(
    context: &Context,
    data: Option<&LlvmModule>,
    block: BlockId,
) -> Option<OperationId> {
    if !context.block(block).properties.abnormal_entry {
        return None;
    }
    for &edge in context.block(block).incoming() {
        let source = context.edge(edge).source;
        if context.block(source).outgoing().first() != Some(&edge)
            || context.block(source).operations().is_empty()
        {
            continue;
        }
        let terminator = context.block(source).terminator().expect("a terminator");
        if context.opcode(terminator) == GenericOp::Invoke.id()
            && returns_twice(context, data, terminator)
        {
            return Some(terminator);
        }
    }
    None
}

/// Whether `operation` is a call that may jump to a returns-twice call of its caller: any call
/// of a function with effects but one that is `nocallback`, which LLVM defines to come back only
/// by returning or unwinding: a function declared here, defined in another module. Intrinsics
/// and inline assembly do not jump, but for the jump of a `__builtin_longjmp`, which is refused
/// here.
pub fn may_jump_back(
    context: &Context,
    data: Option<&LlvmModule>,
    operation: OperationId,
) -> Result<bool> {
    if let GenericProps::InlineAsmCall(record) = matchers::generic(context, operation)
        && record.asm_string[..] == *crate::llvm_transform::returns_twice::LONGJMP_ASM
    {
        return Err(
            "__builtin_longjmp in a function with returns-twice calls is not supported".into(),
        );
    }
    let opcode = context.opcode(operation);
    if opcode != GenericOp::Call.id() && opcode != GenericOp::Invoke.id() {
        return Ok(false);
    }
    if optional_state_result(context, operation).is_none() {
        // Without effects it cannot reach a `longjmp`.
        return Ok(false);
    }
    // `nocallback` is a promise about other modules: it has no effect on a function this
    // module defines, nor on a call that may reach one.
    let Some(id) = callee(context, data, operation) else {
        return Ok(true);
    };
    let data = data.expect("a callee's module");
    if data
        .function(id)
        .is_ok_and(|function| function.defined_in_module())
    {
        return Ok(true);
    }
    Ok(!call_has(context, Some(data), operation, "nocallback"))
}

struct Edges<'a> {
    function: &'a MIFunction,
    data: Option<&'a LlvmModule>,
    names: BlockNames,
    dispatch: BlockId,
    /// Where the dispatch block leads.
    receivers: Vec<BlockId>,
    /// The calls with an abnormal edge.
    jumping: Vec<OperationId>,
}

/// Make each returns-twice call and each call that may jump back an invoke into the dispatch
/// block, which leads to each arrival and to each of `receivers`, the blocks where a
/// `__builtin_longjmp` lands, and repair SSA. Whether the function has abnormal edges.
pub fn add_abnormal_edges(
    context: &mut Context,
    function: &MIFunction,
    data: Option<&LlvmModule>,
    layout: &DataLayout,
    receivers: &[BlockId],
) -> Result<bool> {
    let calls: Vec<OperationId> = function
        .blocks(context)
        .iter()
        .flat_map(|&block| context.block(block).operations().iter().copied())
        .filter(|&operation| returns_twice(context, data, operation))
        .collect();
    if calls.is_empty() && receivers.is_empty() {
        return Ok(false);
    }
    if calls.is_empty() && !jumpers_reached(context, data, receivers)? {
        // Nothing here can jump, so no receiver is ever entered.
        for &receiver in receivers {
            retire_receiver(context, receiver);
        }
        return Ok(false);
    }
    let dispatch = context.add_block(
        function.body,
        "dispatch",
        BlockProperties {
            abnormal_entry: true,
            ..BlockProperties::default()
        },
    );
    // Behind every block but the exit, which stays last.
    context.move_last_block_back(function.body, dispatch);
    context.add_argument(dispatch, Type::State);
    let mut edges = Edges {
        function,
        data,
        names: BlockNames::new(context, function),
        dispatch,
        receivers: Vec::new(),
        jumping: Vec::new(),
    };
    for call in calls {
        let arrival = arrival(context, &mut edges, call);
        edges.receivers.push(arrival);
    }
    for &receiver in receivers {
        context.block_properties_mut(receiver).abnormal_entry = true;
        edges.receivers.push(receiver);
    }
    jumping_calls(context, &mut edges)?;
    // In function order, as the dispatch block's edges are added.
    let order: HashMap<BlockId, usize> = function
        .blocks(context)
        .iter()
        .enumerate()
        .map(|(index, &block)| (block, index))
        .collect();
    edges.receivers.sort_by_key(|block| order[block]);
    let block_of = |context: &Context, call: OperationId| {
        context.operation(call).block.expect("a placed call")
    };
    edges
        .jumping
        .sort_by_key(|&call| order[&block_of(context, call)]);
    for &call in &edges.jumping {
        add_abnormal_edge(context, dispatch, call);
    }
    for &receiver in &edges.receivers {
        let mut values = vec![context.block(dispatch).arguments()[0]];
        let arguments: Vec<_> = context.block(receiver).arguments()[1..].to_vec();
        for argument in arguments {
            // The jump sets the result.
            let ty = context.value(argument).ty.clone();
            let built = crate::isel::generic_build::build_values(
                context,
                dispatch,
                GenericOp::Arbitrary,
                [ty],
                &[],
                Arbitrary::default(),
            );
            values.push(built[0]);
        }
        context.add_successor(dispatch, receiver, &values);
    }
    crate::isel::generic_build::build(context, dispatch, GenericOp::AbnormalDispatch, &[], Plain);
    repair_ssa(context, function, layout, dispatch);
    Ok(true)
}

/// Whether a call that may jump back follows one of `receivers`, where the `__builtin_setjmp`
/// they belong to has run: only such a call can enter a receiver.
fn jumpers_reached(
    context: &Context,
    data: Option<&LlvmModule>,
    receivers: &[BlockId],
) -> Result<bool> {
    let mut reached: Vec<BlockId> = Vec::new();
    let mut seen: HashSet<BlockId> = HashSet::default();
    let mut pending: Vec<BlockId> = receivers.to_vec();
    while let Some(block) = pending.pop() {
        if !seen.insert(block) {
            continue;
        }
        reached.push(block);
        pending.extend(context.successors(block));
    }
    for block in reached {
        for &operation in context.block(block).operations() {
            if may_jump_back(context, data, operation)? {
                return Ok(true);
            }
        }
    }
    Ok(false)
}

/// Remove the never-entered `receiver`. Its address stays stored in the jump buffer, so the
/// label moves to the block the receiver leads to, the `__builtin_setjmp`'s continuation, which
/// nothing else names.
fn retire_receiver(context: &mut Context, receiver: BlockId) {
    let &[edge] = context.block(receiver).outgoing() else {
        panic!("a receiver with one edge")
    };
    let join = context.edge(edge).dest;
    let label = context.block_properties_mut(receiver).block_address.take();
    assert!(context.block(join).properties.block_address.is_none());
    context.block_properties_mut(join).block_address = label;
    context.remove_edge(edge);
    for operation in context.block(receiver).operations().to_vec() {
        for operand in context.operation(operation).operands().to_vec() {
            context.set_operand(operand, None);
        }
        context.invalidate_operation(operation);
    }
    assert!(context.block(receiver).incoming().is_empty());
    context.remove_block(receiver);
}

/// End the block of the returns-twice `call` with it and give it an arrival, which takes its
/// result.
fn arrival(context: &mut Context, edges: &mut Edges<'_>, call: OperationId) -> BlockId {
    let block = context.operation(call).block.expect("a placed call");
    let arrival = if context.opcode(call) == GenericOp::Invoke.id() {
        split_normal_edge(context, edges, call, "arrival")
    } else {
        end_block(context, edges, call, "arrival")
    };
    context.block_properties_mut(arrival).abnormal_entry = true;
    let results: Vec<ValueId> = context
        .operation(call)
        .results()
        .iter()
        .copied()
        .filter(|&r| context.value(r).ty != Type::State)
        .collect();
    if let [result] = results[..] {
        let ty = context.value(result).ty.clone();
        let argument = context.add_argument(arrival, ty);
        context.replace_uses_with(result, Some(argument));
        let edge = context.block(block).outgoing()[0];
        context.add_operand(OperandOwner::Edge(edge), Some(result));
    } else {
        assert!(results.is_empty(), "one result at most");
    }
    edges.jumping.push(call);
    arrival
}

/// Make `call` the invoke ending its block, with what depends on it moved into a new block
/// behind it, its normal destination.
fn end_block(
    context: &mut Context,
    edges: &mut Edges<'_>,
    call: OperationId,
    suffix: &str,
) -> BlockId {
    let block = context.operation(call).block.expect("a placed call");
    let stem = context
        .block(block)
        .label
        .with_suffix(format_args!(".{suffix}"));
    let (rest, state) = split_after(context, edges.function, &mut edges.names, call, stem);
    let operand = state_operand(context, call);
    context.set_operand(operand, Some(state));
    context.set_operation_name(call, GenericOp::Invoke.id());
    let mut order: Vec<OperationId> = context
        .block(block)
        .operations()
        .iter()
        .copied()
        .filter(|&o| o != call)
        .collect();
    order.push(call);
    context.reorder_operations(block, order);
    let after = optional_state_result(context, call).expect("a call's state");
    context.add_successor(block, rest, &[after]);
    rest
}

/// Put a new block on the normal edge of `invoke`, which only that edge enters; the new block.
fn split_normal_edge(
    context: &mut Context,
    edges: &mut Edges<'_>,
    invoke: OperationId,
    suffix: &str,
) -> BlockId {
    let block = context.operation(invoke).block.expect("a placed invoke");
    let edge = context.block(block).outgoing()[0];
    let name = edges.names.claim(
        context
            .block(block)
            .label
            .with_suffix(format_args!(".{suffix}")),
    );
    let new = context.split_edge(edge, name, BlockProperties::default());
    // The state goes through the new block's argument, as in every block.
    let state = context.add_argument(new, Type::State);
    let operand = context
        .edge(edge)
        .operands()
        .iter()
        .copied()
        .find(|&o| {
            context
                .operand(o)
                .value
                .is_some_and(|v| context.value(v).ty == Type::State)
        })
        .expect("a state on the normal edge");
    let value = context.operand(operand).value;
    let normal = context.block(block).outgoing()[0];
    context.add_operand(OperandOwner::Edge(normal), value);
    context.set_operand(operand, Some(state));
    crate::isel::generic_build::build(context, new, GenericOp::Br, &[], Branch::default());
    new
}

/// Give each call that may jump back and that a receiver reaches a block of its own that it
/// ends, and collect them.
fn jumping_calls(context: &mut Context, edges: &mut Edges<'_>) -> Result<()> {
    let mut reached: HashSet<BlockId> = HashSet::default();
    let mut pending: Vec<BlockId> = edges.receivers.clone();
    while let Some(block) = pending.pop() {
        if block == edges.dispatch || !reached.insert(block) {
            continue;
        }
        pending.extend(context.successors(block));
    }
    let mut work: std::collections::VecDeque<BlockId> = edges
        .function
        .blocks(context)
        .iter()
        .copied()
        .filter(|block| reached.contains(block))
        .collect();
    while let Some(block) = work.pop_front() {
        let terminator = context.block(block).terminator();
        if let Some(terminator) = terminator
            && context.opcode(terminator) == GenericOp::Invoke.id()
            && !edges.jumping.contains(&terminator)
            && may_jump_back(context, edges.data, terminator)?
        {
            edges.jumping.push(terminator);
            isolate_invoke_results(context, edges, terminator);
        }
        let mut call = None;
        for &operation in context.block(block).operations() {
            if Some(operation) != terminator && may_jump_back(context, edges.data, operation)? {
                call = Some(operation);
                break;
            }
        }
        let Some(call) = call else {
            continue;
        };
        let rest = end_block(context, edges, call, "resume");
        edges.jumping.push(call);
        // Both halves may hold more calls that jump.
        work.push_front(rest);
        work.push_front(block);
    }
    Ok(())
}

/// Give an invoke with an abnormal edge and a result a normal destination of its own, where its
/// result counts as defined.
fn isolate_invoke_results(context: &mut Context, edges: &mut Edges<'_>, invoke: OperationId) {
    if context
        .operation(invoke)
        .results()
        .iter()
        .all(|&r| context.value(r).ty == Type::State)
    {
        return;
    }
    let block = context.operation(invoke).block.expect("a placed invoke");
    let normal = context.edge(context.block(block).outgoing()[0]).dest;
    if context.block(normal).incoming().len() > 1 {
        split_normal_edge(context, edges, invoke, "normal");
    }
}

fn add_abnormal_edge(context: &mut Context, dispatch: BlockId, call: OperationId) {
    let block = context.operation(call).block.expect("a placed call");
    let weights = if context.block(block).outgoing().len() == 2 {
        // An invoke's landing pad stays its second edge; the abnormal one takes its share from
        // the likelier of the two.
        let (mut normal, mut unwind) = match crate::mir::successor_probabilities(context, block) {
            Some(&[normal, unwind]) => (normal, unwind),
            _ => (NORMAL, ABNORMAL),
        };
        if normal >= unwind {
            normal -= ABNORMAL;
        } else {
            unwind -= ABNORMAL;
        }
        vec![normal, unwind, ABNORMAL]
    } else {
        vec![NORMAL, ABNORMAL]
    };
    let after = optional_state_result(context, call).expect("a call's state");
    context.add_successor(block, dispatch, &[after]);
    crate::mir::set_successor_probabilities(context, block, Some(weights), false);
}

/// Where `value` counts as defined: a block argument in its block, an invoke's result at the
/// start of its normal destination, which only its normal edge enters, any other result in its
/// operation's block.
fn definition_block(context: &Context, value: ValueId) -> BlockId {
    match context.value(value).owner {
        ValueProducer::Block(block) => block,
        ValueProducer::Operation(owner) => {
            let block = context.operation(owner).block.expect("a placed operation");
            if context.opcode(owner) == GenericOp::Invoke.id()
                && context.value(value).ty != Type::State
            {
                context.edge(context.block(block).outgoing()[0]).dest
            } else {
                block
            }
        }
    }
}

/// Where a use takes place: an edge's at the end of its source.
fn use_block(context: &Context, use_: OperandId) -> BlockId {
    match context.operand(use_).owner {
        OperandOwner::Operation(owner) => context.operation(owner).block.expect("a placed user"),
        OperandOwner::Edge(edge) => context.edge(edge).source,
    }
}

fn undominated_uses(
    context: &Context,
    tree: &DominatorTree<BlockId>,
    value: ValueId,
    home: BlockId,
) -> Vec<OperandId> {
    let mut uses = Vec::new();
    for &use_ in context.value(value).uses() {
        if let OperandOwner::Edge(edge) = context.operand(use_).owner
            && let ValueProducer::Operation(owner) = context.value(value).owner
            && context
                .block(context.operation(owner).block.expect("a placed operation"))
                .outgoing()
                .first()
                == Some(&edge)
        {
            // A result on its operation's first edge: an invoke's normal one.
            continue;
        }
        let block = use_block(context, use_);
        if !tree.is_reachable(block) {
            // Code that never runs; it keeps what it reads.
            continue;
        }
        if !tree.dominates(home, block) {
            uses.push(use_);
        }
    }
    uses
}

/// Rewrite each use its definition does not dominate to read the value that reaches it, as the
/// module docs say.
fn repair_ssa(
    context: &mut Context,
    function: &MIFunction,
    layout: &DataLayout,
    dispatch: BlockId,
) {
    let entry = function.entry(context).expect("an entry block");
    let tree = {
        let graph: &Context = context;
        compute_dominator_tree(
            entry,
            |block| graph.predecessors(block),
            |block| graph.successors(block),
        )
    };
    let frontiers = {
        let graph: &Context = context;
        dominance_frontiers(&tree, |block| graph.predecessors(block))
    };
    let mut values: Vec<ValueId> = Vec::new();
    for &block in function.blocks(context) {
        values.extend(context.block(block).arguments().iter().copied());
        for &operation in context.block(block).operations() {
            values.extend(context.operation(operation).results().iter().copied());
        }
    }
    for value in values {
        let home = definition_block(context, value);
        if !tree.is_reachable(home) {
            continue;
        }
        let uses = undominated_uses(context, &tree, value, home);
        if !uses.is_empty() {
            Repair {
                function,
                layout,
                tree: &tree,
                frontiers: &frontiers,
                dispatch,
                value,
                home,
                definitions: HashMap::default(),
                undefined: None,
            }
            .run(context, &uses);
        }
    }
}

/// The SSA repair of one value, defined in `home`: it goes to memory at the end of `home` and
/// comes back at the start of each arrival it is live into that `home` does not dominate, and
/// block arguments join those definitions where they meet.
struct Repair<'a> {
    function: &'a MIFunction,
    layout: &'a DataLayout,
    tree: &'a DominatorTree<BlockId>,
    frontiers: &'a HashMap<BlockId, Vec<BlockId>>,
    dispatch: BlockId,
    value: ValueId,
    home: BlockId,
    /// The value at the start of each block that defines or joins it anew.
    definitions: HashMap<BlockId, ValueId>,
    undefined: Option<ValueId>,
}

impl Repair<'_> {
    fn run(&mut self, context: &mut Context, uses: &[OperandId]) {
        let mut live = self.live_in(context, uses, &[]);
        let arrivals: Vec<BlockId> = context
            .block(self.dispatch)
            .outgoing()
            .iter()
            .map(|&edge| context.edge(edge).dest)
            .filter(|dest| live.contains(dest) && !self.tree.dominates(self.home, *dest))
            .collect();
        if !arrivals.is_empty() {
            self.reload(context, &arrivals);
            live = self.live_in(context, uses, &arrivals);
        }
        // The iterated dominance frontier of the definitions, where the value is live; in
        // function order.
        let mut pending: Vec<BlockId> = std::iter::once(self.home)
            .chain(arrivals.iter().copied())
            .collect();
        let mut seen: HashSet<BlockId> = HashSet::default();
        while let Some(block) = pending.pop() {
            for &join in self.frontiers.get(&block).map_or(&[][..], |v| &v[..]) {
                if seen.insert(join) {
                    pending.push(join);
                }
            }
        }
        // No block entered abnormally joins: no code may stand on its edges from the dispatch
        // block, and where the value is live into one but has no load there, its definition
        // dominates it, so that whatever reaches it is the value itself.
        let joins: Vec<BlockId> = self
            .function
            .blocks(context)
            .iter()
            .copied()
            .filter(|block| {
                seen.contains(block)
                    && live.contains(block)
                    && !self.definitions.contains_key(block)
                    && !context.block(*block).properties.abnormal_entry
            })
            .collect();
        let ty = context.value(self.value).ty.clone();
        for &join in &joins {
            let argument = context.add_argument(join, ty.clone());
            self.definitions.insert(join, argument);
        }
        for &join in &joins {
            for edge in context.block(join).incoming().to_vec() {
                let source = context.edge(edge).source;
                let value = self.at_end(context, source);
                context.add_operand(OperandOwner::Edge(edge), Some(value));
            }
        }
        for &use_ in uses {
            let value = match context.operand(use_).owner {
                OperandOwner::Operation(owner) => {
                    let block = context.operation(owner).block.expect("a placed user");
                    self.at_start(context, block)
                }
                OperandOwner::Edge(_) => {
                    let block = use_block(context, use_);
                    self.at_end(context, block)
                }
            };
            context.set_operand(use_, Some(value));
        }
    }

    /// The blocks the value is live into, up from `uses` to `home` or one of `arrivals`.
    fn live_in(
        &self,
        context: &Context,
        uses: &[OperandId],
        arrivals: &[BlockId],
    ) -> HashSet<BlockId> {
        let stops: HashSet<BlockId> = std::iter::once(self.home)
            .chain(arrivals.iter().copied())
            .collect();
        let mut live: HashSet<BlockId> = HashSet::default();
        let mut pending: Vec<BlockId> = Vec::new();
        for &use_ in uses {
            let block = use_block(context, use_);
            if matches!(context.operand(use_).owner, OperandOwner::Operation(_))
                || !stops.contains(&block)
            {
                pending.push(block);
            }
        }
        while let Some(block) = pending.pop() {
            if !live.insert(block) {
                continue;
            }
            if stops.contains(&block) {
                continue;
            }
            pending.extend(context.predecessors(block));
        }
        live
    }

    /// Store the value at the end of `home` and load it at the start of each of `arrivals`; a
    /// state needs neither, its arrival's own state argument follows it.
    fn reload(&mut self, context: &mut Context, arrivals: &[BlockId]) {
        if context.value(self.value).ty == Type::State {
            for &arrival in arrivals {
                self.definitions
                    .insert(arrival, context.block(arrival).arguments()[0]);
            }
            return;
        }
        let ty = matchers::value_type(context, self.value);
        let llvm = ty.to_llvm().expect("a data type");
        let align = self
            .layout
            .abi_alignment(&llvm.types, llvm.get())
            .expect("an alignment") as i64;
        let entry = self.function.entry(context).expect("an entry block");
        let one = crate::isel::generic_build::build_iconst(
            context,
            self.function,
            LlvmType::Integer(32),
            1,
        );
        let slot = crate::isel::generic_build::build_values(
            context,
            entry,
            GenericOp::Alloca,
            [LlvmType::Pointer { address_space: 0 }],
            &[one],
            Alloca {
                align,
                ..Alloca::new((&ty).result_type())
            },
        )[0];
        let name = context
            .value_name(self.value)
            .map(|(name, _)| name.clone())
            .filter(|name| !name.is_empty())
            .unwrap_or_else(|| "value".into());
        context.set_value_name(slot, name.with_suffix(".slot"));

        store_at_end(context, self.home, self.value, slot, align);
        let value_type = context.value(self.value).ty.clone();
        for &arrival in arrivals {
            let state = context.block(arrival).arguments()[0];
            let built = crate::isel::generic_build::build_values(
                context,
                arrival,
                GenericOp::Load,
                [value_type.clone(), Type::State],
                &[slot, state],
                Load {
                    align,
                    ..Load::new()
                },
            );
            let (loaded, after) = (built[0], built[1]);
            let load = match context.value(loaded).owner {
                ValueProducer::Operation(load) => load,
                ValueProducer::Block(_) => unreachable!("a load's result"),
            };
            let keep = context
                .value(state)
                .uses()
                .iter()
                .copied()
                .find(|&use_| context.operand(use_).owner == OperandOwner::Operation(load))
                .expect("the load's state");
            context.replace_uses_with(state, Some(after));
            context.set_operand(keep, Some(state));
            self.definitions.insert(arrival, loaded);
        }
    }

    fn at_start(&mut self, context: &mut Context, block: BlockId) -> ValueId {
        if let Some(&definition) = self.definitions.get(&block) {
            return definition;
        }
        match self.tree.immediate_dominator(block) {
            None => self.undefined_value(context),
            Some(idom) => self.at_end(context, idom),
        }
    }

    fn at_end(&mut self, context: &mut Context, block: BlockId) -> ValueId {
        let mut current = Some(block);
        while let Some(node) = current
            && self.tree.is_reachable(node)
        {
            if node == self.home {
                return self.value;
            }
            if let Some(&definition) = self.definitions.get(&node) {
                return definition;
            }
            current = self.tree.immediate_dominator(node);
        }
        self.undefined_value(context)
    }

    /// What a path that never passed a definition reads: the dispatch block's state for a
    /// state, else an ARBITRARY there. No path that runs has it.
    fn undefined_value(&mut self, context: &mut Context) -> ValueId {
        if context.value(self.value).ty == Type::State {
            return context.block(self.dispatch).arguments()[0];
        }
        if let Some(undefined) = self.undefined {
            return undefined;
        }
        let ty = context.value(self.value).ty.clone();
        let undefined = crate::isel::generic_build::build_values(
            context,
            self.dispatch,
            GenericOp::Arbitrary,
            [ty],
            &[],
            Arbitrary::default(),
        )[0];
        self.undefined = Some(undefined);
        undefined
    }
}

/// Store `value` into `slot` at the end of `block`, in front of a terminator that takes a
/// state, such as a call that may jump back, else behind every effect the block's edges pass on.
fn store_at_end(context: &mut Context, block: BlockId, value: ValueId, slot: ValueId, align: i64) {
    let terminator = context.block(block).terminator().expect("a terminator");
    if takes_state(context, terminator) {
        let operand = state_operand(context, terminator);
        let state = context.operand(operand).value.expect("a state");
        let after = crate::isel::generic_build::build_values(
            context,
            block,
            GenericOp::Store,
            [Type::State],
            &[value, slot, state],
            Store {
                align,
                ..Store::new()
            },
        )[0];
        context.set_operand(operand, Some(after));
        return;
    }
    let mut states: Vec<ValueId> = Vec::new();
    for &edge in context.block(block).outgoing() {
        for &operand in context.edge(edge).operands() {
            if let Some(v) = context.operand(operand).value
                && context.value(v).ty == Type::State
                && !states.contains(&v)
            {
                states.push(v);
            }
        }
    }
    let [state] = states[..] else {
        // Nothing runs behind the block.
        assert!(states.is_empty(), "one state on a block's edges");
        return;
    };
    let after = crate::isel::generic_build::build_values(
        context,
        block,
        GenericOp::Store,
        [Type::State],
        &[value, slot, state],
        Store {
            align,
            ..Store::new()
        },
    )[0];
    for edge in context.block(block).outgoing().to_vec() {
        for operand in context.edge(edge).operands().to_vec() {
            if context.operand(operand).value == Some(state) {
                context.set_operand(operand, Some(after));
            }
        }
    }
}

fn takes_state(context: &Context, operation: OperationId) -> bool {
    context.operation(operation).operands().iter().any(|&o| {
        context
            .operand(o)
            .value
            .is_some_and(|v| context.value(v).ty == Type::State)
    })
}
