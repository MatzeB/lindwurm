//! Borrowed traversal of live arenas and the inputs owned by graph entities.
use super::*;
use std::iter::FusedIterator;
use std::slice;

// Owner inputs live in several existing structures. Keep traversal borrowed and
// allocation-free without moving those slots into a second ownership table.
enum OwnerOperands<'a> {
    Slots(slice::Iter<'a, OperandId>),
    Single(Option<OperandId>),
    Function(slice::Iter<'a, FunctionData>),
    Tuple(slice::Iter<'a, MetadataValue>),
    Fields(slice::Iter<'a, (Option<super::super::DebugField>, MetadataValue)>),
}

fn typed_slot(value: &MetadataValue) -> Option<OperandId> {
    match value {
        MetadataValue::TypedValue { operand, .. } => Some(*operand),
        _ => None,
    }
}

impl Iterator for OwnerOperands<'_> {
    type Item = OperandId;

    fn next(&mut self) -> Option<OperandId> {
        match self {
            Self::Slots(slots) => slots.next().copied(),
            Self::Single(slot) => slot.take(),
            Self::Function(data) => data.next().map(|data| data.operand),
            Self::Tuple(values) => values.find_map(typed_slot),
            Self::Fields(fields) => fields.find_map(|(_, value)| typed_slot(value)),
        }
    }

    fn size_hint(&self) -> (usize, Option<usize>) {
        match self {
            Self::Slots(slots) => slots.size_hint(),
            Self::Single(slot) => (
                usize::from(slot.is_some()),
                Some(usize::from(slot.is_some())),
            ),
            Self::Function(data) => data.size_hint(),
            Self::Tuple(values) => (0, Some(values.len())),
            Self::Fields(fields) => (0, Some(fields.len())),
        }
    }
}

impl DoubleEndedIterator for OwnerOperands<'_> {
    fn next_back(&mut self) -> Option<OperandId> {
        match self {
            Self::Slots(slots) => slots.next_back().copied(),
            Self::Single(slot) => slot.take(),
            Self::Function(data) => data.next_back().map(|data| data.operand),
            Self::Tuple(values) => values.by_ref().rev().find_map(typed_slot),
            Self::Fields(fields) => fields
                .by_ref()
                .rev()
                .find_map(|(_, value)| typed_slot(value)),
        }
    }
}

impl FusedIterator for OwnerOperands<'_> {}

impl Module {
    /// Live context-owned values in allocation order, including unused constants
    /// and metadata wrappers. Erased values are skipped. This is arena order,
    /// not module, block or instruction layout order. Collect handles before
    /// mutating the module; iteration itself borrows it without allocating.
    pub fn values(&self) -> impl DoubleEndedIterator<Item = (ValueId, &Value)> + FusedIterator {
        self.values.iter().enumerate().filter_map(|(slot, value)| {
            (value.kind != ValueKind::Erased).then_some((
                ValueId {
                    module: self.id,
                    slot,
                },
                value,
            ))
        })
    }

    /// Live operand slots in allocation order, skipping retired slots. Unfilled
    /// slots are included with `Operand::value == None` during staged edits.
    /// Use owner_operands for owner-local input order, which can differ after
    /// role-preserving instruction edits. Iteration borrows without allocating.
    pub fn operands(
        &self,
    ) -> impl DoubleEndedIterator<Item = (OperandId, &Operand)> + FusedIterator {
        self.operands
            .iter()
            .enumerate()
            .filter_map(|(slot, operand)| {
                operand.as_ref().map(|operand| {
                    (
                        OperandId {
                            module: self.id,
                            slot,
                        },
                        operand,
                    )
                })
            })
    }

    /// The input-owning role of a value. Arguments, blocks and inline assembly
    /// are leaves; ownership of a function body or block contents is not an
    /// operand edge. Functions own only prefix/prologue/personality inputs.
    pub fn value_operand_owner(&self, value: ValueId) -> Result<Option<OperandOwner>, IrError> {
        Ok(match self.value(value)?.kind {
            ValueKind::Global(id) => Some(OperandOwner::Global(id)),
            ValueKind::Function(id) => Some(OperandOwner::Function(id)),
            ValueKind::IndirectSymbol(id) => Some(OperandOwner::IndirectSymbol(id)),
            ValueKind::Instruction(id) => Some(OperandOwner::Instruction(id)),
            ValueKind::Constant => Some(OperandOwner::Constant(value)),
            ValueKind::MetadataAsValue(id) => Some(OperandOwner::MetadataAsValue(id)),
            ValueKind::Argument { .. } | ValueKind::Block(_) | ValueKind::InlineAsm(_) => None,
            ValueKind::Erased => return Err(IrError::InvalidHandle),
        })
    }

    fn operand_iter_for_owner(&self, owner: OperandOwner) -> Result<OwnerOperands<'_>, IrError> {
        Ok(match owner {
            OperandOwner::Instruction(id) => {
                OwnerOperands::Slots(self.instruction(id)?.operands.iter())
            }
            OperandOwner::Global(id) => OwnerOperands::Single(self.global(id)?.initializer),
            OperandOwner::Function(id) => OwnerOperands::Function(self.function(id)?.data.iter()),
            OperandOwner::IndirectSymbol(id) => {
                OwnerOperands::Single(Some(self.indirect_symbol(id)?.target))
            }
            OperandOwner::Constant(id) => {
                let value = self.value(id)?;
                if value.kind != ValueKind::Constant {
                    return Err(IrError::InvalidConstant);
                }
                OwnerOperands::Slots(
                    value
                        .constant
                        .as_ref()
                        .ok_or(IrError::InvalidConstant)?
                        .operands()
                        .iter(),
                )
            }
            OperandOwner::Metadata(id) => match self
                .metadata_node(id)?
                .data
                .as_ref()
                .ok_or(IrError::InvalidMetadata)?
            {
                MetadataNodeData::Tuple { operands, .. } => OwnerOperands::Tuple(operands.iter()),
                MetadataNodeData::Specialized { fields, .. } => {
                    OwnerOperands::Fields(fields.iter())
                }
            },
            OperandOwner::MetadataAsValue(id) => {
                OwnerOperands::Single(match self.metadata_as_value(id)?.data {
                    MetadataAsValueData::Value { operand, .. } => Some(operand),
                    _ => None,
                })
            }
            OperandOwner::DebugRecord(id) => {
                OwnerOperands::Slots(self.debug_record(id)?.operands.iter())
            }
        })
    }

    /// Ordered input slots of any owner, including void instructions, metadata
    /// and debug records that do not have a result ValueId. Includes unfilled
    /// inputs. Metadata yields only typed LLVM value fields, in field order;
    /// operand indices can have gaps. MetadataId references/attachments and
    /// container membership are separate edges and are not OperandIds.
    /// Unresolved metadata and incomplete constant payloads report an error.
    pub fn owner_operands(
        &self,
        owner: OperandOwner,
    ) -> Result<impl DoubleEndedIterator<Item = OperandId> + FusedIterator + '_, IrError> {
        self.operand_iter_for_owner(owner)
    }

    /// Ordered input slots of this value's user role, or an empty iterator for
    /// leaves. Does not descend into function bodies, blocks or metadata-node
    /// references. See owner_operands for non-value owners and staging rules.
    pub fn value_operands(
        &self,
        value: ValueId,
    ) -> Result<impl DoubleEndedIterator<Item = OperandId> + FusedIterator + '_, IrError> {
        match self.value_operand_owner(value)? {
            Some(owner) => self.operand_iter_for_owner(owner),
            None => Ok(OwnerOperands::Single(None)),
        }
    }
}
