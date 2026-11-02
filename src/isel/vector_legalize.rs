//! The vector legalization engine (Python's `legalize_vectors()` in `isel/vector_legalize.py`),
//! decisions first: which operations of a connected vector graph go lane by lane and which block
//! arguments become lanes. The rewriting of the operations is not ported yet.
use super::rewrite::{RewriteContext, matchers};
use super::vector_masks::{element_type_of, lanes_of_vector};
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::mir::{GenericOp, LlvmType, Type};
use std::collections::HashSet;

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
    fn operation_action(&self, cx: &RewriteContext<'_, ()>, operation: OperationId) -> OperationAction;
    fn pieces(&self, ty: &LlvmType) -> Vec<LlvmType>;
    /// The lanes `operation` works on at once where it has no form for whole pieces of its
    /// values, none where it has.
    fn narrow_lanes(&self, _cx: &RewriteContext<'_, ()>, _operation: OperationId) -> Option<u64> {
        None
    }
    /// Whether `name` is one of the target's own intrinsics, which selection takes as they are.
    fn target_intrinsic(&self, _name: &str) -> bool {
        false
    }
    /// What putting one lane of `ty` into a vector costs, and taking one out.
    fn lane_costs(&self, _ty: &LlvmType) -> (u64, u64) {
        (2, 2)
    }
}

/// Cost beyond any real one.
pub const INFINITE: u64 = 1 << 20;

pub fn is_constant(cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
    super::vector_components::is_constant_operation(cx.context.opcode(operation))
}

const LANEWISE: [GenericOp; 37] = [
    GenericOp::Add, GenericOp::Sub, GenericOp::Mul, GenericOp::Udiv, GenericOp::Sdiv, GenericOp::Urem,
    GenericOp::Srem, GenericOp::And, GenericOp::Or, GenericOp::Xor, GenericOp::Shl, GenericOp::Lshr,
    GenericOp::Ashr, GenericOp::Fadd, GenericOp::Fsub, GenericOp::Fmul, GenericOp::Fdiv, GenericOp::Frem,
    GenericOp::Fneg, GenericOp::Freeze, GenericOp::Icmp, GenericOp::Fcmp, GenericOp::Select,
    GenericOp::Trunc, GenericOp::Zext, GenericOp::Sext, GenericOp::Fptrunc, GenericOp::Fpext,
    GenericOp::Fptosi, GenericOp::Fptoui, GenericOp::Sitofp, GenericOp::Uitofp, GenericOp::Ptrtoint,
    GenericOp::Inttoptr, GenericOp::Ptrtoaddr, GenericOp::AddrSpaceCast, GenericOp::Bitcast,
];

pub fn is_lanewise(op: GenericOp) -> bool {
    LANEWISE.contains(&op)
}

/// Intrinsics that apply to each lane on its own (LangRef's "element-wise").
const ELEMENTWISE: [&str; 51] = [
    "abs", "bitreverse", "bswap", "canonicalize", "ceil", "copysign", "cos", "ctlz", "ctpop", "cttz", "exp",
    "exp10", "exp2", "fabs", "floor", "fma", "fmuladd", "fptosi.sat", "fptoui.sat", "fshl", "fshr",
    "is.fpclass", "ldexp", "llrint", "llround", "log", "log10", "log2", "lrint", "lround", "maximum",
    "maximumnum", "maxnum", "minimum", "minimumnum", "minnum", "nearbyint", "pow", "powi", "rint", "round",
    "roundeven", "sadd.sat", "sin", "smax", "smin", "sqrt", "sshl.sat", "ssub.sat", "tan", "trunc",
];
const ELEMENTWISE_SATURATING: [&str; 4] = ["uadd.sat", "ushl.sat", "usub.sat", "umax"];

/// The scalar intrinsic one lane of the element-wise vector intrinsic `name` calls: each vector
/// type in its name becomes its element type, as `llvm.fmuladd.v4f64` becomes `llvm.fmuladd.f64`.
pub fn lane_intrinsic(name: &str) -> Option<String> {
    for stem in ELEMENTWISE.iter().chain(ELEMENTWISE_SATURATING.iter()).chain(["umin"].iter()) {
        let prefix = format!("llvm.{stem}.");
        let Some(rest) = name.strip_prefix(&prefix) else { continue };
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
        let parts: Vec<&str> = lanes.iter().zip(&suffixes).map(|(l, s)| l.unwrap_or(s)).collect();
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
    cx.context.operation(operation).results().iter().copied().filter(|&r| cx.context.value(r).ty != Type::State).collect()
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
pub fn rejects(policy: &dyn VectorPolicy, cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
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
}

impl<'p> Legalizer<'p> {
    pub fn new(policy: &'p dyn VectorPolicy) -> Self {
        Legalizer { policy, unrolled: HashSet::new(), lane_arguments: HashSet::new(), stacked: HashSet::new() }
    }

    /// Whether `value` has a vector type the policy splits into pieces.
    pub fn split_type(&self, cx: &RewriteContext<'_, ()>, value: ValueId) -> bool {
        vector_type(cx, value).is_some_and(|t| matches!(self.policy.type_action(&t), TypeAction::Split | TypeAction::Widen))
    }

    /// A vector compare: its mask's users make its chunks.
    pub fn mask_compare(cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
        let compare = [GenericOp::Icmp, GenericOp::Fcmp].iter().any(|o| o.id() == cx.context.opcode(operation));
        compare && vector_type(cx, cx.result(operation)).is_some()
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
        let touches_split = data_results(cx, operation).into_iter().chain(inputs(cx, operation)).any(|v| self.split_type(cx, v));
        touches_split && !Self::mask_compare(cx, operation) && self.problem(cx, operation, false).is_some()
    }

    /// Why `operation` cannot be rewritten lane by lane (`lanes`) or on the pieces of its
    /// vectors; none where it can. (The pieces of masked memory and bitcasts are the policy's.)
    pub fn problem(&self, cx: &RewriteContext<'_, ()>, operation: OperationId, lanes: bool) -> Option<String> {
        let name = GenericOp::from_id(cx.context.opcode(operation))?;
        match name {
            GenericOp::Load | GenericOp::Store => {
                let (volatile, ordered, elementwise) = match matchers::generic(cx.context, operation) {
                    crate::mir::generic::GenericProps::Load(r) => (r.volatile, r.ordering.is_some(), r.elementwise),
                    crate::mir::generic::GenericProps::Store(r) => (r.volatile, r.ordering.is_some(), false),
                    _ => return None,
                };
                if volatile || ordered || (name == GenericOp::Load && elementwise) {
                    return Some("Cannot split volatile or atomic vector memory".into());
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
                        return Some("Cannot index lanes narrower than a byte at a variable index".into());
                    }
                }
            }
            GenericOp::ShuffleVector => {}
            op if (lanes && (is_lanewise(op) || op == GenericOp::Gep)) || (!lanes && self.piece_rewritable(cx, operation)) => {}
            GenericOp::Gather if lanes => return Some("Cannot unroll a gather".into()),
            GenericOp::BuiltinCall if lanes => {
                let target = cx.callee_name(operation).unwrap_or_default();
                let args = cx.call_arguments(operation);
                if target.starts_with("llvm.vector.reduce.") {
                    let kind = target.split('.').nth(3).unwrap_or("");
                    if !["add", "mul", "and", "or", "xor", "smax", "smin", "umax", "umin"].contains(&kind) || args.len() != 1 {
                        return Some(format!("Cannot scalarize vector reduction {target}"));
                    }
                } else if lane_intrinsic(&target).is_some() {
                    let result = vector_type(cx, cx.result(operation));
                    let variadic = matchers::call_view(cx.context, operation).is_some_and(|v| match v.function_type {
                        Type::Llvm(text) => matches!(LlvmType::from_mir_text(text), LlvmType::Function { variadic: true, .. }),
                        _ => false,
                    });
                    let bad_lanes = |t: &LlvmType, r: &LlvmType| lanes_of_vector(t) != lanes_of_vector(r);
                    match result {
                        Some(r) if !variadic && !args.iter().filter_map(|&a| vector_type(cx, a)).any(|t| bad_lanes(&t, &r)) => {}
                        _ => return Some(format!("Invalid element-wise vector intrinsic {target}")),
                    }
                } else {
                    return Some(format!("Cannot scalarize vector call {target}"));
                }
            }
            other => return Some(format!("Cannot legalize vector operation {other:?}")),
        }
        None
    }

    /// What can be rewritten on pieces.
    fn piece_rewritable(&self, cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
        let Some(name) = GenericOp::from_id(cx.context.opcode(operation)) else { return false };
        match name {
            GenericOp::BuiltinCall => {
                let target = cx.callee_name(operation).unwrap_or_default();
                if target.starts_with("llvm.masked.load.") || target.starts_with("llvm.masked.store.") {
                    return true;
                }
                if target.starts_with("llvm.vector.reduce.") {
                    let kind = target.split('.').nth(3).unwrap_or("");
                    return ["add", "mul", "and", "or", "xor", "smax", "smin", "umax", "umin"].contains(&kind);
                }
                lane_intrinsic(&target).is_some()
            }
            GenericOp::Bitcast => {
                let source = cx.value_type(matchers::data_inputs(cx.context, operation)[0]);
                let result = cx.value_type(cx.result(operation));
                if !(matches!(source, LlvmType::Vector { .. }) && matches!(result, LlvmType::Vector { .. })) {
                    return false;
                }
                if lanes_of_vector(&source) == lanes_of_vector(&result) {
                    return true;
                }
                // Pieces of the same bytes cast one to one.
                let sizes = |t: &LlvmType| -> Vec<Option<u64>> {
                    self.policy.pieces(t).iter().map(|p| t_store_size(cx, p)).collect()
                };
                sizes(&source) == sizes(&result)
            }
            GenericOp::Load | GenericOp::Store | GenericOp::ExtractElement | GenericOp::InsertElement
            | GenericOp::ShuffleVector | GenericOp::Gather => true,
            op => is_lanewise(op) && !matches!(op, GenericOp::Icmp | GenericOp::Fcmp | GenericOp::Select),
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
        data_results(cx, operation).into_iter().chain(inputs(cx, operation)).any(|v| self.split_type(cx, v))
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
            && matchers::int_constant(cx.context, matchers::data_inputs(cx.context, operation)[1]).is_some()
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
                        if Self::constant_extract(cx, user) { 1 } else { lanes }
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
    pub fn decide(&mut self, cx: &RewriteContext<'_, ()>, component: &[OperationId], arguments: &[ValueId]) {
        if !component.iter().any(|&op| self.must_unroll(cx, op)) {
            return;
        }
        enum Node {
            Operation(OperationId),
            Argument(ValueId),
        }
        let mut nodes: Vec<Node> =
            component.iter().filter(|&&op| !Self::constant_extract(cx, op)).map(|&op| Node::Operation(op)).collect();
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
                    costs.push((packed, self.unrolled_cost(cx, *op)));
                }
                Node::Argument(a) => {
                    let ValueProducer::Block(b) = cx.context.value(*a).owner else { unreachable!() };
                    costs.push((0, if abi.contains(&Some(b)) { INFINITE } else { 0 }));
                }
            }
        }
        let mut pairs: Vec<(usize, usize, u64)> = Vec::new();
        for (n, node) in nodes.iter().enumerate() {
            let reads: Vec<ValueId> = match node {
                Node::Operation(op) => inputs(cx, *op),
                Node::Argument(a) => {
                    let ValueProducer::Block(b) = cx.context.value(*a).owner else { unreachable!() };
                    let index = cx.context.value(*a).number;
                    cx.context.block(b).incoming().iter().map(|&e| matchers::operand_value(cx.context, cx.context.edge(e).operands()[index])).collect()
                }
            };
            for value in reads {
                let Some(ty) = vector_type(cx, value) else { continue };
                let producer = match cx.context.value(value).owner {
                    ValueProducer::Operation(o) => Node::Operation(o),
                    ValueProducer::Block(_) => Node::Argument(value),
                };
                let Some(other) = number(&producer) else { continue };
                let (insert, extract) = if element_type_of(&ty) == LlvmType::Integer(1) {
                    (INFINITE, INFINITE)
                } else {
                    let (i, e) = self.policy.lane_costs(&ty);
                    (i * lanes_of_vector(&ty), e * lanes_of_vector(&ty))
                };
                // Read whole from lanes: an insert per lane; read as lanes from a whole vector:
                // an extract per lane.
                pairs.push((n, other, insert));
                pairs.push((other, n, extract));
            }
        }
        // A constant-index extract takes one lane out where what it reads stays whole.
        for &op in component {
            if !Self::constant_extract(cx, op) {
                continue;
            }
            let value = matchers::data_inputs(cx.context, op)[0];
            let Some(ty) = vector_type(cx, value) else { continue };
            let producer = match cx.context.value(value).owner {
                ValueProducer::Operation(o) => Node::Operation(o),
                ValueProducer::Block(_) => Node::Argument(value),
            };
            if let Some(other) = number(&producer) {
                let (packed, unrolled) = costs[other];
                let extract = self.policy.lane_costs(&ty).1;
                costs[other] = (INFINITE.min(packed + extract), unrolled);
            }
        }
        let mut lanes = crate::graph::min_cut::second_side(&costs, &pairs);
        // An operation that can go neither way goes lane by lane, where the rewriting reports why
        // it cannot.
        lanes.extend(costs.iter().enumerate().filter(|(_, c)| c.0 >= INFINITE).map(|(n, _)| n));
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

fn t_store_size(cx: &RewriteContext<'_, ()>, ty: &LlvmType) -> Option<u64> {
    ty.to_llvm().and_then(|t| cx.layout.store_size(&t).ok()).map(|s| s as u64)
}
