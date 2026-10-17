//! Alignment facts for native pointer producers and global storage.
use super::*;
use crate::llvm_ir::{DataLayout, LayoutError};
use std::fmt;

/// Failure resolving native pointer facts, type bodies, or target storage layout.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AlignmentQueryError {
    Ir(IrError),
    Type(TypeQueryError),
    Layout(LayoutError),
}

impl fmt::Display for AlignmentQueryError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Ir(error) => error.fmt(f),
            Self::Type(error) => error.fmt(f),
            Self::Layout(error) => error.fmt(f),
        }
    }
}

impl std::error::Error for AlignmentQueryError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        Some(match self {
            Self::Ir(error) => error,
            Self::Type(error) => error,
            Self::Layout(error) => error,
        })
    }
}

impl From<IrError> for AlignmentQueryError {
    fn from(error: IrError) -> Self {
        Self::Ir(error)
    }
}
impl From<TypeQueryError> for AlignmentQueryError {
    fn from(error: TypeQueryError) -> Self {
        Self::Type(error)
    }
}
impl From<LayoutError> for AlignmentQueryError {
    fn from(error: LayoutError) -> Self {
        Self::Layout(error)
    }
}

fn attribute_alignment(attributes: &[Attribute]) -> Option<u64> {
    attributes
        .iter()
        .rev()
        .find_map(|attribute| match attribute {
            Attribute::Integer {
                kind: AttributeKind::Alignment,
                value,
            } => Some(*value),
            _ => None,
        })
}

impl Module {
    /// Preferred global storage alignment, including explicit alignment and
    /// LLVM's 16-byte preference for initialized objects larger than 128 bits.
    /// An explicit section/alignment pair is honored exactly. This is a storage
    /// placement preference, not a guarantee for declarations/weak definitions.
    pub fn global_preferred_alignment(&self, global: GlobalId) -> Result<u64, AlignmentQueryError> {
        self.global_preferred_alignment_with_layout(global, &DataLayout::for_module(self))
    }

    /// Like global_preferred_alignment using an explicit layout snapshot.
    /// Bind named types using DataLayout::for_module before querying them.
    pub fn global_preferred_alignment_with_layout(
        &self,
        global: GlobalId,
        layout: &DataLayout,
    ) -> Result<u64, AlignmentQueryError> {
        let global = self.global(global)?;
        if let Some(alignment) = global.alignment
            && global.properties.section.is_some()
        {
            return Ok(alignment);
        }
        let preferred = layout.preferred_alignment(&global.value_type)?;
        Ok(if let Some(explicit) = global.alignment {
            if explicit >= preferred {
                explicit
            } else {
                explicit.max(layout.abi_alignment(&global.value_type)?)
            }
        } else if global.initializer.is_some()
            && preferred < 16
            && layout.type_size_in_bits(&global.value_type)?.minimum() > 128
        {
            16
        } else {
            preferred
        })
    }

    /// Conservative byte alignment from a scalar pointer's producer, using a
    /// fresh module layout/type snapshot. Does not run general known-bits,
    /// dominance, assume, GEP-offset, PHI or alias analysis. One means unknown.
    /// Memory access alignment does not imply alignment of a loaded pointer.
    pub fn pointer_alignment(&self, value: ValueId) -> Result<u64, AlignmentQueryError> {
        self.pointer_alignment_with_layout(value, &DataLayout::for_module(self))
    }

    /// Like pointer_alignment using an explicit layout snapshot. Named storage
    /// types require a snapshot bound through DataLayout::for_module.
    /// Unfilled traversed operands and unresolved required types report errors.
    pub fn pointer_alignment_with_layout(
        &self,
        value: ValueId,
        layout: &DataLayout,
    ) -> Result<u64, AlignmentQueryError> {
        let bound = self.value(value)?;
        let address_space = match self.resolve_type(&bound.ty)? {
            Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
                *address_space
            }
            _ => return Err(IrError::TypeMismatch.into()),
        };
        Ok(match bound.kind {
            ValueKind::Function(function) => {
                self.function_pointer_alignment_with_layout(function, layout)?
            }
            ValueKind::Global(global) => {
                let data = self.global(global)?;
                if let Some(alignment) = data.alignment {
                    alignment
                } else if !self.is_type_sized(&data.value_type)? {
                    1
                } else if self.global_value_is_strong_definition_for_linker(value)? {
                    self.global_preferred_alignment_with_layout(global, layout)?
                } else {
                    layout.abi_alignment(&data.value_type)?
                }
            }
            ValueKind::Argument { function, index } => {
                let attributes = self
                    .function(function)?
                    .argument_attributes(index)
                    .ok_or(IrError::BrokenLink)?;
                if let Some(alignment) = attribute_alignment(attributes) {
                    alignment
                } else if let Some(ty) =
                    attributes
                        .iter()
                        .rev()
                        .find_map(|attribute| match attribute {
                            Attribute::Type {
                                kind: AttributeKind::StructRet,
                                ty,
                            } => Some(ty),
                            _ => None,
                        })
                {
                    if self.is_type_sized(ty)? {
                        layout.abi_alignment(ty)?
                    } else {
                        1
                    }
                } else {
                    1
                }
            }
            ValueKind::Instruction(id) => {
                let instruction = self.instruction(id)?;
                match instruction.opcode {
                    Opcode::Alloca => {
                        let properties = instruction
                            .alloca_properties()
                            .ok_or(IrError::InvalidAlloca)?;
                        match properties.alignment {
                            Some(alignment) => alignment,
                            None => layout.abi_alignment(&properties.allocated_type)?,
                        }
                    }
                    Opcode::Call | Opcode::Invoke | Opcode::CallBr => {
                        let call = instruction.call_properties().ok_or(IrError::InvalidCall)?;
                        if let Some(alignment) = attribute_alignment(&call.return_attributes) {
                            alignment
                        } else if let Some(function) =
                            self.called_function_for_instruction(instruction)?
                        {
                            attribute_alignment(self.function(function)?.return_attributes())
                                .unwrap_or(1)
                        } else {
                            1
                        }
                    }
                    Opcode::Load => self
                        .instruction_pointer_metadata(id)?
                        .alignment
                        .unwrap_or(1),
                    _ => 1,
                }
            }
            ValueKind::Constant => {
                let stripped = self.strip_pointer_casts(value)?;
                let constant = self.value(stripped)?;
                match &constant.constant {
                    Some(Constant::Null | Constant::ZeroInitializer) => {
                        1 << layout.pointer_size_bits(address_space)?.min(32)
                    }
                    Some(Constant::Cast {
                        opcode: Opcode::IntToPtr,
                        operand,
                    }) => {
                        let input = self.operand(*operand)?.value.ok_or(IrError::BrokenLink)?;
                        let bits = layout.pointer_size_bits(address_space)?;
                        // LLVM's OnlyIfReduced ptrtoint(inttoptr(X)) query
                        // cancels the casts only at the same integer width.
                        // Do not infer additional address bits from truncation
                        // or extension across the conversion pair.
                        if let IntegerConstantFold::Value(integer) =
                            self.fold_integer_constant(input)?
                        {
                            let raw = integer.to_bigint();
                            // Zero folds directly to null even across widths.
                            if raw.is_zero()
                                || matches!(self.resolve_type(&self.value(input)?.ty)?, Type::Integer(width) | Type::Byte(width) if u64::from(*width) == bits)
                            {
                                1 << raw.trailing_zeros().unwrap_or(bits).min(bits).min(32)
                            } else {
                                1
                            }
                        } else {
                            1
                        }
                    }
                    None if constant.kind == ValueKind::Constant => {
                        return Err(IrError::BrokenLink.into());
                    }
                    _ => 1,
                }
            }
            _ => 1,
        })
    }
}
