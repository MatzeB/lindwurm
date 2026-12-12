use super::Type;
use crate::llvm_ir::TypeTable;
use smallvec::{SmallVec, smallvec};
use std::fmt;

/// The types a walk has yet to visit: for most types, the type itself and nothing else.
pub(crate) type PendingTypes<'a> = SmallVec<[&'a Type; 8]>;

/// A structural type error, independent of named-type lookup or data layout.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TypeValidationError {
    IntegerWidth(u32),
    ByteWidth(u32),
    AddressSpace(u32),
    VectorLength(u64),
    VectorElement,
    ArrayElement,
    StructElement(usize),
    PointerElement,
    FunctionResult,
    FunctionArgument(usize),
    TypeName,
}

impl fmt::Display for TypeValidationError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::IntegerWidth(bits) => write!(
                f,
                "integer width {bits} is outside 1..={}",
                Type::MAX_INTEGER_BITS
            ),
            Self::ByteWidth(bits) => write!(f, "byte width {bits} must be positive"),
            Self::AddressSpace(space) => write!(
                f,
                "address space {space} exceeds {}",
                Type::MAX_ADDRESS_SPACE
            ),
            Self::VectorLength(count) => {
                write!(f, "vector length {count} is outside 1..={}", u32::MAX)
            }
            Self::TypeName => f.write_str("invalid type name"),
            Self::VectorElement => f.write_str("invalid vector element type"),
            Self::ArrayElement => f.write_str("invalid array element type"),
            Self::StructElement(index) => write!(f, "invalid struct element type at index {index}"),
            Self::PointerElement => f.write_str("invalid typed pointer element type"),
            Self::FunctionResult => f.write_str("invalid function return type"),
            Self::FunctionArgument(index) => {
                write!(f, "invalid function argument type at index {index}")
            }
        }
    }
}

impl std::error::Error for TypeValidationError {}

impl Type {
    pub const MAX_INTEGER_BITS: u32 = 1 << 23;
    pub const MAX_ADDRESS_SPACE: u32 = (1 << 24) - 1;

    /// LLVM's first-class type predicate. This classifies the outer type kind;
    /// use `validate` to check its contents. Label, metadata, and token types
    /// are first class, though particular uses impose additional restrictions.
    pub fn is_first_class(&self) -> bool {
        !matches!(self, Self::Void | Self::Function { .. })
    }

    pub fn is_valid_return_type(&self) -> bool {
        !matches!(self, Self::Function { .. } | Self::Label | Self::Metadata)
    }

    /// Validate widths, counts, and contained-type kinds. Named references are
    /// leaves: this does not resolve their definitions or require sized types.
    pub fn validate(&self, types: &TypeTable) -> Result<(), TypeValidationError> {
        use TypeValidationError as Error;
        let mut pending: PendingTypes<'_> = smallvec![self];
        while let Some(ty) = pending.pop() {
            match ty {
                Self::Named(name) if !name.is_valid() => return Err(Error::TypeName),
                Self::Integer(bits) if !(1..=Self::MAX_INTEGER_BITS).contains(bits) => {
                    return Err(Error::IntegerWidth(*bits));
                }
                Self::Byte(0) => return Err(Error::ByteWidth(0)),
                Self::Pointer { address_space } | Self::TypedPointer { address_space, .. }
                    if *address_space > Self::MAX_ADDRESS_SPACE =>
                {
                    return Err(Error::AddressSpace(*address_space));
                }
                Self::TypedPointer { pointee, .. } => {
                    let pointee = &types[*pointee];
                    if matches!(
                        pointee,
                        Self::Void | Self::Label | Self::Metadata | Self::Token | Self::X86Amx
                    ) {
                        return Err(Error::PointerElement);
                    }
                    pending.push(pointee);
                }
                Self::Vector { count, element, .. } => {
                    if !(1..=u64::from(u32::MAX)).contains(count) {
                        return Err(Error::VectorLength(*count));
                    }
                    let element = &types[*element];
                    if !matches!(
                        element,
                        Self::Integer(_)
                            | Self::Byte(_)
                            | Self::Half
                            | Self::BFloat
                            | Self::Float
                            | Self::Double
                            | Self::X86Fp80
                            | Self::Fp128
                            | Self::PpcFp128
                            | Self::Pointer { .. }
                            | Self::TypedPointer { .. }
                            | Self::Named(_)
                            | Self::Identified(_)
                    ) {
                        return Err(Error::VectorElement);
                    }
                    pending.push(element);
                }
                Self::Array { element, .. } => {
                    let element = &types[*element];
                    if !valid_struct_element(element) || matches!(element, Self::X86Amx) {
                        return Err(Error::ArrayElement);
                    }
                    pending.push(element);
                }
                Self::Struct { fields, .. } => {
                    for (index, field) in fields.iter().enumerate() {
                        let field = &types[*field];
                        if !valid_struct_element(field) {
                            return Err(Error::StructElement(index));
                        }
                        pending.push(field);
                    }
                }
                Self::Function {
                    result, parameters, ..
                } => {
                    let result = &types[*result];
                    if !result.is_valid_return_type() {
                        return Err(Error::FunctionResult);
                    }
                    pending.push(result);
                    for (index, parameter) in parameters.iter().enumerate() {
                        let parameter = &types[*parameter];
                        if !parameter.is_first_class() {
                            return Err(Error::FunctionArgument(index));
                        }
                        pending.push(parameter);
                    }
                }
                Self::TargetExt {
                    type_parameters, ..
                } => pending.extend(type_parameters.iter().map(|parameter| &types[*parameter])),
                _ => {}
            }
        }
        Ok(())
    }
}

fn valid_struct_element(ty: &Type) -> bool {
    !matches!(
        ty,
        Type::Void | Type::Label | Type::Metadata | Type::Function { .. } | Type::Token
    )
}
