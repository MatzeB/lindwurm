//! SSA reconstruction from end-of-block definitions and explicit operand uses.
use super::*;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum PlannedValue {
    Existing(ValueId),
    Phi(BlockId),
    Undef,
}

type PlannedPhi = (BlockId, Vec<(PlannedValue, BlockId)>);

struct SsaPlan {
    ty: Type,
    phis: Vec<PlannedPhi>,
    assignments: Vec<(OperandId, PlannedValue)>,
}

fn resolve(mut value: PlannedValue, aliases: &HashMap<BlockId, PlannedValue>) -> PlannedValue {
    while let PlannedValue::Phi(block) = value {
        let Some(&replacement) = aliases.get(&block) else {
            break;
        };
        value = replacement;
    }
    value
}

impl Module {
    /// Rebuild selected ordinary instruction uses from values available at the
    /// ends of defining blocks. Ordinary uses read the block's incoming value;
    /// PHI value uses read the incoming predecessor's outgoing value. Thus a
    /// local definition is considered *after* ordinary selected uses, following
    /// LLVM SSAUpdater::RewriteUse. Set post-definition local uses directly.
    ///
    /// Missing definitions on a path produce undef. PHIs are placed using
    /// pruned iterated dominance frontiers and trivial planned PHIs collapse
    /// before allocation. Results are the surviving new PHIs in layout order.
    /// Parallel CFG edges retain separate, equal incoming pairs. Metadata,
    /// debug, constant and CFG-label operands are not rewrite targets.
    ///
    /// CFG targets and selected uses must be linked, but selected uses may
    /// violate SSA dominance on entry. Definitions must be available on every
    /// outgoing edge of their block; invoke results can instead be registered
    /// in their dominated normal destination. Type/scope/operand validation
    /// failures restore arenas, block items, links, use order and print hints.
    /// Unrelated staged IR still requires the caller's module verification.
    pub fn repair_ssa_uses(
        &mut self,
        function: FunctionId,
        ty: Type,
        definitions: &[(BlockId, ValueId)],
        uses: &[OperandId],
    ) -> Result<Vec<InstructionId>, IrError> {
        let plan = self.plan_ssa_repair(function, ty, definitions, uses)?;
        self.apply_ssa_repair(plan)
    }

    fn plan_ssa_repair(
        &self,
        function: FunctionId,
        ty: Type,
        definitions: &[(BlockId, ValueId)],
        uses: &[OperandId],
    ) -> Result<SsaPlan, IrError> {
        let ty = self.prepare_type(ty)?;
        self.check_type_structure(&ty)?;
        self.check_instruction_result_type(&Opcode::Phi, &ty)?;
        let cfg = self.control_flow_graph(function)?;
        let info = cfg.dominance_info()?;
        if cfg
            .entry()
            .is_some_and(|entry| !cfg.predecessors(entry).unwrap().is_empty())
        {
            return Err(IrError::InvalidEntryBlock);
        }
        let mut available = HashMap::default();
        for &(block, value) in definitions {
            if self.block(block)?.parent != function
                || self.value_function(value)?.is_some_and(|f| f != function)
            {
                return Err(IrError::CrossFunction);
            }
            if self.value(value)?.ty != ty {
                return Err(IrError::TypeMismatch);
            }
            if available
                .insert(block, value)
                .is_some_and(|old| old != value)
            {
                return Err(IrError::InvalidSsaDefinition);
            }
            for edge in 0..cfg.successors(block)?.len() {
                if !info.value_available_on_edge(value, block, edge)? {
                    return Err(IrError::NonDominatingUse);
                }
            }
        }
        let mut selected = HashSet::default();
        let mut locations = Vec::new();
        let mut live = HashSet::default();
        let mut pending = Vec::new();
        for &slot in uses {
            let operand = self.operand(slot)?;
            let OperandOwner::Instruction(user) = operand.owner else {
                return Err(IrError::InvalidDominanceUse);
            };
            let instruction = self.instruction(user)?;
            if self.block(instruction.parent)?.parent != function {
                return Err(IrError::CrossFunction);
            }
            let old = operand.value.ok_or(IrError::BrokenLink)?;
            if self.value(old)?.ty != ty {
                return Err(IrError::TypeMismatch);
            }
            if !selected.insert(slot) {
                continue;
            }
            let on_edge = instruction.opcode == Opcode::Phi;
            let block = if on_edge {
                if operand.index % 2 != 0 {
                    return Err(IrError::InvalidDominanceUse);
                }
                let predecessor = *instruction
                    .operands()
                    .get(operand.index + 1)
                    .ok_or(IrError::InvalidPhi)?;
                let predecessor = self
                    .operand(predecessor)?
                    .value
                    .ok_or(IrError::BrokenLink)?;
                let ValueKind::Block(block) = self.value(predecessor)?.kind else {
                    return Err(IrError::InvalidPhi);
                };
                if !cfg.successors(block)?.contains(&instruction.parent) {
                    return Err(IrError::InvalidPhi);
                }
                block
            } else {
                instruction.parent
            };
            locations.push((slot, block, on_edge));
            if (!on_edge || !available.contains_key(&block)) && live.insert(block) {
                pending.push(block);
            }
        }
        if locations.is_empty() {
            return Ok(SsaPlan {
                ty,
                phis: Vec::new(),
                assignments: Vec::new(),
            });
        }
        while let Some(block) = pending.pop() {
            for &predecessor in cfg.predecessors(block)? {
                if !available.contains_key(&predecessor) && live.insert(predecessor) {
                    pending.push(predecessor);
                }
            }
        }
        let seeds: Vec<_> = available.keys().copied().collect();
        let live: Vec<_> = live.into_iter().collect();
        let placements = info.iterated_dominance_frontier(&seeds, Some(&live))?;
        let phi_blocks: HashSet<_> = placements.iter().copied().collect();
        let mut incoming = HashMap::default();
        let mut outgoing = HashMap::default();
        let existing = |value: ValueId| {
            if matches!(self.values[value.slot].constant, Some(Constant::Undef)) {
                PlannedValue::Undef
            } else {
                PlannedValue::Existing(value)
            }
        };
        if let Some(tree) = info.dominator_tree() {
            for &block in &tree.preorder {
                let inherited = tree
                    .immediate_dominator(block)
                    .map_or(PlannedValue::Undef, |parent| outgoing[&parent]);
                let entry = if phi_blocks.contains(&block) {
                    PlannedValue::Phi(block)
                } else {
                    inherited
                };
                incoming.insert(block, entry);
                outgoing.insert(
                    block,
                    available.get(&block).copied().map_or(entry, existing),
                );
            }
        }
        for &(block, value) in definitions {
            outgoing.entry(block).or_insert_with(|| existing(value));
        }
        let mut phis = Vec::new();
        for block in placements {
            let inputs: Vec<_> = cfg
                .predecessors(block)?
                .iter()
                .map(|&predecessor| {
                    (
                        outgoing
                            .get(&predecessor)
                            .copied()
                            .unwrap_or(PlannedValue::Undef),
                        predecessor,
                    )
                })
                .collect();
            phis.push((block, inputs));
        }
        let assignments: Vec<_> = locations
            .into_iter()
            .map(|(slot, block, on_edge)| {
                let values = if on_edge { &outgoing } else { &incoming };
                (
                    slot,
                    values.get(&block).copied().unwrap_or(PlannedValue::Undef),
                )
            })
            .collect();
        // Collapse equal-input/self-referential equations before graph edits.
        let mut aliases = HashMap::default();
        loop {
            let mut changed = false;
            for (block, inputs) in &phis {
                if aliases.contains_key(block) {
                    continue;
                }
                let mut unique = None;
                let mut distinct = false;
                for &(value, _) in inputs {
                    let value = resolve(value, &aliases);
                    if value == PlannedValue::Phi(*block) {
                        continue;
                    }
                    if unique.is_some_and(|old| old != value) {
                        distinct = true;
                        break;
                    }
                    unique = Some(value);
                }
                if !distinct {
                    aliases.insert(*block, unique.unwrap_or(PlannedValue::Undef));
                    changed = true;
                }
            }
            if !changed {
                break;
            }
        }
        let phis: Vec<_> = phis
            .into_iter()
            .filter(|(block, _)| !aliases.contains_key(block))
            .map(|(block, inputs)| {
                (
                    block,
                    inputs
                        .into_iter()
                        .map(|(v, b)| (resolve(v, &aliases), b))
                        .collect::<Vec<_>>(),
                )
            })
            .collect();
        let assignments: Vec<_> = assignments
            .into_iter()
            .map(|(slot, value)| (slot, resolve(value, &aliases)))
            .collect();
        Ok(SsaPlan {
            ty,
            phis,
            assignments,
        })
    }

    fn apply_ssa_repair(&mut self, plan: SsaPlan) -> Result<Vec<InstructionId>, IrError> {
        let SsaPlan {
            ty,
            phis,
            assignments,
        } = plan;
        if assignments.is_empty() {
            return Ok(Vec::new());
        }
        // Snapshot only data this operation can change, not the entire module.
        let counts = (
            self.values.len(),
            self.operands.len(),
            self.instructions.len(),
        );
        let blocks: Vec<_> = phis
            .iter()
            .map(|(block, _)| {
                let data = self.block(*block).unwrap();
                (*block, data.instructions.clone(), data.items.clone())
            })
            .collect();
        let mut touched = HashSet::default();
        for (_, inputs) in &phis {
            for &(value, predecessor) in inputs {
                touched.insert(self.block(predecessor)?.value);
                if let PlannedValue::Existing(value) = value {
                    touched.insert(value);
                }
            }
        }
        for &(slot, value) in &assignments {
            touched.extend(self.operand(slot)?.value);
            if let PlannedValue::Existing(value) = value {
                touched.insert(value);
            }
        }
        if let Some(&undef) = self
            .literal_constants
            .get(&(ty.clone(), LiteralConstantKey::Undef))
        {
            touched.insert(undef);
        }
        let original_uses: Vec<_> = touched
            .into_iter()
            .map(|value| (value, self.values[value.slot].uses.clone()))
            .collect();
        let hints: Vec<_> = self
            .use_list_orders
            .iter()
            .map(|order| order.discarded)
            .collect();
        let original_operands: Vec<_> = assignments
            .iter()
            .map(|&(slot, _)| (slot, self.operands[slot.slot].as_ref().unwrap().value))
            .collect();
        let result = (|| {
            let needs_undef = phis
                .iter()
                .flat_map(|(_, inputs)| inputs.iter().map(|&(v, _)| v))
                .chain(assignments.iter().map(|&(_, v)| v))
                .any(|v| v == PlannedValue::Undef);
            let undef = needs_undef
                .then(|| self.add_constant_value(ty.clone(), Constant::Undef))
                .transpose()?;
            let mut materialized = HashMap::default();
            let mut added = Vec::new();
            for (block, _) in &phis {
                let anchor = self.block(*block)?.instructions()[0];
                let phi = self.insert_instruction_with_operands_before(
                    anchor,
                    Opcode::Phi,
                    Some((ty.clone(), None)),
                    InstructionData::Phi(FastMathFlags::default()),
                    &[],
                )?;
                materialized.insert(*block, self.instruction(phi)?.result.unwrap());
                added.push(phi);
            }
            let value = |planned| match planned {
                PlannedValue::Existing(value) => value,
                PlannedValue::Phi(block) => materialized[&block],
                PlannedValue::Undef => undef.unwrap(),
            };
            for ((_, inputs), &phi) in phis.iter().zip(&added) {
                let inputs: Vec<_> = inputs.iter().map(|&(v, b)| (value(v), b)).collect();
                self.set_phi_incomings(phi, &inputs)?;
            }
            let assignments: Vec<_> = assignments
                .iter()
                .map(|&(slot, v)| (slot, value(v)))
                .collect();
            self.set_operands(&assignments)?;
            let mut owners = HashSet::default();
            let mut affected_blocks = HashSet::default();
            for &(slot, _) in &assignments {
                let OperandOwner::Instruction(owner) = self.operand(slot)?.owner else {
                    unreachable!()
                };
                owners.insert(owner);
                affected_blocks.insert(self.instruction(owner)?.parent);
            }
            for owner in owners {
                self.check_linked_instruction(owner)?;
            }
            // A changed return operand can invalidate a preceding musttail
            // call even though the call's own operands did not change.
            for block in affected_blocks {
                for &id in self.block(block)?.instructions() {
                    let instruction = self.instruction(id)?;
                    if instruction
                        .call_properties()
                        .is_some_and(|p| p.tail_kind == TailCallKind::MustTail)
                    {
                        self.verify_musttail_call(instruction)?;
                    }
                }
            }
            Ok(added)
        })();
        if result.is_err() {
            for (slot, value) in original_operands {
                self.operands[slot.slot].as_mut().unwrap().value = value;
            }
            for (block, instructions, items) in blocks {
                let block = self.blocks[block.slot].as_mut().unwrap();
                block.instructions = instructions;
                block.items = items;
            }
            for (value, uses) in original_uses {
                self.values[value.slot].uses = uses;
            }
            self.values.truncate(counts.0);
            self.operands.truncate(counts.1);
            self.instructions.truncate(counts.2);
            self.literal_constants
                .retain(|_, value| value.slot < counts.0);
            self.names.retain(|value, _| value.slot < counts.0);
            for (order, discarded) in self.use_list_orders.iter_mut().zip(hints) {
                order.discarded = discarded;
            }
        }
        result
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn late_failure_restores_arena_lengths_literal_cache_use_order_and_hints() {
        for second_operand in ["0", "undef"] {
            let source = format!(
                "define void @f(i1 %c, i32 %selector) {{\nentry:\n%probe = add i32 %selector, {second_operand}\nbr i1 %c, label %left, label %right\nleft:\nbr label %merge\nright:\nbr label %merge\nmerge:\nswitch i32 %selector, label %exit [i32 0, label %exit]\nexit:\nret void\nuselistorder i32 %selector, {{1, 0}}\n}}\n"
            );
            let mut module = crate::llvm_parse::parse_module(&source).unwrap();
            let (f, data) = module.functions().next().unwrap();
            let blocks = data.blocks().to_vec();
            let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
            let switch = module.block(blocks[3]).unwrap().instructions()[0];
            let slot = module.instruction(switch).unwrap().operands()[2];
            let before = crate::llvm_print::print_module(&module).unwrap();
            let counts = (
                module.values.len(),
                module.operands.len(),
                module.instructions.len(),
                module.literal_constants.len(),
                module.names.len(),
            );
            let uses: Vec<_> = module
                .values
                .iter()
                .map(|value| value.uses.clone())
                .collect();
            let hint = module.function(f).unwrap().use_list_orders()[0];
            assert!(module.use_list_order_is_active(hint).unwrap());
            assert_eq!(
                module.repair_ssa_uses(f, Type::Integer(32), &[(blocks[1], one)], &[slot]),
                Err(IrError::InvalidSwitch)
            );
            assert_eq!(
                (
                    module.values.len(),
                    module.operands.len(),
                    module.instructions.len(),
                    module.literal_constants.len(),
                    module.names.len()
                ),
                counts
            );
            assert_eq!(
                module
                    .values
                    .iter()
                    .map(|value| value.uses.clone())
                    .collect::<Vec<_>>(),
                uses
            );
            assert!(module.use_list_order_is_active(hint).unwrap());
            module.verify().unwrap();
            assert_eq!(crate::llvm_print::print_module(&module).unwrap(), before);
        }
    }
}
