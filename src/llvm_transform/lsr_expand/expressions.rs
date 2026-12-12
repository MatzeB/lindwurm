//! Flat, interned expansion DAG. Projection and destruction never recurse.
use super::*;
use crate::llvm_analysis::recurrence::{
    Expression, ExpressionData, Factor, Linear, RecurrenceError, Term, TermId,
};
use num_traits::{One, Zero};

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub(super) struct NodeId(usize);
/// Counter identity apart from its loop-invariant initial offset.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub(super) struct CounterFamily {
    header: BlockId,
    ty: Type,
    base: Option<ValueId>,
    step: Linear,
}
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub(super) enum Kind {
    Constant(BigInt),
    Unknown(ValueId),
    Sum(Vec<NodeId>),
    Scale(BigInt, NodeId),
    Binary(Opcode, NodeId, NodeId),
    ByteGep(NodeId, NodeId),
    /// A bound of two operands; with `true` a link of a longer bound's chain, which Python's
    /// `_min_max` emits without looking it up, apart from a whole bound of the same operands.
    MinMax(MinMaxKind, NodeId, NodeId, bool),
    Cast(Opcode, NodeId),
    Counter {
        header: BlockId,
        start: NodeId,
        step: NodeId,
    },
}
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub(super) struct Node {
    pub ty: Type,
    pub kind: Kind,
}
impl Kind {
    pub fn children(&self) -> Vec<NodeId> {
        match self {
            Self::Constant(_) | Self::Unknown(_) => vec![],
            Self::Sum(values) => values.clone(),
            Self::Scale(_, value) | Self::Cast(_, value) => vec![*value],
            Self::Binary(_, a, b) | Self::ByteGep(a, b) | Self::MinMax(_, a, b, _) => vec![*a, *b],
            Self::Counter { start, step, .. } => vec![*start, *step],
        }
    }
}
#[derive(Clone)]
struct Info {
    node: Node,
    depth: i32,
    pointer: bool,
    varies: HashSet<BlockId>,
}
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
enum ProjectionKey {
    Form(Linear, Option<ValueId>, Type),
    Term(TermId),
    PointerRec(TermId, ValueId, Type),
}
impl ProjectionKey {
    fn form(form: &Linear) -> Self {
        Self::Form(form.clone(), None, Type::Integer(form.bits()))
    }
}
type LinearParts = (Option<ValueId>, Vec<(ProjectionKey, BigInt)>);
#[derive(Clone, Default)]
pub(super) struct Nodes {
    nodes: Vec<Info>,
    interned: HashMap<Node, NodeId>,
    projected: HashMap<ProjectionKey, NodeId>,
    lowered: HashMap<NodeId, NodeId>,
    /// The steps of a sum or product: Python's `_add` and `_product` emit them one after the
    /// other without remembering them, so only the six instructions before the insertion point
    /// can supply one again (`_scan`), not an earlier expansion that began with the same operands.
    steps: HashSet<NodeId>,
    counter_forms: HashMap<NodeId, (BlockId, Expression)>,
}
impl Nodes {
    pub fn is_step(&self, id: NodeId) -> bool {
        self.steps.contains(&id)
    }
    pub fn counter_form(&self, id: NodeId) -> Option<&(BlockId, Expression)> {
        self.counter_forms.get(&id)
    }
    pub fn counter_family(&self, id: NodeId) -> Option<CounterFamily> {
        let (header, expression) = self.counter_form(id)?;
        Some(CounterFamily {
            header: *header,
            ty: expression.ty.clone(),
            base: expression.base,
            step: expression.step.clone(),
        })
    }
    fn counter(
        &mut self,
        expression: &Expression,
        header: BlockId,
        start: NodeId,
        step: NodeId,
        e: &InstructionEmitter<'_, '_>,
    ) -> Result<NodeId, ExpansionError> {
        let id = self.make(
            expression.ty.clone(),
            Kind::Counter {
                header,
                start,
                step,
            },
            e,
        )?;
        self.counter_forms.insert(id, (header, expression.clone()));
        Ok(id)
    }
    pub fn node(&self, id: NodeId) -> &Node {
        &self.nodes[id.0].node
    }
    fn depth(&self, id: NodeId) -> i32 {
        self.nodes[id.0].depth
    }
    pub fn invariant(&self, id: NodeId, header: BlockId) -> bool {
        !self.nodes[id.0].varies.contains(&header)
    }
    pub fn contains_counter(&self, root: NodeId) -> bool {
        let mut pending = vec![root];
        let mut seen = HashSet::default();
        while let Some(id) = pending.pop() {
            if !seen.insert(id) {
                continue;
            }
            if matches!(self.node(id).kind, Kind::Counter { .. }) {
                return true;
            }
            pending.extend(self.node(id).kind.children());
        }
        false
    }
    pub fn children_read_post_increment(&self, id: NodeId, headers: &HashSet<BlockId>) -> bool {
        if headers.is_empty() {
            return false;
        }
        let mut pending = self.node(id).kind.children();
        let mut seen = HashSet::default();
        while let Some(id) = pending.pop() {
            if !seen.insert(id) {
                continue;
            }
            if matches!(self.node(id).kind, Kind::Counter { header, .. } if headers.contains(&header))
            {
                return true;
            }
            pending.extend(self.node(id).kind.children());
        }
        false
    }
    fn intern(
        &mut self,
        node: Node,
        e: &InstructionEmitter<'_, '_>,
    ) -> Result<NodeId, ExpansionError> {
        if let Some(id) = self.interned.get(&node) {
            return Ok(*id);
        }
        e.bits(&node.ty)?;
        let space = e.pointer(&node.ty)?;
        let pointer = space.is_some();
        if let Some(space) = space
            && matches!(
                node.kind,
                Kind::Sum(_) | Kind::ByteGep(..) | Kind::Counter { .. }
            )
        {
            let pointer_bits = e.layout.pointer_size_bits(space)?;
            let index_bits = e.layout.index_size_bits(space)?;
            if pointer_bits != index_bits {
                return Err(ExpansionError::PointerIndexWidth {
                    address_space: space,
                    pointer_bits,
                    index_bits,
                });
            }
        }
        let mut depth = -1;
        let mut varies = HashSet::default();
        for child in node.kind.children() {
            depth = depth.max(self.depth(child));
            varies.extend(self.nodes[child.0].varies.iter().copied());
        }
        let block = match node.kind {
            Kind::Unknown(value) => {
                if e.module
                    .value_function(value)?
                    .is_some_and(|f| f != e.function())
                {
                    return Err(IrError::CrossFunction.into());
                }
                match e.module.value(value)?.kind {
                    ValueKind::Instruction(id) => Some(e.module.instruction(id)?.parent),
                    _ => None,
                }
            }
            Kind::Counter { header, .. } => {
                if !e.placement.loops.contains_key(&header) {
                    return Err(ExpansionError::NonCanonicalLoop(header));
                }
                // An affine step denotes the current iteration's coefficient,
                // not a sequence of changing increments to accumulate in a PHI.
                if varies.contains(&header) {
                    return Err(RecurrenceError::VariantRecurrence(header).into());
                }
                Some(header)
            }
            _ => None,
        };
        if let Some(block) = block {
            let containing: Vec<_> = e
                .placement
                .loops
                .iter()
                .filter(|(_, l)| l.members.contains(&block))
                .map(|(&h, _)| h)
                .collect();
            depth = depth.max(containing.len() as i32);
            varies.extend(containing);
        }
        let id = NodeId(self.nodes.len());
        self.interned.insert(node.clone(), id);
        self.nodes.push(Info {
            node,
            depth,
            pointer,
            varies,
        });
        Ok(id)
    }
    pub(super) fn make(
        &mut self,
        ty: Type,
        kind: Kind,
        e: &InstructionEmitter<'_, '_>,
    ) -> Result<NodeId, ExpansionError> {
        self.intern(Node { ty, kind }, e)
    }
    fn constant(
        &mut self,
        bits: u32,
        n: BigInt,
        e: &InstructionEmitter<'_, '_>,
    ) -> Result<NodeId, ExpansionError> {
        self.make(Type::Integer(bits), Kind::Constant(n), e)
    }
    fn as_bits(
        &mut self,
        mut id: NodeId,
        bits: u32,
        e: &InstructionEmitter<'_, '_>,
    ) -> Result<NodeId, ExpansionError> {
        let own = e.bits(&self.node(id).ty)?;
        if e.pointer(&self.node(id).ty)?.is_some() {
            id = self.make(Type::Integer(own), Kind::Cast(Opcode::PtrToInt, id), e)?;
        }
        if own > bits {
            id = self.make(Type::Integer(bits), Kind::Cast(Opcode::Trunc, id), e)?;
        } else if own < bits {
            return Err(IrError::TypeMismatch.into());
        }
        Ok(id)
    }
    fn parts(
        &self,
        form: &Linear,
        base: Option<ValueId>,
        ty: &Type,
        data: &ExpressionData,
        e: &InstructionEmitter<'_, '_>,
    ) -> Result<LinearParts, ExpansionError> {
        if !data.owns(form) {
            return Err(RecurrenceError::ForeignExpression.into());
        }
        let mut base = base;
        let mut parts = Vec::new();
        for &(id, ref coefficient) in form.terms() {
            let term = data.term(id)?;
            let factor = coefficient.to_bigint();
            let absorb = if let (Some(value), Term::Recurrence { header, .. }) = (base, term) {
                let loop_ = e
                    .placement
                    .loops
                    .get(header)
                    .ok_or(ExpansionError::NonCanonicalLoop(*header))?;
                factor.is_one()
                    && match e.module.value(value)?.kind {
                        ValueKind::Instruction(id) => {
                            !loop_.members.contains(&e.module.instruction(id)?.parent)
                        }
                        _ => true,
                    }
            } else {
                false
            };
            let key = if absorb {
                ProjectionKey::PointerRec(id, base.take().expect("checked above"), ty.clone())
            } else {
                ProjectionKey::Term(id)
            };
            parts.push((key, factor));
        }
        Ok((base, parts))
    }
    fn dependencies(
        &self,
        key: &ProjectionKey,
        data: &ExpressionData,
        e: &InstructionEmitter<'_, '_>,
    ) -> Result<Vec<ProjectionKey>, ExpansionError> {
        Ok(match key {
            ProjectionKey::Form(form, base, ty) => self
                .parts(form, *base, ty, data, e)?
                .1
                .into_iter()
                .map(|(k, _)| k)
                .collect(),
            ProjectionKey::PointerRec(id, base, ty) => {
                let Term::Recurrence { start, step, .. } = data.term(*id)? else {
                    return Err(IrError::TypeMismatch.into());
                };
                vec![
                    ProjectionKey::Form(start.clone(), Some(*base), ty.clone()),
                    ProjectionKey::form(step),
                ]
            }
            ProjectionKey::Term(id) => match data.term(*id)? {
                Term::Value(_) => vec![],
                Term::Recurrence { start, step, .. } => {
                    vec![ProjectionKey::form(start), ProjectionKey::form(step)]
                }
                Term::Extended { value, .. } => vec![ProjectionKey::form(value)],
                Term::Quotient { numerator, .. } => vec![ProjectionKey::form(numerator)],
                Term::MinMax { operands, .. } => operands.iter().map(ProjectionKey::form).collect(),
                Term::Product { factors, .. } => factors
                    .iter()
                    .map(|factor| match factor {
                        Factor::Term(t) => ProjectionKey::Term(*t),
                        Factor::Sum(f) => ProjectionKey::form(f),
                    })
                    .collect(),
            },
        })
    }
    fn finish(
        &mut self,
        key: &ProjectionKey,
        data: &ExpressionData,
        e: &InstructionEmitter<'_, '_>,
    ) -> Result<NodeId, ExpansionError> {
        match key {
            ProjectionKey::Form(form, base, ty) => {
                let (base, parts) = self.parts(form, *base, ty, data, e)?;
                let mut operands = Vec::new();
                if let Some(base) = base {
                    operands.push(self.make(
                        e.module.value_type(base)?.clone(),
                        Kind::Unknown(base),
                        e,
                    )?);
                }
                for (key, factor) in parts {
                    let mut id = self.projected[&key];
                    if !matches!(key, ProjectionKey::PointerRec(..)) {
                        id = self.as_bits(id, form.bits(), e)?;
                    }
                    if !factor.is_one() {
                        id = self.make(self.node(id).ty.clone(), Kind::Scale(factor, id), e)?;
                    }
                    operands.push(id);
                }
                let constant = form.constant().to_bigint();
                if !constant.is_zero() || operands.is_empty() {
                    if operands.is_empty() && e.pointer(ty)?.is_some() && constant.is_zero() {
                        return self.make(ty.clone(), Kind::Constant(constant), e);
                    }
                    operands.push(self.constant(form.bits(), constant, e)?);
                }
                if operands.len() == 1 {
                    return Ok(operands[0]);
                }
                let ty = if operands.iter().any(|&id| self.nodes[id.0].pointer) {
                    ty.clone()
                } else {
                    Type::Integer(form.bits())
                };
                self.make(ty, Kind::Sum(operands), e)
            }
            ProjectionKey::PointerRec(id, base, ty) => {
                let Term::Recurrence {
                    header,
                    start,
                    step,
                } = data.term(*id)?
                else {
                    unreachable!()
                };
                let deps = self.dependencies(key, data, e)?;
                self.counter(
                    &Expression {
                        ty: ty.clone(),
                        start: start.clone(),
                        step: step.clone(),
                        base: Some(*base),
                    },
                    *header,
                    self.projected[&deps[0]],
                    self.projected[&deps[1]],
                    e,
                )
            }
            ProjectionKey::Term(id) => {
                let ty = Type::Integer(data.term_bits(*id)?);
                let deps = self.dependencies(key, data, e)?;
                let mut operands: Vec<_> = deps.iter().map(|k| self.projected[k]).collect();
                match data.term(*id)? {
                    Term::Value(value) => self.make(
                        e.module.value_type(*value)?.clone(),
                        Kind::Unknown(*value),
                        e,
                    ),
                    Term::Recurrence {
                        header,
                        start,
                        step,
                    } => self.counter(
                        &Expression {
                            ty,
                            start: start.clone(),
                            step: step.clone(),
                            base: None,
                        },
                        *header,
                        operands[0],
                        operands[1],
                        e,
                    ),
                    Term::Extended { signed, .. } => {
                        // Python describes the extension of an opaque value as the extension of
                        // the value itself (`_term_expression`). In a 1-bit form the value's
                        // coefficient 1 reads -1, which would expand as a negation.
                        let mut inner = operands[0];
                        if let Kind::Scale(factor, operand) = &self.node(inner).kind
                            && e.bits(&self.node(inner).ty)? == 1
                            && (factor.clone() & BigInt::one()).is_one()
                            && matches!(self.node(*operand).kind, Kind::Unknown(_))
                        {
                            inner = *operand;
                        }
                        self.make(
                            ty,
                            Kind::Cast(if *signed { Opcode::SExt } else { Opcode::ZExt }, inner),
                            e,
                        )
                    }
                    Term::Quotient { divisor, .. } => {
                        let operand = operands[0];
                        let ty = self.node(operand).ty.clone();
                        let bits = e.bits(&ty)?;
                        let unsigned = divisor & ((BigInt::one() << bits) - 1);
                        let (opcode, rhs) = if let Some(shift) = power_of_two(&unsigned) {
                            (Opcode::LShr, self.constant(bits, BigInt::from(shift), e)?)
                        } else {
                            (Opcode::UDiv, self.constant(bits, unsigned, e)?)
                        };
                        self.make(ty, Kind::Binary(opcode, operand, rhs), e)
                    }
                    Term::Product { bits, .. } => {
                        for operand in &mut operands {
                            *operand = self.as_bits(*operand, *bits, e)?;
                        }
                        operands.sort_by_key(|&n| self.depth(n));
                        let mut total = operands[0];
                        for (index, &operand) in operands.iter().enumerate().skip(1) {
                            total = self.make(
                                ty.clone(),
                                Kind::Binary(Opcode::Mul, total, operand),
                                e,
                            )?;
                            // The whole product is remembered like any expanded node.
                            if index + 1 < operands.len() {
                                self.steps.insert(total);
                            }
                        }
                        Ok(total)
                    }
                    Term::MinMax { kind, .. } => {
                        // From the last operand to the first, as Python's `_min_max`; only the
                        // whole bound is looked up and remembered, not the links before it.
                        let mut total = *operands.last().ok_or(IrError::InvalidOperandCount)?;
                        let rest = &operands[..operands.len() - 1];
                        for (index, &operand) in rest.iter().rev().enumerate() {
                            let link = index + 1 < rest.len();
                            total = self.make(
                                ty.clone(),
                                Kind::MinMax(*kind, total, operand, link),
                                e,
                            )?;
                            if link {
                                self.steps.insert(total);
                            }
                        }
                        Ok(total)
                    }
                }
            }
        }
    }
    pub fn project(
        &mut self,
        expression: &Expression,
        header: BlockId,
        data: &ExpressionData,
        e: &InstructionEmitter<'_, '_>,
    ) -> Result<NodeId, ExpansionError> {
        if !e.placement.loops.contains_key(&header) {
            return Err(ExpansionError::NonCanonicalLoop(header));
        }
        if !data.owns(&expression.start) || !data.owns(&expression.step) {
            return Err(RecurrenceError::ForeignExpression.into());
        }
        let bits = e.bits(&expression.ty)?;
        if bits != expression.start.bits() || bits != expression.step.bits() {
            return Err(IrError::TypeMismatch.into());
        }
        if let Some(base) = expression.base
            && (e.pointer(&expression.ty)?.is_none()
                || e.pointer(e.module.value_type(base)?)? != e.pointer(&expression.ty)?)
        {
            return Err(IrError::TypeMismatch.into());
        }
        let start = ProjectionKey::Form(
            expression.start.clone(),
            expression.base,
            expression.ty.clone(),
        );
        let step = ProjectionKey::form(&expression.step);
        let mut pending = vec![(step.clone(), false), (start.clone(), false)];
        while let Some((key, finish)) = pending.pop() {
            if self.projected.contains_key(&key) {
                continue;
            }
            if finish {
                let id = self.finish(&key, data, e)?;
                self.projected.insert(key, id);
            } else {
                let deps = self.dependencies(&key, data, e)?;
                pending.push((key, true));
                pending.extend(deps.into_iter().rev().map(|k| (k, false)));
            }
        }
        let start = self.projected[&start];
        let root = if expression.step.is_zero() {
            start
        } else {
            self.counter(expression, header, start, self.projected[&step], e)?
        };
        if e.pointer(&expression.ty)?.is_some() && !self.nodes[root.0].pointer {
            self.make(expression.ty.clone(), Kind::Cast(Opcode::IntToPtr, root), e)
        } else {
            Ok(root)
        }
    }

    /// `x` if the sum of `operands`, of type `ty`, is -1 - x of an integer `x`.
    fn complemented(
        &self,
        ty: &Type,
        operands: &[NodeId],
        e: &InstructionEmitter<'_, '_>,
    ) -> Result<Option<NodeId>, ExpansionError> {
        if operands.len() != 2 || e.pointer(ty)?.is_some() {
            return Ok(None);
        }
        let bits = e.bits(ty)?;
        let mask = (BigInt::one() << bits) - 1;
        let all_ones = |n: &BigInt| (n & &mask) == mask;
        let (constant, negated) = match self.node(operands[0]).kind {
            Kind::Constant(_) => (operands[0], operands[1]),
            _ => (operands[1], operands[0]),
        };
        let Kind::Constant(value) = &self.node(constant).kind else {
            return Ok(None);
        };
        let Kind::Scale(factor, operand) = &self.node(negated).kind else {
            return Ok(None);
        };
        Ok((all_ones(value) && all_ones(factor)).then_some(*operand))
    }

    pub fn negative(&self, id: NodeId) -> bool {
        matches!(&self.node(id).kind,Kind::Scale(factor,_) if factor < &BigInt::zero())
    }
    pub fn negate_scale(
        &mut self,
        id: NodeId,
        e: &InstructionEmitter<'_, '_>,
    ) -> Result<NodeId, ExpansionError> {
        let Kind::Scale(factor, operand) = self.node(id).kind.clone() else {
            return Err(IrError::InvalidInstructionData.into());
        };
        if factor == -BigInt::one() {
            Ok(operand)
        } else {
            self.make(self.node(id).ty.clone(), Kind::Scale(-factor, operand), e)
        }
    }
    pub fn lower(
        &mut self,
        id: NodeId,
        e: &InstructionEmitter<'_, '_>,
    ) -> Result<NodeId, ExpansionError> {
        if let Some(id) = self.lowered.get(&id) {
            return Ok(*id);
        }
        let Node { ty, kind } = self.node(id).clone();
        let lowered = match kind {
            Kind::Scale(factor, operand) => {
                let bits = e.bits(&ty)?;
                let (op, lhs, rhs) = if factor == -BigInt::one() {
                    (
                        Opcode::Sub,
                        self.constant(bits, BigInt::zero(), e)?,
                        operand,
                    )
                } else if let Some(shift) =
                    power_of_two(&(factor.clone() & ((BigInt::one() << bits) - 1)))
                {
                    (
                        Opcode::Shl,
                        operand,
                        self.constant(bits, BigInt::from(shift), e)?,
                    )
                } else {
                    (Opcode::Mul, operand, self.constant(bits, factor, e)?)
                };
                self.make(ty, Kind::Binary(op, lhs, rhs), e)?
            }
            Kind::Sum(operands) if self.complemented(&ty, &operands, e)?.is_some() => {
                // A complement, -1 - x, is `xor x, -1`, as the program wrote it and as the DAG
                // combiner makes SCEVExpander's `sub -1, x`.
                let operand = self.complemented(&ty, &operands, e)?.expect("a complement");
                let bits = e.bits(&ty)?;
                let all_ones = self.constant(bits, -BigInt::one(), e)?;
                self.make(ty, Kind::Binary(Opcode::Xor, operand, all_ones), e)?
            }
            Kind::Sum(mut operands) => {
                operands.reverse();
                operands
                    .sort_by_key(|&n| (!self.nodes[n.0].pointer, self.depth(n), self.negative(n)));
                let mut total = operands[0];
                let mut index = 1;
                while index < operands.len() {
                    let operand = operands[index];
                    if e.pointer(&self.node(total).ty)?.is_some() {
                        let depth = self.depth(operand);
                        let first = index;
                        while index < operands.len() && self.depth(operands[index]) == depth {
                            index += 1;
                        }
                        let bits = e.bits(&self.node(total).ty)?;
                        let offset = if index - first == 1 {
                            operand
                        } else {
                            self.make(
                                Type::Integer(bits),
                                Kind::Sum(operands[first..index].to_vec()),
                                e,
                            )?
                        };
                        total = self.make(ty.clone(), Kind::ByteGep(total, offset), e)?;
                        self.steps.insert(total);
                    } else {
                        let (op, operand) = if self.negative(operand) {
                            (Opcode::Sub, self.negate_scale(operand, e)?)
                        } else {
                            (Opcode::Add, operand)
                        };
                        // Python tests the expanded value: an integer constant that came
                        // in as a value (an expanded register) counts as well.
                        let constant = match self.node(total).kind {
                            Kind::Constant(_) => true,
                            Kind::Unknown(value) => matches!(
                                e.module.value(value)?.constant(),
                                Some(Constant::Integer(_) | Constant::Bool(_))
                            ),
                            _ => false,
                        };
                        let (lhs, rhs) = if op == Opcode::Add && constant {
                            (operand, total)
                        } else {
                            (total, operand)
                        };
                        total = self.make(ty.clone(), Kind::Binary(op, lhs, rhs), e)?;
                        self.steps.insert(total);
                        index += 1;
                    }
                }
                total
            }
            _ => id,
        };
        self.lowered.insert(id, lowered);
        Ok(lowered)
    }
}
fn power_of_two(number: &BigInt) -> Option<u64> {
    let unsigned = number.to_biguint()?;
    if unsigned.is_zero() || (&unsigned & (&unsigned - 1u8)) != num_bigint::BigUint::zero() {
        return None;
    }
    unsigned.trailing_zeros()
}
