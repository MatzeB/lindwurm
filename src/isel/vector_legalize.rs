//! The vector legalization engine (Python's `legalize_vectors()` in `isel/vector_legalize.py`),
//! decisions first: which operations of a connected vector graph go lane by lane and which block
//! arguments become lanes. The rewriting of the operations is not ported yet.
use super::rewrite::builder::Const;
use super::rewrite::{RewriteContext, matchers};
use super::vector_masks::{element_type_of, lanes_of_vector};
use crate::hash::{HashMap, HashSet};
use crate::ir::BlockId;
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::isel::generic_build::{ResultType, build};
use crate::isel::generic_type_verify::float_bits;
use crate::mir::generic::piece_properties;
use crate::mir::generic::{Fields, GenericProps};
use crate::mir::{GenericOp, LlvmType, Type};
use crate::raise::value_error;
use crate::x86::lower_generic::GepLanes;
use num_bigint::BigInt;

pub use crate::x86::vector_policy::TypeAction;

pub type Cx<'a, 'b> = &'a mut RewriteContext<'b, ()>;

/// What an operation on vectors becomes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OperationAction {
    /// Selection has a form for it, on pieces where its values split.
    Legal,
    /// It goes lane by lane.
    Unroll,
    /// It becomes other vector operations.
    Expand,
    /// `extractelement` or `insertelement` at a variable index: through a stack slot.
    Stack,
}

/// Target choices for vector legalization.
pub trait VectorPolicy {
    fn type_action(&self, ty: &LlvmType) -> TypeAction;
    fn operation_action(
        &self,
        cx: &RewriteContext<'_, ()>,
        operation: OperationId,
    ) -> OperationAction;
    fn pieces(&self, ty: &LlvmType) -> Vec<LlvmType>;
    /// The lanes `operation` works on at once where it has no form for whole pieces of its
    /// values, none where it has.
    fn narrow_lanes(&self, _cx: &RewriteContext<'_, ()>, _operation: OperationId) -> Option<u64> {
        None
    }
    /// The lanes of a piece of type `ty` within which an interleave of two such pieces works.
    fn interleave_lanes(&self, ty: &LlvmType) -> u64 {
        lanes_of_vector(ty)
    }
    /// Whether `name` is one of the target's own intrinsics, which selection takes as they are.
    fn target_intrinsic(&self, _name: &str) -> bool {
        false
    }
    /// What putting one lane of `ty` into a vector costs, and taking one out.
    fn lane_costs(&self, _ty: &LlvmType) -> (u64, u64) {
        (2, 2)
    }
    /// How many lanes of type `element` the vector arguments of a loop's header may take apart:
    /// those stay in registers through the loop, as many as there are of their kind, while the
    /// loop needs some for the rest of its values.
    fn carried_lanes(&self, _element: &LlvmType) -> u64 {
        8
    }
}

/// How often each block runs, in whole multiples of the entry, the loops' headers and the loop
/// each block is a direct member of: computed for a function the first time `decide` needs them,
/// shared by the function's graphs.
#[derive(Default)]
pub struct LoopFacts {
    weights: HashMap<BlockId, u64>,
    headers: HashSet<BlockId>,
    loop_of: HashMap<BlockId, crate::graph::loops::LoopId>,
    /// The parent of each loop, by index.
    parents: Vec<Option<crate::graph::loops::LoopId>>,
}

pub type SharedLoopFacts = std::rc::Rc<std::cell::RefCell<Option<LoopFacts>>>;

/// What can go only one way costs this, as Python's (`graph.min_cut.INFINITE`): weighted by a
/// hot loop's frequency, real costs exceed any smaller bound.
pub const INFINITE: u64 = crate::graph::min_cut::INFINITE;

/// Whether a loop header's argument is a counter: every edge from inside its loop passes the
/// argument plus a constant (Python `_counts_by_constant`).
///
/// Lane by lane those are counters that step by constants. Where they start from constants too,
/// each is another one plus a constant, which folds into the addresses that read it, and one
/// register carries them; else each costs an addition a round, in a register or in its slot. Kept
/// whole, every reader that goes lane by lane, the addresses of a scatter for one, takes all the
/// lanes out of the vector on every round.
fn counts_by_constant(cx: &RewriteContext<'_, ()>, facts: &LoopFacts, argument: ValueId) -> bool {
    let ValueProducer::Block(header) = cx.context.value(argument).owner else {
        unreachable!("a block argument")
    };
    let number = cx.context.value(argument).number();
    let the_loop = facts.loop_of[&header];
    let constant = |value: ValueId| {
        matchers::defining_op(cx.context, value)
            .is_some_and(|o| cx.context.opcode(o) == GenericOp::Constant.id())
    };
    let mut counts = false;
    for &edge in cx.context.block(header).incoming() {
        let mut inside = facts.loop_of.get(&cx.context.edge(edge).source).copied();
        while let Some(id) = inside
            && id != the_loop
        {
            inside = facts.parents[id.0];
        }
        if inside.is_none() {
            continue;
        }
        let value = matchers::operand_value(cx.context, cx.context.edge(edge).operands()[number]);
        let Some(add) = matchers::defining_op(cx.context, value)
            .filter(|&o| cx.context.opcode(o) == GenericOp::Add.id())
        else {
            return false;
        };
        let operands: Vec<ValueId> = cx
            .context
            .operation(add)
            .operands()
            .iter()
            .map(|&o| matchers::operand_value(cx.context, o))
            .collect();
        let [left, right] = operands[..] else {
            return false;
        };
        if !((left == argument && constant(right)) || (right == argument && constant(left))) {
            return false;
        }
        counts = true;
    }
    counts
}

fn weighted(cost: u64, weight: u64) -> u64 {
    INFINITE.min(cost.saturating_mul(weight))
}

fn is_floating(ty: &LlvmType) -> bool {
    matches!(
        ty,
        LlvmType::Half
            | LlvmType::BFloat
            | LlvmType::Float
            | LlvmType::Double
            | LlvmType::X86Fp80
            | LlvmType::Fp128
            | LlvmType::PpcFp128
    )
}

pub fn is_constant(cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
    super::vector_components::is_constant_operation(cx.context.opcode(operation))
}

const LANEWISE: [GenericOp; 38] = [
    GenericOp::Add,
    GenericOp::Sub,
    GenericOp::Mul,
    GenericOp::Udiv,
    GenericOp::Sdiv,
    GenericOp::Urem,
    GenericOp::Srem,
    GenericOp::And,
    GenericOp::Or,
    GenericOp::Xor,
    GenericOp::Shl,
    GenericOp::Lshr,
    GenericOp::Ashr,
    GenericOp::Fadd,
    GenericOp::Fsub,
    GenericOp::Fmul,
    GenericOp::Fdiv,
    GenericOp::Frem,
    GenericOp::Fneg,
    GenericOp::Fma,
    GenericOp::Freeze,
    GenericOp::Icmp,
    GenericOp::Fcmp,
    GenericOp::Select,
    GenericOp::Trunc,
    GenericOp::Zext,
    GenericOp::Sext,
    GenericOp::Fptrunc,
    GenericOp::Fpext,
    GenericOp::Fptosi,
    GenericOp::Fptoui,
    GenericOp::Sitofp,
    GenericOp::Uitofp,
    GenericOp::Ptrtoint,
    GenericOp::Inttoptr,
    GenericOp::Ptrtoaddr,
    GenericOp::AddrSpaceCast,
    GenericOp::Bitcast,
];

pub fn is_lanewise(op: GenericOp) -> bool {
    LANEWISE.contains(&op)
}

fn is_mask_compare(c: &crate::mir::Context, op: OperationId, name: GenericOp) -> bool {
    matches!(name, GenericOp::Icmp | GenericOp::Fcmp)
        && matches!(
            matchers::value_type(c, matchers::result_value(c, op)),
            LlvmType::Vector { .. }
        )
}

/// Check lane-wise results under the widest policy. Mask comparisons
/// leave splitting to their users. ABI vectors and shuffles can bridge pieces.
pub(crate) fn illegal_vector_result(
    c: &crate::mir::Context,
    op: OperationId,
    name: GenericOp,
    policy: &crate::x86::vector_policy::X86VectorPolicy,
) -> bool {
    if !is_lanewise(name) {
        return false;
    }
    let value = c.operation(op).results()[0];
    if !matches!(&c.value(value).ty, Type::Llvm(text) if text.starts_with('<')) {
        return false;
    }
    if is_mask_compare(c, op, name) {
        return false;
    }
    let ty = matchers::value_type(c, value);
    matches!(ty,LlvmType::Vector{scalable,..} if scalable || policy.type_action(&ty)!=TypeAction::Legal)
}

/// Intrinsics that apply to each lane on its own (LangRef's "element-wise").
const ELEMENTWISE: [&str; 59] = [
    "acos",
    "arithmetic.fence",
    "asin",
    "atan",
    "atan2",
    "cosh",
    "sinh",
    "tanh",
    "abs",
    "bitreverse",
    "bswap",
    "canonicalize",
    "ceil",
    "copysign",
    "cos",
    "ctlz",
    "ctpop",
    "cttz",
    "exp",
    "exp10",
    "exp2",
    "fabs",
    "floor",
    "fma",
    "fmuladd",
    "fptosi.sat",
    "fptoui.sat",
    "fshl",
    "fshr",
    "is.fpclass",
    "ldexp",
    "llrint",
    "llround",
    "log",
    "log10",
    "log2",
    "lrint",
    "lround",
    "maximum",
    "maximumnum",
    "maxnum",
    "minimum",
    "minimumnum",
    "minnum",
    "nearbyint",
    "pow",
    "powi",
    "rint",
    "round",
    "roundeven",
    "sadd.sat",
    "sin",
    "smax",
    "smin",
    "sqrt",
    "sshl.sat",
    "ssub.sat",
    "tan",
    "trunc",
];
const ELEMENTWISE_SATURATING: [&str; 4] = ["uadd.sat", "ushl.sat", "usub.sat", "umax"];

/// The scalar intrinsic one lane of the element-wise vector intrinsic `name` calls: each vector
/// type in its name becomes its element type, as `llvm.fmuladd.v4f64` becomes `llvm.fmuladd.f64`.
pub fn lane_intrinsic(name: &str) -> Option<String> {
    for stem in ELEMENTWISE
        .iter()
        .chain(ELEMENTWISE_SATURATING.iter())
        .chain(["umin"].iter())
    {
        let prefix = format!("llvm.{stem}.");
        let Some(rest) = name.strip_prefix(&prefix) else {
            continue;
        };
        let suffixes: Vec<&str> = rest.split('.').collect();
        let lanes: Vec<Option<&str>> = suffixes
            .iter()
            .map(|s| {
                let digits = s.strip_prefix('v')?;
                let at = digits.find(|c: char| !c.is_ascii_digit())?;
                (at > 0).then(|| &digits[at..])
            })
            .collect();
        if lanes.iter().all(Option::is_none) {
            return None;
        }
        let parts: Vec<&str> = lanes
            .iter()
            .zip(&suffixes)
            .map(|(l, s)| l.unwrap_or(s))
            .collect();
        return Some(format!("{prefix}{}", parts.join(".")));
    }
    None
}

/// The vector inputs of an operation (a shuffle's mask is not vector data).
fn inputs(cx: &RewriteContext<'_, ()>, operation: OperationId) -> Vec<ValueId> {
    let mut data = matchers::data_inputs(cx.context, operation);
    if cx.context.opcode(operation) == GenericOp::ShuffleVector.id() {
        data.truncate(2);
    }
    data
}

fn data_results(cx: &RewriteContext<'_, ()>, operation: OperationId) -> Vec<ValueId> {
    cx.context
        .operation(operation)
        .results()
        .iter()
        .copied()
        .filter(|&r| cx.context.value(r).ty != Type::State)
        .collect()
}

fn vector_type(cx: &RewriteContext<'_, ()>, value: ValueId) -> Option<LlvmType> {
    if cx.context.value(value).ty == Type::State {
        return None;
    }
    let ty = cx.value_type(value);
    matches!(ty, LlvmType::Vector { .. }).then_some(ty)
}

/// Whether `operation` goes lane by lane: the policy unrolls it, or one of its vector values has a
/// type that is scalarized. Constants take the form their users need.
pub fn rejects(
    policy: &dyn VectorPolicy,
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
) -> bool {
    if is_constant(cx, operation) {
        return false;
    }
    if policy.operation_action(cx, operation) == OperationAction::Unroll {
        return true;
    }
    data_results(cx, operation)
        .into_iter()
        .chain(inputs(cx, operation))
        .filter_map(|v| vector_type(cx, v))
        .any(|t| policy.type_action(&t) == TypeAction::Scalarize)
}

/// The state of the decisions for one graph (Python's `Context`).
pub struct Legalizer<'p> {
    pub policy: &'p dyn VectorPolicy,
    /// Operations that go lane by lane, and block arguments that become their lanes.
    pub unrolled: HashSet<OperationId>,
    pub lane_arguments: HashSet<ValueId>,
    /// Lane operations at a variable index that go through a stack slot.
    pub stacked: HashSet<OperationId>,
    /// Whether loads of one value read the state of the original load.
    pub parallel_loads: bool,
    /// Parts of a value in its own form, by (value, number, lanes).
    pub cache: HashMap<(ValueId, i64, bool), ValueId>,
    // Decoded GEP expressions for immutable vector constants in this graph.
    gep_lanes: HashMap<ValueId, GepLanes>,
    /// The states the operations made for an original operation, in order.
    pub states: HashMap<OperationId, Vec<ValueId>>,
    /// Lanes put together into a vector for a reader of pieces, by (value, first lane, lanes).
    pub built: HashMap<(ValueId, u64, u64), ValueId>,
    /// Chunks of lanes taken out of a piece for a reader, by (value, first lane, lanes, reader).
    pub chunks: HashMap<(ValueId, u64, u64, OperationId), ValueId>,
    /// The chunks and lanes of narrowed loads, by (value, first lane, type, load).
    pub narrowed_chunks: HashMap<(ValueId, u64, String, OperationId), ValueId>,
    /// Loads whose chunks extensions load on their own.
    pub narrowed: Vec<OperationId>,
    /// The parts an insert at a variable index loads back, by insert.
    pub stack_parts: HashMap<OperationId, Vec<ValueId>>,
    /// How often blocks run and which head loops (`block_weight`).
    pub loops: SharedLoopFacts,
}

impl<'p> Legalizer<'p> {
    pub fn new(policy: &'p dyn VectorPolicy) -> Self {
        Legalizer {
            policy,
            unrolled: HashSet::default(),
            lane_arguments: HashSet::default(),
            stacked: HashSet::default(),
            parallel_loads: true,
            cache: HashMap::default(),
            gep_lanes: HashMap::default(),
            states: HashMap::default(),
            built: HashMap::default(),
            chunks: HashMap::default(),
            narrowed_chunks: HashMap::default(),
            narrowed: Vec::new(),
            stack_parts: HashMap::default(),
            loops: SharedLoopFacts::default(),
        }
    }

    fn loop_facts<'a>(
        &'a self,
        cx: &RewriteContext<'_, ()>,
    ) -> std::cell::RefMut<'a, Option<LoopFacts>> {
        let mut facts = self.loops.borrow_mut();
        if facts.is_none() {
            let function = cx.function;
            let entry = function.entry(cx.context).expect("an entry block");
            let loops = crate::graph::loops::compute_loopinfo(
                entry,
                |b| cx.context.predecessors(b),
                |b| cx.context.successors(b),
            );
            let frequencies = crate::graph::block_frequency::compute_block_frequencies(
                &loops,
                &crate::mir::branch_probability::mir_branch_probabilities(
                    cx.context, function, &loops,
                ),
            );
            let mut result = LoopFacts {
                parents: loops.loops.iter().map(|l| l.parent).collect(),
                ..LoopFacts::default()
            };
            for &block in function.blocks(cx.context) {
                let weight = crate::regalloc::support::bounded_weight(&frequencies, block)
                    .round_ties_even()
                    .max(1.0);
                result.weights.insert(block, weight as u64);
                let Some(&id) = loops.node_to_loop.get(&block) else {
                    continue;
                };
                result.loop_of.insert(block, id);
                if loops.loops[id.0].depth > 0 && loops.header(id) == block {
                    result.headers.insert(block);
                }
            }
            *facts = Some(result);
        }
        facts
    }

    /// How often `block` runs, as a whole multiple of the entry, at least one: the static
    /// estimate of `mir::branch_probability`, which takes a loop to run some rounds.
    fn block_weight(&self, cx: &RewriteContext<'_, ()>, block: BlockId) -> u64 {
        self.loop_facts(cx)
            .as_ref()
            .and_then(|f| f.weights.get(&block).copied())
            .unwrap_or(1)
    }

    /// Whether `value` has a vector type the policy splits into pieces.
    pub fn split_type(&self, cx: &RewriteContext<'_, ()>, value: ValueId) -> bool {
        vector_type(cx, value).is_some_and(|t| {
            matches!(
                self.policy.type_action(&t),
                TypeAction::Split | TypeAction::Widen
            )
        })
    }

    /// A vector compare: its mask's users make its chunks.
    pub fn mask_compare(cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
        GenericOp::from_id(cx.context.opcode(operation))
            .is_some_and(|name| is_mask_compare(cx.context, operation, name))
    }

    /// Whether `value` is made as its lanes: a result of an unrolled operation or a block
    /// argument that becomes lanes.
    pub fn lanes(&self, cx: &RewriteContext<'_, ()>, value: ValueId) -> bool {
        match cx.context.value(value).owner {
            ValueProducer::Operation(o) => self.unrolled.contains(&o),
            ValueProducer::Block(_) => self.lane_arguments.contains(&value),
        }
    }

    fn must_unroll(&self, cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
        if rejects(self.policy, cx, operation) {
            return true;
        }
        let touches_split = data_results(cx, operation)
            .into_iter()
            .chain(inputs(cx, operation))
            .any(|v| self.split_type(cx, v));
        touches_split
            && !Self::mask_compare(cx, operation)
            && self.problem(cx, operation, false).is_some()
    }

    /// Why `operation` cannot be rewritten lane by lane (`lanes`) or on the pieces of its
    /// vectors; none where it can. (The pieces of masked memory and bitcasts are the policy's.)
    pub fn problem(
        &self,
        cx: &RewriteContext<'_, ()>,
        operation: OperationId,
        lanes: bool,
    ) -> Option<String> {
        let name = GenericOp::from_id(cx.context.opcode(operation))?;
        match name {
            GenericOp::Load | GenericOp::Store => {
                // A volatile access splits as llc's does: each piece volatile, each byte accessed
                // once, in order (`parallel_load`).
                let whole = match matchers::generic(cx.context, operation) {
                    crate::mir::generic::GenericProps::Load(r) => {
                        r.ordering.is_some() || r.elementwise
                    }
                    crate::mir::generic::GenericProps::Store(r) => r.ordering.is_some(),
                    _ => return None,
                };
                if whole {
                    return Some("Cannot split atomic vector memory".into());
                }
            }
            GenericOp::ExtractElement | GenericOp::InsertElement => {
                let data = matchers::data_inputs(cx.context, operation);
                if matchers::int_constant(cx.context, *data.last().unwrap()).is_none() {
                    if !self.stacked.contains(&operation) {
                        return Some("Vector indices must be constant".into());
                    }
                    if let Some(LlvmType::Vector { element, .. }) = vector_type(cx, data[0])
                        && matches!(*element, LlvmType::Integer(bits) if bits % 8 != 0)
                    {
                        return Some(
                            "Cannot index lanes narrower than a byte at a variable index".into(),
                        );
                    }
                }
            }
            GenericOp::ShuffleVector => {}
            op if (lanes && (is_lanewise(op) || op == GenericOp::Gep))
                || (!lanes && self.piece_rewritable(cx, operation))
                || op == GenericOp::Scatter => {}
            GenericOp::Gather if lanes => return Some("Cannot unroll a gather".into()),
            GenericOp::BuiltinCall if lanes => {
                let target = cx.callee_name(operation).unwrap_or_default();
                let args = cx.call_arguments(operation);
                if target.starts_with("llvm.vector.reduce.") {
                    let kind = target.split('.').nth(3).unwrap_or("");
                    let supported = [
                        "add", "mul", "and", "or", "xor", "smax", "smin", "umax", "umin",
                    ]
                    .contains(&kind);
                    if !supported || args.len() != 1 {
                        return Some(format!("Cannot scalarize vector reduction {target}"));
                    }
                } else if lane_intrinsic(&target).is_some() {
                    let result = vector_type(cx, cx.result(operation));
                    let variadic = matchers::call_view(cx.context, operation).is_some_and(|v| {
                        match v.function_type {
                            Type::Llvm(text) => matches!(
                                LlvmType::from_mir_text(text),
                                LlvmType::Function { variadic: true, .. }
                            ),
                            _ => false,
                        }
                    });
                    let bad_lanes =
                        |t: &LlvmType, r: &LlvmType| lanes_of_vector(t) != lanes_of_vector(r);
                    match result {
                        Some(r)
                            if !variadic
                                && !args
                                    .iter()
                                    .filter_map(|&a| vector_type(cx, a))
                                    .any(|t| bad_lanes(&t, &r)) => {}
                        _ => {
                            return Some(format!("Invalid element-wise vector intrinsic {target}"));
                        }
                    }
                } else {
                    return Some(format!("Cannot scalarize vector call {target}"));
                }
            }
            other => {
                return Some(format!(
                    "Cannot legalize vector operation {}",
                    other.spelling()
                ));
            }
        }
        None
    }

    /// What can be rewritten on pieces.
    fn piece_rewritable(&self, cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
        let Some(name) = GenericOp::from_id(cx.context.opcode(operation)) else {
            return false;
        };
        match name {
            GenericOp::BuiltinCall => {
                let target = cx.callee_name(operation).unwrap_or_default();
                if target.starts_with("llvm.masked.load.")
                    || target.starts_with("llvm.masked.store.")
                {
                    return true;
                }
                if target.starts_with("llvm.vector.reduce.") {
                    let kind = target.split('.').nth(3).unwrap_or("");
                    return [
                        "add", "mul", "and", "or", "xor", "smax", "smin", "umax", "umin",
                    ]
                    .contains(&kind);
                }
                lane_intrinsic(&target).is_some()
            }
            GenericOp::Bitcast => {
                let source = cx.value_type(matchers::data_inputs(cx.context, operation)[0]);
                let result = cx.value_type(cx.result(operation));
                if !(matches!(source, LlvmType::Vector { .. })
                    && matches!(result, LlvmType::Vector { .. }))
                {
                    return false;
                }
                if lanes_of_vector(&source) == lanes_of_vector(&result) {
                    return true;
                }
                // Pieces of the same bytes cast one to one.
                let sizes = |t: &LlvmType| -> Vec<Option<u64>> {
                    self.policy
                        .pieces(t)
                        .iter()
                        .map(|p| t_store_size(cx, p))
                        .collect()
                };
                sizes(&source) == sizes(&result)
            }
            GenericOp::Load
            | GenericOp::Store
            | GenericOp::ExtractElement
            | GenericOp::InsertElement
            | GenericOp::ShuffleVector
            | GenericOp::Gather
            | GenericOp::Scatter => true,
            op => {
                is_lanewise(op)
                    && !matches!(op, GenericOp::Icmp | GenericOp::Fcmp | GenericOp::Select)
            }
        }
    }

    /// Whether `operation` is rewritten: it goes lane by lane, touches a vector that splits, or
    /// extracts a lane that is made on its own.
    pub fn affected(&self, cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
        if self.unrolled.contains(&operation) || self.stacked.contains(&operation) {
            return true;
        }
        if is_constant(cx, operation) || Self::mask_compare(cx, operation) {
            return false;
        }
        if self.policy.narrow_lanes(cx, operation).is_some() {
            return true;
        }
        if cx.context.opcode(operation) == GenericOp::ExtractElement.id()
            && self.lanes(cx, matchers::data_inputs(cx.context, operation)[0])
        {
            return true;
        }
        data_results(cx, operation)
            .into_iter()
            .chain(inputs(cx, operation))
            .any(|v| self.split_type(cx, v))
    }

    fn lane_count(cx: &RewriteContext<'_, ()>, operation: OperationId) -> u64 {
        data_results(cx, operation)
            .into_iter()
            .chain(inputs(cx, operation))
            .filter_map(|v| vector_type(cx, v))
            .map(|t| lanes_of_vector(&t))
            .max()
            .unwrap_or(1)
    }

    fn piece_count(&self, cx: &RewriteContext<'_, ()>, operation: OperationId) -> u64 {
        data_results(cx, operation)
            .into_iter()
            .chain(inputs(cx, operation))
            .filter(|&v| self.split_type(cx, v))
            .filter_map(|v| vector_type(cx, v))
            .map(|t| self.policy.pieces(&t).len() as u64)
            .max()
            .unwrap_or(1)
    }

    fn constant_extract(cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
        cx.context.opcode(operation) == GenericOp::ExtractElement.id()
            && matchers::int_constant(cx.context, matchers::data_inputs(cx.context, operation)[1])
                .is_some()
    }

    /// What `operation` costs lane by lane: one operation per lane, but for shuffles and inserts,
    /// which only pass lanes on, and loads, which load the lanes their readers take.
    fn unrolled_cost(&self, cx: &RewriteContext<'_, ()>, operation: OperationId) -> u64 {
        if self.problem(cx, operation, true).is_some() {
            return INFINITE;
        }
        let lanes = Self::lane_count(cx, operation);
        if self.stacked.contains(&operation) {
            return 2 * lanes + 1;
        }
        let opcode = cx.context.opcode(operation);
        if opcode == GenericOp::ShuffleVector.id() || opcode == GenericOp::InsertElement.id() {
            return 0;
        }
        if opcode == GenericOp::Load.id() {
            let read: u64 = cx
                .context
                .value(cx.result(operation))
                .uses()
                .iter()
                .map(|&u| match cx.context.operand(u).owner {
                    crate::ir::OperandOwner::Operation(user) => {
                        if Self::constant_extract(cx, user) {
                            1
                        } else {
                            lanes
                        }
                    }
                    _ => lanes,
                })
                .sum();
            return lanes.min(read);
        }
        lanes
    }

    /// Which operations of a graph go lane by lane, and which block arguments become lanes: those
    /// the policy unrolls, and those that touch a split value but have no form for pieces, must.
    /// The others go lane by lane where that is cheaper than the inserts and extracts between the
    /// forms, by a partition of least cost with one operation per piece or per lane.
    pub fn decide(
        &mut self,
        cx: &RewriteContext<'_, ()>,
        component: &[OperationId],
        arguments: &[ValueId],
    ) {
        if !component.iter().any(|&op| self.must_unroll(cx, op)) {
            return;
        }
        enum Node {
            Operation(OperationId),
            Argument(ValueId),
        }
        let mut nodes: Vec<Node> = component
            .iter()
            .filter(|&&op| !Self::constant_extract(cx, op))
            .map(|&op| Node::Operation(op))
            .collect();
        nodes.extend(arguments.iter().map(|&a| Node::Argument(a)));
        let number = |producer: &Node| -> Option<usize> {
            nodes.iter().position(|n| match (n, producer) {
                (Node::Operation(a), Node::Operation(b)) => a == b,
                (Node::Argument(a), Node::Argument(b)) => a == b,
                _ => false,
            })
        };
        let blocks = cx.blocks();
        let abi = [blocks.first().copied(), blocks.last().copied()];
        let mut costs: Vec<(u64, u64)> = Vec::new();
        for node in &nodes {
            match node {
                Node::Operation(op) => {
                    let packed = if self.must_unroll(cx, *op) {
                        INFINITE
                    } else if self.stacked.contains(op) {
                        2 * self.piece_count(cx, *op) + 1
                    } else {
                        self.piece_count(cx, *op)
                    };
                    let block = cx.context.operation(*op).block.expect("a placed operation");
                    let weight = self.block_weight(cx, block);
                    costs.push((
                        weighted(packed, weight),
                        weighted(self.unrolled_cost(cx, *op), weight),
                    ));
                }
                Node::Argument(a) => {
                    let ValueProducer::Block(b) = cx.context.value(*a).owner else {
                        unreachable!()
                    };
                    let ty = cx.value_type(*a);
                    if !abi.contains(&Some(b))
                        && self.policy.type_action(&ty) == TypeAction::Scalarize
                    {
                        costs.push((INFINITE, 0));
                    } else {
                        costs.push((0, if abi.contains(&Some(b)) { INFINITE } else { 0 }));
                    }
                }
            }
        }
        let mut pairs: Vec<(usize, usize, u64)> = Vec::new();
        for (n, node) in nodes.iter().enumerate() {
            // A conversion runs where the reader is: an operation's block, or for a block
            // argument, the end of each block that passes it. An argument of a loop's exit taken
            // apart into lanes would take them apart on every round.
            let reads: Vec<(ValueId, BlockId)> = match node {
                Node::Operation(op) => {
                    let block = cx.context.operation(*op).block.expect("a placed operation");
                    inputs(cx, *op).into_iter().map(|v| (v, block)).collect()
                }
                Node::Argument(a) => {
                    let ValueProducer::Block(b) = cx.context.value(*a).owner else {
                        unreachable!()
                    };
                    let index = cx.context.value(*a).number();
                    cx.context
                        .block(b)
                        .incoming()
                        .iter()
                        .map(|&e| {
                            (
                                matchers::operand_value(
                                    cx.context,
                                    cx.context.edge(e).operands()[index],
                                ),
                                cx.context.edge(e).source,
                            )
                        })
                        .collect()
                }
            };
            for (value, at) in reads {
                let Some(ty) = vector_type(cx, value) else {
                    continue;
                };
                let producer = match cx.context.value(value).owner {
                    ValueProducer::Operation(o) => Node::Operation(o),
                    ValueProducer::Block(_) => Node::Argument(value),
                };
                let Some(other) = number(&producer) else {
                    continue;
                };
                let (insert, extract) = if element_type_of(&ty) == LlvmType::Integer(1) {
                    (INFINITE, INFINITE)
                } else {
                    let (i, e) = self.policy.lane_costs(&ty);
                    (i * lanes_of_vector(&ty), e * lanes_of_vector(&ty))
                };
                // Read whole from lanes: an insert per lane; read as lanes from a whole vector:
                // an extract per lane.
                let weight = self.block_weight(cx, at);
                pairs.push((n, other, weighted(insert, weight)));
                pairs.push((other, n, weighted(extract, weight)));
            }
        }
        // A constant-index extract takes one lane out where what it reads stays whole.
        for &op in component {
            if !Self::constant_extract(cx, op) {
                continue;
            }
            let value = matchers::data_inputs(cx.context, op)[0];
            let Some(ty) = vector_type(cx, value) else {
                continue;
            };
            let producer = match cx.context.value(value).owner {
                ValueProducer::Operation(o) => Node::Operation(o),
                ValueProducer::Block(_) => Node::Argument(value),
            };
            if let Some(other) = number(&producer) {
                let (packed, unrolled) = costs[other];
                let block = cx.context.operation(op).block.expect("a placed operation");
                let extract = weighted(self.policy.lane_costs(&ty).1, self.block_weight(cx, block));
                costs[other] = (INFINITE.min(packed + extract), unrolled);
            }
        }
        let mut lanes = crate::graph::min_cut::second_side(&costs, &pairs);
        // The arguments of loop headers among `lanes` whose lanes of one kind exceed what the
        // policy lets a loop carry apart (`carried_lanes`). A counter (`counts_by_constant`)
        // counts as one lane, whatever it has.
        let crowded: Vec<usize> = {
            let facts = self.loop_facts(cx);
            let facts = facts.as_ref().expect("loop facts");
            // Python's list of tuples.
            #[allow(clippy::type_complexity)]
            let mut groups: Vec<((BlockId, bool), Vec<(usize, u64, LlvmType)>)> = Vec::new();
            for &n in &lanes {
                let Node::Argument(a) = &nodes[n] else {
                    continue;
                };
                let ValueProducer::Block(owner) = cx.context.value(*a).owner else {
                    continue;
                };
                if !facts.headers.contains(&owner) {
                    continue;
                }
                let ty = cx.value_type(*a);
                let carried = if counts_by_constant(cx, facts, *a) {
                    1
                } else {
                    lanes_of_vector(&ty)
                };
                let element = element_type_of(&ty);
                let key = (owner, is_floating(&element));
                match groups.iter_mut().find(|(k, _)| *k == key) {
                    Some((_, members)) => members.push((n, carried, element)),
                    None => groups.push((key, vec![(n, carried, element)])),
                }
            }
            let mut crowded = Vec::new();
            for (_, members) in groups {
                let carried: u64 = members.iter().map(|(_, carried, _)| carried).sum();
                if carried > self.policy.carried_lanes(&members[0].2) {
                    crowded.extend(members.iter().map(|(n, _, _)| *n));
                }
            }
            crowded
        };
        if !crowded.is_empty() {
            // Weighted by frequency, lanes that a loop's operations take without a conversion
            // every round win easily; more of them than registers would be spilled every round
            // instead. Such loops keep their arguments whole when the type has a packed form.
            for n in crowded {
                if costs[n].0 < INFINITE {
                    costs[n] = (costs[n].0, INFINITE);
                }
            }
            lanes = crate::graph::min_cut::second_side(&costs, &pairs);
        }
        // An operation that can go neither way goes lane by lane, where the rewriting reports why
        // it cannot.
        lanes.extend(
            costs
                .iter()
                .enumerate()
                .filter(|(_, c)| c.0 >= INFINITE)
                .map(|(n, _)| n),
        );
        for n in lanes {
            match &nodes[n] {
                Node::Operation(op) => {
                    self.unrolled.insert(*op);
                }
                Node::Argument(a) => {
                    self.lane_arguments.insert(*a);
                }
            }
        }
    }
}

pub fn t_store_size(cx: &RewriteContext<'_, ()>, ty: &LlvmType) -> Option<u64> {
    ty.to_llvm()
        .and_then(|t| cx.layout.store_size(&t.types, t.get()).ok())
}

fn gcd(a: i64, b: i64) -> i64 {
    if b == 0 { a } else { gcd(b, a % b) }
}

/// A constant in front of `anchor`.
pub fn constant(cx: Cx<'_, '_>, _anchor: OperationId, constant: Const) -> ValueId {
    crate::isel::generic_build::build_constant(cx.context, cx.function, &constant)
}

/// An integer constant of `bits` bits in front of `anchor`.
pub fn integer(cx: Cx<'_, '_>, anchor: OperationId, value: i128, bits: u32) -> ValueId {
    constant(
        cx,
        anchor,
        Const::Int(LlvmType::Integer(bits), BigInt::from(value)),
    )
}

impl Legalizer<'_> {
    /// A piece of `anchor` of any opcode, a call included, in `anchor`'s block with a record that
    /// is a piece of `anchor`'s; one that threads a state records the state it makes for `anchor`
    /// (Python's `build_values()` and `_record_split_state()`, which its sites spell out).
    #[allow(clippy::too_many_arguments)]
    pub fn emit(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        op: GenericOp,
        ty: &LlvmType,
        inputs: &[ValueId],
        state: Option<ValueId>,
        align: Option<i64>,
        fields: Fields,
    ) -> OperationId {
        let mut fields = fields;
        if let Some(align) = align {
            fields = fields.align(align);
        }
        if align.is_some() {
            fields = fields.volatile(false);
        }
        let properties =
            crate::isel::generic_build::anchored_properties(cx.context, op, anchor, fields)
                .expect("a well-formed record");
        let block = cx.block_of(anchor);
        let mut operands = inputs.to_vec();
        operands.extend(state);
        let operation = build(cx.context, block, op, &operands, properties);
        if *ty != LlvmType::Void {
            cx.context.add_result(operation, ty.result_type());
        }
        if state.is_some() {
            cx.context.add_result(operation, Type::State);
        }
        crate::isel::calls::specialize_call(cx.context, cx.data.as_ref(), operation)
            .expect("a call");
        if state.is_some() {
            let outgoing = crate::mir::state::state_result(cx.context, operation);
            self.record_split_state(anchor, outgoing);
        }
        operation
    }

    /// Track a stateful piece of `anchor` for the next piece and the final state join (Python's
    /// `_record_split_state()`).
    pub fn record_split_state(&mut self, anchor: OperationId, outgoing: ValueId) {
        self.states.entry(anchor).or_default().push(outgoing);
    }

    /// The value of a piece of `anchor` (see [`Self::emit`]), or what it simplifies to (Python's
    /// `build_value()`); one that threads a state is built as asked.
    #[allow(clippy::too_many_arguments)]
    pub fn value(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        op: GenericOp,
        ty: &LlvmType,
        inputs: &[ValueId],
        state: Option<ValueId>,
        fields: Fields,
    ) -> ValueId {
        if state.is_some() {
            let operation = self.emit(cx, anchor, op, ty, inputs, state, None, fields);
            return cx.result(operation);
        }
        let properties =
            crate::isel::generic_build::anchored_properties(cx.context, op, anchor, fields)
                .expect("a well-formed record");
        let block = cx.block_of(anchor);
        if crate::isel::rewrite::builder::call_record(op) {
            let operation = build(cx.context, block, op, inputs, properties);
            let result = cx.context.add_result(operation, ty.result_type());
            crate::isel::calls::specialize_call(cx.context, cx.data.as_ref(), operation)
                .expect("a call");
            return result;
        }
        cx.build_value(block, op, ty, inputs, properties)
    }

    /// `base` plus `offset` bytes.
    pub fn address(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        base: ValueId,
        offset: i64,
    ) -> ValueId {
        if offset == 0 {
            return base;
        }
        let ty = cx.value_type(base);
        let LlvmType::Pointer { address_space } = ty else {
            panic!("a pointer")
        };
        let bits = cx.layout.index_size_bits(address_space).unwrap_or(64) as u32;
        let index = integer(cx, anchor, i128::from(offset), bits);
        cx.build_value(
            cx.block_of(anchor),
            GenericOp::PtrAdd,
            &ty,
            &[base, index],
            piece_properties(cx.context, GenericOp::PtrAdd, anchor, Fields::new())
                .expect("a piece record"),
        )
    }

    /// The alignment of the access `offset` bytes into the memory of `operation`.
    pub fn alignment(
        &self,
        cx: &RewriteContext<'_, ()>,
        operation: OperationId,
        offset: i64,
    ) -> i64 {
        let mut align = match matchers::generic(cx.context, operation) {
            crate::mir::generic::GenericProps::Load(r) => r.align,
            crate::mir::generic::GenericProps::Store(r) => r.align,
            _ => 0,
        };
        if align == 0 {
            let value = if cx.context.opcode(operation) == GenericOp::Load.id() {
                cx.result(operation)
            } else {
                matchers::data_inputs(cx.context, operation)[0]
            };
            let llvm = cx.value_type(value).to_llvm().expect("a sized type");
            align = cx
                .layout
                .abi_alignment(&llvm.types, llvm.get())
                .expect("an alignment") as i64;
        }
        gcd(align, offset)
    }

    /// Whether the pieces of load `operation` take its incoming state each, rather than forming a
    /// chain: not for a volatile one.
    fn parallel_load(&self, cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
        self.parallel_loads
            && !matches!(
                matchers::generic(cx.context, operation),
                crate::mir::generic::GenericProps::Load(r) if r.volatile
            )
    }

    /// The state a load of `operation` reads: that of the original load, or the previous part's
    /// where loads are not in parallel.
    pub fn load_state(
        &self,
        cx: &RewriteContext<'_, ()>,
        operation: OperationId,
    ) -> Option<ValueId> {
        if !self.parallel_load(cx, operation)
            && let Some(previous) = self.states.get(&operation).and_then(|s| s.last())
        {
            return Some(*previous);
        }
        crate::mir::state::optional_input_state(cx.context, operation)
    }

    /// A shuffle of `a` and `b` (of one type) by `indices`, none undefined.
    pub fn shuffle_of(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        a: ValueId,
        b: ValueId,
        indices: &[Option<u64>],
    ) -> ValueId {
        let ty = cx.value_type(a);
        let element = element_type_of(&ty);
        let lanes: Vec<String> = indices
            .iter()
            .map(|i| i.map_or("i32 undef".to_string(), |i| format!("i32 {i}")))
            .collect();
        let mask_type = LlvmType::Vector {
            count: indices.len() as u64,
            scalable: false,
            element: Box::new(LlvmType::Integer(32)),
        };
        let mask = constant(
            cx,
            anchor,
            Const::Text(mask_type, format!("<{}>", lanes.join(", "))),
        );
        let result = LlvmType::Vector {
            count: indices.len() as u64,
            scalable: false,
            element: Box::new(element),
        };
        cx.build_value(
            cx.block_of(anchor),
            GenericOp::ShuffleVector,
            &result,
            &[a, b, mask],
            piece_properties(cx.context, GenericOp::ShuffleVector, anchor, Fields::new())
                .expect("a piece record"),
        )
    }

    /// The lane counts `lanes` lanes of a widened piece are loaded or stored in, so as to touch
    /// no byte past them: the widest legal vectors that fit, single lanes for the rest.
    pub fn sub_parts(&self, element: &LlvmType, mut lanes: u64) -> Vec<u64> {
        let mut counts = Vec::new();
        while lanes > 0 {
            let mut count = 1u64 << (63 - lanes.leading_zeros());
            while count > 1 && {
                let ty = LlvmType::Vector {
                    count,
                    scalable: false,
                    element: Box::new(element.clone()),
                };
                self.policy.type_action(&ty) != TypeAction::Legal
            } {
                count /= 2;
            }
            counts.push(count);
            lanes -= count;
        }
        counts
    }

    /// A part of type `part_type` loaded from `base` plus `offset`, `base` aligned to `align`:
    /// whole, or for a widened piece with padding after its first `lanes` lanes only those, put
    /// together (LLVM's `GenWidenVectorLoads()`).
    #[allow(clippy::too_many_arguments)]
    pub fn load_part(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        base: ValueId,
        offset: i64,
        part_type: &LlvmType,
        lanes: u64,
        state: Option<ValueId>,
        align: i64,
    ) -> ValueId {
        let whole = match part_type {
            LlvmType::Vector { count, .. } => lanes >= *count,
            _ => true,
        };
        if whole {
            let address = self.address(cx, anchor, base, offset);
            let state = state.or_else(|| self.load_state(cx, anchor));
            let block = cx.block_of(anchor);
            let properties = piece_properties(
                cx.context,
                GenericOp::Load,
                anchor,
                Fields::new().align(gcd(align, offset)),
            )
            .expect("a piece record");
            let load = match state {
                None => cx.build_value(block, GenericOp::Load, part_type, &[address], properties),
                Some(state) => {
                    let [value, outgoing] = crate::isel::generic_build::build_values(
                        cx.context,
                        block,
                        GenericOp::Load,
                        [part_type.result_type(), Type::State],
                        &[address, state],
                        properties,
                    )[..] else {
                        unreachable!("a value and a state")
                    };
                    self.record_split_state(anchor, outgoing);
                    value
                }
            };
            return load;
        }
        let element = element_type_of(part_type);
        let size = t_store_size(cx, &element).expect("a sized element") as i64;
        let width = lanes_of_vector(part_type);
        let mut result: Option<ValueId> = None;
        let mut first = 0u64;
        for count in self.sub_parts(&element, lanes) {
            let ty = if count == 1 {
                element.clone()
            } else {
                LlvmType::Vector {
                    count,
                    scalable: false,
                    element: Box::new(element.clone()),
                }
            };
            let at = offset + first as i64 * size;
            let address = self.address(cx, anchor, base, at);
            let load_state = state.or_else(|| self.load_state(cx, anchor));
            let block = cx.block_of(anchor);
            let properties = piece_properties(
                cx.context,
                GenericOp::Load,
                anchor,
                Fields::new().align(gcd(align, at)),
            )
            .expect("a piece record");
            let load = match load_state {
                None => cx.build_value(block, GenericOp::Load, &ty, &[address], properties),
                Some(state) => {
                    let [value, outgoing] = crate::isel::generic_build::build_values(
                        cx.context,
                        block,
                        GenericOp::Load,
                        [(&ty).result_type(), Type::State],
                        &[address, state],
                        properties,
                    )[..] else {
                        unreachable!("a value and a state")
                    };
                    self.record_split_state(anchor, outgoing);
                    value
                }
            };
            let loaded = load;
            if count == 1 {
                let base_value = match result {
                    Some(r) => r,
                    None => constant(cx, anchor, Const::Poison(part_type.clone())),
                };
                let position = integer(cx, anchor, i128::from(first), 32);
                result = Some(
                    cx.build_value(
                        cx.block_of(anchor),
                        GenericOp::InsertElement,
                        part_type,
                        &[base_value, loaded, position],
                        piece_properties(
                            cx.context,
                            GenericOp::InsertElement,
                            anchor,
                            Fields::new(),
                        )
                        .expect("a piece record"),
                    ),
                );
            } else {
                // Twice the lanes at a time: no target widens a part of a small register to a
                // large one at once.
                let mut wide = loaded;
                let mut now = count;
                while now < width {
                    now = width.min(2 * now);
                    let wide_type = cx.value_type(wide);
                    let poison = constant(cx, anchor, Const::Poison(wide_type));
                    let indices: Vec<Option<u64>> =
                        (0..now).map(|i| (i < count).then_some(i)).collect();
                    wide = self.shuffle_of(cx, anchor, wide, poison, &indices);
                }
                result = Some(match result {
                    None => wide,
                    Some(r) => {
                        let merged: Vec<Option<u64>> = (0..width)
                            .map(|i| match i {
                                i if i < first => Some(i),
                                i if i < first + count => Some(width + i - first),
                                _ => None,
                            })
                            .collect();
                        self.shuffle_of(cx, anchor, r, wide, &merged)
                    }
                });
            }
            first += count;
        }
        result.expect("a loaded part")
    }

    /// Store `part` to `base` plus `offset`, `base` aligned to `align`: whole, or for a widened
    /// piece with padding after its first `lanes` lanes only those (LLVM's
    /// `GenWidenVectorStores()`). The state after.
    #[allow(clippy::too_many_arguments)]
    pub fn store_part(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        part: ValueId,
        base: ValueId,
        offset: i64,
        lanes: u64,
        state: ValueId,
        align: i64,
    ) -> ValueId {
        let part_type = cx.value_type(part);
        let mut accesses: Vec<(ValueId, i64)> = Vec::new();
        match &part_type {
            LlvmType::Vector { count, .. } if lanes < *count => {
                let element = element_type_of(&part_type);
                let mut first = 0u64;
                for count in self.sub_parts(&element, lanes) {
                    let value = if count == 1 {
                        let position = integer(cx, anchor, i128::from(first), 32);
                        cx.build_value(
                            cx.block_of(anchor),
                            GenericOp::ExtractElement,
                            &element,
                            &[part, position],
                            piece_properties(
                                cx.context,
                                GenericOp::ExtractElement,
                                anchor,
                                Fields::new(),
                            )
                            .expect("a piece record"),
                        )
                    } else {
                        let poison = constant(cx, anchor, Const::Poison(part_type.clone()));
                        let indices: Vec<Option<u64>> = (first..first + count).map(Some).collect();
                        self.shuffle_of(cx, anchor, part, poison, &indices)
                    };
                    accesses.push((
                        value,
                        first as i64 * t_store_size(cx, &element).expect("a sized element") as i64,
                    ));
                    first += count;
                }
            }
            _ => accesses.push((part, 0)),
        }
        let mut state = state;
        for (value, at) in accesses {
            let address = self.address(cx, anchor, base, offset + at);
            let block = cx.block_of(anchor);
            let properties = piece_properties(
                cx.context,
                GenericOp::Store,
                anchor,
                Fields::new().align(gcd(align, offset + at)),
            )
            .expect("a piece record");
            let store_state = crate::isel::generic_build::build_values(
                cx.context,
                block,
                GenericOp::Store,
                [Type::State],
                &[value, address, state],
                properties,
            )[0];
            self.record_split_state(anchor, store_state);
            state = store_state;
        }
        state
    }
}

// ---- Parts: lanes and pieces ----

fn vector_of(count: u64, element: &LlvmType) -> LlvmType {
    LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(element.clone()),
    }
}

fn zero_of(ty: &LlvmType) -> Const {
    match ty {
        LlvmType::Vector { .. } => Const::Text(ty.clone(), "zeroinitializer".into()),
        LlvmType::Pointer { .. } => Const::Null(ty.clone()),
        LlvmType::Half | LlvmType::BFloat | LlvmType::Float | LlvmType::Double => {
            Const::Float(ty.clone(), "0x0p+0".into())
        }
        _ => Const::Int(ty.clone(), BigInt::from(0)),
    }
}

/// Lane `number` of the vector constant `value` (a lane past the last, padding of a widened piece,
/// is the last lane again, which keeps a splat a splat).
pub fn constant_lane(cx: &RewriteContext<'_, ()>, value: ValueId, number: u64) -> Const {
    read_constant_lane(cx, value, number, None)
}

fn read_constant_lane(
    cx: &RewriteContext<'_, ()>,
    value: ValueId,
    number: u64,
    geps: Option<&mut HashMap<ValueId, GepLanes>>,
) -> Const {
    let ty = cx.value_type(value);
    let number = number.min(lanes_of_vector(&ty) - 1);
    let element = element_type_of(&ty);
    if matchers::is_undef_or_poison(cx.context, value) {
        return if matchers::matches(cx.context, value, &[GenericOp::Poison]) {
            Const::Poison(element)
        } else {
            Const::Undef(element)
        };
    }
    if matchers::is_zeroinitializer(cx.context, value) {
        return zero_of(&element);
    }
    let Some((_, text)) = matchers::vector_constant_lane(cx.context, value, number as usize) else {
        // A constant expression's lane is the expression of its operands' lanes.
        let op = matchers::defining_op(cx.context, value).expect("a constant");
        let GenericProps::LlvmSource(source) = matchers::generic(cx.context, op) else {
            value_error("Cannot take apart vector constant")
        };
        let Some(crate::mir::DataValue::String(text)) = source.attributes.get("constant") else {
            value_error("Cannot take apart vector constant")
        };
        let decode = || {
            GepLanes::decode(text.to_str().unwrap_or_default())
                .unwrap_or_else(|| value_error("Cannot take apart vector constant"))
        };
        let lane = match geps {
            Some(cache) => cache
                .entry(value)
                .or_insert_with(decode)
                .lane(number as usize),
            None => decode().lane(number as usize),
        };
        return Const::Text(element, lane.expect("Cannot take apart vector constant"));
    };
    super::constant_expr::operand_const(&element, &text).expect("a lane constant")
}

impl Legalizer<'_> {
    pub fn piece_types(&self, ty: &LlvmType) -> Vec<LlvmType> {
        self.policy.pieces(ty)
    }

    pub fn part_types(&self, ty: &LlvmType, lanes: bool) -> Vec<LlvmType> {
        if lanes {
            vec![element_type_of(ty); lanes_of_vector(ty) as usize]
        } else {
            self.piece_types(ty)
        }
    }

    /// Whether `value` is made in parts: lanes or pieces.
    pub fn split(&self, cx: &RewriteContext<'_, ()>, value: ValueId) -> bool {
        vector_type(cx, value).is_some() && (self.lanes(cx, value) || self.split_type(cx, value))
    }

    /// Where to put what is made from `value` for all of its readers: in front of the operation
    /// that defines it, or of its block's first.
    pub fn anchor(cx: &RewriteContext<'_, ()>, value: ValueId) -> OperationId {
        match cx.context.value(value).owner {
            ValueProducer::Operation(o) => o,
            ValueProducer::Block(b) => cx.context.block(b).operations()[0],
        }
    }

    /// Lanes `start` to `start + count` of `value`, which is made as lanes, put together into a
    /// vector with `insertelement`.
    pub fn reassemble(
        &mut self,
        cx: Cx<'_, '_>,
        value: ValueId,
        start: u64,
        count: u64,
    ) -> ValueId {
        if let Some(&built) = self.built.get(&(value, start, count)) {
            return built;
        }
        let ty = cx.value_type(value);
        let anchor = Self::anchor(cx, value);
        let part = vector_of(count, &element_type_of(&ty));
        let mut result = constant(cx, anchor, Const::Poison(part.clone()));
        for number in 0..count {
            let lane = self.piece(cx, value, (start + number) as i64, true);
            let position = integer(cx, anchor, i128::from(number), 32);
            result = cx.build_value(
                cx.block_of(anchor),
                GenericOp::InsertElement,
                &part,
                &[result, lane, position],
                piece_properties(cx.context, GenericOp::InsertElement, anchor, Fields::new())
                    .expect("a piece record"),
            );
        }
        self.built.insert((value, start, count), result);
        result
    }

    /// Piece `number` of `value` for an operation on pieces: its own piece, or, for a value made
    /// as lanes, its lanes put together.
    pub fn get_piece(&mut self, cx: Cx<'_, '_>, value: ValueId, number: i64) -> ValueId {
        let Some(ty) = vector_type(cx, value) else {
            return value;
        };
        if !self.lanes(cx, value) {
            return self.piece(cx, value, number, false);
        }
        let parts = self.piece_types(&ty);
        if number < 0 || number as usize >= parts.len() {
            let anchor = Self::anchor(cx, value);
            return constant(cx, anchor, Const::Poison(element_type_of(&ty)));
        }
        let start: u64 = parts[..number as usize].iter().map(lanes_if_vector).sum();
        let count = lanes_if_vector(&parts[number as usize]);
        self.reassemble(cx, value, start, count)
    }

    /// Lane `number` of `value` for an operation that goes lane by lane, in front of `anchor`: the
    /// lane itself where the value is made as lanes or is a constant, else taken out of its piece.
    pub fn get_lane(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        value: ValueId,
        number: i64,
    ) -> ValueId {
        let Some(ty) = vector_type(cx, value) else {
            return value;
        };
        let constant_value =
            matchers::defining_op(cx.context, value).is_some_and(|o| is_constant(cx, o));
        if self.lanes(cx, value) || constant_value {
            return self.piece(cx, value, number, true);
        }
        if number < 0 || number as u64 >= lanes_of_vector(&ty) {
            return constant(cx, anchor, Const::Poison(element_type_of(&ty)));
        }
        self.extract(cx, anchor, value, number as u64)
    }

    /// The piece of `value` that holds lane `number` and the lane's index in it.
    pub fn lane(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        value: ValueId,
        number: u64,
    ) -> (ValueId, u64) {
        let ty = cx.value_type(value);
        let parts = self.piece_types(&ty);
        let total: u64 = parts.iter().map(lanes_if_vector).sum();
        if number >= total {
            return (constant(cx, anchor, Const::Poison(parts[0].clone())), 0);
        }
        let mut number = number;
        for (index, part) in parts.iter().enumerate() {
            let count = lanes_of_vector(part);
            if number < count {
                return (self.get_piece(cx, value, index as i64), number);
            }
            number -= count;
        }
        unreachable!("Invalid vector lane")
    }

    /// Whether every use of `value` extracts a constant lane.
    fn only_extracted(cx: &RewriteContext<'_, ()>, value: ValueId) -> bool {
        let uses = cx.context.value(value).uses();
        !uses.is_empty()
            && uses.iter().all(|&u| match cx.context.operand(u).owner {
                crate::ir::OperandOwner::Operation(user) => {
                    cx.context.opcode(user) == GenericOp::ExtractElement.id()
                        && cx.context.operation(user).operands()[0] == u
                        && matchers::int_constant(
                            cx.context,
                            matchers::data_inputs(cx.context, user)[1],
                        )
                        .is_some()
                }
                _ => false,
            })
    }

    /// Lane `number` of `value`, which is made as pieces, taken out of the piece that holds it in
    /// front of `anchor`.
    pub fn extract(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        value: ValueId,
        number: u64,
    ) -> ValueId {
        let ty = cx.value_type(value);
        if self.split_type(cx, value)
            && let ValueProducer::Operation(owner) = cx.context.value(value).owner
            && cx.context.opcode(owner) == GenericOp::Load.id()
            && Self::only_extracted(cx, value)
        {
            // A split load whose lanes are only extracted loads them one by one, as unrolling would.
            let element = element_type_of(&ty);
            if number >= lanes_of_vector(&ty) {
                return constant(cx, anchor, Const::Poison(element));
            }
            let key = (value, -1 - number as i64, true);
            if !self.cache.contains_key(&key) {
                let offset =
                    number as i64 * t_store_size(cx, &element).expect("a sized element") as i64;
                let base = matchers::data_inputs(cx.context, owner)[0];
                let address = self.address(cx, owner, base, offset);
                let state = self.load_state(cx, owner);
                let align = self.alignment(cx, owner, offset);
                let block = cx.block_of(owner);
                let properties = piece_properties(
                    cx.context,
                    GenericOp::Load,
                    owner,
                    Fields::new().align(align),
                )
                .expect("a piece record");
                let load = match state {
                    None => {
                        cx.build_value(block, GenericOp::Load, &element, &[address], properties)
                    }
                    Some(state) => {
                        let [value, outgoing] = crate::isel::generic_build::build_values(
                            cx.context,
                            block,
                            GenericOp::Load,
                            [(&element).result_type(), Type::State],
                            &[address, state],
                            properties,
                        )[..] else {
                            unreachable!("a value and a state")
                        };
                        self.record_split_state(owner, outgoing);
                        value
                    }
                };
                let loaded = load;
                self.cache.insert(key, loaded);
            }
            return self.cache[&key];
        }
        let (piece, index) = self.lane(cx, anchor, value, number);
        let piece_type = cx.value_type(piece);
        let position = integer(cx, anchor, i128::from(index), 32);
        cx.build_value(
            cx.block_of(anchor),
            GenericOp::ExtractElement,
            element_type_of(&piece_type),
            &[piece, position],
            piece_properties(cx.context, GenericOp::ExtractElement, anchor, Fields::new())
                .expect("a piece record"),
        )
    }

    /// `parts`, all of one type, one after the other in a vector.
    pub fn concat(&mut self, cx: Cx<'_, '_>, anchor: OperationId, parts: Vec<ValueId>) -> ValueId {
        let mut parts = parts;
        while parts.len() > 1 {
            let mut joined = Vec::new();
            for pair in parts.chunks(2) {
                let (a, b) = (pair[0], pair[1]);
                let ty = cx.value_type(a);
                let lanes = 2 * lanes_of_vector(&ty);
                let indices: Vec<Option<u64>> = (0..lanes).map(Some).collect();
                joined.push(self.shuffle_of(cx, anchor, a, b, &indices));
            }
            parts = joined;
        }
        parts[0]
    }

    /// Lanes `start` to `start + lanes` of `value`, which lie in one of its pieces: that piece, or
    /// a shuffle that moves them to the bottom; for a value made as lanes, those lanes put
    /// together.
    pub fn subvector(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        value: ValueId,
        start: u64,
        lanes: u64,
    ) -> ValueId {
        let ty = cx.value_type(value);
        let part = vector_of(lanes, &element_type_of(&ty));
        if matchers::is_zeroinitializer(cx.context, value) {
            return constant(cx, anchor, Const::Text(part, "zeroinitializer".into()));
        }
        if matchers::matches(cx.context, value, &[GenericOp::Constant]) {
            let element = element_type_of(&ty);
            let text: Vec<String> = (0..lanes)
                .map(|n| {
                    const_text(
                        &read_constant_lane(cx, value, start + n, Some(&mut self.gep_lanes)),
                        &element,
                    )
                })
                .collect();
            return constant(
                cx,
                anchor,
                Const::Text(part, format!("<{}>", text.join(", "))),
            );
        }
        if self.lanes(cx, value) {
            return self.reassemble(cx, value, start, lanes);
        }
        if narrowable_load(cx, value) && start + lanes <= lanes_of_vector(&ty) {
            return self.narrowed_load(cx, value, start, &part);
        }
        if let ValueProducer::Operation(owner) = cx.context.value(value).owner
            && Self::mask_compare(cx, owner)
        {
            // A compare's mask, made chunk by chunk where its extension reads it.
            let key = (value, -1 - (start * 1024 + lanes) as i64, false);
            if !self.cache.contains_key(&key) {
                let inputs = matchers::data_inputs(cx.context, owner);
                let a = self.subvector(cx, anchor, inputs[0], start, lanes);
                let b = self.subvector(cx, anchor, inputs[1], start, lanes);
                let name = GenericOp::from_id(cx.context.opcode(owner)).unwrap();
                let predicate = match matchers::generic(cx.context, owner) {
                    crate::mir::generic::GenericProps::Compare(c) => c.pred,
                    _ => unreachable!(),
                };
                let properties =
                    piece_properties(cx.context, name, anchor, Fields::new().pred(predicate))
                        .expect("a piece record");
                let result = cx.build_value(cx.block_of(anchor), name, &part, &[a, b], properties);
                self.cache.insert(key, result);
            }
            return self.cache[&key];
        }
        let (piece, index) = self.lane(cx, anchor, value, start);
        let piece_type = cx.value_type(piece);
        // A chunk may reach past the short last piece of a split vector into lanes that no piece
        // holds: those beyond the vector's end, which the chunk's widened reader leaves undefined.
        let available = lanes.min(lanes_of_vector(&piece_type) - index);
        assert!(
            available == lanes || start + available >= lanes_of_vector(&ty),
            "chunk crosses a piece"
        );
        if index == 0 && lanes == lanes_of_vector(&piece_type) {
            return piece;
        }
        if let Some(&chunk) = self.chunks.get(&(value, start, lanes, anchor)) {
            return chunk;
        }
        let mut mask: Vec<String> = (0..available)
            .map(|i| format!("i32 {}", index + i))
            .collect();
        mask.extend((available..lanes).map(|_| "i32 undef".to_string()));
        let mask_type = vector_of(lanes, &LlvmType::Integer(32));
        let poison = constant(cx, anchor, Const::Poison(piece_type));
        let mask = constant(
            cx,
            anchor,
            Const::Text(mask_type, format!("<{}>", mask.join(", "))),
        );
        let chunk = cx.build_value(
            cx.block_of(anchor),
            GenericOp::ShuffleVector,
            &part,
            &[piece, poison, mask],
            piece_properties(cx.context, GenericOp::ShuffleVector, anchor, Fields::new())
                .expect("a piece record"),
        );
        self.chunks.insert((value, start, lanes, anchor), chunk);
        chunk
    }
}

fn lanes_if_vector(ty: &LlvmType) -> u64 {
    match ty {
        LlvmType::Vector { count, .. } => *count,
        _ => 1,
    }
}

/// The text of a lane constant after its type.
pub fn const_text(constant: &Const, element: &LlvmType) -> String {
    let text = match constant {
        Const::Int(LlvmType::Integer(1), n) => (if *n == BigInt::from(0) {
            "false"
        } else {
            "true"
        })
        .to_string(),
        Const::Int(_, n) => n.to_string(),
        // A lane of a vector's text is spelled as LLVM prints it (`5.000000e-01`), not as a
        // `g.fconst` (`0x1p-1`).
        Const::Float(ty, t) => ty
            .to_llvm()
            .and_then(|llvm| {
                let bits = crate::llvm_text::floating::parse_value_literal(llvm.get(), t)?;
                crate::llvm_text::floating::format_floating_bits(llvm.get(), bits)
            })
            .unwrap_or_else(|| t.clone()),
        Const::Null(_) => "null".into(),
        Const::Undef(_) => "undef".into(),
        Const::Poison(_) => "poison".into(),
        Const::Text(_, t) => t.clone(),
        Const::Global(_, name) => format!("@{name}"),
    };
    format!("{} {text}", element.mir_text())
}

/// Whether `value` is a plain load that only extensions read, which their chunks and lanes load
/// on their own.
fn narrowable_load(cx: &RewriteContext<'_, ()>, value: ValueId) -> bool {
    let ValueProducer::Operation(owner) = cx.context.value(value).owner else {
        return false;
    };
    if cx.context.opcode(owner) != GenericOp::Load.id() {
        return false;
    }
    let simple = matches!(matchers::generic(cx.context, owner), crate::mir::generic::GenericProps::Load(r) if !r.volatile && r.ordering.is_none());
    let uses = cx.context.value(value).uses();
    simple
        && !uses.is_empty()
        && uses.iter().all(|&u| match cx.context.operand(u).owner {
            crate::ir::OperandOwner::Operation(user) => {
                cx.context.opcode(user) == GenericOp::Sext.id()
                    || cx.context.opcode(user) == GenericOp::Zext.id()
            }
            _ => false,
        })
}

impl Legalizer<'_> {
    /// Part `number` of `value`: a lane where `lanes` holds, else a piece. It is made from the
    /// operation that defines `value`, in front of it.
    pub fn piece(&mut self, cx: Cx<'_, '_>, value: ValueId, number: i64, lanes: bool) -> ValueId {
        let Some(ty) = vector_type(cx, value) else {
            assert_eq!(number, 0);
            return value;
        };
        if !lanes && !self.split(cx, value) {
            assert_eq!(number, 0);
            return value;
        }
        let key = (value, number, lanes);
        if let Some(&cached) = self.cache.get(&key) {
            return cached;
        }
        let ValueProducer::Operation(anchor) = cx.context.value(value).owner else {
            panic!("Block argument pieces must be precreated");
        };
        let parts = self.part_types(&ty, lanes);
        if number < 0 || number as usize >= parts.len() {
            assert!(lanes);
            return constant(cx, anchor, Const::Poison(element_type_of(&ty)));
        }
        let part_type = parts[number as usize].clone();
        let offset: i64 = parts[..number as usize]
            .iter()
            .map(|t| t_store_size(cx, t).expect("a sized part") as i64)
            .sum();
        let start: u64 = if lanes {
            number as u64
        } else {
            parts[..number as usize].iter().map(lanes_if_vector).sum()
        };
        let inputs = matchers::data_inputs(cx.context, anchor);
        let name = GenericOp::from_id(cx.context.opcode(anchor)).expect("a generic operation");
        let total = lanes_of_vector(&ty);
        let result: ValueId = if self.stacked.contains(&anchor) {
            let parts = self.stack_insert(cx, anchor, lanes);
            parts[number as usize]
        } else if matchers::is_zeroinitializer(cx.context, value) {
            constant(cx, anchor, zero_of(&part_type))
        } else if matchers::matches(cx.context, value, &[GenericOp::Constant]) {
            if lanes {
                let c = read_constant_lane(cx, value, start, Some(&mut self.gep_lanes));
                constant(cx, anchor, c)
            } else {
                let element = element_type_of(&part_type);
                let text: Vec<String> = (0..lanes_of_vector(&part_type))
                    .map(|n| {
                        const_text(
                            &read_constant_lane(cx, value, start + n, Some(&mut self.gep_lanes)),
                            &element,
                        )
                    })
                    .collect();
                constant(
                    cx,
                    anchor,
                    Const::Text(part_type.clone(), format!("<{}>", text.join(", "))),
                )
            }
        } else if matches!(name, GenericOp::Undef | GenericOp::Poison) {
            constant(
                cx,
                anchor,
                if name == GenericOp::Poison {
                    Const::Poison(part_type.clone())
                } else {
                    Const::Undef(part_type.clone())
                },
            )
        } else if !lanes
            && super::masked_memory::masked_kind(cx, anchor)
                == Some(super::masked_memory::MaskedKind::Load)
        {
            self.masked_part(cx, anchor, number as u64, &part_type, offset)
                .expect("a loaded piece")
        } else if name == GenericOp::Load {
            let align = self.alignment(cx, anchor, 0);
            self.load_part(
                cx,
                anchor,
                inputs[0],
                offset,
                &part_type,
                total - start,
                None,
                align,
            )
        } else if lanes && name == GenericOp::InsertElement {
            let index = index_of(cx, inputs[2]);
            if index >= total {
                constant(cx, anchor, Const::Poison(part_type.clone()))
            } else if number as u64 == index {
                inputs[1]
            } else {
                self.get_lane(cx, anchor, inputs[0], number)
            }
        } else if lanes && name == GenericOp::ShuffleVector {
            let mask = matchers::vector_mask(cx.context, value).expect("a constant mask");
            match mask[number as usize] {
                None => constant(cx, anchor, Const::Poison(part_type.clone())),
                Some(index) => {
                    let source_lanes = lanes_of_vector(&cx.value_type(inputs[0])) as usize;
                    self.get_lane(
                        cx,
                        anchor,
                        inputs[index / source_lanes],
                        (index % source_lanes) as i64,
                    )
                }
            }
        } else if lanes && name == GenericOp::Gep {
            let uniform: Vec<bool> = inputs
                .iter()
                .map(|&v| vector_type(cx, v).is_none())
                .collect();
            let scaled = if inputs.len() < 2 || uniform[1] {
                None
            } else {
                scaled_lanes(cx, anchor, inputs[1])
            };
            let lane_inputs: Vec<ValueId> = inputs
                .iter()
                .enumerate()
                .map(|(position, &v)| {
                    let v = match scaled {
                        Some(scaled) if position == 1 => scaled,
                        _ => v,
                    };
                    self.get_lane(cx, anchor, v, number)
                })
                .collect();
            self.gep(
                cx,
                anchor,
                &lane_inputs,
                &part_type,
                Some(&uniform),
                scaled.is_some(),
            )
        } else if lanes
            && name == GenericOp::BuiltinCall
            && lane_intrinsic(&cx.callee_name(anchor).unwrap_or_default()).is_some()
        {
            let lane_name = lane_intrinsic(&cx.callee_name(anchor).unwrap_or_default()).unwrap();
            self.lane_call(cx, anchor, &lane_name, &part_type, number)
        } else if lanes && name == GenericOp::Bitcast && regroups(cx, inputs[0], &ty) {
            self.bitcast_lane(cx, anchor, inputs[0], &ty, number as u64)
        } else if !lanes && name == GenericOp::ShuffleVector {
            let count = lanes_of_vector(&part_type);
            self.shuffle(cx, anchor, start..start + count)
        } else if !lanes && name == GenericOp::InsertElement {
            let count = lanes_of_vector(&part_type);
            let index = index_of(cx, inputs[2]);
            let source_piece = self.get_piece(cx, inputs[0], number);
            if start <= index && index < start + count {
                let position = integer(cx, anchor, i128::from(index - start), 32);
                cx.build_value(
                    cx.block_of(anchor),
                    name,
                    &part_type,
                    &[source_piece, inputs[1], position],
                    piece_properties(cx.context, name, anchor, Fields::new())
                        .expect("a piece record"),
                )
            } else {
                source_piece
            }
        } else if !lanes && name == GenericOp::Bitcast && regroups(cx, inputs[0], &ty) {
            let source_piece = self.get_piece(cx, inputs[0], number);
            cx.build_value(
                cx.block_of(anchor),
                name,
                &part_type,
                &[source_piece],
                piece_properties(cx.context, name, anchor, Fields::new()).expect("a piece record"),
            )
        } else if !lanes
            && (is_lanewise(name)
                || name == GenericOp::Gather
                || (name == GenericOp::BuiltinCall
                    && lane_intrinsic(&cx.callee_name(anchor).unwrap_or_default()).is_some()))
        {
            self.chunked(cx, anchor, start, &part_type)
        } else if lanes && is_lanewise(name) {
            if inputs
                .iter()
                .filter_map(|&v| vector_type(cx, v))
                .any(|t| lanes_of_vector(&t) != total)
            {
                value_error("Cannot scalarize a vector cast that changes lane count");
            }
            let state = self.piece_state(cx, anchor);
            let lane_inputs: Vec<ValueId> = inputs
                .iter()
                .map(|&v| self.get_lane(cx, anchor, v, number))
                .collect();
            self.value(
                cx,
                anchor,
                name,
                &part_type,
                &lane_inputs,
                state,
                Fields::new(),
            )
        } else {
            value_error(format!("Cannot legalize vector source {}", name.spelling()));
        };
        self.cache.insert(key, result);
        result
    }
}

fn index_of(cx: &RewriteContext<'_, ()>, value: ValueId) -> u64 {
    let number = matchers::int_constant(cx.context, value)
        .unwrap_or_else(|| value_error("Vector indices must be constant"));
    let LlvmType::Integer(bits) = cx.value_type(value) else {
        panic!("an integer index")
    };
    let modulus = BigInt::from(1) << bits;
    u64::try_from(((number % &modulus) + &modulus) % &modulus).expect("a small index")
}

/// Whether a bitcast of `source` to `ty` puts other bits in a lane than the source lane of the
/// same number: lane counts differ, or the source is a scalar.
fn regroups(cx: &RewriteContext<'_, ()>, source: ValueId, ty: &LlvmType) -> bool {
    let source_type = cx.value_type(source);
    !matches!(source_type, LlvmType::Vector { .. })
        || lanes_of_vector(&source_type) != lanes_of_vector(ty)
}

fn size_in_bits(cx: &RewriteContext<'_, ()>, ty: &LlvmType) -> u32 {
    match ty {
        LlvmType::Integer(bits) => *bits,
        LlvmType::Half | LlvmType::BFloat => 16,
        LlvmType::Float => 32,
        LlvmType::Double => 64,
        LlvmType::Pointer { address_space } => {
            cx.layout.pointer_size_bits(*address_space).unwrap_or(64) as u32
        }
        other => value_error(format!("Cannot scalarize a bitcast of {other} lanes")),
    }
}

impl Legalizer<'_> {
    fn as_integer(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        value: ValueId,
        ty: &LlvmType,
    ) -> ValueId {
        let current = cx.value_type(value);
        if current == *ty {
            return value;
        }
        let name = if matches!(current, LlvmType::Pointer { .. }) {
            GenericOp::Ptrtoint
        } else {
            GenericOp::Bitcast
        };
        cx.build_value(
            cx.block_of(anchor),
            name,
            ty,
            &[value],
            piece_properties(cx.context, name, anchor, Fields::new()).expect("a piece record"),
        )
    }

    /// Lane `number` of a bitcast to `ty` that regroups bits: the source's lanes, a scalar source
    /// one lane, as integers, little endian.
    fn bitcast_lane(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        source: ValueId,
        ty: &LlvmType,
        number: u64,
    ) -> ValueId {
        if !cx.layout.little_endian() {
            value_error("Cannot scalarize a big-endian vector bitcast");
        }
        let source_type = cx.value_type(source);
        let element = if matches!(source_type, LlvmType::Vector { .. }) {
            element_type_of(&source_type)
        } else {
            source_type.clone()
        };
        let source_bits = size_in_bits(cx, &element);
        let target_element = element_type_of(ty);
        let lane_bits = size_in_bits(cx, &target_element);
        let lane_type = LlvmType::Integer(lane_bits);
        let first = number * u64::from(lane_bits);
        let source_int = LlvmType::Integer(source_bits);
        let result;
        if lane_bits <= source_bits {
            if !source_bits.is_multiple_of(lane_bits) {
                value_error("Cannot scalarize a bitcast of unaligned lanes");
            }
            let lane = self.get_lane(cx, anchor, source, (first / u64::from(source_bits)) as i64);
            let mut part = self.as_integer(cx, anchor, lane, &source_int);
            if !first.is_multiple_of(u64::from(source_bits)) {
                let shift = integer(
                    cx,
                    anchor,
                    i128::from(first % u64::from(source_bits)),
                    source_bits,
                );
                part = cx.build_value(
                    cx.block_of(anchor),
                    GenericOp::Lshr,
                    &source_int,
                    &[part, shift],
                    piece_properties(cx.context, GenericOp::Lshr, anchor, Fields::new())
                        .expect("a piece record"),
                );
            }
            if lane_bits < source_bits {
                part = cx.build_value(
                    cx.block_of(anchor),
                    GenericOp::Trunc,
                    &lane_type,
                    &[part],
                    piece_properties(cx.context, GenericOp::Trunc, anchor, Fields::new())
                        .expect("a piece record"),
                );
            }
            result = part;
        } else {
            if !lane_bits.is_multiple_of(source_bits) {
                value_error("Cannot scalarize a bitcast of unaligned lanes");
            }
            let mut accumulated = integer(cx, anchor, 0, lane_bits);
            for index in 0..u64::from(lane_bits / source_bits) {
                let lane = self.get_lane(
                    cx,
                    anchor,
                    source,
                    (first / u64::from(source_bits) + index) as i64,
                );
                let part = self.as_integer(cx, anchor, lane, &source_int);
                let mut part = cx.build_value(
                    cx.block_of(anchor),
                    GenericOp::Zext,
                    &lane_type,
                    &[part],
                    piece_properties(cx.context, GenericOp::Zext, anchor, Fields::new())
                        .expect("a piece record"),
                );
                if index > 0 {
                    let shift = integer(
                        cx,
                        anchor,
                        i128::from(index * u64::from(source_bits)),
                        lane_bits,
                    );
                    part = cx.build_value(
                        cx.block_of(anchor),
                        GenericOp::Shl,
                        &lane_type,
                        &[part, shift],
                        piece_properties(cx.context, GenericOp::Shl, anchor, Fields::new())
                            .expect("a piece record"),
                    );
                }
                accumulated = cx.build_value(
                    cx.block_of(anchor),
                    GenericOp::Or,
                    &lane_type,
                    &[accumulated, part],
                    piece_properties(cx.context, GenericOp::Or, anchor, Fields::new())
                        .expect("a piece record"),
                );
            }
            result = accumulated;
        }
        if target_element == lane_type {
            return result;
        }
        let name = if matches!(target_element, LlvmType::Pointer { .. }) {
            GenericOp::Inttoptr
        } else {
            GenericOp::Bitcast
        };
        cx.build_value(
            cx.block_of(anchor),
            name,
            &target_element,
            &[result],
            piece_properties(cx.context, name, anchor, Fields::new()).expect("a piece record"),
        )
    }

    /// Lane `number` of an element-wise intrinsic call: the scalar intrinsic `name` on that lane
    /// of each vector argument, other arguments as they are.
    fn lane_call(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        name: &str,
        ty: &LlvmType,
        number: i64,
    ) -> ValueId {
        let arguments: Vec<ValueId> = cx
            .call_arguments(anchor)
            .into_iter()
            .map(|v| self.get_lane(cx, anchor, v, number))
            .collect();
        self.scalar_call(cx, anchor, name, ty, &arguments, true)
    }

    /// A call of scalar intrinsic `name` in place of vector call `anchor`, in its state chain.
    pub fn scalar_call(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        name: &str,
        ty: &LlvmType,
        arguments: &[ValueId],
        _lanewise: bool,
    ) -> ValueId {
        let function_type = LlvmType::Function {
            result: Box::new(ty.clone()),
            parameters: arguments.iter().map(|&a| cx.value_type(a)).collect(),
            variadic: false,
        };
        cx.declare_function(name, &function_type);
        let state = self.piece_state(cx, anchor);
        let mut fields = Fields::new()
            .function_type(&function_type)
            .num_arguments(arguments.len());
        fields.set("callee_name", name.to_string());
        // The callee's address, a definition nothing reads.
        constant(
            cx,
            anchor,
            Const::Global(LlvmType::Pointer { address_space: 0 }, name.to_string()),
        );
        self.value(
            cx,
            anchor,
            GenericOp::BuiltinCall,
            ty,
            arguments,
            state,
            fields,
        )
    }

    /// One lane of a vector GEP from the lanes of its operands. The scalar operands, the same in
    /// every lane (`uniform`), are added first: their sum is then one value that every lane shares.
    fn gep(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        inputs: &[ValueId],
        ty: &LlvmType,
        uniform: Option<&[bool]>,
        scaled_first: bool,
    ) -> ValueId {
        let LlvmType::Pointer { address_space } = ty else {
            panic!("a pointer")
        };
        let mut base = inputs[0];
        let record = match matchers::generic(cx.context, anchor) {
            crate::mir::generic::GenericProps::Gep(r) => r.source_element_type.clone(),
            _ => panic!("a gep"),
        };
        let Type::Llvm(text) = record else {
            panic!("a source element type")
        };
        let mut current = LlvmType::from_mir_text(&text);
        let bits = cx.layout.index_size_bits(*address_space).unwrap_or(64) as u32;
        let index_type = LlvmType::Integer(bits);
        // The terms of the lane's own operands, added after the shared ones.
        let mut lane_terms: Vec<ValueId> = Vec::new();
        let size_of = |cx: &RewriteContext<'_, ()>, t: &LlvmType, store: bool| -> i64 {
            let llvm = t.to_llvm().expect("a sized type");
            (if store {
                cx.layout.store_size(&llvm.types, llvm.get())
            } else {
                cx.layout.alloc_size(&llvm.types, llvm.get())
            })
            .expect("a size") as i64
        };
        for (position, &index) in inputs[1..].iter().enumerate() {
            let stride: i64;
            if position == 0 {
                stride = size_of(cx, &current, false);
            } else {
                current.resolve_named_in_layout(&cx.layout);
                match current.clone() {
                    LlvmType::Struct { fields, .. } => {
                        let field = usize::try_from(
                            matchers::int_constant(cx.context, index).expect("a constant field"),
                        )
                        .expect("a field");
                        let llvm = current.to_llvm().expect("a struct");
                        let offset = cx
                            .layout
                            .struct_layout(&llvm.types, llvm.get())
                            .expect("a layout")
                            .field_offsets[field] as i64;
                        base = self.address(cx, anchor, base, offset);
                        current = fields[field].clone();
                        continue;
                    }
                    LlvmType::Array { element, .. } => {
                        current = *element;
                        stride = size_of(cx, &current, false);
                    }
                    LlvmType::Vector { element, .. } => {
                        current = *element;
                        stride = size_of(cx, &current, true);
                    }
                    _ => panic!("GEP index descends into a non-aggregate type"),
                }
            }
            let LlvmType::Integer(source_bits) = cx.value_type(index) else {
                panic!("an integer index")
            };
            let mut index = index;
            if source_bits != bits {
                let name = if source_bits < bits {
                    GenericOp::Sext
                } else {
                    GenericOp::Trunc
                };
                index = cx.build_value(
                    cx.block_of(anchor),
                    name,
                    &index_type,
                    &[index],
                    piece_properties(cx.context, name, anchor, Fields::new())
                        .expect("a piece record"),
                );
            }
            if stride != 1 && !(position == 0 && scaled_first) {
                let factor = integer(cx, anchor, i128::from(stride), bits);
                index = cx.build_value(
                    cx.block_of(anchor),
                    GenericOp::Mul,
                    &index_type,
                    &[index, factor],
                    piece_properties(cx.context, GenericOp::Mul, anchor, Fields::new())
                        .expect("a piece record"),
                );
            }
            if uniform.is_some_and(|u| !u[position + 1]) {
                lane_terms.push(index);
                continue;
            }
            base = cx.build_value(
                cx.block_of(anchor),
                GenericOp::PtrAdd,
                ty,
                &[base, index],
                piece_properties(cx.context, GenericOp::PtrAdd, anchor, Fields::new())
                    .expect("a piece record"),
            );
        }
        for index in lane_terms {
            base = cx.build_value(
                cx.block_of(anchor),
                GenericOp::PtrAdd,
                ty,
                &[base, index],
                piece_properties(cx.context, GenericOp::PtrAdd, anchor, Fields::new())
                    .expect("a piece record"),
            );
        }
        base
    }

    /// The piece of lane-wise `anchor` from lane `start`: the operation on chunks of lanes that
    /// lie within one piece of every vector operand, put together where the piece has more lanes
    /// than a chunk.
    fn chunked(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        start: u64,
        part_type: &LlvmType,
    ) -> ValueId {
        let result_type = cx.value_type(cx.result(anchor));
        let is_call = cx.context.opcode(anchor) == GenericOp::BuiltinCall.id();
        let inputs = if is_call {
            cx.call_arguments(anchor)
        } else {
            matchers::data_inputs(cx.context, anchor)
        };
        let vectors: Vec<LlvmType> = inputs.iter().filter_map(|&v| vector_type(cx, v)).collect();
        let mut types = vec![result_type.clone()];
        // A compare's mask takes the chunks of its reader, made for it.
        types.extend(
            vectors
                .iter()
                .filter(|t| element_type_of(t) != LlvmType::Integer(1))
                .cloned(),
        );
        let chunk = types
            .iter()
            .map(|t| lanes_of_vector(&self.policy.pieces(t)[0]))
            .min()
            .unwrap();
        let lanes = lanes_of_vector(part_type).min(chunk).min(
            self.policy
                .narrow_lanes(cx, anchor)
                .unwrap_or(lanes_of_vector(part_type)),
        );
        assert!(lanes_of_vector(part_type).is_multiple_of(lanes));
        if !is_call
            && cx.context.opcode(anchor) != GenericOp::Gather.id()
            && vectors.iter().any(|t| {
                element_type_of(t) != LlvmType::Integer(1)
                    && u64::from(size_in_bits(cx, &element_type_of(t))) * lanes < 32
            })
        {
            let name = GenericOp::from_id(cx.context.opcode(anchor)).unwrap();
            if let Some(extended) =
                self.extend_in_register(cx, anchor, name, start, part_type, lanes)
            {
                return extended;
            }
            return self.chunk_by_lanes(cx, anchor, start, part_type, &inputs);
        }
        let name = GenericOp::from_id(cx.context.opcode(anchor)).unwrap();
        let mut chunks = Vec::new();
        let mut first = start;
        while first < start + lanes_of_vector(part_type) {
            let operands: Vec<ValueId> = inputs
                .iter()
                .map(|&v| {
                    if vector_type(cx, v).is_some() {
                        self.subvector(cx, anchor, v, first, lanes)
                    } else {
                        v
                    }
                })
                .collect();
            let chunk_type = vector_of(lanes, &element_type_of(&result_type));
            if is_call {
                let callee = cx.callee_name(anchor).unwrap_or_default();
                let renamed = regex_lanes(&callee, lanes);
                chunks.push(self.scalar_call(cx, anchor, &renamed, &chunk_type, &operands, true));
            } else {
                let state = if name == GenericOp::Gather {
                    // Each chunk reads from the gather's state, as the pieces of a split load do.
                    self.load_state(cx, anchor)
                } else {
                    self.piece_state(cx, anchor)
                };
                let made = self.value(
                    cx,
                    anchor,
                    name,
                    &chunk_type,
                    &operands,
                    state,
                    Fields::new(),
                );
                chunks.push(made);
            }
            first += lanes;
        }
        self.concat(cx, anchor, chunks)
    }
}

/// `.v8` in the intrinsic name becomes `.v{lanes}`.
fn regex_lanes(name: &str, lanes: u64) -> String {
    let mut out = String::new();
    let mut rest = name;
    while let Some(at) = rest.find(".v") {
        let after = &rest[at + 2..];
        let digits = after.chars().take_while(|c| c.is_ascii_digit()).count();
        if digits == 0 {
            out.push_str(&rest[..at + 2]);
            rest = after;
            continue;
        }
        out.push_str(&rest[..at]);
        out.push_str(&format!(".v{lanes}"));
        rest = &after[digits..];
    }
    out.push_str(rest);
    out
}

impl Legalizer<'_> {
    /// `value` bitcast to `ty`, unless it has that type.
    fn recast(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        value: ValueId,
        ty: &LlvmType,
    ) -> ValueId {
        if cx.value_type(value) == *ty {
            return value;
        }
        cx.build_value(
            cx.block_of(anchor),
            GenericOp::Bitcast,
            ty,
            &[value],
            piece_properties(cx.context, GenericOp::Bitcast, anchor, Fields::new())
                .expect("a piece record"),
        )
    }

    /// The piece of `value` that holds lane `number` and the lane's index in it, or with `narrow`
    /// lanes at a time the chunk of that many lanes that holds it.
    fn narrow_lane(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        value: ValueId,
        number: u64,
        narrow: Option<u64>,
    ) -> (ValueId, u64) {
        let Some(narrow) = narrow else {
            return self.lane(cx, anchor, value, number);
        };
        let ty = cx.value_type(value);
        let first = number - number % narrow;
        (
            self.subvector(cx, anchor, value, first, narrow.min(lanes_of_vector(&ty))),
            number - first,
        )
    }

    /// Sources of a shuffle's piece that differ only in their lane counts, each as a vector of
    /// the most lanes among them and `ty`, lanes past its own undefined.
    fn widen_sources(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        sources: &[ValueId],
        ty: &LlvmType,
    ) -> Option<HashMap<ValueId, ValueId>> {
        let types: Vec<LlvmType> = sources.iter().map(|&v| cx.value_type(v)).collect();
        if sources.len() < 2
            || lanes_of_vector(ty) < 4
            || !types.iter().all(|t| {
                matches!(t, LlvmType::Vector { .. }) && element_type_of(t) == element_type_of(ty)
            })
        {
            return None;
        }
        let lanes = types
            .iter()
            .map(lanes_of_vector)
            .max()
            .unwrap()
            .max(lanes_of_vector(ty));
        if types.iter().all(|t| lanes_of_vector(t) == lanes) {
            return None;
        }
        let wide = vector_of(lanes, &element_type_of(ty));
        let mut widened = HashMap::default();
        for (&value, t) in sources.iter().zip(&types) {
            if lanes_of_vector(t) == lanes {
                widened.insert(value, value);
                continue;
            }
            let own = lanes_of_vector(t);
            let indices: Vec<Option<u64>> = (0..lanes).map(|i| (i < own).then_some(i)).collect();
            let poison = constant(cx, anchor, Const::Poison(t.clone()));
            let made = self.shuffle_of(cx, anchor, value, poison, &indices);
            let _ = &wide;
            widened.insert(value, made);
        }
        Some(widened)
    }

    /// A shuffle from more than two sources of type `ty`, as shuffles of two.
    fn fold_sources(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        selected: &[Option<(ValueId, u64)>],
        sources: &[ValueId],
        ty: &LlvmType,
    ) -> ValueId {
        let lanes = lanes_of_vector(ty);
        let (first, second) = (sources[0], sources[1]);
        let indices: Vec<Option<u64>> = selected
            .iter()
            .map(|item| match item {
                Some((v, i)) if *v == first || *v == second => {
                    Some(i + if *v == second { lanes } else { 0 })
                }
                _ => None,
            })
            .collect();
        let mut result = self.shuffle_of(cx, anchor, first, second, &indices);
        let mut placed = vec![first, second];
        for &source in &sources[2..] {
            let indices: Vec<Option<u64>> = selected
                .iter()
                .enumerate()
                .map(|(number, item)| match item {
                    None => None,
                    Some((v, i)) if *v == source => Some(lanes + i),
                    Some((v, _)) if placed.contains(v) => Some(number as u64),
                    _ => None,
                })
                .collect();
            result = self.shuffle_of(cx, anchor, result, source, &indices);
            placed.push(source);
        }
        result
    }

    /// Result lanes `lanes` of shuffle `anchor`, from the pieces of its inputs; where the policy
    /// narrows the shuffle, chunk by chunk from chunks of its inputs, the result chunks put
    /// together.
    pub fn shuffle(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        lanes: std::ops::Range<u64>,
    ) -> ValueId {
        let result = cx.result(anchor);
        let mask = matchers::vector_mask(cx.context, result).expect("a constant mask");
        let inputs = matchers::data_inputs(cx.context, anchor);
        let source_lanes = lanes_of_vector(&cx.value_type(inputs[0]));
        let full_type = cx.value_type(result);
        let narrow = self.policy.narrow_lanes(cx, anchor);
        if let Some(narrow) = narrow
            && lanes.end - lanes.start > narrow
        {
            let mut parts = Vec::new();
            let mut first = lanes.start;
            while first < lanes.end {
                parts.push(self.shuffle(cx, anchor, first..first + narrow));
                first += narrow;
            }
            return self.concat(cx, anchor, parts);
        }
        // Lanes past the result's own are padding of a widened piece.
        let wanted: Vec<Option<usize>> = lanes
            .clone()
            .map(|i| mask.get(i as usize).copied().flatten())
            .collect();
        let mut selected: Vec<Option<(ValueId, u64)>> = Vec::new();
        for item in wanted {
            selected.push(item.map(|i| {
                self.narrow_lane(
                    cx,
                    anchor,
                    inputs[i / source_lanes as usize],
                    i as u64 % source_lanes,
                    narrow,
                )
            }));
        }
        let mut sources: Vec<ValueId> = Vec::new();
        for (v, _) in selected.iter().flatten() {
            if !sources.contains(v) {
                sources.push(*v);
            }
        }
        let ty = vector_of(lanes.end - lanes.start, &element_type_of(&full_type));
        if let Some(widened) = self.widen_sources(cx, anchor, &sources, &ty) {
            selected = selected
                .into_iter()
                .map(|item| item.map(|(v, i)| (widened[&v], i)))
                .collect();
            sources.clear();
            for (v, _) in selected.iter().flatten() {
                if !sources.contains(v) {
                    sources.push(*v);
                }
            }
        }
        if (1..=2).contains(&sources.len())
            && sources
                .iter()
                .all(|&v| cx.value_type(v) == cx.value_type(sources[0]))
        {
            let (a, b) = (sources[0], *sources.last().unwrap());
            let at = lanes_of_vector(&cx.value_type(a));
            let indices: Vec<Option<u64>> = selected
                .iter()
                .map(|item| item.map(|(v, i)| i + if v != a { at } else { 0 }))
                .collect();
            return self.shuffle_of(cx, anchor, a, b, &indices);
        }
        if let Some(transposed) = self.transpose(cx, anchor, &selected, &ty) {
            return transposed;
        }
        if !sources.is_empty() && sources.iter().all(|&v| cx.value_type(v) == ty) {
            // More sources of the result's own type: fold them in one at a time.
            return self.fold_sources(cx, anchor, &selected, &sources, &ty);
        }
        let mut result = constant(cx, anchor, Const::Poison(ty.clone()));
        for (number, item) in selected.iter().enumerate() {
            let Some((v, i)) = item else { continue };
            let element = self.extract(cx, anchor, *v, *i);
            let position = integer(cx, anchor, number as i128, 32);
            result = cx.build_value(
                cx.block_of(anchor),
                GenericOp::InsertElement,
                &ty,
                &[result, element, position],
                piece_properties(cx.context, GenericOp::InsertElement, anchor, Fields::new())
                    .expect("a piece record"),
            );
        }
        result
    }
}

impl Legalizer<'_> {
    fn input_state(cx: &RewriteContext<'_, ()>, operation: OperationId) -> Option<ValueId> {
        crate::mir::state::optional_input_state(cx.context, operation)
    }

    /// The state a piece of `anchor` reads: the one the piece before it wrote, in the chain of
    /// `anchor`'s pieces, or `anchor`'s own for the first. The pieces of what reads the arbitrary
    /// state, an unordered call or a division that cannot trap, all read it: chained, all but the
    /// first would seem ordered, never to be removed or moved (Python's `_piece_state`).
    fn piece_state(&self, cx: &RewriteContext<'_, ()>, anchor: OperationId) -> Option<ValueId> {
        let state = Self::input_state(cx, anchor);
        if let Some(own) = state
            && !crate::mir::state::is_arbitrary(cx.context, own)
            && let Some(last) = self.states.get(&anchor).and_then(|s| s.last())
        {
            return Some(*last);
        }
        state
    }

    /// Rewrite `operation` to the parts its readers take.
    /// The stores of a constant-mask scatter, lane by lane, or its scatters of the chunks of
    /// legal pieces with an active lane, in order (Python's `_scatter_parts`).
    fn scatter_parts(&mut self, cx: Cx<'_, '_>, operation: OperationId, lanes: bool) {
        let inputs = matchers::data_inputs(cx.context, operation);
        let (base, index, stored) = (inputs[0], inputs[1], inputs[2]);
        let (index_type, data_type) = (cx.value_type(index), cx.value_type(stored));
        let GenericProps::Scatter(props) = matchers::generic(cx.context, operation).clone() else {
            panic!("a scatter")
        };
        let count = if lanes {
            1
        } else {
            [&index_type, &data_type]
                .iter()
                .map(|t| lanes_of_vector(&self.policy.pieces(t)[0]))
                .min()
                .unwrap()
        };
        let mut state = Self::input_state(cx, operation).expect("a scatter state");
        let mut first = 0;
        while first < lanes_of_vector(&data_type) {
            let mask = (props.mask >> first) & ((1i64 << count) - 1);
            if mask != 0 {
                let block = cx.block_of(operation);
                state = if lanes {
                    let mut offset = self.get_lane(cx, operation, index, first as i64);
                    if props.scale != 1 {
                        let scale = integer(cx, operation, i128::from(props.scale), 64);
                        offset = cx.build_value(
                            block,
                            GenericOp::Mul,
                            LlvmType::Integer(64),
                            &[offset, scale],
                            crate::mir::generic::generic_properties(GenericOp::Mul, Fields::new())
                                .expect("a well-formed record"),
                        );
                    }
                    let base_type = cx.value_type(base);
                    let pointer = cx.build_value(
                        block,
                        GenericOp::PtrAdd,
                        &base_type,
                        &[base, offset],
                        crate::mir::generic::generic_properties(GenericOp::PtrAdd, Fields::new())
                            .expect("a well-formed record"),
                    );
                    let value = self.get_lane(cx, operation, stored, first as i64);
                    crate::isel::generic_build::build_values(
                        cx.context,
                        block,
                        GenericOp::Store,
                        [Type::State],
                        &[value, pointer, state],
                        crate::mir::generic::generic_properties(
                            GenericOp::Store,
                            Fields::new().align(props.align),
                        )
                        .expect("a well-formed record"),
                    )[0]
                } else {
                    let index_part = self.subvector(cx, operation, index, first, count);
                    let stored_part = self.subvector(cx, operation, stored, first, count);
                    crate::isel::generic_build::build_values(
                        cx.context,
                        block,
                        GenericOp::Scatter,
                        [Type::State],
                        &[base, index_part, stored_part, state],
                        crate::mir::generic::Scatter { mask, ..*props },
                    )[0]
                };
                self.record_split_state(operation, state);
            }
            first += count;
        }
    }

    fn rewrite(&mut self, cx: Cx<'_, '_>, operation: OperationId) {
        let name = GenericOp::from_id(cx.context.opcode(operation)).expect("a generic operation");
        let inputs = matchers::data_inputs(cx.context, operation);
        let lanes = self.unrolled.contains(&operation);
        if name == GenericOp::Scatter {
            self.scatter_parts(cx, operation, lanes);
            return;
        }
        if name == GenericOp::BuiltinCall
            && super::masked_memory::masked_kind(cx, operation)
                == Some(super::masked_memory::MaskedKind::Store)
        {
            let parts = super::masked_memory::masked_parts(cx, operation).expect("a masked call");
            assert!(!lanes);
            let mut offset = 0i64;
            for (n, part_type) in self.part_types(&parts.ty, false).iter().enumerate() {
                self.masked_part(cx, operation, n as u64, part_type, offset);
                offset += t_store_size(cx, part_type).expect("a sized part") as i64;
            }
            return;
        }
        if name == GenericOp::Store {
            let (vector, ptr) = (inputs[0], inputs[1]);
            let vector_type = cx.value_type(vector);
            let mut state = Self::input_state(cx, operation).expect("a store state");
            let (mut offset, mut start) = (0i64, 0u64);
            for (n, part_type) in self.part_types(&vector_type, lanes).iter().enumerate() {
                let part = if lanes {
                    self.get_lane(cx, operation, vector, n as i64)
                } else {
                    self.get_piece(cx, vector, n as i64)
                };
                let align = self.alignment(cx, operation, 0);
                state = self.store_part(
                    cx,
                    operation,
                    part,
                    ptr,
                    offset,
                    lanes_of_vector(&vector_type) - start,
                    state,
                    align,
                );
                offset += t_store_size(cx, part_type).expect("a sized part") as i64;
                start += lanes_if_vector(part_type);
            }
            return;
        }
        let result0 = cx.result(operation);
        let ty = if cx.context.value(result0).ty == Type::State {
            LlvmType::Void
        } else {
            cx.value_type(result0)
        };
        let result: ValueId;
        if name == GenericOp::ExtractElement && self.stacked.contains(&operation) {
            result = self.stack_extract(cx, operation, lanes);
        } else if name == GenericOp::ExtractElement {
            result = self.get_lane(cx, operation, inputs[0], index_of(cx, inputs[1]) as i64);
        } else if matches!(ty, LlvmType::Vector { .. }) && self.split(cx, result0) {
            // Users take the parts they need. Unrolled operations, and those in the state chain
            // other than loads, make them all, so that each part keeps its turn.
            if lanes || (Self::input_state(cx, operation).is_some() && name != GenericOp::Load) {
                for n in 0..self.part_types(&ty, lanes).len() {
                    self.piece(cx, result0, n as i64, lanes);
                }
            }
            return;
        } else if self.stacked.contains(&operation) {
            // An insert whose result stays whole.
            result = self.stack_insert(cx, operation, false)[0];
        } else if !lanes && name == GenericOp::ShuffleVector {
            result = self.shuffle(cx, operation, 0..lanes_of_vector(&ty));
        } else if matches!(ty, LlvmType::Vector { .. }) {
            // A result of one piece from split operands.
            assert!(!lanes);
            result = self.chunked(cx, operation, 0, &ty);
        } else if name == GenericOp::BuiltinCall && !lanes {
            result = self.reduce_pieces(cx, operation);
        } else if name == GenericOp::BuiltinCall {
            let vector = cx.call_arguments(operation)[0];
            let vector_type = cx.value_type(vector);
            let callee = cx.callee_name(operation).unwrap_or_default();
            let kind = callee.split('.').nth(3).unwrap_or("").to_string();
            let mut accumulated = self.get_lane(cx, operation, vector, 0);
            for n in 1..lanes_of_vector(&vector_type) {
                let lane = self.get_lane(cx, operation, vector, n as i64);
                if ["smax", "smin", "umax", "umin"].contains(&kind.as_str()) {
                    let LlvmType::Integer(bits) = ty else {
                        panic!("an integer reduction")
                    };
                    accumulated = self.scalar_call(
                        cx,
                        operation,
                        &format!("llvm.{kind}.i{bits}"),
                        &ty,
                        &[accumulated, lane],
                        false,
                    );
                } else {
                    let op = match kind.as_str() {
                        "add" => GenericOp::Add,
                        "mul" => GenericOp::Mul,
                        "and" => GenericOp::And,
                        "or" => GenericOp::Or,
                        _ => GenericOp::Xor,
                    };
                    accumulated = cx.build_value(
                        cx.block_of(operation),
                        op,
                        &ty,
                        &[accumulated, lane],
                        piece_properties(cx.context, op, operation, Fields::new())
                            .expect("a piece record"),
                    );
                }
            }
            result = accumulated;
        } else if name == GenericOp::Bitcast {
            // Lane by lane: each lane, a floating-point one through an integer of its width,
            // zero-extended, shifted to its place (lane 0 lowest, little-endian) and or-ed in.
            // Full LTO leaves `bitcast <12 x double> to i768` that a shift and a truncation then
            // take two lanes from (n-body). A floating-point result is that integer of its width,
            // bitcast (`bitcast <2 x i16> to float` where the target splits `<2 x i16>`).
            let vector = inputs[0];
            let vt = cx.value_type(vector);
            let bits = match ty {
                LlvmType::Integer(bits) => bits,
                _ => float_bits(&ty).unwrap_or_else(|| {
                    value_error("Cannot scalarize this vector-to-scalar bitcast")
                }),
            };
            let result_type = ty;
            let ty = LlvmType::Integer(bits);
            if !cx.layout.little_endian() || !matches!(&vt, LlvmType::Vector { .. }) {
                value_error("Cannot scalarize this vector-to-scalar bitcast");
            }
            let element = element_type_of(&vt);
            let width: u32 = match element {
                LlvmType::Integer(width) => width,
                _ => float_bits(&element).unwrap_or_else(|| {
                    value_error("Cannot scalarize this vector-to-scalar bitcast")
                }),
            };
            let floating = !matches!(element, LlvmType::Integer(_));
            let lane_type = LlvmType::Integer(width);
            let mut accumulated = integer(cx, operation, 0, bits);
            for n in 0..lanes_of_vector(&vt) {
                let mut part = self.get_lane(cx, operation, vector, n as i64);
                if floating {
                    part = cx.build_value(
                        cx.block_of(operation),
                        GenericOp::Bitcast,
                        &lane_type,
                        &[part],
                        piece_properties(cx.context, GenericOp::Bitcast, operation, Fields::new())
                            .expect("a piece record"),
                    );
                }
                if width != bits {
                    part = cx.build_value(
                        cx.block_of(operation),
                        GenericOp::Zext,
                        &ty,
                        &[part],
                        piece_properties(cx.context, GenericOp::Zext, operation, Fields::new())
                            .expect("a piece record"),
                    );
                }
                if n > 0 {
                    let shift = integer(cx, operation, (n * u64::from(width)) as i128, bits);
                    part = cx.build_value(
                        cx.block_of(operation),
                        GenericOp::Shl,
                        &ty,
                        &[part, shift],
                        piece_properties(cx.context, GenericOp::Shl, operation, Fields::new())
                            .expect("a piece record"),
                    );
                }
                accumulated = cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Or,
                    &ty,
                    &[accumulated, part],
                    piece_properties(cx.context, GenericOp::Or, operation, Fields::new())
                        .expect("a piece record"),
                );
            }
            result = if result_type == ty {
                accumulated
            } else {
                cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Bitcast,
                    &result_type,
                    &[accumulated],
                    piece_properties(cx.context, GenericOp::Bitcast, operation, Fields::new())
                        .expect("a piece record"),
                )
            };
        } else {
            value_error(format!("Cannot legalize vector user {}", name.spelling()));
        }
        cx.context.replace_uses_with(result0, Some(result));
    }

    /// Give the readers that are not rewritten, operations and edges to arguments that stay
    /// whole, the vectors made as lanes put together.
    fn reassemble_for_others(
        &mut self,
        cx: Cx<'_, '_>,
        affected: &[OperationId],
        arguments: &[ValueId],
    ) {
        let values: Vec<ValueId> = affected
            .iter()
            .filter(|op| self.unrolled.contains(op))
            .flat_map(|&op| cx.context.operation(op).results().to_vec())
            .chain(
                arguments
                    .iter()
                    .copied()
                    .filter(|a| self.lane_arguments.contains(a)),
            )
            .collect();
        for value in values {
            if cx.context.value(value).ty == Type::State
                || vector_type(cx, value).is_none()
                || self.split_type(cx, value)
            {
                continue;
            }
            for use_ in cx.context.value(value).uses().to_vec() {
                match cx.context.operand(use_).owner {
                    crate::ir::OperandOwner::Operation(user) => {
                        if affected.contains(&user) {
                            continue;
                        }
                    }
                    crate::ir::OperandOwner::Edge(edge) => {
                        let number = cx
                            .context
                            .edge(edge)
                            .operands()
                            .iter()
                            .position(|&o| o == use_)
                            .unwrap();
                        let argument =
                            cx.context.block(cx.context.edge(edge).dest).arguments()[number];
                        if arguments.contains(&argument) {
                            continue;
                        }
                    }
                }
                let whole = self.get_piece(cx, value, 0);
                cx.context.set_operand(use_, Some(whole));
            }
        }
    }

    /// Legalize one connected vector graph; whether it changed.
    pub fn run(
        &mut self,
        cx: Cx<'_, '_>,
        component: &[OperationId],
        arguments: &[ValueId],
    ) -> bool {
        let affected: Vec<OperationId> = component
            .iter()
            .copied()
            .filter(|&op| self.affected(cx, op))
            .collect();
        let arguments: Vec<ValueId> = arguments
            .iter()
            .copied()
            .filter(|&a| self.split(cx, a))
            .collect();
        if affected.is_empty() && arguments.is_empty() {
            return false;
        }
        let blocks = cx.blocks();
        for &argument in &arguments {
            let ValueProducer::Block(b) = cx.context.value(argument).owner else {
                unreachable!()
            };
            if Some(b) == blocks.first().copied() || Some(b) == blocks.last().copied() {
                value_error("Vector ABI values cannot be scalarized or split");
            }
        }
        for &operation in &affected {
            if let Some(problem) = self.problem(cx, operation, self.unrolled.contains(&operation)) {
                value_error(problem);
            }
        }
        // Publish all block argument parts before following any loop backedge.
        for &argument in &arguments {
            let ValueProducer::Block(b) = cx.context.value(argument).owner else {
                unreachable!()
            };
            let ty = cx.value_type(argument);
            let lanes = self.lane_arguments.contains(&argument);
            for (n, part_type) in self.part_types(&ty, lanes).into_iter().enumerate() {
                let added = cx.context.add_argument(b, Type::Llvm(part_type.mir_text()));
                self.cache.insert((argument, n as i64, lanes), added);
            }
        }
        for &argument in &arguments {
            let ValueProducer::Block(b) = cx.context.value(argument).owner else {
                unreachable!()
            };
            let ty = cx.value_type(argument);
            let lanes = self.lane_arguments.contains(&argument);
            let number = cx.context.value(argument).number();
            for edge in cx.context.block(b).incoming().to_vec() {
                let old =
                    matchers::operand_value(cx.context, cx.context.edge(edge).operands()[number]);
                let source = cx.context.edge(edge).source;
                let terminator = *cx
                    .context
                    .block(source)
                    .operations()
                    .last()
                    .expect("a terminator");
                for n in 0..self.part_types(&ty, lanes).len() {
                    let part = if lanes {
                        self.get_lane(cx, terminator, old, n as i64)
                    } else {
                        self.get_piece(cx, old, n as i64)
                    };
                    cx.context
                        .add_operand(crate::ir::OperandOwner::Edge(edge), Some(part));
                }
            }
        }
        for &operation in &affected {
            self.rewrite(cx, operation);
        }
        self.reassemble_for_others(cx, &affected, &arguments);
        for &operation in &affected {
            let states: Vec<ValueId> = cx
                .context
                .operation(operation)
                .results()
                .iter()
                .copied()
                .filter(|&r| cx.context.value(r).ty == Type::State)
                .collect();
            if let [state] = states[..] {
                let outputs = self.states.get(&operation).cloned().unwrap_or_default();
                let opcode = cx.context.opcode(operation);
                let parallel = self.parallel_load(cx, operation)
                    && (opcode == GenericOp::Load.id() || opcode == GenericOp::Gather.id());
                let chosen: Vec<ValueId> = if parallel {
                    outputs
                } else {
                    outputs.last().copied().into_iter().collect()
                };
                let block = cx.block_of(operation);
                let fallback = Self::input_state(cx, operation);
                let replacement =
                    crate::mir::state::join_states(cx.context, block, &chosen, fallback);
                cx.context.replace_uses_with(state, Some(replacement));
            }
        }
        // Disconnect the old graph before removing vector arguments and cycles, with the compares
        // whose chunks their extensions made.
        for &operation in &affected {
            for operand in cx.context.operation(operation).operands().to_vec() {
                cx.context.set_operand(operand, None);
            }
        }
        let compares: Vec<OperationId> = component
            .iter()
            .copied()
            .filter(|&op| {
                !self.unrolled.contains(&op)
                    && Self::mask_compare(cx, op)
                    && cx
                        .context
                        .operation(op)
                        .results()
                        .iter()
                        .all(|&r| cx.context.value(r).uses().is_empty())
                    && matchers::data_inputs(cx.context, op)
                        .iter()
                        .any(|&v| self.split(cx, v))
            })
            .collect();
        for operation in compares {
            for operand in cx.context.operation(operation).operands().to_vec() {
                cx.context.set_operand(operand, None);
            }
            cx.context.invalidate_operation(operation);
        }
        for &argument in &arguments {
            cx.context.remove_block_argument(argument);
        }
        for &operation in &affected {
            if cx.context.is_live(operation) {
                cx.context.invalidate_operation(operation);
            }
        }
        self.finish_narrowed(cx, &affected);
        true
    }
}

impl Legalizer<'_> {
    /// The lanes of load `value` from lane `start` on as `ty`, a vector of those lanes or one
    /// lane's element, loaded on their own at their offset, once per function.
    fn narrowed_load(
        &mut self,
        cx: Cx<'_, '_>,
        value: ValueId,
        start: u64,
        ty: &LlvmType,
    ) -> ValueId {
        let ValueProducer::Operation(owner) = cx.context.value(value).owner else {
            unreachable!()
        };
        let vector = cx.value_type(value);
        let lanes = lanes_if_vector(ty);
        assert!(
            start + lanes <= lanes_of_vector(&vector),
            "narrowed load past its end"
        );
        if !self.narrowed.contains(&owner) {
            self.narrowed.push(owner);
        }
        let key = (value, start, ty.mir_text(), owner);
        if !self.narrowed_chunks.contains_key(&key) {
            let element = element_type_of(&vector);
            let offset = start as i64 * t_store_size(cx, &element).expect("a sized element") as i64;
            let base = matchers::data_inputs(cx.context, owner)[0];
            let address = self.address(cx, owner, base, offset);
            let state = self.load_state(cx, owner);
            let align = self.alignment(cx, owner, offset);
            let block = cx.block_of(owner);
            let properties = piece_properties(
                cx.context,
                GenericOp::Load,
                owner,
                Fields::new().align(align),
            )
            .expect("a piece record");
            let load = match state {
                None => cx.build_value(block, GenericOp::Load, ty, &[address], properties),
                Some(state) => {
                    let [value, outgoing] = crate::isel::generic_build::build_values(
                        cx.context,
                        block,
                        GenericOp::Load,
                        [ty.result_type(), Type::State],
                        &[address, state],
                        properties,
                    )[..] else {
                        unreachable!("a value and a state")
                    };
                    self.record_split_state(owner, outgoing);
                    value
                }
            };
            let loaded = load;
            self.narrowed_chunks.insert(key.clone(), loaded);
        }
        self.narrowed_chunks[&key]
    }

    /// Lane `number` of an operand of a lane-wise operation: of a load that only extensions read,
    /// loaded on its own, and otherwise taken out of its piece.
    fn operand_lane(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        value: ValueId,
        number: u64,
    ) -> ValueId {
        let ty = cx.value_type(value);
        if narrowable_load(cx, value) {
            return self.narrowed_load(cx, value, number, &element_type_of(&ty));
        }
        self.extract(cx, anchor, value, number)
    }

    /// The piece of extension `anchor` from lane `start` where a chunk of `lanes` lanes of its
    /// source would be narrower than a register: each chunk extended from the low lanes of a
    /// source chunk of 32 bits or more.
    fn extend_in_register(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        name: GenericOp,
        start: u64,
        part_type: &LlvmType,
        lanes: u64,
    ) -> Option<ValueId> {
        if !matches!(name, GenericOp::Zext | GenericOp::Sext) {
            return None;
        }
        let source = matchers::data_inputs(cx.context, anchor)[0];
        let source_type = cx.value_type(source);
        let result_type = cx.value_type(cx.result(anchor));
        if narrowable_load(cx, source) || self.lanes(cx, source) {
            return None;
        }
        let bits = size_in_bits(cx, &element_type_of(&source_type));
        let mut source_lanes = lanes;
        while source_lanes * u64::from(bits) < 32 {
            source_lanes *= 2;
        }
        let in_register = if name == GenericOp::Zext {
            GenericOp::ZextInReg
        } else {
            GenericOp::SextInReg
        };
        let chunk_type = vector_of(lanes, &element_type_of(&result_type));
        let firsts: Vec<u64> = (start..start + lanes_of_vector(part_type))
            .step_by(lanes as usize)
            .collect();
        for &first in &firsts {
            let (piece, index) = self.lane(cx, anchor, source, first);
            if index + source_lanes > lanes_of_vector(&cx.value_type(piece)) {
                return None;
            }
        }
        let mut chunks = Vec::new();
        for first in firsts {
            let sub = self.subvector(cx, anchor, source, first, source_lanes);
            chunks.push(
                cx.build_value(
                    cx.block_of(anchor),
                    in_register,
                    &chunk_type,
                    &[sub],
                    piece_properties(cx.context, in_register, anchor, Fields::new())
                        .expect("a piece record"),
                ),
            );
        }
        Some(self.concat(cx, anchor, chunks))
    }

    /// The piece of lane-wise `anchor` from lane `start`, computed lane by lane where its chunks
    /// would be too narrow: each lane of the vector operands taken out, the operation on the
    /// scalars, the results put into the piece.
    fn chunk_by_lanes(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        start: u64,
        part_type: &LlvmType,
        inputs: &[ValueId],
    ) -> ValueId {
        let result_type = cx.value_type(cx.result(anchor));
        let name = GenericOp::from_id(cx.context.opcode(anchor)).unwrap();
        let mut result = constant(cx, anchor, Const::Poison(part_type.clone()));
        for number in 0..lanes_of_vector(part_type) {
            let lane = start + number;
            if lane >= lanes_of_vector(&result_type) {
                break; // Padding of a widened piece.
            }
            let operands: Vec<ValueId> = inputs
                .iter()
                .map(|&v| {
                    if vector_type(cx, v).is_some() {
                        self.operand_lane(cx, anchor, v, lane)
                    } else {
                        v
                    }
                })
                .collect();
            let state = self.piece_state(cx, anchor);
            let scalar = self.value(
                cx,
                anchor,
                name,
                &element_type_of(&result_type),
                &operands,
                state,
                Fields::new(),
            );
            let position = integer(cx, anchor, i128::from(number), 32);
            result = cx.build_value(
                cx.block_of(anchor),
                GenericOp::InsertElement,
                part_type,
                &[result, scalar, position],
                piece_properties(cx.context, GenericOp::InsertElement, anchor, Fields::new())
                    .expect("a piece record"),
            );
        }
        result
    }

    /// Order what came after a whole load whose chunks were loaded on their own after those loads
    /// too, and drop the load once nothing reads it.
    pub fn finish_narrowed(&mut self, cx: Cx<'_, '_>, rewritten: &[OperationId]) {
        let loads = std::mem::take(&mut self.narrowed);
        for load in loads {
            if rewritten.contains(&load) {
                continue;
            }
            let chunks = self.states.get(&load).cloned().unwrap_or_default();
            let state = crate::mir::state::state_result(cx.context, load);
            let uses = cx.context.value(state).uses().to_vec();
            let block = cx.block_of(load);
            let loaded_used = !cx.context.value(cx.result(load)).uses().is_empty();
            let replacement = if loaded_used {
                let mut all = vec![state];
                all.extend(chunks);
                crate::mir::state::join_states(cx.context, block, &all, None)
            } else {
                let fallback = Self::input_state(cx, load);
                crate::mir::state::join_states(cx.context, block, &chunks, fallback)
            };
            for use_ in uses {
                cx.context.set_operand(use_, Some(replacement));
            }
            if !loaded_used {
                for operand in cx.context.operation(load).operands().to_vec() {
                    cx.context.set_operand(operand, None);
                }
                cx.context.invalidate_operation(load);
            }
        }
    }
}

/// The value reduction `kind` of `bits`-bit lanes leaves unchanged, as a signed value.
fn identity(kind: &str, bits: u32) -> BigInt {
    match kind {
        "add" | "or" | "xor" | "umax" => BigInt::from(0),
        "and" | "umin" => BigInt::from(-1),
        "mul" => BigInt::from(1),
        "smax" => -(BigInt::from(1) << (bits - 1)),
        "smin" => (BigInt::from(1) << (bits - 1)) - 1,
        other => panic!("no identity for {other}"),
    }
}

fn reduction_op(kind: &str) -> GenericOp {
    match kind {
        "add" => GenericOp::Add,
        "mul" => GenericOp::Mul,
        "and" => GenericOp::And,
        "or" => GenericOp::Or,
        _ => GenericOp::Xor,
    }
}

impl Legalizer<'_> {
    /// A reduction of a split vector: its pieces combined lane by lane with the reduction's
    /// operation, then the reduction of what is left, which the target reduces in one register.
    fn reduce_pieces(&mut self, cx: Cx<'_, '_>, operation: OperationId) -> ValueId {
        let vector = cx.call_arguments(operation)[0];
        let vector_type = cx.value_type(vector);
        let name = cx.callee_name(operation).unwrap_or_default();
        let kind = name.split('.').nth(3).unwrap_or("").to_string();
        let ty = cx.value_type(cx.result(operation));
        let parts = self.piece_types(&vector_type);
        let mut pieces: Vec<ValueId> = (0..parts.len())
            .map(|n| self.get_piece(cx, vector, n as i64))
            .collect();
        let minmax = ["smax", "smin", "umax", "umin"].contains(&kind.as_str());
        // The padding of a widened vector must not change the result: fill it with the
        // reduction's identity.
        let padding =
            parts.iter().map(lanes_if_vector).sum::<u64>() - lanes_of_vector(&vector_type);
        if padding > 0 {
            let last = cx.value_type(*pieces.last().unwrap());
            let LlvmType::Integer(bits) = element_type_of(&last) else {
                panic!("integer lanes")
            };
            let width = lanes_of_vector(&last);
            let lane = format!(
                "{} {}",
                element_type_of(&last).mir_text(),
                identity(&kind, bits)
            );
            let neutral = constant(
                cx,
                operation,
                Const::Text(
                    last.clone(),
                    format!("<{}>", vec![lane; width as usize].join(", ")),
                ),
            );
            let indices: Vec<Option<u64>> = (0..width)
                .map(|i| Some(if i < width - padding { i } else { width + i }))
                .collect();
            let at = pieces.len() - 1;
            pieces[at] = self.shuffle_of(cx, operation, pieces[at], neutral, &indices);
        }
        let first_type = cx.value_type(pieces[0]);
        let whole: Vec<ValueId> = pieces
            .iter()
            .copied()
            .filter(|&p| cx.value_type(p) == first_type)
            .collect();
        let rest: Vec<ValueId> = pieces
            .iter()
            .copied()
            .filter(|&p| cx.value_type(p) != first_type)
            .collect();
        let mut combined = whole[0];
        for &piece in &whole[1..] {
            if minmax {
                let LlvmType::Integer(bits) = element_type_of(&first_type) else {
                    panic!("integer lanes")
                };
                let call_name = format!("llvm.{kind}.v{}i{bits}", lanes_of_vector(&first_type));
                combined = self.scalar_call(
                    cx,
                    operation,
                    &call_name,
                    &first_type,
                    &[combined, piece],
                    true,
                );
            } else {
                combined = {
                    let op = reduction_op(&kind);
                    cx.build_value(
                        cx.block_of(operation),
                        op,
                        &first_type,
                        &[combined, piece],
                        piece_properties(cx.context, op, operation, Fields::new())
                            .expect("a piece record"),
                    )
                };
            }
        }
        let mut result: Option<ValueId> = None;
        for piece in std::iter::once(combined).chain(rest) {
            let piece_type = cx.value_type(piece);
            let call_name = regex_lanes(&name, lanes_of_vector(&piece_type));
            let reduced = self.scalar_call(cx, operation, &call_name, &ty, &[piece], true);
            result = Some(match result {
                None => reduced,
                Some(r) if minmax => {
                    let LlvmType::Integer(bits) = ty else {
                        panic!("an integer reduction")
                    };
                    self.scalar_call(
                        cx,
                        operation,
                        &format!("llvm.{kind}.i{bits}"),
                        &ty,
                        &[r, reduced],
                        false,
                    )
                }
                Some(r) => {
                    let op = reduction_op(&kind);
                    cx.build_value(
                        cx.block_of(operation),
                        op,
                        &ty,
                        &[r, reduced],
                        piece_properties(cx.context, op, operation, Fields::new())
                            .expect("a piece record"),
                    )
                }
            });
        }
        result.expect("a reduction")
    }
}

impl Legalizer<'_> {
    /// Piece `number` of masked load or store `anchor`, `offset` bytes into its memory: the same
    /// call on the pieces of its data and mask, after the pieces before it in the state chain.
    /// The loaded piece, none for a store.
    fn masked_part(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        number: u64,
        part_type: &LlvmType,
        offset: i64,
    ) -> Option<ValueId> {
        let parts = super::masked_memory::masked_parts(cx, anchor).expect("a masked call");
        let mask_piece = self.get_piece(cx, parts.mask, number as i64);
        let (name, function_type) = super::masked_memory::masked_signature(
            cx,
            anchor,
            part_type,
            &cx.value_type(mask_piece),
            None,
        );
        cx.declare_function(&name, &function_type);
        let address = self.address(cx, anchor, parts.pointer, offset);
        let mut arguments: Vec<ValueId> = Vec::new();
        if let Some(stored) = parts.stored {
            arguments.push(self.get_piece(cx, stored, number as i64));
        }
        arguments.push(address);
        if let Some(align) = parts.align {
            let aligned = if offset != 0 {
                gcd(align, offset)
            } else {
                align
            };
            arguments.push(integer(cx, anchor, i128::from(aligned), 32));
        }
        arguments.push(mask_piece);
        if let Some(passthru) = parts.passthru {
            arguments.push(self.get_piece(cx, passthru, number as i64));
        }
        let state = self.piece_state(cx, anchor);
        // The callee's address, a definition nothing reads.
        constant(
            cx,
            anchor,
            Const::Global(LlvmType::Pointer { address_space: 0 }, name.clone()),
        );
        let mut fields = Fields::new()
            .function_type(&function_type)
            .num_arguments(arguments.len());
        fields.set("callee_name", name);
        let result_type = if parts.stored.is_some() {
            LlvmType::Void
        } else {
            part_type.clone()
        };
        let call = self.emit(
            cx,
            anchor,
            GenericOp::BuiltinCall,
            &result_type,
            &arguments,
            state,
            None,
            fields,
        );
        if parts.stored.is_some() {
            None
        } else {
            Some(cx.result(call))
        }
    }
}

impl Legalizer<'_> {
    /// A shuffle that takes lane k of a different source for each of its lanes, as a column of a
    /// transpose: a tree of interleaves, each of the low or high halves of two values, units of
    /// one lane first, then of two and so on, as LLVM lowers the strided shuffles of a transpose.
    /// None for any other shuffle.
    fn transpose(
        &mut self,
        cx: Cx<'_, '_>,
        anchor: OperationId,
        selected: &[Option<(ValueId, u64)>],
        ty: &LlvmType,
    ) -> Option<ValueId> {
        let lanes = lanes_of_vector(ty);
        if lanes < 2 || lanes & (lanes - 1) != 0 || selected.len() as u64 != lanes {
            return None;
        }
        let items: Vec<(ValueId, u64)> = selected.iter().flatten().copied().collect();
        let mut values: Vec<ValueId> = items.iter().map(|i| i.0).collect();
        let positions: HashSet<u64> = items.iter().map(|i| i.1).collect();
        let distinct: HashSet<ValueId> = values.iter().copied().collect();
        if items.len() as u64 != lanes || distinct.len() as u64 != lanes || positions.len() != 1 {
            return None;
        }
        let source = cx.value_type(values[0]);
        if !matches!(source, LlvmType::Vector { .. })
            || element_type_of(&source) != element_type_of(ty)
            || values.iter().any(|&v| cx.value_type(v) != source)
            || !lanes_of_vector(&source).is_multiple_of(lanes)
            || lanes_of_vector(&source) & (lanes_of_vector(&source) - 1) != 0
        {
            return None;
        }
        let width = lanes_of_vector(&source);
        let part = width.min(self.policy.interleave_lanes(&source));
        let element = element_type_of(&source);
        // A unit of several lanes is one integer lane of its width where one fits.
        let bits = match element {
            LlvmType::Integer(_) | LlvmType::Float | LlvmType::Double => {
                Some(size_in_bits(cx, &element))
            }
            _ => None,
        };
        let mut position = *positions.iter().next().unwrap();
        let mut unit = 1u64;
        while values.len() > 1 {
            // Within parts while the units are smaller than a part, then across them.
            let span = if unit < part { part } else { width };
            let half = span / unit / 2;
            let base = position - position % span;
            let local = position % span / unit;
            let high = local >= half;
            let mut level = source.clone();
            if unit > 1 && bits.is_some_and(|b| u64::from(b) * unit <= 64) {
                level = vector_of(
                    width / unit,
                    &LlvmType::Integer(bits.unwrap() * unit as u32),
                );
            }
            let step = if level != source { 1 } else { unit };
            let count = width / unit * step;
            let mut indices: Vec<Option<u64>> = Vec::new();
            let mut start = 0;
            while start < width / unit {
                for q in 0..span / unit {
                    let first = (start + q / 2 + if high { half } else { 0 }) * step;
                    for t in 0..step {
                        indices.push(Some(first + t + if q % 2 == 1 { count } else { 0 }));
                    }
                }
                start += span / unit;
            }
            let mask_text: Vec<String> = indices
                .iter()
                .map(|i| format!("i32 {}", i.unwrap()))
                .collect();
            let mask_type = vector_of(count, &LlvmType::Integer(32));
            let mut next = Vec::new();
            for pair in values.chunks(2) {
                let a = self.recast(cx, anchor, pair[0], &level);
                let b = self.recast(cx, anchor, pair[1], &level);
                let mask = constant(
                    cx,
                    anchor,
                    Const::Text(mask_type.clone(), format!("<{}>", mask_text.join(", "))),
                );
                next.push(
                    cx.build_value(
                        cx.block_of(anchor),
                        GenericOp::ShuffleVector,
                        &level,
                        &[a, b, mask],
                        piece_properties(
                            cx.context,
                            GenericOp::ShuffleVector,
                            anchor,
                            Fields::new(),
                        )
                        .expect("a piece record"),
                    ),
                );
            }
            values = next;
            // Unit `local` of a half is unit `local % half` of twice the lanes.
            position = base + local % half * 2 * unit;
            unit *= 2;
        }
        values[0] = self.recast(cx, anchor, values[0], &source);
        if width == lanes {
            return Some(values[0]);
        }
        let mask_text: Vec<String> = (0..lanes)
            .map(|t| format!("i32 {}", position + t))
            .collect();
        let mask_type = vector_of(lanes, &LlvmType::Integer(32));
        let poison = constant(cx, anchor, Const::Poison(source));
        let mask = constant(
            cx,
            anchor,
            Const::Text(mask_type, format!("<{}>", mask_text.join(", "))),
        );
        Some(
            cx.build_value(
                cx.block_of(anchor),
                GenericOp::ShuffleVector,
                ty,
                &[values[0], poison, mask],
                piece_properties(cx.context, GenericOp::ShuffleVector, anchor, Fields::new())
                    .expect("a piece record"),
            ),
        )
    }
}

impl Legalizer<'_> {
    /// A new stack slot for a vector of `ty` in the entry block, and its alignment: the vector's,
    /// at most the stack's.
    fn stack_slot(&mut self, cx: Cx<'_, '_>, ty: &LlvmType) -> (ValueId, i64) {
        let llvm = ty.to_llvm().expect("a sized vector");
        let mut align = cx
            .layout
            .abi_alignment(&llvm.types, llvm.get())
            .expect("an alignment");
        if let Some(stack) = cx.layout.stack_alignment() {
            align = align.min(stack);
        }
        let entry = cx.function.entry(cx.context).expect("an entry block");
        let anchor = cx.context.block(entry).operations()[0];
        let one = integer(cx, anchor, 1, 32);
        let mut fields = Fields::new().align(align as i64);
        fields.set("allocated_type", Type::Llvm(ty.mir_text()));
        let pointer = LlvmType::Pointer {
            address_space: cx.layout.alloca_address_space(),
        };
        let block = cx.block_of(anchor);
        let properties = piece_properties(cx.context, GenericOp::Alloca, anchor, fields)
            .expect("a piece record");
        let slot = cx.build_value(block, GenericOp::Alloca, &pointer, &[one], properties);
        (slot, align as i64)
    }

    /// Store the vector `operation` indexes into a new stack slot, part by part in the form
    /// `lanes` gives, in front of `operation`: the slot, its alignment, the address of the lane at
    /// the index, clamped to the lanes, and the state after the stores.
    fn stack_store(
        &mut self,
        cx: Cx<'_, '_>,
        operation: OperationId,
        lanes: bool,
    ) -> (ValueId, i64, ValueId, ValueId) {
        let inputs = matchers::data_inputs(cx.context, operation);
        let (vector, mut index) = (inputs[0], *inputs.last().unwrap());
        let ty = cx.value_type(vector);
        let (slot, align) = self.stack_slot(cx, &ty);
        let block = cx.block_of(operation);
        let mut state = cx.context.block(block).arguments()[0];
        assert!(cx.context.value(state).ty == Type::State);
        let llvm = ty.to_llvm().expect("a sized vector");
        let alloc = cx
            .layout
            .alloc_size(&llvm.types, llvm.get())
            .expect("a size") as i64;
        let (mut offset, mut start) = (0i64, 0u64);
        for (n, part_type) in self.part_types(&ty, lanes).iter().enumerate() {
            let part = if lanes {
                self.get_lane(cx, operation, vector, n as i64)
            } else {
                self.get_piece(cx, vector, n as i64)
            };
            // The slot holds a whole padded piece: no need to leave its padding out.
            let size = t_store_size(cx, part_type).expect("a sized part") as i64;
            let whole = offset + size <= alloc;
            let count = if whole {
                lanes_if_vector(part_type)
            } else {
                lanes_of_vector(&ty) - start
            };
            state = self.store_part(cx, operation, part, slot, offset, count, state, align);
            offset += size;
            start += lanes_if_vector(part_type);
        }
        let LlvmType::Integer(index_bits) = cx.value_type(index) else {
            panic!("an integer index")
        };
        let index_type = LlvmType::Integer(index_bits);
        let count = lanes_of_vector(&ty);
        let last = integer(cx, operation, i128::from(count - 1), index_bits);
        if count & (count - 1) == 0 {
            index = cx.build_value(
                cx.block_of(operation),
                GenericOp::And,
                &index_type,
                &[index, last],
                piece_properties(cx.context, GenericOp::And, operation, Fields::new())
                    .expect("a piece record"),
            );
        } else {
            let properties = piece_properties(
                cx.context,
                GenericOp::Icmp,
                operation,
                Fields::new().pred(crate::mir::generic::Predicate::Ult),
            )
            .expect("a piece record");
            let below = cx.build_value(
                cx.block_of(operation),
                GenericOp::Icmp,
                LlvmType::Integer(1),
                &[index, last],
                properties,
            );
            index = cx.build_value(
                cx.block_of(operation),
                GenericOp::Select,
                &index_type,
                &[below, index, last],
                piece_properties(cx.context, GenericOp::Select, operation, Fields::new())
                    .expect("a piece record"),
            );
        }
        let bits = cx
            .layout
            .index_size_bits(cx.layout.alloca_address_space())
            .unwrap_or(64) as u32;
        if index_bits != bits {
            let name = if index_bits < bits {
                GenericOp::Zext
            } else {
                GenericOp::Trunc
            };
            index = cx.build_value(
                cx.block_of(operation),
                name,
                LlvmType::Integer(bits),
                &[index],
                piece_properties(cx.context, name, operation, Fields::new())
                    .expect("a piece record"),
            );
        }
        let size = t_store_size(cx, &element_type_of(&ty)).expect("a sized element") as i128;
        if size != 1 {
            let factor = integer(cx, operation, size, bits);
            index = cx.build_value(
                cx.block_of(operation),
                GenericOp::Mul,
                LlvmType::Integer(bits),
                &[index, factor],
                piece_properties(cx.context, GenericOp::Mul, operation, Fields::new())
                    .expect("a piece record"),
            );
        }
        let pointer = cx.value_type(slot);
        let address = cx.build_value(
            cx.block_of(operation),
            GenericOp::PtrAdd,
            &pointer,
            &[slot, index],
            piece_properties(cx.context, GenericOp::PtrAdd, operation, Fields::new())
                .expect("a piece record"),
        );
        (slot, align, address, state)
    }

    /// An `extractelement` at a variable index: the vector stored to a stack slot, the lane
    /// loaded from it.
    fn stack_extract(&mut self, cx: Cx<'_, '_>, operation: OperationId, lanes: bool) -> ValueId {
        let (_, align, address, state) = self.stack_store(cx, operation, lanes);
        let ty = cx.value_type(cx.result(operation));
        let size = t_store_size(cx, &ty).expect("a sized lane") as i64;
        let block = cx.block_of(operation);
        let properties = piece_properties(
            cx.context,
            GenericOp::Load,
            operation,
            Fields::new().align(gcd(align, size)),
        )
        .expect("a piece record");
        let [value, outgoing] = crate::isel::generic_build::build_values(
            cx.context,
            block,
            GenericOp::Load,
            [(&ty).result_type(), Type::State],
            &[address, state],
            properties,
        )[..] else {
            unreachable!("a value and a state")
        };
        self.record_split_state(operation, outgoing);
        value
    }

    /// The parts of an `insertelement` at a variable index: the vector stored to a stack slot, the
    /// lane stored over it, and the vector loaded back in the form `lanes` gives.
    fn stack_insert(
        &mut self,
        cx: Cx<'_, '_>,
        operation: OperationId,
        lanes: bool,
    ) -> Vec<ValueId> {
        if let Some(parts) = self.stack_parts.get(&operation) {
            return parts.clone();
        }
        let (slot, align, address, state) = self.stack_store(cx, operation, lanes);
        let lane = matchers::data_inputs(cx.context, operation)[1];
        let lane_size = t_store_size(cx, &cx.value_type(lane)).expect("a sized lane") as i64;
        let block = cx.block_of(operation);
        let properties = piece_properties(
            cx.context,
            GenericOp::Store,
            operation,
            Fields::new().align(gcd(align, lane_size)),
        )
        .expect("a piece record");
        let store_state = crate::isel::generic_build::build_values(
            cx.context,
            block,
            GenericOp::Store,
            [Type::State],
            &[lane, address, state],
            properties,
        )[0];
        self.record_split_state(operation, store_state);
        let state = store_state;
        let ty = cx.value_type(cx.result(operation));
        let llvm = ty.to_llvm().expect("a sized vector");
        let alloc = cx
            .layout
            .alloc_size(&llvm.types, llvm.get())
            .expect("a size") as i64;
        let mut parts = Vec::new();
        let (mut offset, mut start) = (0i64, 0u64);
        for part_type in self.part_types(&ty, lanes) {
            let size = t_store_size(cx, &part_type).expect("a sized part") as i64;
            let whole = offset + size <= alloc;
            let count = if whole {
                lanes_if_vector(&part_type)
            } else {
                lanes_of_vector(&ty) - start
            };
            parts.push(self.load_part(
                cx,
                operation,
                slot,
                offset,
                &part_type,
                count,
                Some(state),
                align,
            ));
            offset += size;
            start += lanes_if_vector(&part_type);
        }
        self.stack_parts.insert(operation, parts.clone());
        parts
    }
}

/// The first index of vector GEP `anchor` already multiplied by its stride, where a vector form of
/// the GEP built that product (a gather's byte offsets, `isel/gather.rs`), in the GEP's block: a
/// lane of it is then the lane's offset as it is, with no scalar multiply. Gram-Schmidt stores the
/// lanes of the column it gathered: the stores read the gather's offsets instead of multiplying
/// each index by the row's 9600 bytes again (Python `_scaled_lanes`).
fn scaled_lanes(cx: Cx<'_, '_>, anchor: OperationId, index: ValueId) -> Option<ValueId> {
    let record = match matchers::generic(cx.context, anchor) {
        crate::mir::generic::GenericProps::Gep(r) => r.source_element_type.clone(),
        _ => panic!("a gep"),
    };
    let Type::Llvm(text) = record else {
        panic!("a source element type")
    };
    let source = LlvmType::from_mir_text(&text);
    let llvm = source.to_llvm().expect("a sized type");
    let stride = cx
        .layout
        .alloc_size(&llvm.types, llvm.get())
        .expect("a size") as i128;
    let index_type = cx.value_type(index);
    let LlvmType::Vector { element, .. } = &index_type else {
        return None;
    };
    let LlvmType::Integer(element_bits) = **element else {
        return None;
    };
    if stride == 1 || cx.layout.index_size_bits(0).ok() != Some(u64::from(element_bits)) {
        return None;
    }
    let block = cx.context.operation(anchor).block;
    for &use_ in cx.context.value(index).uses() {
        let crate::ir::OperandOwner::Operation(reader) = cx.context.operand(use_).owner else {
            continue;
        };
        if cx.context.opcode(reader) != GenericOp::Mul.id()
            || cx.context.operation(reader).block != block
        {
            continue;
        }
        let result = cx.context.operation(reader).results()[0];
        if cx.value_type(result) != index_type {
            continue;
        }
        let other: Vec<ValueId> = matchers::data_inputs(cx.context, reader)
            .into_iter()
            .filter(|&v| v != index)
            .collect();
        if other.len() == 1 && crate::isel::gather::splat_constant(cx, other[0]) == Some(stride) {
            return Some(result);
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mir::{MIFunction, new_context};

    #[test]
    fn nested_gep_only_checks_the_requested_lane() {
        let expr = GepLanes::decode("<2 x ptr> getelementptr (i8, <2 x ptr> getelementptr inbounds (i32, ptr @a, <2 x i64> <i64 7, i32 3>), i64 4)").unwrap();
        assert_eq!(
            expr.lane(0).unwrap(),
            "getelementptr (i8, ptr getelementptr inbounds (i32, ptr @a, i64 7), i64 4)"
        );
        assert_eq!(expr.lane(1), None);
    }

    #[test]
    fn constant_gep_lanes_are_shared_and_padding_repeats_the_last_lane() {
        let mut context = new_context();
        let function = MIFunction::new(&mut context, "f");
        context.add_block(function.body, "entry", Default::default());
        let mut data = None;
        let cx = RewriteContext::new(&mut context, &function, &mut data, ());
        let ty = vector_of(2, &LlvmType::Pointer { address_space: 0 });
        let mut cache = HashMap::default();
        for base in ["@a", "@b"] {
            let gep = Const::Text(
                ty.clone(),
                format!("getelementptr (i32, ptr {base}, <2 x i64> <i64 7, i64 -3>)"),
            );
            let value = crate::isel::generic_build::build_constant(cx.context, cx.function, &gep);
            for (lane, index) in [(1, -3), (0, 7), (2, -3)] {
                let Const::Text(_, text) = read_constant_lane(&cx, value, lane, Some(&mut cache))
                else {
                    panic!("a scalar GEP")
                };
                assert_eq!(
                    text,
                    format!("getelementptr (i32, ptr {base}, i64 {index})")
                );
            }
        }
        assert_eq!(cache.len(), 2);
    }
}
