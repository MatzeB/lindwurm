//! Pointer storage guarantees at the value's definition, without source I/O.
use super::*;
use crate::llvm_ir::{DataLayout, LayoutError};
use std::fmt;

/// Failure resolving native pointer facts, type bodies, or target storage layout.
/// AlignmentQueryError remains an alias for compatibility with alignment APIs.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PointerQueryError {
    Ir(IrError),
    Type(TypeQueryError),
    Layout(LayoutError),
}

impl fmt::Display for PointerQueryError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Ir(error) => error.fmt(f),
            Self::Type(error) => error.fmt(f),
            Self::Layout(error) => error.fmt(f),
        }
    }
}
impl std::error::Error for PointerQueryError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        Some(match self {
            Self::Ir(error) => error,
            Self::Type(error) => error,
            Self::Layout(error) => error,
        })
    }
}
impl From<IrError> for PointerQueryError {
    fn from(error: IrError) -> Self {
        Self::Ir(error)
    }
}
impl From<TypeQueryError> for PointerQueryError {
    fn from(error: TypeQueryError) -> Self {
        Self::Type(error)
    }
}
impl From<LayoutError> for PointerQueryError {
    fn from(error: LayoutError) -> Self {
        Self::Layout(error)
    }
}

/// A producer's dereferenceable-byte promise at definition, with separate
/// nullability and deallocation qualifications. Zero bytes means unknown and
/// does not prove nonnull, regardless of can_be_null. This is not a proof that
/// an arbitrary memory operation can be speculated or moved across a lifetime.
/// Address-space null semantics and null_pointer_is_valid remain separate even
/// with a nonzero unconditional byte promise.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PointerDereferenceability {
    pub bytes: u64,
    /// The byte promise is conditional on the pointer being nonnull.
    pub can_be_null: bool,
    /// Storage may be deallocated within the value's static scope. Byte promises
    /// do not automatically hold after a potentially freeing operation.
    pub can_be_freed: bool,
}

const MEMORY_PARAMETER_KINDS: [AttributeKind; 5] = [
    AttributeKind::ByVal,
    AttributeKind::ByRef,
    AttributeKind::Preallocated,
    AttributeKind::InAlloca,
    AttributeKind::StructRet,
];

fn integer_attribute(attributes: &[Attribute], kind: AttributeKind) -> u64 {
    attributes
        .iter()
        .rev()
        .find_map(|attribute| match attribute {
            Attribute::Integer {
                kind: candidate,
                value,
            } if *candidate == kind => Some(*value),
            _ => None,
        })
        .unwrap_or(0)
}

impl Module {
    fn pointer_fact_address_space(&self, value: ValueId) -> Result<u32, PointerQueryError> {
        match self.resolve_type(self.value_type(value)?)? {
            Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
                Ok(*address_space)
            }
            _ => Err(IrError::TypeMismatch.into()),
        }
    }

    /// Conservative deallocation classification within the value's static
    /// scope, following LLVM's canBeFreed. Constants/global symbols cannot be
    /// freed. ABI memory parameters and arguments in nofree+nosync functions
    /// are protected. This is independent of the dereferenceable byte count.
    /// LLVM's statepoint-example collector rule is recognized only in AS1 and
    /// only while the module has no statepoint declaration. No general GC or
    /// whole-function lifetime analysis is inferred.
    pub fn pointer_can_be_freed(&self, value: ValueId) -> Result<bool, PointerQueryError> {
        let address_space = self.pointer_fact_address_space(value)?;
        let function = match self.value(value)?.kind {
            ValueKind::Constant
            | ValueKind::Global(_)
            | ValueKind::Function(_)
            | ValueKind::IndirectSymbol(_) => return Ok(false),
            ValueKind::Argument { function, index } => {
                let attributes = self
                    .function(function)?
                    .argument_attributes(index as usize)
                    .ok_or(IrError::BrokenLink)?;
                if attributes.iter().any(|attribute| {
                    attribute
                        .kind()
                        .is_some_and(|kind| MEMORY_PARAMETER_KINDS.contains(&kind))
                }) {
                    return Ok(false);
                }
                let attributes = self.function_attributes(function)?;
                let no_sync = attributes
                    .iter()
                    .any(|attribute| attribute.kind() == Some(AttributeKind::NoSync));
                let no_free = attributes
                    .iter()
                    .any(|attribute| attribute.kind() == Some(AttributeKind::NoFree))
                    || !self
                        .function_memory_effects(function)?
                        .overall_access()
                        .may_write();
                if no_free && no_sync {
                    return Ok(false);
                }
                function
            }
            ValueKind::Instruction(instruction) => {
                self.block(self.instruction(instruction)?.parent)?.parent
            }
            _ => return Ok(true),
        };
        if address_space != 1
            || self.function(function)?.properties.gc.as_deref() != Some(b"statepoint-example")
        {
            return Ok(true);
        }
        for (_, function) in self.functions() {
            if signature_attributes::is_statepoint_name(self.value_name(function.value)?) {
                return Ok(true);
            }
        }
        Ok(false)
    }

    /// Producer dereferenceability at definition using a fresh module layout
    /// and type snapshot. Includes nullable promises and possible deallocation;
    /// unlike LLVM's optional process-wide switch, lifetime qualifications are
    /// always explicit. Does not infer facts through GEPs, aliases or PHIs.
    pub fn pointer_dereferenceability(
        &self,
        value: ValueId,
    ) -> Result<PointerDereferenceability, PointerQueryError> {
        self.pointer_dereferenceability_with_layout(value, &DataLayout::for_module(self))
    }

    /// Like pointer_dereferenceability using a supplied analysis snapshot.
    /// Bind named storage types using DataLayout::for_module; rebuild after
    /// named type-body edits. Store size, not allocation size, supplies bytes.
    /// Scalable allocas/ABI parameters contribute their known minimum. Array allocas do not
    /// supply a byte promise. Unfilled traversed inputs are errors.
    pub fn pointer_dereferenceability_with_layout(
        &self,
        value: ValueId,
        layout: &DataLayout,
    ) -> Result<PointerDereferenceability, PointerQueryError> {
        let mut result = PointerDereferenceability {
            bytes: 0,
            can_be_null: false,
            can_be_freed: self.pointer_can_be_freed(value)?,
        };
        match self.value(value)?.kind {
            ValueKind::Argument { function, index } => {
                let attributes = self
                    .function(function)?
                    .argument_attributes(index as usize)
                    .ok_or(IrError::BrokenLink)?;
                result.bytes = integer_attribute(attributes, AttributeKind::Dereferenceable);
                if result.bytes == 0 {
                    for kind in MEMORY_PARAMETER_KINDS {
                        if let Some(ty) =
                            attributes
                                .iter()
                                .rev()
                                .find_map(|attribute| match attribute {
                                    Attribute::Type {
                                        kind: candidate,
                                        ty,
                                    } if *candidate == kind => Some(ty),
                                    _ => None,
                                })
                        {
                            let ty = &self.types[*ty];
                            if self.is_type_sized(ty)? {
                                result.bytes = layout.type_store_size(&self.types, ty)?.minimum();
                            }
                            break;
                        }
                    }
                }
                if result.bytes == 0 {
                    result.bytes =
                        integer_attribute(attributes, AttributeKind::DereferenceableOrNull);
                    result.can_be_null = true;
                }
            }
            ValueKind::Instruction(id) => {
                let instruction = self.instruction(id)?;
                match instruction.opcode {
                    Opcode::Call | Opcode::Invoke | Opcode::CallBr => {
                        let call = instruction.call_properties().ok_or(IrError::InvalidCall)?;
                        let function = self.called_function_for_instruction(instruction)?;
                        let inherited = match function {
                            Some(function) => self.function(function)?.return_attributes(),
                            None => &[],
                        };
                        result.bytes = integer_attribute(
                            &call.return_attributes,
                            AttributeKind::Dereferenceable,
                        )
                        .max(integer_attribute(inherited, AttributeKind::Dereferenceable));
                        if result.bytes == 0 {
                            result.bytes = integer_attribute(
                                &call.return_attributes,
                                AttributeKind::DereferenceableOrNull,
                            )
                            .max(integer_attribute(
                                inherited,
                                AttributeKind::DereferenceableOrNull,
                            ));
                            result.can_be_null = true;
                        }
                    }
                    Opcode::Load | Opcode::IntToPtr => {
                        let metadata = self.instruction_pointer_metadata(id)?;
                        result.bytes = metadata.dereferenceable.unwrap_or(0);
                        if result.bytes == 0 {
                            result.bytes = metadata.dereferenceable_or_null.unwrap_or(0);
                            result.can_be_null = true;
                        }
                    }
                    Opcode::Alloca => {
                        let properties = instruction
                            .alloca_properties()
                            .ok_or(IrError::InvalidAlloca)?;
                        let Some(InstructionOperands::Alloca { count }) =
                            instruction.operand_roles()
                        else {
                            return Err(IrError::InvalidAlloca.into());
                        };
                        let single = if let Some(count) = count {
                            let value = self.operand(count)?.value.ok_or(IrError::BrokenLink)?;
                            match self.value(value)?.constant() {
                                Some(Constant::Integer(integer)) => {
                                    integer.as_bigint() == &BigInt::from(1_u8)
                                }
                                Some(Constant::Bool(true)) => true,
                                _ => false,
                            }
                        } else {
                            true
                        };
                        if single {
                            result.bytes = layout
                                .type_store_size(
                                    &self.types,
                                    &self.types[properties.allocated_type],
                                )?
                                .minimum();
                            result.can_be_freed = false;
                        }
                    }
                    _ => {}
                }
            }
            ValueKind::Global(global) => {
                let global = self.global(global)?;
                if global.properties.linkage != Linkage::ExternWeak
                    && self.is_type_sized(&self.types[global.value_type])?
                {
                    let size =
                        layout.type_store_size(&self.types, &self.types[global.value_type])?;
                    result.bytes = size.fixed().ok_or_else(|| {
                        LayoutError("scalable global has no fixed dereferenceable size".into())
                    })?;
                    result.can_be_freed = false;
                }
            }
            _ => {}
        }
        Ok(result)
    }
}
