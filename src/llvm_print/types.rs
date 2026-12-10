//! Type spelling in a temporary module namespace.
use crate::llvm_ir::{IrError, Module, NamedTypeId, Type, TypeName, TypeRef, TypeTable};
use std::fmt;

/// A type spelling using the surrounding module's declaration namespace.
/// Construct with llvm_print::display_type. Standalone Type formatting is
/// available for diagnostics; nominal handles need a module namespace.
pub struct TypeDisplay<'a> {
    pub(crate) ty: &'a Type,
    /// The table the type's contained types are in.
    pub(crate) types: &'a TypeTable,
    pub(crate) module: Option<&'a Module>,
}

pub(crate) struct NamedTypeDisplay<'a>(pub &'a TypeName);

impl fmt::Display for NamedTypeDisplay<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "%{}", self.0)
    }
}

impl Type {
    /// The spelling of a type of `types`, for diagnostics: a nominal handle has no name
    /// without its module ([`display_type`]).
    pub fn display<'a>(&'a self, types: &'a TypeTable) -> TypeDisplay<'a> {
        TypeDisplay {
            ty: self,
            types,
            module: None,
        }
    }
}

impl TypeRef {
    /// The spelling of this type of `types` ([`Type::display`]).
    pub fn display(self, types: &TypeTable) -> TypeDisplay<'_> {
        types[self].display(types)
    }
}

impl fmt::Display for TypeDisplay<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let display = |ty: &TypeRef| TypeDisplay {
            ty: &self.types[*ty],
            types: self.types,
            module: self.module,
        };
        match self.ty {
            Type::Void => f.write_str("void"),
            Type::Label => f.write_str("label"),
            Type::Metadata => f.write_str("metadata"),
            Type::Token => f.write_str("token"),
            Type::X86Amx => f.write_str("x86_amx"),
            Type::X86Mmx => f.write_str("x86_mmx"),
            Type::Integer(n) => write!(f, "i{n}"),
            Type::Byte(n) => write!(f, "b{n}"),
            Type::Half => f.write_str("half"),
            Type::BFloat => f.write_str("bfloat"),
            Type::Float => f.write_str("float"),
            Type::Double => f.write_str("double"),
            Type::X86Fp80 => f.write_str("x86_fp80"),
            Type::Fp128 => f.write_str("fp128"),
            Type::PpcFp128 => f.write_str("ppc_fp128"),
            Type::Pointer { address_space } => {
                if *address_space == 0 {
                    f.write_str("ptr")
                } else {
                    write!(f, "ptr addrspace({address_space})")
                }
            }
            Type::Array { count, element } => write!(f, "[{count} x {}]", display(element)),
            Type::Vector {
                count,
                scalable,
                element,
            } => {
                if *scalable {
                    write!(f, "<vscale x {count} x {}>", display(element))
                } else {
                    write!(f, "<{count} x {}>", display(element))
                }
            }
            Type::Struct { fields, packed } => {
                if fields.is_empty() {
                    return f.write_str(if *packed { "<{}>" } else { "{}" });
                }
                f.write_str(if *packed { "<{ " } else { "{ " })?;
                for (i, field) in fields.iter().enumerate() {
                    if i > 0 {
                        f.write_str(", ")?;
                    }
                    write!(f, "{}", display(field))?;
                }
                f.write_str(if *packed { " }>" } else { " }" })
            }
            Type::Named(name) => {
                let name = self
                    .module
                    .and_then(|module| module.type_definition(name))
                    .map_or(name, |definition| &definition.name);
                write!(f, "%{name}")
            }
            Type::Identified(id) => {
                if let Some(module) = self.module {
                    let name = &module.named_type(*id).map_err(|_| fmt::Error)?.name;
                    write!(f, "%{name}")
                } else {
                    // A declaration handle has no standalone assembly name.
                    // Diagnostics remain printable; assembly uses module context.
                    write!(f, "identified({id:?})")
                }
            }
            Type::Function {
                result,
                parameters,
                variadic,
            } => {
                write!(f, "{} (", display(result))?;
                for (i, ty) in parameters.iter().enumerate() {
                    if i > 0 {
                        f.write_str(", ")?;
                    }
                    write!(f, "{}", display(ty))?;
                }
                if *variadic {
                    if !parameters.is_empty() {
                        f.write_str(", ")?;
                    }
                    f.write_str("...")?;
                }
                f.write_str(")")
            }
            Type::TypedPointer {
                pointee,
                address_space,
            } => {
                if *address_space == 0 {
                    write!(f, "{}*", display(pointee))
                } else {
                    write!(f, "{} addrspace({address_space})*", display(pointee))
                }
            }
            Type::TargetExt {
                name,
                type_parameters,
                int_parameters,
            } => {
                write!(f, "target({}", super::format_llvm_bytes(name))?;
                for ty in type_parameters {
                    write!(f, ", {}", display(ty))?;
                }
                for n in int_parameters {
                    write!(f, ", {n}")?;
                }
                f.write_str(")")
            }
        }
    }
}

/// Format a type using a module namespace, permitting staged unresolved names.
/// Checks structural validity and handle ownership without expanding bodies.
pub fn display_type<'a>(
    module: &'a Module,
    ty: &'a (impl crate::llvm_ir::TypeLike + ?Sized),
) -> Result<TypeDisplay<'a>, IrError> {
    let ty = ty.get_in(module.types());
    module.validate_type_structure(ty)?;
    Ok(TypeDisplay {
        ty,
        types: module.types(),
        module: Some(module),
    })
}

/// [`display_type`] of a type of the module.
pub fn display_type_ref(module: &Module, ty: TypeRef) -> Result<TypeDisplay<'_>, IrError> {
    display_type(module, module.ty(ty))
}

/// Spell a nominal declaration handle in its owning module's namespace.
pub fn display_named_type(
    module: &Module,
    id: NamedTypeId,
) -> Result<impl fmt::Display + '_, IrError> {
    Ok(NamedTypeDisplay(&module.named_type(id)?.name))
}
