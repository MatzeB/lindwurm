//! Explicit pointer-result promises, backed by ordinary metadata/value links.
use super::*;
use num_traits::ToPrimitive;

/// Explicit metadata on a scalar pointer result, without inferring attributes,
/// address-space/null semantics, or memory-access alignment. Some(0) byte counts
/// remain distinct from absent promises. Alignment is checked by the setter.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct PointerResultMetadata {
    pub nonnull: bool,
    pub alignment: Option<u64>,
    pub dereferenceable: Option<u64>,
    pub dereferenceable_or_null: Option<u64>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
enum Kind {
    NonNull,
    Alignment,
    Dereferenceable,
    DereferenceableOrNull,
}

impl Kind {
    fn from_bytes(bytes: &[u8]) -> Option<Self> {
        Some(match bytes {
            b"nonnull" => Self::NonNull,
            b"align" => Self::Alignment,
            b"dereferenceable" => Self::Dereferenceable,
            b"dereferenceable_or_null" => Self::DereferenceableOrNull,
            _ => return None,
        })
    }
    fn name(self) -> &'static str {
        match self {
            Self::NonNull => "nonnull",
            Self::Alignment => "align",
            Self::Dereferenceable => "dereferenceable",
            Self::DereferenceableOrNull => "dereferenceable_or_null",
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Fact {
    NonNull,
    Alignment(u64),
    Dereferenceable(u64),
    DereferenceableOrNull(u64),
}

impl Fact {
    fn kind(self) -> Kind {
        match self {
            Self::NonNull => Kind::NonNull,
            Self::Alignment(_) => Kind::Alignment,
            Self::Dereferenceable(_) => Kind::Dereferenceable,
            Self::DereferenceableOrNull(_) => Kind::DereferenceableOrNull,
        }
    }
    fn scalar(self) -> Option<u64> {
        match self {
            Self::NonNull => None,
            Self::Alignment(value)
            | Self::Dereferenceable(value)
            | Self::DereferenceableOrNull(value) => Some(value),
        }
    }
}

impl PointerResultMetadata {
    fn facts(self) -> impl Iterator<Item = Fact> {
        [
            self.nonnull.then_some(Fact::NonNull),
            self.alignment.map(Fact::Alignment),
            self.dereferenceable.map(Fact::Dereferenceable),
            self.dereferenceable_or_null
                .map(Fact::DereferenceableOrNull),
        ]
        .into_iter()
        .flatten()
    }
}

impl Module {
    fn check_pointer_metadata_placement(
        &self,
        instruction: &Instruction,
        kind: Kind,
    ) -> Result<(), IrError> {
        let allowed = instruction.opcode == Opcode::Load
            || instruction.opcode == Opcode::IntToPtr
                && matches!(kind, Kind::Dereferenceable | Kind::DereferenceableOrNull);
        let pointer = instruction
            .result
            .map(|id| self.value(id))
            .transpose()?
            .is_some_and(|value| {
                matches!(value.ty, Type::Pointer { .. } | Type::TypedPointer { .. })
            });
        if !allowed || !pointer {
            return Err(IrError::InvalidPointerMetadata);
        }
        Ok(())
    }

    fn read_pointer_fact(
        &self,
        instruction: &Instruction,
        kind: Kind,
        node: MetadataId,
        data: Option<&MetadataNodeData>,
        allow_pending: bool,
        replacement: Option<(OperandId, ValueId)>,
    ) -> Result<Option<Fact>, IrError> {
        self.check_pointer_metadata_placement(instruction, kind)?;
        let Some(data) = data else {
            return if allow_pending {
                Ok(None)
            } else {
                Err(IrError::BrokenLink)
            };
        };
        if kind == Kind::NonNull {
            // DIExpression's numeric words are not MDNode operands. LLVM's
            // emptiness rule also accepts it and the operandless DIAssignID.
            let empty = match data {
                MetadataNodeData::Tuple { operands } => operands.is_empty(),
                MetadataNodeData::Specialized { kind, .. } => matches!(
                    kind,
                    super::super::DebugNodeKind::Expression | super::super::DebugNodeKind::AssignId
                ),
            };
            return if empty {
                Ok(Some(Fact::NonNull))
            } else {
                Err(IrError::InvalidPointerMetadata)
            };
        }
        let MetadataNodeData::Tuple { operands } = data else {
            return Err(IrError::InvalidPointerMetadata);
        };
        let [
            MetadataValue::TypedValue {
                ty: Type::Integer(64),
                operand,
            },
        ] = operands.as_slice()
        else {
            return Err(IrError::InvalidPointerMetadata);
        };
        let slot = self.operand(*operand)?;
        if slot.owner != OperandOwner::Metadata(node) || slot.index != 0 {
            return Err(IrError::BrokenLink);
        }
        let value = if let Some((changed, value)) = replacement
            && changed == *operand
        {
            Some(value)
        } else {
            slot.value
        };
        let Some(value) = value else {
            return if allow_pending {
                Ok(None)
            } else {
                Err(IrError::BrokenLink)
            };
        };
        let bound = self.value(value)?;
        if bound.kind != ValueKind::Constant || bound.ty != Type::Integer(64) {
            return Err(IrError::InvalidPointerMetadata);
        }
        let IntegerConstantFold::Value(integer) = self.fold_integer_constant(value)? else {
            return Err(IrError::InvalidPointerMetadata);
        };
        let raw = integer.to_bigint();
        let unsigned = if integer.is_negative() {
            raw + (BigInt::from(1u8) << 64u32)
        } else {
            raw
        };
        let value = unsigned.to_u64().ok_or(IrError::InvalidPointerMetadata)?;
        Ok(Some(match kind {
            Kind::Alignment => {
                if !valid_alignment(value) {
                    return Err(IrError::InvalidPointerMetadata);
                }
                Fact::Alignment(value)
            }
            Kind::Dereferenceable => Fact::Dereferenceable(value),
            Kind::DereferenceableOrNull => Fact::DereferenceableOrNull(value),
            Kind::NonNull => unreachable!(),
        }))
    }

    /// Decode explicit nonnull/align/dereferenceable result metadata. Missing
    /// promises use default fields; present unfinished nodes/inputs error.
    /// This does not infer call attributes, nonnull from dereferenceability,
    /// address-space rules, or the alignment of the load's memory access.
    pub fn instruction_pointer_metadata(
        &self,
        id: InstructionId,
    ) -> Result<PointerResultMetadata, IrError> {
        let instruction = self.instruction(id)?;
        let mut result = PointerResultMetadata::default();
        let mut seen = HashSet::new();
        for attachment in instruction.metadata() {
            let Some(kind) = Kind::from_bytes(attachment.kind.as_bytes()) else {
                continue;
            };
            if !seen.insert(kind) {
                return Err(IrError::InvalidMetadata);
            }
            let fact = self
                .read_pointer_fact(
                    instruction,
                    kind,
                    attachment.node,
                    self.metadata_node(attachment.node)?.data.as_ref(),
                    false,
                    None,
                )?
                .ok_or(IrError::BrokenLink)?;
            match fact {
                Fact::NonNull => result.nonnull = true,
                Fact::Alignment(value) => result.alignment = Some(value),
                Fact::Dereferenceable(value) => result.dereferenceable = Some(value),
                Fact::DereferenceableOrNull(value) => result.dereferenceable_or_null = Some(value),
            }
        }
        Ok(result)
    }

    fn add_pointer_fact_metadata(&mut self, fact: Fact) -> Result<MetadataId, IrError> {
        let Some(value) = fact.scalar() else {
            return self.add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] });
        };
        let value = self.add_integer_constant(Type::Integer(64), value)?;
        let node = self.reserve_inline_metadata(false);
        let operand = self.add_metadata_value_operand(node, 0)?;
        self.rewrite_metadata_data(
            node,
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::TypedValue {
                    ty: Type::Integer(64),
                    operand,
                }],
            },
            &[(operand, value)],
        )?;
        Ok(node)
    }

    /// Set the four explicit pointer-result promises together. Other attachments
    /// retain order/identity; unchanged facts reuse their nodes. Changed facts
    /// get fresh nodes, leaving shared old nodes alive. Placement/alignment and
    /// remaining attachment errors precede allocation. Semantic no-ops preserve
    /// all state. Default removes these promises and can repair invalid placement.
    pub fn set_instruction_pointer_metadata(
        &mut self,
        id: InstructionId,
        facts: PointerResultMetadata,
    ) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        for fact in facts.facts() {
            self.check_pointer_metadata_placement(instruction, fact.kind())?;
            if let Fact::Alignment(value) = fact
                && !valid_alignment(value)
            {
                return Err(IrError::InvalidPointerMetadata);
            }
        }
        if self.instruction_pointer_metadata(id).ok() == Some(facts) {
            return Ok(());
        }
        let function = self.block(instruction.parent)?.parent;
        let others: Vec<_> = instruction
            .metadata()
            .iter()
            .filter(|a| Kind::from_bytes(a.kind.as_bytes()).is_none())
            .cloned()
            .collect();
        self.check_instruction_metadata_for_function(function, &others)?;
        self.check_instruction_metadata_contracts(instruction, &others, true)?;
        enum Planned {
            Existing(MetadataAttachment),
            New(Fact),
        }
        let mut planned = vec![];
        let mut seen = HashSet::new();
        for attachment in instruction.metadata() {
            let Some(kind) = Kind::from_bytes(attachment.kind.as_bytes()) else {
                planned.push(Planned::Existing(attachment.clone()));
                continue;
            };
            if !seen.insert(kind) {
                return Err(IrError::InvalidMetadata);
            }
            if let Some(fact) = facts.facts().find(|f| f.kind() == kind) {
                let old = self.read_pointer_fact(
                    instruction,
                    kind,
                    attachment.node,
                    self.metadata_node(attachment.node)?.data.as_ref(),
                    false,
                    None,
                );
                if old.ok().flatten() == Some(fact) {
                    planned.push(Planned::Existing(attachment.clone()));
                } else {
                    planned.push(Planned::New(fact));
                }
            }
        }
        for fact in facts.facts().filter(|f| !seen.contains(&f.kind())) {
            planned.push(Planned::New(fact));
        }
        let mut metadata = vec![];
        for attachment in planned {
            metadata.push(match attachment {
                Planned::Existing(attachment) => attachment,
                Planned::New(fact) => MetadataAttachment {
                    kind: fact.kind().name().into(),
                    node: self.add_pointer_fact_metadata(fact)?,
                },
            });
        }
        self.set_instruction_metadata(id, metadata)
    }

    pub(super) fn check_instruction_pointer_attachments(
        &self,
        instruction: &Instruction,
        metadata: &[MetadataAttachment],
        allow_pending: bool,
    ) -> Result<(), IrError> {
        for attachment in metadata {
            if let Some(kind) = Kind::from_bytes(attachment.kind.as_bytes()) {
                self.read_pointer_fact(
                    instruction,
                    kind,
                    attachment.node,
                    self.metadata_node(attachment.node)?.data.as_ref(),
                    allow_pending,
                    None,
                )?;
            }
        }
        Ok(())
    }

    pub(super) fn check_pointer_metadata_data(
        &self,
        instruction: &Instruction,
        name: &[u8],
        node: MetadataId,
        data: Option<&MetadataNodeData>,
        replacement: Option<(OperandId, ValueId)>,
    ) -> Result<(), IrError> {
        if let Some(kind) = Kind::from_bytes(name) {
            self.read_pointer_fact(instruction, kind, node, data, true, replacement)?;
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn final_verification_rejects_reciprocal_but_invalid_pointer_metadata() {
        let mut module = crate::llvm_parse::parse_module("define ptr @f(ptr %p) {\nentry:\n %x = load ptr, ptr %p, !align !0\n ret ptr %x\n}\n!0 = !{i64 8}\n").unwrap();
        let node = module.metadata_reference(0);
        let slot = module
            .owner_operands(OperandOwner::Metadata(node))
            .unwrap()
            .next()
            .unwrap();
        let old = module.operand(slot).unwrap().value.unwrap();
        let bad = module.add_integer_constant(Type::Integer(64), 3).unwrap();
        module.operands[slot.slot].as_mut().unwrap().value = Some(bad);
        module.values[old.slot].uses.retain(|&s| s != slot);
        module.values[bad.slot].uses.push(slot);
        module.verify_links().unwrap();
        assert_eq!(module.verify(), Err(IrError::InvalidPointerMetadata));
    }
}
