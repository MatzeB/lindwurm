//! Additional basic uses of invariant values already needed by formulas.
use super::*;
use crate::llvm_analysis::lsr_fixups::Fixup;
use crate::llvm_analysis::recurrence::{Factor, Term, TermId};
use crate::llvm_ir::{InstructionId, Module, Opcode, OperandId, ValueId, ValueKind};

#[derive(Clone, Copy, PartialEq, Eq, Hash)]
enum Item {
    Term(TermId),
    Value(ValueId),
}

fn input(module: &Module, slot: OperandId) -> Result<ValueId, RecurrenceError> {
    Ok(module.operand(slot)?.value.ok_or(IrError::BrokenLink)?)
}
fn callee_name(module: &Module, id: InstructionId) -> Result<Option<&str>, RecurrenceError> {
    let Some(call) = module.instruction(id)?.call_operands() else {
        return Ok(None);
    };
    let value = module.strip_constant_identities(input(module, call.callee)?)?;
    Ok(module.name(value)?)
}
/// Mirror the reference's SCEV operand boundary, using native opcodes and
/// constant payloads. A modeled producer contributes its inputs, not a second
/// opaque register representing that whole producer.
fn modeled(module: &Module, id: InstructionId) -> Result<bool, RecurrenceError> {
    let instruction = module.instruction(id)?;
    Ok(match instruction.opcode {
        Opcode::Add
        | Opcode::Sub
        | Opcode::Mul
        | Opcode::UDiv
        | Opcode::Trunc
        | Opcode::SExt
        | Opcode::ZExt
        | Opcode::GetElementPtr
        | Opcode::PtrToInt
        | Opcode::BitCast => true,
        Opcode::Shl | Opcode::LShr | Opcode::AShr | Opcode::And | Opcode::Or | Opcode::Xor => {
            match instruction.operands().get(1) {
                Some(&slot) => matches!(
                    module.value(input(module, slot)?)?.constant,
                    Some(crate::llvm_ir::Constant::Integer(_) | crate::llvm_ir::Constant::Bool(_))
                ),
                None => false,
            }
        }
        Opcode::Call => callee_name(module, id)?.is_some_and(|name| {
            ["llvm.smin.i", "llvm.smax.i", "llvm.umin.i", "llvm.umax.i"]
                .iter()
                .any(|prefix| {
                    name.strip_prefix(prefix)
                        .is_some_and(|bits| bits.parse::<u32>().is_ok())
                })
        }),
        _ => false,
    })
}
fn edge_block(
    module: &Module,
    user: InstructionId,
    slot: OperandId,
) -> Result<BlockId, RecurrenceError> {
    let instruction = module.instruction(user)?;
    if instruction.opcode != Opcode::Phi {
        return Ok(instruction.parent);
    }
    for edge in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
        if edge.value == slot {
            let ValueKind::Block(block) = module.value(input(module, edge.predecessor)?)?.kind
            else {
                return Err(IrError::InvalidPhi.into());
            };
            return Ok(block);
        }
    }
    Err(IrError::InvalidPhi.into())
}

impl CandidatePlan {
    /// Account for invariant formula inputs also needed by a dominated,
    /// unmodeled instruction. One representative user per invariant value is
    /// enough to expose its register cost; repeated eligible slots of that
    /// user remain distinct fixups. PHI slots are classified on incoming edges.
    ///
    /// Call before generation. The plan update is atomic and repeat collection
    /// is idempotent. The module is never changed; expression interning may grow
    /// on failure. As with generation, source graph edits require new snapshots.
    pub fn collect_invariant_fixups(
        &mut self,
        analysis: &mut LoopRecurrences<'_>,
        policy: &impl StrengthReductionPolicy,
    ) -> Result<usize, GenerationError> {
        if self.next_stage != 0 {
            return Err(GenerationError::CollectionAfterGeneration);
        }
        Registers::new(analysis, self.header)?;
        for use_ in &self.uses {
            Registers::new(analysis, self.header)?.check(&use_.group.expression)?;
            for fixup in &use_.group.fixups {
                let slot = analysis
                    .module()
                    .operand(fixup.slot)
                    .map_err(RecurrenceError::from)?;
                if slot.owner != OperandOwner::Instruction(fixup.user)
                    || slot.value != Some(fixup.operand)
                {
                    return Err(RecurrenceError::Ir(IrError::BrokenLink).into());
                }
            }
        }
        let collected = self.invariant_fixups(analysis)?;
        let mut updated = self.clone();
        let mut count = 0;
        let mut claimed: HashSet<_> = self
            .uses
            .iter()
            .flat_map(|u| u.group.fixups.iter().map(|f| f.slot))
            .collect();
        for (register, fixups) in collected {
            let fixups: Vec<_> = fixups
                .into_iter()
                .filter(|f| claimed.insert(f.slot))
                .collect();
            if fixups.is_empty() {
                continue;
            }
            let index = updated
                .uses
                .iter()
                .position(|u| u.group.kind == UseKind::Basic && u.group.expression == register);
            let index = match index {
                Some(index) => index,
                None => {
                    let index = updated.uses.len();
                    updated.uses.push(UseCandidates {
                        group: FixupGroup {
                            expression: register.clone(),
                            kind: UseKind::Basic,
                            access: None,
                            fixups: vec![],
                            min_offset: 0,
                            max_offset: 0,
                            all_fixups_outside_loop: true,
                        },
                        formulas: vec![],
                        registers: vec![],
                        register_ids: HashMap::new(),
                        seen: HashSet::new(),
                    });
                    index
                }
            };
            let use_ = &mut updated.uses[index];
            count += fixups.len();
            for fixup in fixups {
                use_.group.all_fixups_outside_loop &= fixup.fully_outside_loop;
                use_.group.fixups.push(fixup);
            }
            let formula = Formula {
                base_regs: vec![register],
                ..Formula::default()
            };
            if !formula.legal_for(analysis, self.header, &use_.group, policy)? {
                return Err(GenerationError::IllegalFormula);
            }
            if use_.remember(formula.clone()) {
                for register in formula.registers() {
                    updated.register_uses.count(register, index);
                }
            }
        }
        *self = updated;
        Ok(count)
    }

    fn invariant_fixups(
        &self,
        analysis: &mut LoopRecurrences<'_>,
    ) -> Result<Vec<(Register, Vec<Fixup>)>, RecurrenceError> {
        let module = analysis.module();
        let natural = analysis
            .loop_info()
            .loop_for_header(self.header)?
            .ok_or(RecurrenceError::InvalidLoop(self.header))?;
        let members: HashSet<_> = natural.blocks().iter().copied().collect();
        let Some(tree) = analysis.loop_info().dominance_info().dominator_tree() else {
            return Ok(vec![]);
        };
        let dominated: HashSet<_> = tree
            .preorder
            .iter()
            .copied()
            .filter(|&b| tree.dominates(self.header, b))
            .collect();
        let mut positions = HashMap::new();
        for &block in module.function(analysis.function())?.blocks() {
            for &id in module.block(block)?.instructions() {
                positions.insert(id, positions.len());
            }
        }
        let mut pending = vec![];
        for register in self.register_uses.registers() {
            if let Some(base) = register.base {
                pending.push(Item::Value(base));
            }
            pending.extend(
                register
                    .start
                    .terms()
                    .iter()
                    .chain(register.step.terms())
                    .map(|&(term, _)| Item::Term(term)),
            );
        }
        let mut seen = HashSet::new();
        let mut collected = vec![];
        while let Some(item) = pending.pop() {
            if !seen.insert(item) {
                continue;
            }
            let value = match item {
                Item::Term(term) => {
                    let mut forms = vec![];
                    match analysis.expressions().term(term)? {
                        Term::Value(value) => pending.push(Item::Value(*value)),
                        Term::Recurrence { start, step, .. } => forms.extend([start, step]),
                        Term::Extended { value, .. } => forms.push(value),
                        Term::Quotient { numerator, .. } => forms.push(numerator),
                        Term::MinMax { operands, .. } => forms.extend(operands),
                        Term::Product { factors, .. } => {
                            for factor in factors {
                                match factor {
                                    Factor::Term(term) => pending.push(Item::Term(*term)),
                                    Factor::Sum(form) => forms.push(form),
                                }
                            }
                        }
                    }
                    pending.extend(
                        forms
                            .into_iter()
                            .flat_map(|f| f.terms())
                            .map(|&(term, _)| Item::Term(term)),
                    );
                    continue;
                }
                Item::Value(value) => value,
            };
            match module.value(value)?.kind {
                ValueKind::Instruction(id) => {
                    if members.contains(&module.instruction(id)?.parent) {
                        continue;
                    }
                    if modeled(module, id)? {
                        let instruction = module.instruction(id)?;
                        let operands: Vec<_> = if let Some(call) = instruction.call_operands() {
                            call.arguments.to_vec()
                        } else {
                            instruction.operands().to_vec()
                        };
                        for slot in operands {
                            pending.push(Item::Value(input(module, slot)?));
                        }
                        continue;
                    }
                }
                ValueKind::Argument { .. } => {}
                // Globals/functions/constant expressions are constants too.
                _ => continue,
            }
            let Some(bits) = analysis.expressions().value_bits(value)? else {
                continue;
            };
            let mut users: Vec<_> = module
                .value(value)?
                .uses()
                .iter()
                .filter_map(|&slot| {
                    let OperandOwner::Instruction(id) = module.operand(slot).ok()?.owner else {
                        return None;
                    };
                    positions.get(&id).copied().map(|position| (position, id))
                })
                .collect();
            users.sort_unstable_by_key(|&(position, _)| position);
            users.dedup();
            for (_, user) in users {
                if modeled(module, user)?
                    || callee_name(module, user)?.is_some_and(|n| n.starts_with("llvm.lifetime."))
                {
                    continue;
                }
                let instruction = module.instruction(user)?;
                if instruction.opcode == Opcode::ICmp {
                    let other = instruction
                        .operands()
                        .iter()
                        .copied()
                        .map(|s| input(module, s))
                        .collect::<Result<Vec<_>, _>>()?
                        .into_iter()
                        .find(|&v| v != value);
                    if let Some(other) = other
                        && let Some(expression) = analysis.describe(self.header, other)?
                        && !expression.has_zero_step()
                    {
                        continue;
                    }
                }
                let mut fixups = vec![];
                for &slot in instruction.operands() {
                    if input(module, slot)? != value {
                        continue;
                    }
                    let block = edge_block(module, user, slot)?;
                    if !dominated.contains(&block) {
                        continue;
                    }
                    fixups.push(Fixup {
                        user,
                        operand: value,
                        slot,
                        post_increment: false,
                        offset: 0,
                        fully_outside_loop: !members.contains(&block),
                    });
                }
                if fixups.is_empty() {
                    continue;
                }
                let register = if matches!(
                    module.resolve_type(&module.value(value)?.ty)?,
                    crate::llvm_ir::Type::Pointer { .. }
                        | crate::llvm_ir::Type::TypedPointer { .. }
                ) {
                    Registers::new(analysis, self.header)?.from_base(value, bits)?
                } else {
                    Register {
                        ty: module.value(value)?.ty.clone(),
                        start: analysis
                            .expressions_mut()
                            .unknown(value)?
                            .ok_or(IrError::InvalidType)?,
                        step: analysis.expressions_mut().constant(bits, 0)?,
                        base: None,
                    }
                };
                collected.push((register, fixups));
                break;
            }
        }
        Ok(collected)
    }
}
