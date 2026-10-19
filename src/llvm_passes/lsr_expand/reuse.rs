//! Existing counters and tested invariants captured from the borrowed graph.
use super::expressions::{Kind, NodeId, Nodes};
use super::*;
use crate::llvm_analysis::recurrence::{Expression, ExpressionData, LoopRecurrences};
use crate::llvm_ir::{Attribute, AttributeKind, Instruction};

pub(super) struct Candidate {
    header: BlockId,
    expression: Expression,
    counter: ExistingCounter,
}
#[derive(Clone, Copy)]
pub(crate) struct ExistingCounter {
    pub phi: ValueId,
    pub increment: ValueId,
}
/// An owned expansion snapshot. Capture after finishing recurrence analysis so
/// roots and existing-PHI descriptions use the same term arena and ordering.
/// Dominating branches also contribute tested invariant source values. Their
/// reuse is checked at the actual insertion point, after loop hoisting.
/// Do not mutate the described graph before constructing the expander.
pub struct ExpansionInputs {
    pub(super) data: ExpressionData,
    pub(super) tested: Vec<super::tested::TestedInvariant>,
    candidates: Vec<Candidate>,
    function: Option<FunctionId>,
}
impl ExpansionInputs {
    /// Consume an analysis, retaining its algebra and eligible source counters.
    pub fn capture(mut analysis: LoopRecurrences<'_>) -> Result<Self, ExpansionError> {
        let module = analysis.module();
        let function = analysis.function();
        let loops = analysis.loop_info();
        let dominance = loops.dominance_info();
        let mut eligible = Vec::new();
        for loop_ in loops.loops() {
            let (Some(predecessor), Some(latch)) = (loop_.predecessor(), loop_.latch()) else {
                continue;
            };
            let entry = *module
                .block(predecessor)?
                .instructions()
                .last()
                .ok_or(IrError::BrokenLink)?;
            for &phi in module.block(loop_.header())?.instructions() {
                let instruction = module.instruction(phi)?;
                if instruction.opcode != Opcode::Phi {
                    break;
                }
                let value = instruction.result.ok_or(IrError::InvalidPhi)?;
                let latch_value = module.block(latch)?.value;
                let mut increment = None;
                let mut agrees = true;
                for incoming in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
                    if input(module, incoming.predecessor)? == latch_value {
                        let next = input(module, incoming.value)?;
                        if increment.is_some_and(|previous| previous != next) {
                            agrees = false;
                        }
                        increment = Some(next);
                    }
                }
                let Some(increment) = increment.filter(|_| agrees) else {
                    continue;
                };
                let mut current = increment;
                let mut plain = false;
                for _ in 0..8 {
                    let ValueKind::Instruction(id) = module.value(current)?.kind else {
                        break;
                    };
                    let update = module.instruction(id)?;
                    let opcode = matches!(update.opcode, Opcode::Add | Opcode::Sub)
                        && update.integer_flags() == Some(IntegerFlags::default());
                    let byte_gep = update.opcode == Opcode::GetElementPtr
                        && update.gep_properties().is_some_and(|p| {
                            p.source_element_type == Type::Integer(8)
                                && !p.inbounds
                                && !p.nuw
                                && !p.nusw
                                && p.inrange.is_none()
                        });
                    if !(opcode || byte_gep) || update.operands().len() != 2 {
                        break;
                    }
                    let step = input(module, update.operands()[1])?;
                    if !dominance.value_available_before(step, entry)? {
                        break;
                    }
                    current = input(module, update.operands()[0])?;
                    if current == value {
                        plain = true;
                        break;
                    }
                }
                if plain {
                    eligible.push((
                        loop_.header(),
                        ExistingCounter {
                            phi: value,
                            increment,
                        },
                    ));
                }
            }
        }
        let mut candidates = Vec::new();
        for (header, counter) in eligible {
            if let Some(expression) = analysis.describe(header, counter.phi)? {
                candidates.push(Candidate {
                    header,
                    expression,
                    counter,
                });
            }
        }
        let tested = super::tested::capture(&mut analysis)?;
        Ok(Self {
            data: analysis.into_data(),
            tested,
            candidates,
            function: Some(function),
        })
    }
    /// Cleanup considers every modeled header PHI, rather than the expansion
    /// inventory's bounded cheap update-chain heuristic. Legality still uses
    /// the exact same phase-specific poison provenance proof.
    pub(crate) fn capture_congruence(
        mut analysis: LoopRecurrences<'_>,
        header: BlockId,
    ) -> Result<Self, ExpansionError> {
        let module = analysis.module();
        let function = analysis.function();
        let natural = analysis
            .loop_info()
            .loop_for_header(header)?
            .ok_or(crate::llvm_analysis::recurrence::RecurrenceError::InvalidLoop(header))?;
        let mut candidates = vec![];
        if let (Some(_), Some(latch)) = (natural.predecessor(), natural.latch()) {
            let latch_value = module.block(latch)?.value;
            let phis: Vec<_> = module
                .block(header)?
                .instructions()
                .iter()
                .copied()
                .take_while(|&i| {
                    module
                        .instruction(i)
                        .is_ok_and(|data| data.opcode == Opcode::Phi)
                })
                .collect();
            for phi in phis {
                let value = module.instruction(phi)?.result.ok_or(IrError::InvalidPhi)?;
                if module.value(value)?.uses().is_empty() {
                    continue;
                }
                let mut increments = HashSet::new();
                for incoming in module
                    .instruction(phi)?
                    .phi_incomings()
                    .ok_or(IrError::InvalidPhi)?
                {
                    if input(module, incoming.predecessor)? == latch_value {
                        increments.insert(input(module, incoming.value)?);
                    }
                }
                if increments.len() != 1 {
                    continue;
                }
                if let Some(expression) = analysis.describe(header, value)? {
                    candidates.push(Candidate {
                        header,
                        expression,
                        counter: ExistingCounter {
                            phi: value,
                            increment: *increments.iter().next().unwrap(),
                        },
                    });
                }
            }
        }
        Ok(Self {
            data: analysis.into_data(),
            tested: vec![],
            candidates,
            function: Some(function),
        })
    }
    /// Read-only graph projection; the emitter borrow prevents unrelated edits
    /// while proving source candidates. This routine emits no instructions.
    pub(crate) fn congruent_groups(
        &self,
        module: &mut Module,
        function: FunctionId,
        layout: &DataLayout,
    ) -> Result<Vec<(ExistingCounter, Vec<ExistingCounter>)>, ExpansionError> {
        let e = InstructionEmitter::new(module, function, layout)?;
        if self.function != Some(function) {
            return Err(IrError::CrossFunction.into());
        }
        let mut nodes = Nodes::default();
        let mut groups: Vec<(Option<ExistingCounter>, Vec<ExistingCounter>)> = vec![];
        let mut indices = HashMap::new();
        for candidate in &self.candidates {
            let ty = e
                .module
                .resolve_type(&e.module.value(candidate.counter.phi)?.ty)?;
            if layout.is_non_integral_pointer_type(ty) {
                continue;
            }
            if candidate.expression.is_constant() && matches!(ty, Type::Integer(_) | Type::Byte(_))
            {
                continue;
            }
            let root = match nodes.project(&candidate.expression, candidate.header, &self.data, &e)
            {
                Ok(node) => node,
                Err(
                    ExpansionError::PointerIndexWidth { .. } | ExpansionError::NonCanonicalLoop(_),
                ) => continue,
                Err(error) => return Err(error),
            };
            let (start, step) = if let Kind::Counter { start, step, .. } = nodes.node(root).kind {
                (start, step)
            } else if candidate.expression.step.is_zero() {
                let zero = Expression {
                    ty: Type::Integer(candidate.expression.step.bits()),
                    start: candidate.expression.step.clone(),
                    step: candidate.expression.step.clone(),
                    base: None,
                };
                (
                    root,
                    nodes.project(&zero, candidate.header, &self.data, &e)?,
                )
            } else {
                continue;
            };
            let safe = candidate_preserves_definedness(candidate, start, step, &nodes, &e)?;
            let index = *indices.entry(root).or_insert_with(|| {
                let index = groups.len();
                groups.push((None, vec![]));
                index
            });
            groups[index].1.push(candidate.counter);
            if safe && groups[index].0.is_none() {
                groups[index].0 = Some(candidate.counter);
            }
        }
        let mut result = vec![];
        for (representative, mut members) in groups {
            if let Some(representative) = representative {
                members.retain(|member| member.phi != representative.phi);
                if !members.is_empty() {
                    result.push((representative, members));
                }
                continue;
            }
            // Equal algebra alone is insufficient when every source has
            // promises/cancelled dependencies. Exact cyclic SSA congruence
            // still permits sharing when those poison conditions agree.
            while !members.is_empty() {
                let representative = members.remove(0);
                let mut merged = vec![];
                let mut remaining = vec![];
                for member in members {
                    if structurally_congruent(e.module, representative.phi, member.phi)? {
                        merged.push(member)
                    } else {
                        remaining.push(member)
                    }
                }
                if !merged.is_empty() {
                    result.push((representative, merged));
                }
                members = remaining;
            }
        }
        Ok(result)
    }
    /// Match direct update values to already-live safe PHIs in the same phase.
    /// The caller checks dominance and applies each replacement transactionally.
    pub(crate) fn congruent_updates(
        &self,
        module: &mut Module,
        function: FunctionId,
        layout: &DataLayout,
        header: BlockId,
        updates: &[(ValueId, Expression)],
        live: &HashSet<InstructionId>,
    ) -> Result<Vec<(ValueId, ValueId)>, ExpansionError> {
        let e = InstructionEmitter::new(module, function, layout)?;
        let mut nodes = Nodes::default();
        let indexed = self.index_counters(&mut nodes, &e, true, Some(live))?;
        let mut result = Vec::new();
        for (target, expression) in updates {
            if layout
                .is_non_integral_pointer_type(e.module.resolve_type(&e.module.value(*target)?.ty)?)
            {
                continue;
            }
            let node = match nodes.project(expression, header, &self.data, &e) {
                Ok(node) => node,
                Err(
                    ExpansionError::PointerIndexWidth { .. } | ExpansionError::NonCanonicalLoop(_),
                ) => continue,
                Err(error) => return Err(error),
            };
            if let Some(counter) = indexed.get(&node)
                && counter.phi != *target
                && e.module.value(counter.phi)?.ty == e.module.value(*target)?.ty
            {
                result.push((counter.phi, *target));
            }
        }
        Ok(result)
    }
    /// Match a current PHI read to a safe, already-live constant-step update.
    /// The caller supplies direct literal-step integer updates and checks every
    /// target use for dominance, possibly after hoisting a plain update.
    /// Constant steps cannot cancel an opaque start
    /// dependency in the shifted phase; symbolic strides need a stronger proof.
    pub(crate) fn congruent_current_reads(
        &self,
        module: &mut Module,
        function: FunctionId,
        layout: &DataLayout,
        header: BlockId,
        updates: &[(ValueId, Expression)],
        live: &HashSet<InstructionId>,
    ) -> Result<Vec<(ValueId, ValueId)>, ExpansionError> {
        let e = InstructionEmitter::new(module, function, layout)?;
        let mut nodes = Nodes::default();
        let indexed = self.index_counters(&mut nodes, &e, true, Some(live))?;
        let safe: HashSet<_> = indexed.values().map(|counter| counter.increment).collect();
        let mut sources = HashMap::new();
        for (value, expression) in updates {
            if !safe.contains(value) || !expression.step.is_constant() || expression.step.is_zero()
            {
                continue;
            }
            let node = match nodes.project(expression, header, &self.data, &e) {
                Ok(node) => node,
                Err(
                    ExpansionError::PointerIndexWidth { .. } | ExpansionError::NonCanonicalLoop(_),
                ) => continue,
                Err(error) => return Err(error),
            };
            sources.entry(node).or_insert(*value);
        }
        let mut result = Vec::new();
        for candidate in &self.candidates {
            let ValueKind::Instruction(phi) = e.module.value(candidate.counter.phi)?.kind else {
                return Err(IrError::InvalidPhi.into());
            };
            if !live.contains(&phi) {
                continue;
            }
            let node = match nodes.project(&candidate.expression, header, &self.data, &e) {
                Ok(node) => node,
                Err(
                    ExpansionError::PointerIndexWidth { .. } | ExpansionError::NonCanonicalLoop(_),
                ) => continue,
                Err(error) => return Err(error),
            };
            if let Some(&source) = sources.get(&node)
                && e.module.value(source)?.ty == e.module.value(candidate.counter.phi)?.ty
            {
                result.push((source, candidate.counter.phi));
            }
        }
        Ok(result)
    }
    pub fn data(&self) -> &ExpressionData {
        &self.data
    }
    /// Algebra-only inputs, for expressions built without LoopRecurrences.
    /// No existing counters are matched; emitted counters still share a cache.
    pub fn from_data(data: ExpressionData) -> Self {
        Self {
            data,
            tested: vec![],
            candidates: Vec::new(),
            function: None,
        }
    }
    pub(super) fn index(
        &self,
        nodes: &mut Nodes,
        e: &InstructionEmitter<'_, '_>,
    ) -> Result<HashMap<NodeId, ExistingCounter>, ExpansionError> {
        self.index_counters(nodes, e, false, None)
    }
    fn index_counters(
        &self,
        nodes: &mut Nodes,
        e: &InstructionEmitter<'_, '_>,
        integral_only: bool,
        live: Option<&HashSet<InstructionId>>,
    ) -> Result<HashMap<NodeId, ExistingCounter>, ExpansionError> {
        if self.function.is_some_and(|f| f != e.function()) {
            return Err(IrError::CrossFunction.into());
        }
        let mut indexed = HashMap::new();
        for candidate in &self.candidates {
            if let Some(live) = live {
                let ValueKind::Instruction(phi) = e.module.value(candidate.counter.phi)?.kind
                else {
                    return Err(IrError::InvalidPhi.into());
                };
                if !live.contains(&phi) {
                    continue;
                }
            }
            if integral_only
                && e.layout.is_non_integral_pointer_type(
                    e.module
                        .resolve_type(&e.module.value(candidate.counter.phi)?.ty)?,
                )
            {
                continue;
            }
            let node = match nodes.project(&candidate.expression, candidate.header, &self.data, e) {
                Ok(node) => node,
                Err(
                    ExpansionError::PointerIndexWidth { .. } | ExpansionError::NonCanonicalLoop(_),
                ) => continue,
                Err(error) => return Err(error),
            };
            let Kind::Counter { start, step, .. } = nodes.node(node).kind else {
                continue;
            };
            let safe = candidate_preserves_definedness(candidate, start, step, nodes, e)?;
            if safe {
                indexed.entry(node).or_insert(candidate.counter);
            }
        }
        Ok(indexed)
    }
}
fn candidate_preserves_definedness(
    candidate: &Candidate,
    start: NodeId,
    step: NodeId,
    nodes: &Nodes,
    e: &InstructionEmitter<'_, '_>,
) -> Result<bool, ExpansionError> {
    let ValueKind::Instruction(phi) = e.module.value(candidate.counter.phi)?.kind else {
        return Err(IrError::InvalidPhi.into());
    };
    let mut safe = plain_properties(e.module.instruction(phi)?);
    for incoming in e
        .module
        .instruction(phi)?
        .phi_incomings()
        .ok_or(IrError::InvalidPhi)?
    {
        if input(e.module, incoming.predecessor)?
            == e.module
                .block(
                    e.placement.loops[&candidate.header]
                        .entry
                        .ok_or(IrError::InvalidPhi)?,
                )?
                .value
        {
            safe &= dependencies_preserve_definedness(
                input(e.module, incoming.value)?,
                start,
                None,
                nodes,
                e.module,
            )?;
        }
    }
    safe &= dependencies_preserve_definedness(
        candidate.counter.increment,
        step,
        Some(candidate.counter.phi),
        nodes,
        e.module,
    )?;
    Ok(safe)
}

fn input(module: &Module, slot: crate::llvm_ir::OperandId) -> Result<ValueId, IrError> {
    module.operand(slot)?.value.ok_or(IrError::InvalidPhi)
}
fn poison_attributes(attributes: &[Attribute]) -> bool {
    attributes.iter().any(|attribute| {
        matches!(
            attribute.kind(),
            Some(
                AttributeKind::Range
                    | AttributeKind::NonNull
                    | AttributeKind::Alignment
                    | AttributeKind::NoFPClass
            )
        )
    })
}
pub(super) fn plain_properties(i: &Instruction) -> bool {
    !i.has_poison_generating_flags_or_metadata()
        && i.gep_properties().is_none_or(|p| p.inrange.is_none())
        && i.call_properties().is_none_or(|p| {
            !poison_attributes(&p.return_attributes)
                && p.argument_attributes.iter().all(|a| !poison_attributes(a))
                && p.operand_bundles.is_empty()
        })
}
/// Algebraic descriptions discard poison-generating promises. Reusing their
/// source computation is only sound when it cannot reintroduce such poison.
/// Opaque leaves are already part of the requested expression, so their exact
/// original value (including poison) is retained and is a traversal boundary.
fn dependencies_preserve_definedness(
    value: ValueId,
    root: NodeId,
    boundary: Option<ValueId>,
    nodes: &Nodes,
    module: &Module,
) -> Result<bool, ExpansionError> {
    let mut opaque: HashSet<_> = boundary.into_iter().collect();
    let mut pending = vec![root];
    let mut seen = HashSet::new();
    while let Some(id) = pending.pop() {
        if !seen.insert(id) {
            continue;
        }
        if let Kind::Unknown(value) = nodes.node(id).kind {
            opaque.insert(value);
        }
        pending.extend(nodes.node(id).kind.children());
    }
    let mut pending = vec![value];
    let mut seen = HashSet::new();
    while let Some(value) = pending.pop() {
        if opaque.contains(&value) || !seen.insert(value) {
            continue;
        }
        let value = module.value(value)?;
        match value.kind {
            ValueKind::Instruction(id) => {
                let instruction = module.instruction(id)?;
                if !plain_properties(instruction) {
                    return Ok(false);
                }
                // Freeze guarantees a non-poison result independently of its
                // operand. Other unmodeled producers must remain opaque leaves;
                // their algebraically cancelled result may still be poison.
                if instruction.opcode == Opcode::Freeze {
                    continue;
                }
                let plain_minmax = if instruction.opcode == Opcode::Call {
                    let call = instruction.call_operands().ok_or(IrError::InvalidCall)?;
                    let callee = module.strip_constant_identities(input(module, call.callee)?)?;
                    let name = module.name(callee)?.unwrap_or("");
                    call.arguments.len() == 2
                        && ["llvm.smin.i", "llvm.smax.i", "llvm.umin.i", "llvm.umax.i"]
                            .iter()
                            .any(|prefix| {
                                name.strip_prefix(prefix)
                                    .is_some_and(|bits| bits.parse::<u32>().is_ok())
                            })
                } else {
                    false
                };
                // Scaling emits shifts for powers of two. A plain shift by a
                // known in-range constant adds no poison beyond its operand.
                let plain_shift = instruction.opcode == Opcode::Shl
                    && super::chain_definedness::safe_constant_operation(
                        module,
                        instruction.result.ok_or(IrError::BrokenLink)?,
                        instruction,
                    )?;
                if !plain_minmax
                    && !plain_shift
                    && !matches!(
                        instruction.opcode,
                        Opcode::Phi
                            | Opcode::Add
                            | Opcode::Sub
                            | Opcode::Mul
                            | Opcode::And
                            | Opcode::Or
                            | Opcode::Xor
                            | Opcode::Trunc
                            | Opcode::ZExt
                            | Opcode::SExt
                            | Opcode::GetElementPtr
                            | Opcode::PtrToInt
                            | Opcode::IntToPtr
                            | Opcode::BitCast
                            | Opcode::ICmp
                            | Opcode::Select
                    )
                {
                    return Ok(false);
                }
                pending.extend(
                    instruction
                        .operands()
                        .iter()
                        .map(|&slot| input(module, slot))
                        .collect::<Result<Vec<_>, _>>()?,
                );
            }
            // An argument absent from the canonical expression is a cancelled
            // dependency. Its poison must not be reintroduced through a PHI.
            ValueKind::Argument { .. } => return Ok(false),
            ValueKind::Function(id) => {
                let f = module.function(id)?;
                if poison_attributes(f.return_attributes())
                    || (0..f.arguments().len())
                        .any(|index| f.argument_attributes(index).is_some_and(poison_attributes))
                {
                    return Ok(false);
                }
            }
            ValueKind::Constant
                if !matches!(
                    value.constant,
                    Some(Constant::Integer(_) | Constant::Bool(_) | Constant::Null)
                ) =>
            {
                return Ok(false);
            }
            _ => {}
        }
    }
    Ok(true)
}

/// Exact cyclic SSA congruence, preserving all promises and opaque inputs.
/// Unlike the canonical proof this can share identically flagged updates;
/// it never equates loads/calls/freezes just from matching opcodes/arguments.
fn structurally_congruent(module: &Module, left: ValueId, right: ValueId) -> Result<bool, IrError> {
    let mut pending = vec![(left, right)];
    let mut seen = HashSet::new();
    while let Some((a, b)) = pending.pop() {
        if a == b || !seen.insert((a, b)) {
            continue;
        }
        let (ValueKind::Instruction(a_id), ValueKind::Instruction(b_id)) =
            (module.value(a)?.kind, module.value(b)?.kind)
        else {
            return Ok(false);
        };
        let (a_i, b_i) = (module.instruction(a_id)?, module.instruction(b_id)?);
        if !module.instructions_have_same_operation(a_id, b_id)? {
            return Ok(false);
        }
        let metadata = |i: &Instruction| {
            i.metadata()
                .iter()
                .filter(|m| !matches!(m.kind.as_bytes(), b"dbg" | b"annotation"))
                .cloned()
                .collect::<Vec<_>>()
        };
        if metadata(a_i) != metadata(b_i) {
            return Ok(false);
        }
        if a_i.opcode == Opcode::Phi {
            if a_i.parent != b_i.parent {
                return Ok(false);
            }
            let incoming = |i: &Instruction| -> Result<HashMap<ValueId, ValueId>, IrError> {
                i.phi_incomings()
                    .ok_or(IrError::InvalidPhi)?
                    .map(|p| Ok((input(module, p.predecessor)?, input(module, p.value)?)))
                    .collect()
            };
            let (a_inputs, b_inputs) = (incoming(a_i)?, incoming(b_i)?);
            if a_inputs.len() != b_inputs.len() {
                return Ok(false);
            }
            for (block, value) in a_inputs {
                let Some(&other) = b_inputs.get(&block) else {
                    return Ok(false);
                };
                pending.push((value, other));
            }
            continue;
        }
        if !matches!(
            a_i.opcode,
            Opcode::Add
                | Opcode::Sub
                | Opcode::Mul
                | Opcode::Shl
                | Opcode::LShr
                | Opcode::AShr
                | Opcode::UDiv
                | Opcode::And
                | Opcode::Or
                | Opcode::Xor
                | Opcode::Trunc
                | Opcode::ZExt
                | Opcode::SExt
                | Opcode::GetElementPtr
                | Opcode::PtrToInt
                | Opcode::IntToPtr
                | Opcode::BitCast
                | Opcode::ICmp
                | Opcode::Select
        ) {
            return Ok(false);
        }
        let a_inputs: Vec<_> = a_i
            .operands()
            .iter()
            .map(|&p| input(module, p))
            .collect::<Result<_, _>>()?;
        let mut b_inputs: Vec<_> = b_i
            .operands()
            .iter()
            .map(|&p| input(module, p))
            .collect::<Result<_, _>>()?;
        if a_inputs.len() != b_inputs.len() {
            return Ok(false);
        }
        if matches!(
            a_i.opcode,
            Opcode::Add | Opcode::Mul | Opcode::And | Opcode::Or | Opcode::Xor
        ) && a_inputs.len() == 2
            && (a_inputs[0] == b_inputs[1] || (a_inputs[0] == left && b_inputs[1] == right))
        {
            b_inputs.swap(0, 1);
        }
        pending.extend(a_inputs.into_iter().zip(b_inputs));
    }
    Ok(true)
}
