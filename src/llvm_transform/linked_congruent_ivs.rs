//! Share congruent native header PHIs and their available increments.
use super::lsr_expand::{ExpansionError, ExpansionInputs};
use crate::llvm_analysis::poison;
use crate::llvm_analysis::recurrence::RecurrenceError;
use crate::llvm_ir::{
    BlockId, Constant, DataLayout, InstructionId, IrError, Module, Opcode, OperandOwner, ValueId,
    ValueKind,
};

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum CongruentIvError {
    Ir(IrError),
    Recurrence(RecurrenceError),
    Expansion(ExpansionError),
}
impl From<IrError> for CongruentIvError {
    fn from(e: IrError) -> Self {
        Self::Ir(e)
    }
}
impl From<RecurrenceError> for CongruentIvError {
    fn from(e: RecurrenceError) -> Self {
        Self::Recurrence(e)
    }
}
impl From<ExpansionError> for CongruentIvError {
    fn from(e: ExpansionError) -> Self {
        Self::Expansion(e)
    }
}
impl std::fmt::Display for CongruentIvError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for CongruentIvError {}
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct CongruentIvReport {
    pub constant_phis: usize,
    pub merged_phis: usize,
    /// Includes updates replaced by an equal-phase header PHI.
    pub merged_increments: usize,
    pub moved_increments: usize,
}
impl CongruentIvReport {
    pub fn changed(&self) -> bool {
        self.constant_phis + self.merged_phis + self.merged_increments + self.moved_increments != 0
    }
}
fn result(module: &Module, id: InstructionId) -> Result<ValueId, IrError> {
    module.instruction(id)?.result.ok_or(IrError::BrokenLink)
}
fn replace(module: &mut Module, from: ValueId, to: ValueId) -> Result<bool, IrError> {
    if from == to {
        return Ok(false);
    }
    let assignments: Vec<_> = module.uses(from)?.map(|slot| (slot, to)).collect();
    if assignments.is_empty() {
        return Ok(false);
    }
    // Python replaces all uses without a check. Verifying the function after each of the
    // many replacements in a large function made the pass quadratic, so that belongs to the
    // verification between passes (on in dev builds). The replaced value is an instruction's:
    // its uses are in its function.
    if !crate::driver::verify_between_passes() {
        module.set_operands(&assignments)?;
    } else {
        match module.value_function(from)? {
            Some(function) => module.set_function_operands_and_verify(function, &assignments)?,
            None => module.set_operands_and_verify(&assignments)?,
        }
    }
    Ok(true)
}
fn dominates_uses(
    module: &Module,
    value: ValueId,
    other: ValueId,
    function: crate::llvm_ir::FunctionId,
) -> Result<bool, IrError> {
    let dominance = module.dominance_info(function)?;
    for slot in module.uses(other)? {
        if matches!(module.operand(slot)?.owner, OperandOwner::Instruction(_))
            && !dominance.value_dominates_use(value, slot)?
        {
            return Ok(false);
        }
    }
    Ok(true)
}
fn merge_increment(
    module: &mut Module,
    header: BlockId,
    source_phi: ValueId,
    source: ValueId,
    target: ValueId,
) -> Result<(bool, bool), CongruentIvError> {
    if source == target || module.uses(target)?.is_empty() {
        return Ok((false, false));
    }
    let (ValueKind::Instruction(source_id), ValueKind::Instruction(target_id)) =
        (module.value(source)?.kind, module.value(target)?.kind)
    else {
        return Ok((false, false));
    };
    let function = module.block(header)?.parent;
    let mut moved = false;
    if !dominates_uses(module, source, target, function)? {
        let instruction = module.instruction(source_id)?;
        if !matches!(
            instruction.opcode,
            Opcode::Add | Opcode::Sub | Opcode::GetElementPtr
        ) || instruction.operands().len() != 2
            || module.operand(instruction.operands()[0])?.value != Some(source_phi)
            || module.instruction(target_id)?.opcode == Opcode::Phi
        {
            return Ok((false, false));
        }
        let step = module
            .operand(instruction.operands()[1])?
            .value
            .ok_or(IrError::BrokenLink)?;
        if !module
            .dominance_info(function)?
            .value_available_before(step, target_id)?
        {
            return Ok((false, false));
        }
        // Pure integer/GEP motion can at most speculate poison, not a trap.
        // Checked movement rejects any source user that would lose dominance.
        if module
            .move_instruction_before_and_verify_function(source_id, target_id)
            .is_err()
        {
            return Ok((false, false));
        }
        moved = true;
    }
    if !dominates_uses(module, source, target, function)? {
        return Ok((false, moved));
    }
    Ok((replace(module, target, source)?, moved))
}

/// Fold constant header PHIs and share equal native recurrences/increments.
/// Increment-only counters may use an already-live safe PHI in the same phase;
/// current-value users and dead source counter chains block that rewrite.
/// Conversely, a shifted current PHI may use a live literal-step integer
/// increment when it dominates every use. A plain update may move to the
/// header's first ordinary insertion point to provide that dominance.
/// A representative must preserve phase-specific canonical definedness, or
/// have exactly congruent cyclic SSA including its promises/opaque inputs.
/// Equal algebra alone never permits introducing a stronger poison source.
/// Non-integral pointer congruence is outside the modeled address domain.
/// Plain integer cycles whose uses reach only plain truncations may share
/// congruent low bits when their stable strict seed dependencies also agree.
///
/// Replacement and movement verify the complete module transactionally. Pure
/// direct updates may move before redundant increments when all SSA uses and
/// dependencies permit it. Results/operand identities of surviving nodes and
/// CFG stay unchanged; debug users participate in replacements. Ordinary DCE
/// belongs to the caller. Earlier verified edits survive a later error.
pub fn replace_congruent_ivs(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
) -> Result<CongruentIvReport, CongruentIvError> {
    crate::llvm_transform::verify_between_passes(module)?;
    let function = module.block(header)?.parent;
    let mut analysis = super::loop_analysis::open(module, function, layout)?;
    analysis
        .loop_info()
        .loop_for_header(header)?
        .ok_or(RecurrenceError::InvalidLoop(header))?;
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
    let mut constants = vec![];
    for phi in phis {
        let value = result(module, phi)?;
        if module.uses(value)?.is_empty() {
            continue;
        }
        let Some(expression) = analysis.describe(header, value)? else {
            continue;
        };
        let ty = module
            .resolve_type(module.value_type(value)?)
            .map_err(|_| IrError::InvalidType)?;
        if expression.is_constant()
            && matches!(
                ty,
                crate::llvm_ir::Type::Integer(_) | crate::llvm_ir::Type::Byte(_)
            )
        {
            constants.push((value, expression.start.constant().to_bigint()));
        }
    }
    let inputs = ExpansionInputs::capture_congruence(analysis.into_inner(), header)?;
    let groups = inputs.congruent_groups(module, function, layout)?;
    // Python deletes the dead phi cycles of the rewrite (`_delete_dead_phis`) before it
    // looks for congruent phis; here dead code elimination comes later, so a counter that
    // is dead by now takes no part: merging its increment would move the live one to it.
    let mut dead = crate::hash::HashSet::default();
    {
        let live = super::dce::live_instructions(module, function)?;
        for (_, targets) in &groups {
            for target in targets {
                if let ValueKind::Instruction(id) = module.value(target.phi)?.kind
                    && !live.contains(module, &id)?
                {
                    dead.insert(target.phi);
                }
            }
        }
    }
    let mut report = CongruentIvReport::default();
    for (value, constant) in constants {
        let constant = module.add_integer_constant(module.value_type(value)?.clone(), constant)?;
        if replace(module, value, constant)? {
            report.constant_phis += 1;
        }
    }
    for (source, targets) in groups {
        for target in targets {
            if dead.contains(&target.phi)
                || module.value(source.phi)?.ty != module.value(target.phi)?.ty
            {
                continue;
            }
            if replace(module, target.phi, source.phi)? {
                report.merged_phis += 1;
            }
            if target.increment == target.phi {
                continue;
            }
            let mut analysis = super::loop_analysis::open(module, function, layout)?;
            let source_expression = analysis.describe(header, source.increment)?;
            let target_expression = analysis.describe(header, target.increment)?;
            let equal = source_expression.is_some() && source_expression == target_expression;
            drop(analysis);
            if !equal {
                continue;
            }
            let (merged, moved) = merge_increment(
                module,
                header,
                source.phi,
                source.increment,
                target.increment,
            )?;
            report.merged_increments += usize::from(merged);
            report.moved_increments += usize::from(moved);
        }
    }
    crate::llvm_transform::verify_between_passes(module)?;
    Ok(report)
}

/// Whether `other` adds to `phi` what `first` does, in one step.
fn same_increment(
    module: &Module,
    phi: ValueId,
    first: ValueId,
    other: ValueId,
) -> Result<bool, IrError> {
    let (ValueKind::Instruction(first_id), ValueKind::Instruction(other_id)) =
        (module.value(first)?.kind, module.value(other)?.kind)
    else {
        return Ok(false);
    };
    let (a, b) = (module.instruction(first_id)?, module.instruction(other_id)?);
    if !matches!(a.opcode, Opcode::Add | Opcode::Sub | Opcode::GetElementPtr)
        || a.opcode != b.opcode
        || a.operands().len() != 2
        || b.operands().len() != 2
    {
        return Ok(false);
    }
    let operand = |instruction: crate::llvm_ir::InstructionRef<'_>, index: usize| {
        module
            .operand(instruction.operands()[index])
            .map(|operand| operand.value)
    };
    if operand(a, 0)? != Some(phi) || operand(b, 0)? != Some(phi) {
        return Ok(false);
    }
    let (Some(step), Some(other_step)) = (operand(a, 1)?, operand(b, 1)?) else {
        return Ok(false);
    };
    if step == other_step {
        return Ok(true);
    }
    let (x, y) = (module.value(step)?, module.value(other_step)?);
    Ok(x.ty == y.ty
        && matches!(
            (x.constant(), y.constant()),
            (Some(Constant::Integer(m)), Some(Constant::Integer(n))) if m == n
        ))
}

/// Python's `Expander.sink_joined_increments()`, after dead code is gone. Uses
/// of a reused counter plus its step read a branch's increment that dominates
/// them; if only the join then reads the branches' equal increments, they
/// become one sum at the join, as InstCombine's `foldPHIArgBinOpIntoPHI` does.
pub(super) fn sink_joined_increments(
    module: &mut Module,
    joins: &[(ValueId, ValueId)],
) -> Result<usize, IrError> {
    let mut sunk = 0;
    for &(phi, join) in joins {
        let ValueKind::Instruction(join_id) = module.value(join)?.kind else {
            continue;
        };
        if module.instruction(join_id).is_err() {
            continue;
        }
        let mut incomings = Vec::<ValueId>::new();
        for edge in module
            .instruction(join_id)?
            .phi_incomings()
            .ok_or(IrError::InvalidPhi)?
        {
            let value = module
                .operand(edge.value)?
                .value
                .ok_or(IrError::BrokenLink)?;
            if !incomings.contains(&value) {
                incomings.push(value);
            }
        }
        let mut same = true;
        for &incoming in &incomings {
            same &= same_increment(module, phi, incomings[0], incoming)?;
        }
        if !same {
            continue;
        }
        let function = module.block(module.instruction(join_id)?.parent)?.parent;
        for &increment in &incomings {
            // Uses of sums like this increment that it dominates read it.
            let copies: Vec<_> = module
                .uses(phi)?
                .filter_map(|slot| match module.operand(slot).ok()?.owner {
                    OperandOwner::Instruction(user) => Some(user),
                    _ => None,
                })
                .collect();
            for copy in copies {
                let Ok(data) = module.instruction(copy) else {
                    continue;
                };
                let Some(copy_value) = data.result else {
                    continue;
                };
                if copy_value != increment
                    && same_increment(module, phi, increment, copy_value)?
                    && dominates_uses(module, increment, copy_value, function)?
                {
                    replace(module, copy_value, increment)?;
                    module.erase_instruction(copy)?;
                }
            }
        }
        let only_join = incomings.iter().all(|&increment| {
            module.uses(increment).is_ok_and(|mut uses| {
                uses.all(|slot| {
                    module
                        .operand(slot)
                        .is_ok_and(|o| o.owner == OperandOwner::Instruction(join_id))
                })
            })
        });
        if !only_join {
            continue;
        }
        let ValueKind::Instruction(first) = module.value(incomings[0])?.kind else {
            continue;
        };
        let block = module.instruction(join_id)?.parent;
        let mut target = None;
        for &id in module.block(block)?.instructions() {
            if module.instruction(id)?.opcode != Opcode::Phi {
                target = Some(id);
                break;
            }
        }
        let target = target.ok_or(IrError::BrokenLink)?;
        // The edges' incoming values stop dominating until the join is gone.
        module.move_instruction_before(first, target)?;
        let assignments: Vec<_> = module
            .uses(join)?
            .map(|slot| (slot, incomings[0]))
            .collect();
        module.set_operands(&assignments)?;
        module.erase_instruction(join_id)?;
        for &other in &incomings[1..] {
            if let ValueKind::Instruction(id) = module.value(other)?.kind {
                module.erase_instruction(id)?;
            }
        }
        crate::llvm_transform::verify_between_passes(module)?;
        sunk += 1;
    }
    Ok(sunk)
}

/// The end of Python's `_generate_chain` for a chain whose last link is the latch PHI: every
/// header PHI of the type of `source`, the chain's last value, whose value from the latch is
/// another instruction that describes the same as `source` gets `source` from the latch. It
/// runs once the fixups are rewritten, so it also reaches the PHIs strength reduction made.
/// What the PHIs read before is left to dead code elimination. Returns the PHIs changed.
pub(super) fn share_chain_tails(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
    tails: &[ValueId],
) -> Result<usize, RecurrenceError> {
    let function = module.block(header)?.parent;
    let mut changed = 0;
    for &source in tails {
        let Some(latch) = module
            .loop_info(function)?
            .loop_for_header(header)?
            .and_then(|natural| natural.latch())
        else {
            return Ok(changed);
        };
        let mut analysis = super::loop_analysis::open(module, function, layout)?;
        let described = analysis.describe(header, source)?;
        let ty = module.value(source)?.ty;
        let mut assignments = Vec::new();
        for &phi in module.block(header)?.instructions() {
            let instruction = module.instruction(phi)?;
            if instruction.opcode != Opcode::Phi {
                break;
            }
            if module.value(result(module, phi)?)?.ty != ty {
                continue;
            }
            for pair in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
                if module.phi_incoming_edge(pair.value)?.source != latch {
                    continue;
                }
                let post = module
                    .operand(pair.value)?
                    .value
                    .ok_or(IrError::BrokenLink)?;
                if post == source || !matches!(module.value(post)?.kind, ValueKind::Instruction(_))
                {
                    continue;
                }
                if analysis.describe(header, post)? == described {
                    assignments.push((pair.value, source));
                }
            }
        }
        drop(analysis);
        changed += assignments.len();
        module.set_operands(&assignments)?;
    }
    Ok(changed)
}

/// Python's `_phi_width`: wide before narrow, pointers last.
fn phi_width(module: &Module, value: ValueId) -> Result<(bool, i64), IrError> {
    let ty = module
        .resolve_type(module.value_type(value)?)
        .map_err(|_| IrError::InvalidType)?;
    Ok(match ty {
        crate::llvm_ir::Type::Pointer { .. } => (true, -64),
        crate::llvm_ir::Type::Integer(bits) => (false, -i64::from(*bits)),
        _ => (false, 0),
    })
}

/// The value a header phi takes from `latch`, its first edge from there.
fn latch_value(module: &Module, phi: InstructionId, latch: BlockId) -> Result<ValueId, IrError> {
    for pair in module
        .instruction(phi)?
        .phi_incomings()
        .ok_or(IrError::InvalidPhi)?
    {
        if module.phi_incoming_edge(pair.value)?.source == latch {
            return module.operand(pair.value)?.value.ok_or(IrError::BrokenLink);
        }
    }
    Err(IrError::InvalidPhi)
}

/// Python's `_merge_congruent_phis` (`replaceCongruentIVs()`) for a loop around a reduced one:
/// header phis that compute the same recurrence become one, wide before narrow, pointers
/// last; a constant integer phi becomes its constant. The increments replaced go to `dead`.
/// Returns how many phis were replaced, also those nothing read.
///
/// The descriptions are taken before anything changes: a replacement keeps every other value's
/// recurrence, as Python's cached analysis does.
fn merge_congruent_phis(
    module: &mut Module,
    header: BlockId,
    latch: BlockId,
    preheader: BlockId,
    layout: &DataLayout,
    dead: &mut Vec<InstructionId>,
) -> Result<usize, CongruentIvError> {
    let function = module.block(header)?.parent;
    // Values that cannot be poison on entry (Python's `assumed_not_poison` of the preheader).
    // Finding them goes through all code that dominates the loop, so they are asked for once two
    // phis have the same recurrence.
    let mut assumed_on_entry: Option<Vec<ValueId>> = None;
    let mut phis = Vec::new();
    for &id in module.block(header)?.instructions() {
        if module.instruction(id)?.opcode != Opcode::Phi {
            break;
        }
        phis.push(id);
    }
    let mut keyed = Vec::new();
    for &phi in &phis {
        keyed.push((phi_width(module, result(module, phi)?)?, phi));
    }
    // A stable sort, as Python's.
    keyed.sort_by_key(|&(width, _)| width);
    let phis: Vec<InstructionId> = keyed.into_iter().map(|(_, phi)| phi).collect();
    let mut described = crate::hash::HashMap::default();
    {
        let mut analysis = super::loop_analysis::open(module, function, layout)?;
        for &phi in &phis {
            let value = result(module, phi)?;
            described.insert(value, analysis.describe(header, value)?);
        }
    }
    let mut seen = crate::hash::HashMap::default();
    let mut replaced = 0;
    for phi in phis {
        let value = result(module, phi)?;
        let Some(expression) = described[&value].clone() else {
            continue;
        };
        let ty = module.value(value)?.ty;
        let pointer = matches!(
            module.resolve_type(&ty).map_err(|_| IrError::InvalidType)?,
            crate::llvm_ir::Type::Pointer { .. }
        );
        if expression.is_constant() && !pointer {
            let constant =
                module.add_integer_constant(ty, expression.start.constant().to_bigint())?;
            replace(module, value, constant)?;
            replaced += 1;
            continue;
        }
        let Some(&original) = seen.get(&expression) else {
            seen.insert(expression, value);
            continue;
        };
        if module.value(original)?.ty != ty {
            continue;
        }
        let (mut original, mut value, mut phi) = (original, value, phi);
        let kept = poison::congruent_poison(module, original, latch)?;
        let candidate = poison::congruent_poison(module, value, latch)?;
        if assumed_on_entry.is_none() {
            let dominance = module.dominance_info(function)?;
            let tree = dominance.dominator_tree().ok_or(IrError::BrokenLink)?;
            assumed_on_entry = Some(poison::assumed_not_poison_once(module, tree, preheader)?);
        }
        let assumed = assumed_on_entry.as_deref().expect("just found");
        if !poison::poison_within(&kept, &candidate, assumed) {
            if !poison::poison_within(&candidate, &kept, assumed) {
                continue;
            }
            // The later phi is poison in fewer cases: keep it instead.
            seen.insert(expression, value);
            let ValueKind::Instruction(original_id) = module.value(original)?.kind else {
                return Err(IrError::BrokenLink.into());
            };
            (original, value, phi) = (value, original, original_id);
        }
        let ValueKind::Instruction(original_phi) = module.value(original)?.kind else {
            return Err(IrError::BrokenLink.into());
        };
        let increment = latch_value(module, phi, latch)?;
        let original_increment = latch_value(module, original_phi, latch)?;
        replace_congruent_increment(
            module,
            header,
            layout,
            original,
            increment,
            original_increment,
            dead,
        )?;
        replace(module, value, original)?;
        replaced += 1;
    }
    Ok(replaced)
}

/// Python's `_replace_congruent_increment`: the increment of a replaced phi becomes the
/// original's, which moves above it where its step allows.
fn replace_congruent_increment(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
    original: ValueId,
    increment: ValueId,
    original_increment: ValueId,
    dead: &mut Vec<InstructionId>,
) -> Result<(), CongruentIvError> {
    let (ValueKind::Instruction(increment_id), ValueKind::Instruction(original_id)) = (
        module.value(increment)?.kind,
        module.value(original_increment)?.kind,
    ) else {
        return Ok(());
    };
    if increment == original_increment {
        return Ok(());
    }
    {
        let function = module.block(header)?.parent;
        let mut analysis = super::loop_analysis::open(module, function, layout)?;
        if analysis.describe(header, increment)? != analysis.describe(header, original_increment)? {
            return Ok(());
        }
    }
    let function = module
        .block(module.instruction(increment_id)?.parent)?
        .parent;
    if !module
        .dominance_info(function)?
        .value_available_before(original_increment, increment_id)?
    {
        // Hoist the original increment above the other, if its step allows: an add, a sub or
        // Python's `PtrAdd`.
        let instruction = module.instruction(original_id)?;
        let ptr_add = instruction.opcode == Opcode::GetElementPtr
            && instruction.gep_properties().is_some_and(|p| p.ptr_add);
        if !(matches!(instruction.opcode, Opcode::Add | Opcode::Sub) || ptr_add)
            || instruction.operands().len() != 2
            || module.operand(instruction.operands()[0])?.value != Some(original)
        {
            return Ok(());
        }
        let step = module
            .operand(instruction.operands()[1])?
            .value
            .ok_or(IrError::BrokenLink)?;
        if !module
            .dominance_info(function)?
            .value_available_before(step, increment_id)?
        {
            return Ok(());
        }
        // Above a phi that is the other's update, one iteration behind (`%b = phi [%a, latch]`
        // of `%a = phi [%a.next, latch]`): after the phis, as LLVM's `hoistIVInc()` does.
        let before = if module.instruction(increment_id)?.opcode == Opcode::Phi {
            let block = module.instruction(increment_id)?.parent;
            let mut first = None;
            for &id in module.block(block)?.instructions() {
                if module.instruction(id)?.opcode != Opcode::Phi {
                    first = Some(id);
                    break;
                }
            }
            first.ok_or(IrError::BrokenLink)?
        } else {
            increment_id
        };
        module.move_instruction_before(original_id, before)?;
    }
    replace(module, increment, original_increment)?;
    dead.push(increment_id);
    Ok(())
}

/// Python's `_loop_simplified`, the latch and preheader of a loop in LoopSimplify form: one predecessor
/// outside, which branches only to the header, one inside, and exits entered from the loop
/// only.
fn simplified_latch(
    info: &crate::llvm_ir::LoopInfo<'_>,
    header: BlockId,
) -> Result<Option<(BlockId, BlockId)>, IrError> {
    let cfg = info.control_flow_graph();
    let natural = info.loop_for_header(header)?.ok_or(IrError::BrokenLink)?;
    let predecessors = cfg.predecessors(header)?;
    let outside: Vec<BlockId> = predecessors
        .iter()
        .copied()
        .filter(|&b| !natural.contains(b))
        .collect();
    let inside: Vec<BlockId> = predecessors
        .iter()
        .copied()
        .filter(|&b| natural.contains(b))
        .collect();
    let (&[preheader], &[latch]) = (&outside[..], &inside[..]) else {
        return Ok(None);
    };
    if cfg.successors(preheader)?.len() != 1 {
        return Ok(None);
    }
    for &block in natural.blocks() {
        for &successor in cfg.successors(block)? {
            if natural.contains(successor) {
                continue;
            }
            if cfg
                .predecessors(successor)?
                .iter()
                .any(|&p| !natural.contains(p))
            {
                return Ok(None);
            }
        }
    }
    Ok(Some((latch, preheader)))
}

/// Python's `_replace_congruent_phis` for the loop strength reduction rewrote: the congruent
/// phis of `header` merge, and the increments replaced go (`_delete_dead`).
pub(super) fn merge_reduced_congruent_phis(
    module: &mut Module,
    header: BlockId,
    layout: &DataLayout,
) -> Result<usize, CongruentIvError> {
    let function = module.block(header)?.parent;
    let Some((latch, preheader)) = module
        .loop_info(function)?
        .loop_for_header(header)?
        .and_then(|natural| Some((natural.latch()?, natural.predecessor()?)))
    else {
        return Ok(0);
    };
    let mut dead = Vec::new();
    let merged = merge_congruent_phis(module, header, latch, preheader, layout, &mut dead)?;
    super::dce::delete_dead_from(module, dead)?;
    Ok(merged)
}

/// Python's `_replace_outer_congruent_phis`: `replaceCongruentIVs()` in the loops around the
/// innermost ones, as `ReduceLoopStrength()` runs it for every loop it visits, smaller loops
/// first; only where a loop is in LoopSimplify form already. The replaced increments go,
/// then the dead phi cycles of the header. Returns how many phis were replaced.
pub(super) fn replace_outer_congruent_phis(
    module: &mut Module,
    function: crate::llvm_ir::FunctionId,
    layout: &DataLayout,
) -> Result<usize, CongruentIvError> {
    // Merging phis leaves the graph alone: one look at the loops does for all of them.
    let mut loops: Vec<(usize, BlockId, (BlockId, BlockId))> = Vec::new();
    {
        let info = module.loop_info(function)?;
        let parents: crate::hash::HashSet<_> =
            info.loops().iter().filter_map(|l| l.parent()).collect();
        for natural in info.loops() {
            if parents.contains(&natural.header())
                && let Some(simplified) = simplified_latch(&info, natural.header())?
            {
                loops.push((natural.blocks().len(), natural.header(), simplified));
            }
        }
    }
    // A loop inside another has fewer blocks; the sort is stable.
    loops.sort_by_key(|&(blocks, ..)| blocks);
    // Python's `manager`: one analysis for the loops, until a merge changes what it read.
    let mut analysis = super::loop_analysis::Scope::enter();
    let mut replaced = 0;
    for (_, header, (latch, preheader)) in loops {
        let mut dead = Vec::new();
        let merged = merge_congruent_phis(module, header, latch, preheader, layout, &mut dead)?;
        if merged != 0 {
            super::dce::delete_dead_from(module, dead)?;
            super::dce::delete_dead_phis(module, header)?;
            replaced += merged;
            analysis.restart();
        }
    }
    Ok(replaced)
}
