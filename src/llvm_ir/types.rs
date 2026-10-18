mod validation;
pub use validation::TypeValidationError;

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum Type {
    Void,
    Label,
    Metadata,
    Token,
    X86Amx,
    X86Mmx,
    Integer(u32),
    Byte(u32),
    Half,
    BFloat,
    Float,
    Double,
    X86Fp80,
    Fp128,
    PpcFp128,
    Pointer {
        address_space: u32,
    },
    Array {
        count: u64,
        element: Box<Type>,
    },
    Vector {
        count: u64,
        scalable: bool,
        element: Box<Type>,
    },
    Struct {
        fields: Vec<Type>,
        packed: bool,
    },
    /// Unresolved type-reader spelling; bind with Module::bind_type.
    Named(super::TypeName),
    /// Nominal reference owned by a module, independent of its printed name.
    Identified(super::NamedTypeId),
    Function {
        result: Box<Type>,
        parameters: Vec<Type>,
        variadic: bool,
    },
    TargetExt {
        /// LLVM string bytes, including names that are not UTF-8.
        name: Vec<u8>,
        /// Type parameters precede integer parameters in assembly.
        type_parameters: Vec<Type>,
        int_parameters: Vec<u32>,
    },
    /// Older LLVM's typed pointer syntax.
    TypedPointer {
        pointee: Box<Type>,
        address_space: u32,
    },
}

/// LLVM target-extension properties, independent of source spelling and layout
/// size. A sized extension need not support zero initialization or global use.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct TargetExtensionInfo {
    pub layout_type: Type,
    pub has_zero_initializer: bool,
    pub can_be_global: bool,
}

impl Type {
    /// Bit width of a scalar floating encoding; vectors and non-floats return None.
    pub fn floating_bit_width(&self) -> Option<u32> {
        match self {
            Self::Half | Self::BFloat => Some(16),
            Self::Float => Some(32),
            Self::Double => Some(64),
            Self::X86Fp80 => Some(80),
            Self::Fp128 | Self::PpcFp128 => Some(128),
            _ => None,
        }
    }

    /// Significand precision of a scalar binary floating format, including its
    /// implicit/explicit leading bit. PPC double-double has nonuniform precision
    /// and returns None, as do vectors and non-floating types.
    pub fn floating_precision(&self) -> Option<u32> {
        super::floating::binary_format(self).map(|format| format.precision)
    }

    /// Storage representation used by the local LLVM target extension rules.
    /// Unknown extensions have a void (unsized) layout. Non-extension types
    /// return None.
    pub fn target_extension_layout(&self) -> Option<Self> {
        self.target_extension_info().map(|info| info.layout_type)
    }

    /// Target-extension layout and legality properties from LLVM's target type
    /// table. Unknown names have void layout and neither property. Returns None
    /// for non-extension types. Type/integer parameters do not change these
    /// name-based properties; callers still validate their parameter types.
    pub fn target_extension_info(&self) -> Option<TargetExtensionInfo> {
        let Self::TargetExt { name, .. } = self else {
            return None;
        };
        Some(if name.starts_with(b"spirv.") {
            TargetExtensionInfo {
                layout_type: Self::Pointer { address_space: 0 },
                has_zero_initializer: name != b"spirv.Image",
                can_be_global: true,
            }
        } else if name == b"aarch64.svcount" {
            TargetExtensionInfo {
                layout_type: Self::Vector {
                    count: 16,
                    scalable: true,
                    element: Box::new(Self::Integer(1)),
                },
                has_zero_initializer: true,
                can_be_global: false,
            }
        } else {
            TargetExtensionInfo {
                layout_type: Self::Void,
                has_zero_initializer: false,
                can_be_global: false,
            }
        })
    }

    /// Canonical LLVM IR type used by the editable value graph.
    pub fn into_opaque_pointers(self) -> Self {
        match self {
            Self::TypedPointer { address_space, .. } => Self::Pointer { address_space },
            Self::Array { count, element } => Self::Array {
                count,
                element: Box::new((*element).into_opaque_pointers()),
            },
            Self::Vector {
                count,
                scalable,
                element,
            } => Self::Vector {
                count,
                scalable,
                element: Box::new((*element).into_opaque_pointers()),
            },
            Self::Struct { fields, packed } => Self::Struct {
                fields: fields.into_iter().map(Self::into_opaque_pointers).collect(),
                packed,
            },
            Self::Function {
                result,
                parameters,
                variadic,
            } => Self::Function {
                result: Box::new((*result).into_opaque_pointers()),
                parameters: parameters
                    .into_iter()
                    .map(Self::into_opaque_pointers)
                    .collect(),
                variadic,
            },
            Self::TargetExt {
                name,
                type_parameters,
                int_parameters,
            } => Self::TargetExt {
                name,
                type_parameters: type_parameters
                    .into_iter()
                    .map(Self::into_opaque_pointers)
                    .collect(),
                int_parameters,
            },
            other => other,
        }
    }
}
