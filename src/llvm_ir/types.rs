use super::TypeRef;

mod validation;
pub(crate) use validation::PendingTypes;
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
        element: TypeRef,
    },
    Vector {
        count: u64,
        scalable: bool,
        element: TypeRef,
    },
    Struct {
        fields: Vec<TypeRef>,
        packed: bool,
    },
    /// Unresolved type-reader spelling; bind with Module::bind_type.
    Named(super::TypeName),
    /// Nominal reference owned by a module, independent of its printed name.
    Identified(super::NamedTypeId),
    Function {
        result: TypeRef,
        parameters: Vec<TypeRef>,
        variadic: bool,
    },
    TargetExt {
        /// LLVM string bytes, including names that are not UTF-8.
        name: Vec<u8>,
        /// Type parameters precede integer parameters in assembly.
        type_parameters: Vec<TypeRef>,
        int_parameters: Vec<u32>,
    },
    /// Older LLVM's typed pointer syntax.
    TypedPointer {
        pointee: TypeRef,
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
    /// The contained types of a type other than a function.
    fn children(&self) -> &[TypeRef] {
        match self {
            Self::Array { element, .. } | Self::Vector { element, .. } => {
                std::slice::from_ref(element)
            }
            Self::TypedPointer { pointee, .. } => std::slice::from_ref(pointee),
            Self::Struct { fields, .. } => fields,
            Self::TargetExt {
                type_parameters, ..
            } => type_parameters,
            _ => &[],
        }
    }

    /// Every contained type in order, a function's result before its parameters.
    pub fn for_each_child(&self, mut visit: impl FnMut(TypeRef)) {
        if let Self::Function {
            result, parameters, ..
        } = self
        {
            visit(*result);
            parameters.iter().copied().for_each(visit);
        } else {
            self.children().iter().copied().for_each(visit);
        }
    }

    /// Whether any contained type satisfies `test`.
    pub fn any_child(&self, mut test: impl FnMut(TypeRef) -> bool) -> bool {
        if let Self::Function {
            result, parameters, ..
        } = self
        {
            test(*result) || parameters.iter().any(|&parameter| test(parameter))
        } else {
            self.children().iter().any(|&child| test(child))
        }
    }

    /// This type with each contained type replaced by `map` of it, in the order of
    /// `for_each_child`.
    pub fn map_children<E>(
        &self,
        mut map: impl FnMut(TypeRef) -> Result<TypeRef, E>,
    ) -> Result<Self, E> {
        Ok(match self {
            Self::Array { count, element } => Self::Array {
                count: *count,
                element: map(*element)?,
            },
            Self::Vector {
                count,
                scalable,
                element,
            } => Self::Vector {
                count: *count,
                scalable: *scalable,
                element: map(*element)?,
            },
            Self::TypedPointer {
                pointee,
                address_space,
            } => Self::TypedPointer {
                pointee: map(*pointee)?,
                address_space: *address_space,
            },
            Self::Struct { fields, packed } => Self::Struct {
                fields: fields
                    .iter()
                    .map(|&field| map(field))
                    .collect::<Result<_, _>>()?,
                packed: *packed,
            },
            Self::Function {
                result,
                parameters,
                variadic,
            } => Self::Function {
                result: map(*result)?,
                parameters: parameters
                    .iter()
                    .map(|&parameter| map(parameter))
                    .collect::<Result<_, _>>()?,
                variadic: *variadic,
            },
            Self::TargetExt {
                name,
                type_parameters,
                int_parameters,
            } => Self::TargetExt {
                name: name.clone(),
                type_parameters: type_parameters
                    .iter()
                    .map(|&parameter| map(parameter))
                    .collect::<Result<_, _>>()?,
                int_parameters: int_parameters.clone(),
            },
            other => other.clone(),
        })
    }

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
                    element: TypeRef::I1,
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

    /// Canonical LLVM IR type used by the editable value graph: typed pointers become
    /// opaque ones, also inside aggregates and signatures.
    pub fn into_opaque_pointers(types: &mut super::TypeTable, ty: TypeRef) -> TypeRef {
        let opaque = match &types[ty] {
            Self::TypedPointer { address_space, .. } => Self::Pointer {
                address_space: *address_space,
            },
            other if other.any_child(|_| true) => {
                let other = other.clone();
                let Ok(opaque) = other.map_children::<std::convert::Infallible>(|child| {
                    Ok(Self::into_opaque_pointers(types, child))
                });
                opaque
            }
            _ => return ty,
        };
        types.intern(opaque)
    }
}
