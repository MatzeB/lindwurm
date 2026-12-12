//! Conservative block-address provenance over native SSA and constant links.
use super::*;

/// An owned provenance snapshot, not an indirectbr destination-list rewrite.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct BlockAddressTargets {
    /// Possible block identities, deduplicated in operand discovery order.
    pub blocks: Vec<BlockId>,
    /// Unsupported leaves or nodes in cycles without a grounded leaf. Values
    /// may also be poison or non-block pointers; this is not a proof of validity.
    pub unknown: Vec<ValueId>,
}
impl BlockAddressTargets {
    /// All traversed alternatives resolve to block-address identities. This
    /// neither proves the value non-poison nor that the blocks are valid/listed
    /// targets for any particular indirectbr.
    pub fn is_complete(&self) -> bool {
        self.unknown.is_empty()
    }
}

impl Module {
    /// Follow scalar pointer PHIs, selects and pointer bitcast/addrspacecast
    /// instructions/constants to blockaddress constants. Alternatives are
    /// unioned without evaluating conditions. Loads, calls, freeze, pointer
    /// arithmetic and pointer/integer round trips remain explicit unknowns.
    ///
    /// Iterative traversal handles shared DAGs and cyclic PHIs. Cycles grounded
    /// by a blockaddress or unknown leaf reuse that leaf; cycles with no leaf
    /// remain unknown. The result is an overapproximation for defined values,
    /// not an execution/reachability, poison, address-space conversion or
    /// destination-list validity proof. In particular, freeze cannot be stripped
    /// without establishing that its input is defined.
    ///
    /// Read-only; no names, text or label-pointer comparisons are used. Local
    /// links/types for followed forms are checked. Foreign handles, unfilled
    /// followed slots and malformed blockaddress links return typed errors.
    /// Rebuild the snapshot after changing operands or CFG/block identities.
    pub fn block_address_targets(&self, root: ValueId) -> Result<BlockAddressTargets, IrError> {
        let mut result = BlockAddressTargets {
            blocks: Vec::new(),
            unknown: Vec::new(),
        };
        let mut seen = HashSet::default();
        let mut blocks = HashSet::default();
        let mut order = Vec::new();
        let mut pending = vec![root];
        let mut parents: HashMap<ValueId, Vec<ValueId>> = HashMap::default();
        let mut seeds = Vec::new();
        while let Some(value) = pending.pop() {
            if !seen.insert(value) {
                continue;
            }
            order.push(value);
            let data = self.value(value)?;
            if !matches!(
                self.attribute_type(&self.types[data.ty])?,
                Some(Type::Pointer { .. } | Type::TypedPointer { .. })
            ) {
                return Err(IrError::TypeMismatch);
            }
            let children = match data.constant() {
                Some(Constant::BlockAddress(slots)) => {
                    for (index, &slot) in slots.iter().enumerate() {
                        let operand = self.operand(slot)?;
                        if operand.owner != OperandOwner::Constant(value) || operand.index != index
                        {
                            return Err(IrError::BrokenLink);
                        }
                    }
                    let function = self.operand(slots[0])?.value.ok_or(IrError::BrokenLink)?;
                    let target = self.operand(slots[1])?.value.ok_or(IrError::BrokenLink)?;
                    let (ValueKind::Function(function), ValueKind::Block(block)) =
                        (self.value(function)?.kind, self.value(target)?.kind)
                    else {
                        return Err(IrError::InvalidBlockAddress);
                    };
                    if self.block(block)?.parent != function {
                        return Err(IrError::InvalidBlockAddress);
                    }
                    if blocks.insert(block) {
                        result.blocks.push(block);
                    }
                    seeds.push(value);
                    None
                }
                Some(Constant::Cast {
                    opcode: opcode @ (Opcode::BitCast | Opcode::AddrSpaceCast),
                    operand,
                }) => {
                    let slot = self.operand(*operand)?;
                    if slot.owner != OperandOwner::Constant(value) || slot.index != 0 {
                        return Err(IrError::BrokenLink);
                    }
                    let child = slot.value.ok_or(IrError::BrokenLink)?;
                    if !self.valid_cast_types(opcode, self.value_type(child)?, &self.types[data.ty])
                    {
                        return Err(IrError::InvalidConstant);
                    }
                    Some(vec![child])
                }
                None if matches!(data.kind, ValueKind::Instruction(_)) => {
                    let ValueKind::Instruction(id) = data.kind else {
                        unreachable!()
                    };
                    let instruction = self.instruction(id)?;
                    if instruction.result != Some(value) {
                        return Err(IrError::BrokenLink);
                    }
                    let slots: Option<Vec<_>> = match instruction.opcode {
                        Opcode::Phi => Some(
                            instruction
                                .phi_incomings()
                                .ok_or(IrError::InvalidPhi)?
                                .map(|p| p.value)
                                .collect(),
                        ),
                        Opcode::Select => {
                            Some(instruction.operands().iter().skip(1).copied().collect())
                        }
                        Opcode::BitCast | Opcode::AddrSpaceCast => {
                            Some(instruction.operands().to_vec())
                        }
                        _ => None,
                    };
                    if let Some(slots) = slots {
                        self.instruction_form(id)?;
                        self.verify_instruction_data(instruction, true)?;
                        for (index, &slot) in instruction.operands().iter().enumerate() {
                            let operand = self.operand(slot)?;
                            if operand.owner != OperandOwner::Instruction(id)
                                || operand.index != index
                            {
                                return Err(IrError::BrokenLink);
                            }
                            self.check_operand_assignment(
                                slot,
                                operand.value.ok_or(IrError::BrokenLink)?,
                            )?;
                        }
                        Some(
                            slots
                                .into_iter()
                                .map(|slot| self.operand(slot)?.value.ok_or(IrError::BrokenLink))
                                .collect::<Result<Vec<_>, _>>()?,
                        )
                    } else {
                        result.unknown.push(value);
                        seeds.push(value);
                        None
                    }
                }
                _ => {
                    result.unknown.push(value);
                    seeds.push(value);
                    None
                }
            };
            if let Some(children) = children {
                for &child in &children {
                    parents.entry(child).or_default().push(value);
                }
                pending.extend(children.into_iter().rev());
            }
        }
        // Mark nodes that can reach a grounded leaf. A visited-set alone would
        // incorrectly report an entirely cyclic pointer expression as complete.
        let mut grounded: HashSet<_> = seeds.iter().copied().collect();
        while let Some(value) = seeds.pop() {
            if let Some(users) = parents.get(&value) {
                for &user in users {
                    if grounded.insert(user) {
                        seeds.push(user);
                    }
                }
            }
        }
        result
            .unknown
            .extend(order.into_iter().filter(|value| !grounded.contains(value)));
        Ok(result)
    }
}
