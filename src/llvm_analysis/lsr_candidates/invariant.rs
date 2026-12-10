//! Additional basic uses of invariant values already needed by formulas.
use super::*;
use crate::llvm_analysis::lsr_fixups::Fixup;
use crate::llvm_analysis::lsr_registers::Registers;
use crate::llvm_analysis::lsr_scev::{callee_name, modeled};
use crate::llvm_analysis::recurrence::{Factor, Linear, Term};
use crate::llvm_ir::{Module, Opcode, OperandId, Type, ValueId, ValueKind};

// Short-lived operand lists: boxing the register would buy nothing.
#[allow(clippy::large_enum_variant)]
#[derive(Clone, PartialEq, Eq, Hash)]
enum Item {
    Register(Register),
    Value(ValueId),
}

/// Python's `_register_operands`: the operands of a register as SCEV has them, an add's
/// addends, a recurrence's start and step, a product's factors, a cast's operand; a value
/// for an opaque value. Constants are left out: they have no operands.
fn register_operands(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    register: &Register,
) -> Result<Vec<Item>, RecurrenceError> {
    fn form(
        analysis: &mut LoopRecurrences<'_>,
        ty: Type,
        start: &Linear,
        base: Option<ValueId>,
    ) -> Result<Item, RecurrenceError> {
        Ok(Item::Register(Register {
            ty,
            start: start.clone(),
            step: analysis.expressions_mut().constant(start.bits(), 0)?,
            base,
        }))
    }
    let bits = register.start.bits();
    if !register.has_zero_step() {
        return Ok(vec![
            form(
                analysis,
                register.ty.clone(),
                &register.start,
                register.base,
            )?,
            form(analysis, Type::Integer(bits), &register.step, None)?,
        ]);
    }
    {
        let mut registers = Registers::new(analysis, header)?;
        if let Some(value) = registers.unknown_value(register)? {
            return Ok(vec![Item::Value(value)]);
        }
        let parts = registers.subexpressions(register)?;
        if parts.len() > 1 {
            return Ok(parts.into_iter().map(Item::Register).collect());
        }
        if registers.constant_value(register)?.is_some() {
            return Ok(vec![]);
        }
    }
    let Some((term, factor)) = register.start.terms().first().cloned() else {
        return Ok(vec![]);
    };
    let scaled = factor.to_bigint() != num_bigint::BigInt::from(1);
    let mut result = vec![];
    match analysis.expressions().term(term)?.clone() {
        Term::Quotient { numerator, .. } => {
            result.push(form(
                analysis,
                Type::Integer(numerator.bits()),
                &numerator,
                None,
            )?);
        }
        Term::Recurrence { start, step, .. } => {
            result.push(form(analysis, Type::Integer(bits), &start, register.base)?);
            result.push(form(analysis, Type::Integer(bits), &step, None)?);
        }
        Term::MinMax { operands, .. } => {
            for operand in &operands {
                result.push(form(
                    analysis,
                    Type::Integer(operand.bits()),
                    operand,
                    None,
                )?);
            }
        }
        Term::Product { bits, factors } => {
            for factor in &factors {
                match factor {
                    Factor::Sum(sum) => {
                        result.push(form(analysis, Type::Integer(sum.bits()), sum, None)?);
                    }
                    Factor::Term(term) => {
                        if let Term::Value(value) = analysis.expressions().term(*term)? {
                            result.push(Item::Value(*value));
                        } else {
                            let single = analysis.expressions_mut().linear(
                                bits,
                                num_bigint::BigInt::from(0),
                                [(*term, num_bigint::BigInt::from(1))],
                            )?;
                            result.push(form(analysis, Type::Integer(bits), &single, None)?);
                        }
                    }
                }
            }
        }
        Term::Extended { value, plain, .. } => {
            if plain
                && let [(inner, _)] = value.terms()
                && let Term::Value(source) = analysis.expressions().term(*inner)?
            {
                result.push(Item::Value(*source));
            } else {
                result.push(form(analysis, Type::Integer(value.bits()), &value, None)?);
            }
        }
        Term::Value(value) => {
            if scaled {
                result.push(Item::Value(value));
            }
        }
    }
    Ok(result)
}

fn input(module: &Module, slot: OperandId) -> Result<ValueId, RecurrenceError> {
    Ok(module.operand(slot)?.value.ok_or(IrError::BrokenLink)?)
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
        self.collect_invariant_fixups_excluding(analysis, policy, &[])
    }
    /// As above, reserving exact slots for independently prepared IV chains.
    pub fn collect_invariant_fixups_excluding(
        &mut self,
        analysis: &mut LoopRecurrences<'_>,
        policy: &impl StrengthReductionPolicy,
        reserved: &[OperandId],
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
            .flat_map(|u| u.group.fixups.iter().flat_map(|f| f.slots.iter().copied()))
            .collect();
        claimed.extend(reserved.iter().copied());
        for (register, fixups) in collected {
            let fixups: Vec<_> = fixups
                .into_iter()
                .filter(|f| {
                    let free = f.slots.iter().all(|slot| !claimed.contains(slot));
                    if free {
                        claimed.extend(f.slots.iter().copied());
                    }
                    free
                })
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
                        register_ids: HashMap::default(),
                        seen: HashSet::default(),
                    });
                    index
                }
            };
            let use_ = &mut updated.uses[index];
            count += fixups.iter().map(|fixup| fixup.slots.len()).sum::<usize>();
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
        let mut positions = HashMap::default();
        for &block in module.function(analysis.function())?.blocks() {
            for &id in module.block(block)?.instructions() {
                positions.insert(id, positions.len());
            }
        }
        // Python's worklist: the registers the formulas use, the last one first; a
        // register is replaced by its operands, in their order.
        let mut pending: Vec<Item> = self
            .register_uses
            .registers()
            .iter()
            .cloned()
            .map(Item::Register)
            .collect();
        let mut seen = HashSet::default();
        let mut collected = vec![];
        while let Some(item) = pending.pop() {
            if !seen.insert(item.clone()) {
                continue;
            }
            let value = match item {
                Item::Register(register) => {
                    pending.extend(register_operands(analysis, self.header, &register)?);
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
            // Python walks the use list of the value, which holds the uses in the order they
            // were made, and takes the user of the first use that qualifies: a read the header
            // dominates. A phi that holds the value in several entries is asked once per entry.
            let users: Vec<_> = module
                .value(value)?
                .uses()
                .iter()
                .filter_map(|&slot| {
                    let OperandOwner::Instruction(id) = module.operand(slot).ok()?.owner else {
                        return None;
                    };
                    positions.contains_key(&id).then_some((slot, id))
                })
                .collect();
            for (read, user) in users {
                if !dominated.contains(&module.operand_use_block(read)?) {
                    continue;
                }
                if modeled(module, user)?
                    || callee_name(module, user)?.is_some_and(|n| n.starts_with(b"llvm.lifetime."))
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
                // Python takes the user for the first of its reads the header dominates, and the
                // rewrite then replaces every operand of the user that is the value: all the
                // entries of a phi, also those from blocks the header does not dominate
                // (`_rewrite_phi`, which splits their critical edges too).
                let mut slots = vec![];
                let mut outside = true;
                for &slot in instruction.operands() {
                    if input(module, slot)? != value {
                        continue;
                    }
                    let block = module.operand_use_block(slot)?;
                    // One answer for the user, as Python's `_fully_outside`: a phi is outside
                    // only where none of the entries that hold the value comes from the loop.
                    outside &= !members.contains(&block);
                    slots.push(slot);
                }
                let fixups = vec![Fixup {
                    user,
                    operand: value,
                    slot: slots[0],
                    slots,
                    post_increment: false,
                    offset: 0,
                    fully_outside_loop: outside,
                }];
                let register = if matches!(
                    module.resolve_type(module.value_type(value)?)?,
                    crate::llvm_ir::Type::Pointer { .. }
                        | crate::llvm_ir::Type::TypedPointer { .. }
                ) {
                    Registers::new(analysis, self.header)?.from_base(value, bits)?
                } else {
                    Register {
                        ty: module.value_type(value)?.clone(),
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
