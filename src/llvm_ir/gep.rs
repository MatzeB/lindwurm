//! Target-independent decomposition of scalar GEPs into byte offsets.
use super::{
    Constant, DataLayout, GepOperands, GepProperties, InstructionId, IntegerValue, IrError,
    LayoutError, Module, Type, ValueId,
};
use num_bigint::BigInt;
use std::fmt;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct GepTerm {
    /// Sign-extend or truncate this original index before multiplying.
    pub index: ValueId,
    pub stride: IntegerValue,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct GepOffset {
    pub base: ValueId,
    /// DataLayout's pointer index width, which may differ from pointer width.
    pub index_bits: u32,
    pub terms: Vec<GepTerm>,
    /// Signed byte offset, wrapped to index_bits.
    pub constant: IntegerValue,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum GepError {
    Ir(IrError),
    Layout(LayoutError),
    VectorResult,
    NonScalarIndex,
    NonByteAddressableElement,
}

impl fmt::Display for GepError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Ir(error) => error.fmt(f),
            Self::Layout(error) => error.fmt(f),
            Self::VectorResult => f.write_str("vector-result GEP decomposition is unsupported"),
            Self::NonScalarIndex => f.write_str("GEP index must be a scalar integer"),
            Self::NonByteAddressableElement => {
                f.write_str("GEP vector element is not byte-addressable")
            }
        }
    }
}

impl std::error::Error for GepError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Self::Ir(error) => Some(error),
            Self::Layout(error) => Some(error),
            _ => None,
        }
    }
}

impl From<IrError> for GepError {
    fn from(error: IrError) -> Self {
        Self::Ir(error)
    }
}

impl From<LayoutError> for GepError {
    fn from(error: LayoutError) -> Self {
        Self::Layout(error)
    }
}

/// Decompose a scalar GEP instruction without changing the module. Terms retain
/// original value handles: index-width conversion must happen before scaling,
/// and cannot be distributed through the index's defining arithmetic.
pub fn decompose_gep(
    module: &Module,
    instruction: InstructionId,
    layout: &DataLayout,
) -> Result<GepOffset, GepError> {
    let instruction = module.instruction(instruction)?;
    let result = instruction.result.ok_or(IrError::InvalidGep)?;
    decompose(
        module,
        &module.value(result)?.ty,
        instruction.gep_properties().ok_or(IrError::InvalidGep)?,
        instruction.gep_operands().ok_or(IrError::InvalidGep)?,
        layout,
    )
}

/// The same decomposition for a linked GEP constant expression.
pub fn decompose_gep_constant(
    module: &Module,
    constant: ValueId,
    layout: &DataLayout,
) -> Result<GepOffset, GepError> {
    let value = module.value(constant)?;
    let Some(Constant::GetElementPtr {
        properties,
        operands,
    }) = &value.constant
    else {
        return Err(IrError::InvalidGep.into());
    };
    let (&base, indices) = operands.split_first().ok_or(IrError::InvalidGep)?;
    decompose(
        module,
        &value.ty,
        properties,
        GepOperands { base, indices },
        layout,
    )
}

fn signed(value: BigInt, bits: u32) -> BigInt {
    IntegerValue::normalize_bigint(value, bits).expect("nonzero index width")
}

fn decompose(
    module: &Module,
    result: &Type,
    properties: &GepProperties,
    operands: GepOperands<'_>,
    layout: &DataLayout,
) -> Result<GepOffset, GepError> {
    let address_space = match result {
        Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
            *address_space
        }
        Type::Vector { .. } => return Err(GepError::VectorResult),
        _ => return Err(IrError::InvalidGep.into()),
    };
    let base = module
        .operand(operands.base)?
        .value
        .ok_or(IrError::BrokenLink)?;
    if !matches!(&module.value(base)?.ty, Type::Pointer { address_space: space } | Type::TypedPointer { address_space: space, .. } if *space == address_space)
    {
        return Err(IrError::TypeMismatch.into());
    }
    let bits = u32::try_from(layout.index_size_bits(address_space)?)
        .ok()
        .filter(|&bits| bits != 0)
        .ok_or_else(|| LayoutError("GEP index width cannot be represented".into()))?;
    let mut current = properties.source_element_type.clone();
    // Even a GEP with no indices needs a fixed, sized source element.
    layout.alloc_size(&current)?;
    let mut terms = Vec::new();
    let mut constant = BigInt::from(0);
    for (position, &slot) in operands.indices.iter().enumerate() {
        let index = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
        let value = module.value(index)?;
        let Type::Integer(source_bits) = value.ty else {
            return Err(GepError::NonScalarIndex);
        };
        if source_bits == 0 {
            return Err(IrError::InvalidGep.into());
        }
        let stride = if position == 0 {
            layout.alloc_size(&current)?
        } else {
            current = layout.resolve_named(&current)?;
            match &current {
                Type::Struct { fields, .. } => {
                    let Some(Constant::Integer(field)) = &value.constant else {
                        return Err(IrError::InvalidGep.into());
                    };
                    if source_bits != 32 {
                        return Err(IrError::InvalidGep.into());
                    }
                    let field = field.to_usize().ok_or(IrError::InvalidGep)?;
                    let member = fields.get(field).ok_or(IrError::InvalidGep)?.clone();
                    constant += layout.struct_layout(&current)?.field_offsets[field];
                    current = member;
                    continue;
                }
                Type::Array { element, .. } => {
                    current = element.as_ref().clone();
                    layout.alloc_size(&current)?
                }
                Type::Vector {
                    element,
                    scalable: false,
                    ..
                } => {
                    current = element.as_ref().clone();
                    if !layout.size_in_bits(&current)?.is_multiple_of(8) {
                        return Err(GepError::NonByteAddressableElement);
                    }
                    layout.store_size(&current)?
                }
                _ => return Err(IrError::InvalidGep.into()),
            }
        };
        let stride = signed(BigInt::from(stride), bits);
        let literal = match &value.constant {
            Some(Constant::Integer(integer)) => Some(integer.to_bigint()),
            Some(Constant::Bool(value)) => Some(BigInt::from(u8::from(*value))),
            _ => None,
        };
        if let Some(literal) = literal {
            constant += signed(literal, source_bits) * &stride;
        } else if stride != BigInt::from(0) {
            terms.push(GepTerm {
                index,
                stride: IntegerValue::from_bigint(&stride),
            });
        }
    }
    Ok(GepOffset {
        base,
        index_bits: bits,
        terms,
        constant: IntegerValue::from_bigint(&signed(constant, bits)),
    })
}
