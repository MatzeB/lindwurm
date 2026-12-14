//! Selected-formula materialization and verified exact-slot replacement.
use super::*;
use crate::llvm_analysis::lsr_registers::Register;
use crate::llvm_analysis::{
    lsr_fixups::{Fixup, FixupGroup},
    lsr_formula::Formula,
    lsr_policy::{AddressMode, StrengthReductionPolicy, am_completely_folded_range},
    lsr_uses::UseKind,
    recurrence::{LoopRecurrences, RecurrenceError},
};
use crate::llvm_ir::TypeRef;
use crate::llvm_ir::{IcmpPredicate, OperandId, OperandOwner};

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ApplicationError {
    Expansion(ExpansionError),
    Chain(ChainExpansionError),
    IllegalFormula,
    InvalidFixup,
    ConflictingFixups,
}
impl From<ChainExpansionError> for ApplicationError {
    fn from(e: ChainExpansionError) -> Self {
        Self::Chain(e)
    }
}
impl From<ExpansionError> for ApplicationError {
    fn from(e: ExpansionError) -> Self {
        Self::Expansion(e)
    }
}
impl From<IrError> for ApplicationError {
    fn from(e: IrError) -> Self {
        ExpansionError::from(e).into()
    }
}
impl From<RecurrenceError> for ApplicationError {
    fn from(e: RecurrenceError) -> Self {
        ExpansionError::from(e).into()
    }
}
impl std::fmt::Display for ApplicationError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for ApplicationError {}
struct PreparedFixup {
    source: Fixup,
    before: InstructionId,
    other: Option<OperandId>,
    computation_type: Type,
    operand_type: Type,
    original_register: Option<Register>,
    /// Existing values for the invariant registers of an exit compare.
    kept: Vec<(Register, ValueId)>,
}
struct SelectedGroup {
    kind: UseKind,
    formula: Formula,
    fold_address: bool,
    fixups: Vec<PreparedFixup>,
}
/// A caller-selected solution, checked while its recurrence analysis is live.
/// Candidate generation is responsible for equivalence to the grouped source
/// expression; preparation checks representation, legality and native slots.
/// Capture ExpansionInputs from that same analysis after preparing this plan.
/// Source operands/CFG must remain unchanged before application.
///
/// Python computes the same per fixup while it rewrites (`_rewrite`, `_expand_fixup`,
/// `_compared_invariant`); it is prepared ahead here because the analysis cannot be asked
/// once the expander holds the module (see `strength_reduction`).
pub struct ApplicationPlan {
    function: FunctionId,
    header: BlockId,
    selected: Vec<SelectedGroup>,
    expected: Vec<(OperandId, ValueId)>,
    increment_position: Option<InstructionId>,
}
// Reusing an arbitrary whole expression would keep the expensive arithmetic
// that LSR aims to replace. Limit source reuse to header PHIs and their direct
// integer/byte-pointer backedge updates, with no extra live counter registers.
fn cheap_counter_source(module: &Module, header: BlockId, value: ValueId) -> Result<bool, IrError> {
    let ValueKind::Instruction(id) = module.value(value)?.kind else {
        return Ok(false);
    };
    let instruction = module.instruction(id)?;
    if instruction.opcode == Opcode::Phi {
        if instruction.parent != header {
            return Ok(false);
        }
        // A delayed PHI can describe a recurrence but carries another PHI
        // through its backedge. Keeping it retains that whole counter chain.
        // Only a bounded arithmetic update of this PHI is a cheap source.
        for incoming in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
            let mut current = module
                .operand(incoming.value)?
                .value
                .ok_or(IrError::BrokenLink)?;
            for _ in 0..=8 {
                if current == value {
                    return Ok(true);
                }
                let ValueKind::Instruction(update) = module.value(current)?.kind else {
                    break;
                };
                let update = module.instruction(update)?;
                if !matches!(
                    update.opcode,
                    Opcode::Add | Opcode::Sub | Opcode::GetElementPtr
                ) || update.operands().len() != 2
                    || update.opcode == Opcode::GetElementPtr
                        && !update
                            .gep_properties()
                            .is_some_and(|p| p.source_element_type == TypeRef::I8)
                {
                    break;
                }
                current = module
                    .operand(update.operands()[0])?
                    .value
                    .ok_or(IrError::BrokenLink)?;
            }
        }
        return Ok(false);
    }
    if !matches!(
        instruction.opcode,
        Opcode::Add | Opcode::Sub | Opcode::GetElementPtr
    ) || instruction.operands().len() != 2
        || instruction.opcode == Opcode::GetElementPtr
            && !instruction
                .gep_properties()
                .is_some_and(|p| p.source_element_type == TypeRef::I8)
    {
        return Ok(false);
    }
    let input = module
        .operand(instruction.operands()[0])?
        .value
        .ok_or(IrError::BrokenLink)?;
    let ValueKind::Instruction(phi) = module.value(input)?.kind else {
        return Ok(false);
    };
    let phi = module.instruction(phi)?;
    if phi.opcode != Opcode::Phi || phi.parent != header {
        return Ok(false);
    }
    for incoming in phi.phi_incomings().ok_or(IrError::InvalidPhi)? {
        if module.operand(incoming.value)?.value == Some(value) {
            return Ok(true);
        }
    }
    Ok(false)
}
impl ApplicationPlan {
    pub fn prepare(
        analysis: &mut LoopRecurrences<'_>,
        header: BlockId,
        selected: &[(FixupGroup, Formula)],
        policy: &impl StrengthReductionPolicy,
    ) -> Result<Self, ApplicationError> {
        let module = analysis.module();
        if analysis.loop_info().loop_for_header(header)?.is_none() {
            return Err(RecurrenceError::InvalidLoop(header).into());
        }
        let mut prepared = Vec::new();
        let mut claimed = HashSet::default();
        let mut expected = Vec::new();
        for (group, formula) in selected {
            if !formula.is_canonical() || !formula.legal_for(analysis, header, group, policy)? {
                return Err(ApplicationError::IllegalFormula);
            }
            for reg in formula.registers() {
                if !reg.has_zero_step() && analysis.has_variant_terms(header, reg)? {
                    return Err(RecurrenceError::VariantRecurrence(header).into());
                }
            }
            let natural_type = formula
                .base_regs
                .first()
                .map(|r| r.ty.clone())
                .or_else(|| formula.scaled.as_ref().map(|r| r.register.ty.clone()))
                .or(formula
                    .base_global
                    .map(|v| module.value_type(v).cloned())
                    .transpose()?);
            let mut fixups = Vec::new();
            for fixup in group.fixups.iter().flat_map(Fixup::per_slot) {
                let fixup = &fixup;
                let slot = module.operand(fixup.slot)?;
                if slot.owner != OperandOwner::Instruction(fixup.user)
                    || slot.value != Some(fixup.operand)
                    || fixup.offset < group.min_offset
                    || fixup.offset > group.max_offset
                {
                    return Err(ApplicationError::InvalidFixup);
                }
                let user = module.instruction(fixup.user)?;
                if module.block(user.parent)?.parent != analysis.function() {
                    return Err(IrError::CrossFunction.into());
                }
                let original_type = module.value_type(fixup.operand)?.clone();
                let mut computation_type = natural_type
                    .clone()
                    .unwrap_or_else(|| original_type.clone());
                if analysis.expressions().type_bits(&computation_type)?
                    == analysis.expressions().type_bits(&original_type)?
                {
                    computation_type = original_type.clone();
                }
                let bits = analysis
                    .expressions()
                    .type_bits(&computation_type)?
                    .ok_or(IrError::TypeMismatch)?;
                let mut operand_type = original_type;
                let other = if group.kind == UseKind::IcmpZero {
                    if !matches!(
                        user.icmp_predicate(),
                        Some(IcmpPredicate::Eq | IcmpPredicate::Ne)
                    ) || user.operands().len() != 2
                    {
                        return Err(ApplicationError::InvalidFixup);
                    }
                    let other = *user
                        .operands()
                        .iter()
                        .find(|&&slot| slot != fixup.slot)
                        .ok_or(ApplicationError::InvalidFixup)?;
                    if matches!(
                        module
                            .resolve_type(&operand_type)
                            .map_err(ExpansionError::from)?,
                        Type::Pointer { .. } | Type::TypedPointer { .. }
                    ) {
                        operand_type = Type::Integer(bits);
                        computation_type = operand_type.clone();
                    }
                    Some(other)
                } else {
                    None
                };
                let before = if user.opcode == Opcode::Phi {
                    let block = module.phi_incoming_edge(fixup.slot)?.source;
                    *module
                        .block(block)?
                        .instructions()
                        .last()
                        .ok_or(IrError::BrokenLink)?
                } else {
                    fixup.user
                };
                // The other side of a compare against zero may be another use's operand
                // (Python's `_rewrite` replaces a basic fixup's operand by value, and finds
                // none once the compare took its place).
                if !claimed.insert(fixup.slot) {
                    return Err(ApplicationError::ConflictingFixups);
                }
                for slot in std::iter::once(fixup.slot).chain(other) {
                    expected.push((
                        slot,
                        module.operand(slot)?.value.ok_or(IrError::BrokenLink)?,
                    ));
                }
                // A cheap source counter can carry promises excluded from
                // general reuse. At its own fixup it is already the input.
                // Do not preserve arbitrary expensive expression producers.
                let mut original_register = if cheap_counter_source(module, header, fixup.operand)?
                {
                    analysis.describe(header, fixup.operand)?
                } else {
                    None
                };
                if fixup.post_increment
                    && let Some(register) = &mut original_register
                {
                    register.start =
                        analysis
                            .expressions_mut()
                            .add(&register.start, &register.step, -1)?;
                }
                let mut kept = Vec::new();
                if group.kind == UseKind::IcmpZero {
                    let registers: Vec<Register> = formula
                        .base_regs
                        .iter()
                        .cloned()
                        .chain(formula.scaled.iter().map(|scaled| scaled.register.clone()))
                        .collect();
                    for register in registers {
                        if let Some(value) = super::compared::compared_invariant(
                            analysis, header, fixup.user, &register,
                        )? {
                            kept.push((register, value));
                        }
                    }
                }
                fixups.push(PreparedFixup {
                    kept,
                    source: fixup.clone(),
                    before,
                    other,
                    computation_type,
                    operand_type,
                    original_register,
                });
            }
            let fold_address = am_completely_folded_range(
                policy,
                module,
                group.min_offset..=group.max_offset,
                group.kind,
                group.access.as_ref(),
                AddressMode {
                    base_global: formula.base_global,
                    offset: formula.base_offset,
                    has_base_reg: formula.has_base_reg(),
                    scale: formula.scale(),
                },
            )?;
            prepared.push(SelectedGroup {
                kind: group.kind,
                formula: formula.clone(),
                fold_address,
                fixups,
            });
        }
        Ok(Self {
            function: analysis.function(),
            header,
            selected: prepared,
            expected,
            increment_position: None,
        })
    }

    /// Prepare a solution whose new current-loop counters update before this
    /// anchor. The anchor must belong to the loop and dominate its latch.
    pub fn prepare_with_increment_position(
        analysis: &mut LoopRecurrences<'_>,
        header: BlockId,
        selected: &[(FixupGroup, Formula)],
        policy: &impl StrengthReductionPolicy,
        position: InstructionId,
    ) -> Result<Self, ApplicationError> {
        let mut plan = Self::prepare(analysis, header, selected, policy)?;
        let instruction = analysis.module().instruction(position)?;
        let natural = analysis
            .loop_info()
            .loop_for_header(header)?
            .ok_or(RecurrenceError::InvalidLoop(header))?;
        let valid = natural.contains(instruction.parent)
            && instruction.opcode != Opcode::Phi
            && natural.latch().is_some_and(|latch| {
                analysis
                    .loop_info()
                    .dominance_info()
                    .dominator_tree()
                    .is_some_and(|tree| tree.dominates(instruction.parent, latch))
            });
        if !valid {
            return Err(ExpansionError::InvalidAnchor(position).into());
        }
        plan.increment_position = Some(position);
        Ok(plan)
    }
}
#[derive(Debug)]
pub struct ApplicationReport {
    pub chains: usize,
    pub rewritten_slots: usize,
    pub inserted: Vec<InstructionId>,
    /// Reused header counters whose update joins branch updates: (PHI, join).
    pub joined_increments: Vec<(ValueId, ValueId)>,
    /// The last value of each chain that ends at the latch PHI
    /// (`linked_congruent_ivs::share_chain_tails`).
    pub chain_tails: Vec<ValueId>,
}
impl ExpressionExpander<'_, '_, '_> {
    fn unknown_node(&mut self, value: ValueId) -> Result<NodeId, ExpansionError> {
        self.nodes.make(
            self.emitter.module.value_type(value)?.clone(),
            Kind::Unknown(value),
            &self.emitter,
        )
    }
    fn constant_node(&mut self, bits: u32, n: impl Into<BigInt>) -> Result<NodeId, ExpansionError> {
        self.nodes
            .make(Type::Integer(bits), Kind::Constant(n.into()), &self.emitter)
    }
    fn sum_nodes(&mut self, operands: &[NodeId], ty: &Type) -> Result<NodeId, ExpansionError> {
        if operands.len() == 1 {
            return Ok(operands[0]);
        }
        if operands.is_empty() {
            return Err(IrError::InvalidOperandCount.into());
        }
        let mut ty = ty.clone();
        for &node in operands {
            if self.emitter.pointer(&self.nodes.node(node).ty)?.is_some() {
                ty = self.nodes.node(node).ty.clone();
                break;
            }
        }
        self.nodes
            .make(ty, Kind::Sum(operands.to_vec()), &self.emitter)
    }
    fn compose(
        &mut self,
        operands: &[NodeId],
        ty: &Type,
        before: InstructionId,
        options: usize,
    ) -> Result<ValueId, ExpansionError> {
        let node = self.sum_nodes(operands, ty)?;
        self.schedule(node, before, options, None)
    }
    fn has_emitted_register(
        &mut self,
        register: &Register,
        header: BlockId,
        options: &ExpansionOptions,
    ) -> Result<bool, ExpansionError> {
        let root = self
            .nodes
            .project(register, header, &self.data, &self.emitter)?;
        let Kind::Counter { header, .. } = self.nodes.node(root).kind else {
            return Ok(false);
        };
        let option = self
            .options
            .iter()
            .position(|known| known == options)
            .unwrap_or_else(|| {
                let id = self.options.len();
                self.options.push(options.clone());
                id
            });
        let option = self.counter_options(option, header, root);
        Ok(self.emitted_counters.contains_key(&(root, option)))
    }
    fn formula_register(
        &mut self,
        register: &Register,
        fixup: &PreparedFixup,
        global: bool,
        header: BlockId,
        before: InstructionId,
        options: &ExpansionOptions,
    ) -> Result<ValueId, ExpansionError> {
        // Python keeps the pointer type of the use for a counter added to a
        // global, so the counter starts at null and is added after `ptrtoint`.
        if let Some(&(_, value)) = fixup.kept.iter().find(|(known, _)| known == register) {
            return Ok(value);
        }
        let mut register = register.clone();
        // An invariant added to a global is an integer: `add`, not `inttoptr`.
        if global
            && register.base.is_none()
            && register.has_zero_step()
            && self.emitter.pointer(&register.ty)?.is_some()
        {
            register.ty = Type::Integer(register.start.bits());
        }
        // Python reuses a header counter that is exactly this recurrence:
        // a pre-increment read takes its PHI, a post-increment read its
        // update. Any other value gets the selected register's own counter.
        let exact_phase = match self.emitter.module.value(fixup.source.operand)?.kind {
            ValueKind::Instruction(id) => {
                let instruction = self.emitter.module.instruction(id)?;
                (instruction.opcode == Opcode::Phi && instruction.parent == header)
                    != fixup.source.post_increment
            }
            _ => false,
        };
        if exact_phase
            && fixup.original_register.as_ref() == Some(&register)
            && self.emitter.placement.available(
                self.emitter.module,
                fixup.source.operand,
                before,
            )?
        {
            let emitted = self.has_emitted_register(&register, header, options)?;
            // Own-slot reuse must not keep another phase's source counter
            // alive after this selected register already has a shared PHI.
            if !emitted {
                let phi = match self.emitter.module.value(fixup.source.operand)?.kind {
                    ValueKind::Instruction(id)
                        if self.emitter.module.instruction(id)?.opcode != Opcode::Phi =>
                    {
                        self.emitter
                            .module
                            .operand(self.emitter.module.instruction(id)?.operands()[0])?
                            .value
                            .ok_or(IrError::BrokenLink)?
                    }
                    _ => fixup.source.operand,
                };
                let counter = super::super::reuse::plain_counter(&self.emitter, header, phi)?;
                let counter = match counter {
                    Some(counter) => self
                        .phi_reuse_poison(counter.phi)?
                        .map(|flagged| (counter, flagged)),
                    None => None,
                };
                if let Some((counter, flagged)) = counter {
                    self.clear_flags_soon(flagged);
                    self.reused.borrow_mut().push(counter);
                    // Python drops the wrap flags of a reused counter's update right
                    // away (`_drop_wrap_flags`): a later expansion finds the update as
                    // the plain instruction it will be.
                    let updates = self.update_instructions(counter)?;
                    self.emitter.plain_soon.borrow_mut().extend(updates);
                    // `phi + 0` is the phi: Python reuses the phi itself.
                    let adds_nothing = match self.emitter.module.value(fixup.source.operand)?.kind {
                        ValueKind::Instruction(id) => {
                            let instruction = self.emitter.module.instruction(id)?;
                            instruction.opcode == Opcode::Add
                                && instruction.operands().get(1).is_some_and(|&slot| {
                                    self.emitter
                                        .module
                                        .operand(slot)
                                        .ok()
                                        .and_then(|operand| operand.value)
                                        .is_some_and(|value| {
                                            self.emitter.integer(value).ok().flatten()
                                                == Some(num_bigint::BigInt::from(0))
                                        })
                                })
                        }
                        _ => false,
                    };
                    return Ok(if adds_nothing {
                        phi
                    } else {
                        fixup.source.operand
                    });
                }
            }
        }
        self.expand(&register, header, before, options)
    }
    fn materialize(
        &mut self,
        group: &SelectedGroup,
        fixup: &PreparedFixup,
        header: BlockId,
        increment_position: Option<InstructionId>,
    ) -> Result<(ValueId, Option<ValueId>), ExpansionError> {
        let formula = &group.formula;
        let before = fixup.before;
        let ty = &fixup.computation_type;
        let bits = self.emitter.bits(ty)?;
        let integer = Type::Integer(bits);
        let options = ExpansionOptions {
            post_increment: if fixup.source.post_increment {
                HashSet::from_iter([header])
            } else {
                HashSet::default()
            },
            increment_positions: increment_position
                .map(|position| HashMap::from_iter([(header, position)]))
                .unwrap_or_default(),
        };
        let option = self
            .options
            .iter()
            .position(|known| known == &options)
            .unwrap_or_else(|| {
                let id = self.options.len();
                self.options.push(options.clone());
                id
            });
        let mut operands = Vec::new();
        for register in &formula.base_regs {
            let value = self.formula_register(
                register,
                fixup,
                formula.base_global.is_some(),
                header,
                before,
                &options,
            )?;
            operands.push(self.unknown_node(value)?);
        }
        let mut compare_scaled = None;
        if let Some(scaled) = &formula.scaled {
            let value = self.formula_register(
                &scaled.register,
                fixup,
                formula.base_global.is_some(),
                header,
                before,
                &options,
            )?;
            if group.kind == UseKind::IcmpZero && scaled.scale.get() == -1 {
                compare_scaled = Some(value);
            } else {
                if !operands.is_empty() && group.kind == UseKind::Address && group.fold_address {
                    let value = self.compose(&operands, ty, before, option)?;
                    operands = vec![self.unknown_node(value)?];
                }
                let mut node = self.unknown_node(value)?;
                if scaled.scale.get() != 1 {
                    node = self.nodes.make(
                        self.nodes.node(node).ty.clone(),
                        Kind::Scale(BigInt::from(scaled.scale.get()), node),
                        &self.emitter,
                    )?;
                }
                operands.push(node);
            }
        }
        if let Some(global) = formula.base_global {
            if !operands.is_empty() {
                let value = self.compose(&operands, &integer, before, option)?;
                let value = self.emitter.convert(value, integer.clone(), before)?;
                operands = vec![self.unknown_node(value)?];
            }
            operands.push(self.unknown_node(global)?);
        }
        if !operands.is_empty() {
            let value = self.compose(&operands, ty, before, option)?;
            operands = vec![self.unknown_node(value)?];
        }
        let offset = formula.base_offset.wrapping_add(fixup.source.offset);
        let mut other = None;
        if group.kind == UseKind::IcmpZero {
            if let Some(scaled) = compare_scaled {
                if offset != 0 && operands.is_empty() {
                    // -scaled + offset + unfolded == 0  <=> scaled - unfolded == offset.
                    operands.push(self.unknown_node(scaled)?);
                    if formula.unfolded_offset != 0 {
                        operands.push(
                            self.constant_node(bits, -BigInt::from(formula.unfolded_offset))?,
                        );
                    }
                    let constant = self.emitter.integer_constant(bits, offset)?;
                    other = Some(self.emitter.convert(
                        constant,
                        fixup.operand_type.clone(),
                        before,
                    )?);
                } else {
                    if offset != 0 {
                        operands.push(self.constant_node(bits, offset)?);
                    }
                    if formula.unfolded_offset != 0 {
                        operands.push(self.constant_node(bits, formula.unfolded_offset)?);
                    }
                    other = Some(self.emitter.convert(
                        scaled,
                        fixup.operand_type.clone(),
                        before,
                    )?);
                }
            } else {
                if formula.unfolded_offset != 0 {
                    operands.push(self.constant_node(bits, formula.unfolded_offset)?);
                }
                let constant = self.emitter.integer_constant(bits, -BigInt::from(offset))?;
                other = Some(
                    self.emitter
                        .convert(constant, fixup.operand_type.clone(), before)?,
                );
            }
        } else {
            if offset != 0 {
                operands.push(self.constant_node(bits, offset)?);
            }
            if formula.unfolded_offset != 0 {
                operands.push(self.constant_node(bits, formula.unfolded_offset)?);
            }
        }
        if operands.is_empty() {
            operands.push(self.constant_node(bits, 0)?);
        }
        let full = self.compose(&operands, ty, before, option)?;
        let full = self.emitter.convert(full, ty.clone(), before)?;
        let full = self
            .emitter
            .convert(full, fixup.operand_type.clone(), before)?;
        Ok((full, other))
    }
    /// Consume the expansion session so snapshots cannot be reused after source
    /// operands change. No CFG edits or dead-code cleanup occur here. PHI values
    /// are emitted in their incoming predecessor; edge preparation is separate.
    /// Failure restores the original operands and removes this call's new IR.
    pub fn apply(self, plan: &ApplicationPlan) -> Result<ApplicationReport, ApplicationError> {
        self.apply_solution(plan, None)
    }
    /// Materialize selected formulas and chains against the same unchanged
    /// source graph, then commit their disjoint exact slots together. Either
    /// stage failing rolls back all newly emitted instructions. No DCE occurs.
    pub fn apply_with_chains(
        self,
        plan: &ApplicationPlan,
        chains: &ChainExpansionPlan,
    ) -> Result<ApplicationReport, ApplicationError> {
        self.apply_solution(plan, Some(chains))
    }
    /// Python's `_Instance._shared_poison`: for each recurrence the solution's registers
    /// contain, the sources of poison of every operand whose formula reads it. A phi poison
    /// only through them adds no poison to any of those uses, so the expander may reuse it.
    /// Registers are projected into a copy of the nodes: only recurrences the expander could
    /// reuse a phi for, which are known already, are looked up.
    fn shared_poison(
        &self,
        plan: &ApplicationPlan,
    ) -> Result<HashMap<NodeId, Vec<ValueId>>, ApplicationError> {
        let mut nodes = self.nodes.clone();
        let mut shared: HashMap<NodeId, Vec<ValueId>> = HashMap::default();
        for group in &plan.selected {
            let mut found = Vec::new();
            let registers = group
                .formula
                .base_regs
                .iter()
                .chain(group.formula.scaled.iter().map(|s| &s.register));
            for register in registers {
                let root = match nodes.project(register, plan.header, &self.data, &self.emitter) {
                    Ok(root) => root,
                    Err(
                        ExpansionError::PointerIndexWidth { .. }
                        | ExpansionError::NonCanonicalLoop(_),
                    ) => continue,
                    Err(error) => return Err(error.into()),
                };
                let mut pending = vec![root];
                while let Some(current) = pending.pop() {
                    let kind = &nodes.node(current).kind;
                    if matches!(kind, Kind::Counter { .. }) {
                        found.push(current);
                    }
                    pending.extend(kind.children());
                }
            }
            for fixup in &group.fixups {
                let sources = crate::llvm_analysis::poison::poison_sources(
                    self.emitter.module,
                    fixup.source.operand,
                    &[],
                )?;
                for &node in &found {
                    match shared.get_mut(&node) {
                        None => {
                            shared.insert(node, sources.clone());
                        }
                        Some(known) => known.retain(|value| sources.contains(value)),
                    }
                }
            }
        }
        Ok(shared)
    }
    fn apply_solution(
        mut self,
        plan: &ApplicationPlan,
        chains: Option<&ChainExpansionPlan>,
    ) -> Result<ApplicationReport, ApplicationError> {
        self.shared_poison = self.shared_poison(plan)?;
        let mark = self.emitter.inserted.len();
        self.reuse_flagged_counters();
        // The operands replaced so far, for a later failure to restore.
        let mut replaced: Vec<(OperandId, ValueId)> = Vec::new();
        let result = (|| {
            if plan.function != self.emitter.function() {
                return Err(IrError::CrossFunction.into());
            }
            for &(slot, expected) in &plan.expected {
                if self.emitter.module.operand(slot)?.value != Some(expected) {
                    return Err(ApplicationError::InvalidFixup);
                }
            }
            if let Some(chains) = chains {
                if chains.function != plan.function || chains.header != plan.header {
                    return Err(ChainExpansionError::InvalidChain.into());
                }
                let claimed: HashSet<_> = plan.expected.iter().map(|&(s, _)| s).collect();
                if chains.slots().any(|s| claimed.contains(&s)) {
                    return Err(ApplicationError::ConflictingFixups);
                }
            }
            let mut assignments = Vec::new();
            let mut rewritten_slots = 0;
            // What took the place of an operand of an instruction (Python's
            // `expanded_operands`: not recorded for phis and compares against zero).
            let mut rewritten = HashMap::default();
            // Python rewrites the fixups in use order, whatever their phase.
            for group in &plan.selected {
                for fixup in &group.fixups {
                    let (value, other) =
                        self.materialize(group, fixup, plan.header, plan.increment_position)?;
                    if group.kind != UseKind::IcmpZero
                        && let OperandOwner::Instruction(user) =
                            self.emitter.module.operand(fixup.source.slot)?.owner
                        && self.emitter.module.instruction(user)?.opcode != Opcode::Phi
                    {
                        rewritten.insert((user, fixup.source.operand), value);
                    }
                    // Python sets the operands of a fixup as soon as it is expanded
                    // (`_rewrite`, and `_expand_fixup` for the other side of a compare
                    // against zero): the uses of the new values are made in that order,
                    // between those of the instructions expanded before and after.
                    let mut now = Vec::new();
                    if let Some(slot) = fixup.other {
                        now.push((slot, other.ok_or(ApplicationError::InvalidFixup)?));
                    }
                    // Python's `_rewrite` replaces the operands that are still the fixup's: a
                    // compare against zero may have replaced it as its other side.
                    if group.kind == UseKind::IcmpZero
                        || self.emitter.module.operand(fixup.source.slot)?.value
                            == Some(fixup.source.operand)
                    {
                        now.push((fixup.source.slot, value));
                    }
                    // Both sides of a compare change together: they may change width.
                    now.retain(|&(slot, value)| {
                        self.emitter
                            .module
                            .operand(slot)
                            .is_ok_and(|old| old.value != Some(value))
                    });
                    if !now.is_empty() {
                        for &(slot, _) in &now {
                            if let Some(old) = self.emitter.module.operand(slot)?.value {
                                replaced.push((slot, old));
                            }
                        }
                        self.emitter.module.set_operands(&now)?;
                        rewritten_slots += now.len();
                    }
                }
            }
            let mut chain_tails = Vec::new();
            if let Some(chains) = chains {
                let (links, tails) = self.materialize_chains(chains, &rewritten)?;
                assignments.extend(links);
                chain_tails = tails;
            }
            rewritten_slots += assignments
                .iter()
                .filter(|&&(slot, value)| {
                    self.emitter
                        .module
                        .operand(slot)
                        .is_ok_and(|old| old.value != Some(value))
                })
                .count();
            // The function verified when this expander was made, and the expander only inserts.
            let inserted = self.emitter.inserted.clone();
            self.emitter.module.set_function_operands_and_verify_edit(
                plan.function,
                &assignments,
                &inserted,
            )?;
            let joins = self.drop_reused_wrap_flags()?;
            Ok((rewritten_slots, joins, chain_tails))
        })();
        match result {
            Ok((rewritten_slots, joined_increments, chain_tails)) => Ok(ApplicationReport {
                chain_tails,
                chains: chains.map_or(0, ChainExpansionPlan::chain_count),
                rewritten_slots,
                inserted: self.emitter.into_inserted(),
                joined_increments,
            }),
            Err(error) => {
                for &(slot, old) in replaced.iter().rev() {
                    self.emitter.module.set_operand(slot, old)?;
                }
                self.emitter.rollback(mark)?;
                Err(error)
            }
        }
    }
}
