use super::{
    Attribute, AttributeKind, InstructionOperands, InstructionRef, IrError, Module,
    NamedTypeDefinition, NamedTypeId, Opcode, Type, TypeName, TypeRef,
};
use crate::hash::HashSet;
use crate::llvm_ir::TypeLike;
use crate::llvm_ir::TypeValidationError;
use std::fmt;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum TypeQueryError {
    InvalidType(TypeValidationError),
    UnknownName(TypeName),
    AliasCycle(TypeName),
    Handle(IrError),
}

impl From<TypeValidationError> for TypeQueryError {
    fn from(error: TypeValidationError) -> Self {
        Self::InvalidType(error)
    }
}

impl fmt::Display for TypeQueryError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InvalidType(error) => error.fmt(f),
            Self::UnknownName(name) => write!(f, "unknown type %{name}"),
            Self::AliasCycle(name) => write!(f, "cyclic type alias %{name}"),
            Self::Handle(error) => error.fmt(f),
        }
    }
}
impl std::error::Error for TypeQueryError {}

/// Size classification independent of data layout and of numeric size overflow.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TypeSizeKind {
    Unsized,
    Fixed,
    Scalable,
}

enum TypeVisit<'a> {
    Type(&'a Type, usize),
    LeaveAlias(NamedTypeId, usize),
}

impl Module {
    pub(super) fn verify_type_annotations(&self) -> Result<(), IrError> {
        let mut attributes = Vec::new();
        for group in &self.attribute_groups {
            attributes.extend(group.attributes.iter().flatten());
        }
        for global in self.globals.iter().flatten() {
            attributes.extend(&global.attributes);
        }
        for function in self.functions.iter().flatten() {
            attributes.extend(&function.attributes);
            attributes.extend(&function.return_attributes);
            attributes.extend(function.argument_attributes.iter().flatten());
        }
        for instruction in self
            .instructions
            .iter()
            .flatten()
            .map(|i| self.instruction_ref(i))
        {
            if let Some(properties) = instruction.call_properties() {
                attributes.extend(&properties.attributes);
                attributes.extend(&properties.return_attributes);
                attributes.extend(properties.argument_attributes.iter().flatten());
                for ty in properties
                    .input_types()
                    .chain(properties.function_type.iter())
                {
                    self.validate_type(&self.types[*ty])
                        .map_err(|_| IrError::InvalidType)?;
                }
            }
        }
        self.verify_attribute_type_annotations(attributes)
    }

    pub(super) fn verify_attribute_type_annotations<'a>(
        &self,
        attributes: impl IntoIterator<Item = &'a Attribute>,
    ) -> Result<(), IrError> {
        for attribute in attributes {
            if let Attribute::Type { kind, ty } = attribute {
                let ty = &self.types[*ty];
                self.validate_type(ty).map_err(|_| IrError::InvalidType)?;
                if matches!(
                    kind,
                    AttributeKind::ByVal
                        | AttributeKind::ByRef
                        | AttributeKind::InAlloca
                        | AttributeKind::Preallocated
                ) && !self.is_type_sized(ty).map_err(|_| IrError::InvalidType)?
                {
                    return Err(IrError::UnsizedType);
                }
            }
        }
        Ok(())
    }

    pub(super) fn verify_instruction_sizedness(
        &self,
        instruction: InstructionRef<'_>,
    ) -> Result<(), IrError> {
        let ty = match instruction.opcode {
            Opcode::Alloca => {
                &self.types[instruction
                    .alloca_properties()
                    .ok_or(IrError::InvalidAlloca)?
                    .allocated_type]
            }
            Opcode::GetElementPtr => {
                &self.types[instruction
                    .gep_properties()
                    .ok_or(IrError::InvalidGep)?
                    .source_element_type]
            }
            Opcode::Load => self.value_type(instruction.result.ok_or(IrError::TypeMismatch)?)?,
            Opcode::Store => {
                let Some(InstructionOperands::Store { value, .. }) = instruction.operand_roles()
                else {
                    return Err(IrError::InvalidOperandCount);
                };
                self.value_type(self.operand(value)?.value.ok_or(IrError::BrokenLink)?)?
            }
            _ => return Ok(()),
        };
        if instruction.opcode == Opcode::GetElementPtr {
            return self.verify_gep_source_type(ty);
        }
        if !self.is_type_sized(ty).map_err(|_| IrError::InvalidType)? {
            return Err(IrError::UnsizedType);
        }
        Ok(())
    }

    pub(super) fn verify_gep_source_type(&self, ty: &Type) -> Result<(), IrError> {
        if !self.is_type_sized(ty).map_err(|_| IrError::InvalidType)? {
            return Err(IrError::UnsizedType);
        }
        if matches!(
            self.resolve_type(ty).map_err(|_| IrError::InvalidType)?,
            Type::Struct { .. }
        ) && self
            .contains_scalable_type(ty)
            .map_err(|_| IrError::InvalidType)?
        {
            return Err(IrError::InvalidGep);
        }
        Ok(())
    }

    /// Resolve the outer named references. An opaque identified type remains
    /// Named; a struct body is inspected without expanding its fields or
    /// changing nominal type identity in the module.
    pub fn resolve_type<'a>(
        &'a self,
        ty: &'a (impl TypeLike + ?Sized),
    ) -> Result<&'a Type, TypeQueryError> {
        let mut ty = ty.get_in(&self.types);
        let mut seen = HashSet::default();
        while let Some((id, definition)) = self.type_declaration(ty)? {
            if !seen.insert(id) {
                return Err(TypeQueryError::AliasCycle(definition.name.clone()));
            }
            let Some(body) = definition.body else {
                return Ok(ty);
            };
            ty = &self.types[body];
        }
        Ok(ty)
    }

    pub(super) fn type_declaration(
        &self,
        ty: &Type,
    ) -> Result<Option<(NamedTypeId, &NamedTypeDefinition)>, TypeQueryError> {
        let id = match ty {
            Type::Identified(id) => *id,
            Type::Named(name) => self
                .named_type_id(name)
                .ok_or_else(|| TypeQueryError::UnknownName(name.clone()))?,
            _ => return Ok(None),
        };
        Ok(Some((
            id,
            self.named_type(id).map_err(TypeQueryError::Handle)?,
        )))
    }

    /// Check type structure and module handle ownership without resolving names.
    /// Staged unresolved names and opaque declarations are permitted. Use
    /// validate_type to require complete name resolution and alias validation.
    pub fn validate_type_structure(&self, ty: &(impl TypeLike + ?Sized)) -> Result<(), IrError> {
        let ty = ty.get_in(&self.types);
        self.check_type_structure(ty)
    }

    /// Validate contained types after resolving aliases. Opaque declarations
    /// and recursive identified structs are permitted; missing names and pure
    /// alias cycles are errors. This does not require the type to be sized.
    pub fn validate_type(&self, ty: &(impl TypeLike + ?Sized)) -> Result<(), TypeQueryError> {
        let ty = ty.get_in(&self.types);
        use TypeValidationError as Error;
        ty.validate(&self.types)?;
        // The rest looks through names, and repeats the checks with what they stand for.
        if !self.mentions_names(ty) {
            return Ok(());
        }
        let mut pending = vec![TypeVisit::Type(ty, 0)];
        let mut seen = HashSet::default();
        let mut active_aliases = HashSet::default();
        while let Some(visit) = pending.pop() {
            let (ty, depth) = match visit {
                TypeVisit::Type(ty, depth) => (ty, depth),
                TypeVisit::LeaveAlias(id, depth) => {
                    active_aliases.remove(&(id, depth));
                    continue;
                }
            };
            if let Some((id, definition)) = self.type_declaration(ty)? {
                let resolved = self.resolve_type(ty)?;
                if active_aliases.contains(&(id, depth)) {
                    return Err(TypeQueryError::AliasCycle(definition.name.clone()));
                }
                if !seen.insert(id) {
                    continue;
                }
                if !matches!(resolved, Type::Named(_) | Type::Identified(_)) {
                    resolved.validate(&self.types)?;
                    let nominal = matches!(resolved, Type::Struct { .. });
                    if !nominal {
                        active_aliases.insert((id, depth));
                        pending.push(TypeVisit::LeaveAlias(id, depth));
                    }
                    pending.push(TypeVisit::Type(resolved, depth + usize::from(nominal)));
                }
                continue;
            }
            match ty {
                Type::Vector { element, .. } => {
                    let element_type = self.resolve_type(&self.types[*element])?;
                    if !matches!(
                        element_type,
                        Type::Integer(_)
                            | Type::Byte(_)
                            | Type::Half
                            | Type::BFloat
                            | Type::Float
                            | Type::Double
                            | Type::X86Fp80
                            | Type::Fp128
                            | Type::PpcFp128
                            | Type::Pointer { .. }
                            | Type::TypedPointer { .. }
                    ) {
                        return Err(Error::VectorElement.into());
                    }
                    pending.push(TypeVisit::Type(&self.types[*element], depth));
                }
                Type::Array { element, .. } => {
                    if !valid_struct_element(self.resolve_type(&self.types[*element])?)
                        || matches!(self.resolve_type(&self.types[*element])?, Type::X86Amx)
                    {
                        return Err(Error::ArrayElement.into());
                    }
                    pending.push(TypeVisit::Type(&self.types[*element], depth));
                }
                Type::Struct { fields, .. } => {
                    for (index, field) in fields.iter().enumerate() {
                        if !valid_struct_element(self.resolve_type(&self.types[*field])?) {
                            return Err(Error::StructElement(index).into());
                        }
                        pending.push(TypeVisit::Type(&self.types[*field], depth));
                    }
                }
                Type::TypedPointer { pointee, .. } => {
                    if matches!(
                        self.resolve_type(&self.types[*pointee])?,
                        Type::Void | Type::Label | Type::Metadata | Type::Token | Type::X86Amx
                    ) {
                        return Err(Error::PointerElement.into());
                    }
                    pending.push(TypeVisit::Type(&self.types[*pointee], depth));
                }
                Type::Function {
                    result, parameters, ..
                } => {
                    if !self
                        .resolve_type(&self.types[*result])?
                        .is_valid_return_type()
                    {
                        return Err(Error::FunctionResult.into());
                    }
                    pending.push(TypeVisit::Type(&self.types[*result], depth));
                    for (index, parameter) in parameters.iter().enumerate() {
                        if !self.resolve_type(&self.types[*parameter])?.is_first_class() {
                            return Err(Error::FunctionArgument(index).into());
                        }
                        pending.push(TypeVisit::Type(&self.types[*parameter], depth));
                    }
                }
                Type::TargetExt {
                    type_parameters, ..
                } => pending.extend(
                    type_parameters
                        .iter()
                        .map(|ty| TypeVisit::Type(&self.types[*ty], depth)),
                ),
                _ => {}
            }
        }
        Ok(())
    }

    pub fn type_size_kind(
        &self,
        ty: &(impl TypeLike + ?Sized),
    ) -> Result<TypeSizeKind, TypeQueryError> {
        let ty = ty.get_in(&self.types);
        self.validate_type(ty)?;
        self.type_size_kind_inner(ty, &mut HashSet::default())
    }

    /// Scalable vectors and homogeneous structs of them are sized, even though
    /// they have no fixed byte size. Opaque and recursive by-value types are not.
    pub fn is_type_sized(&self, ty: &(impl TypeLike + ?Sized)) -> Result<bool, TypeQueryError> {
        let ty = ty.get_in(&self.types);
        Ok(self.type_size_kind(ty)? != TypeSizeKind::Unsized)
    }

    /// Look through storage aggregates and named bodies, but not pointers or
    /// function signatures. Unlike sizedness, this is true for mixed unsized
    /// structs containing scalable data as well.
    pub fn contains_scalable_type(
        &self,
        ty: &(impl TypeLike + ?Sized),
    ) -> Result<bool, TypeQueryError> {
        let ty = ty.get_in(&self.types);
        self.validate_type(ty)?;
        let mut pending = vec![ty];
        let mut seen = HashSet::default();
        while let Some(ty) = pending.pop() {
            if let Some((id, _)) = self.type_declaration(ty)? {
                if seen.insert(id) {
                    let resolved = self.resolve_type(ty)?;
                    if !matches!(resolved, Type::Named(_) | Type::Identified(_)) {
                        pending.push(resolved);
                    }
                }
                continue;
            }
            match ty {
                Type::Vector { scalable: true, .. } => return Ok(true),
                Type::TargetExt { .. }
                    if matches!(
                        ty.target_extension_layout(),
                        Some(Type::Vector { scalable: true, .. })
                    ) =>
                {
                    return Ok(true);
                }
                Type::Array { element, .. } => pending.push(&self.types[*element]),
                Type::Struct { fields, .. } => {
                    pending.extend(fields.iter().map(|field| &self.types[*field]))
                }
                _ => {}
            }
        }
        Ok(false)
    }

    fn type_size_kind_inner<'a>(
        &'a self,
        ty: &'a Type,
        active: &mut HashSet<NamedTypeId>,
    ) -> Result<TypeSizeKind, TypeQueryError> {
        use TypeSizeKind::*;
        if let Some((id, definition)) = self.type_declaration(ty)? {
            if !active.insert(id) {
                return Ok(Unsized);
            }
            let result = match definition.body {
                Some(body) => self.type_size_kind_inner(&self.types[body], active)?,
                None => Unsized,
            };
            active.remove(&id);
            return Ok(result);
        }
        Ok(match ty {
            Type::Void | Type::Label | Type::Metadata | Type::Token | Type::Function { .. } => {
                Unsized
            }
            Type::Array { element, .. } => {
                self.type_size_kind_inner(&self.types[*element], active)?
            }
            Type::Vector { scalable, .. } => {
                if *scalable {
                    Scalable
                } else {
                    Fixed
                }
            }
            Type::Struct { fields, .. } => {
                if self.homogeneous_scalable_vectors(fields)? {
                    return Ok(Scalable);
                }
                for field in fields {
                    if self.type_size_kind_inner(&self.types[*field], active)? != Fixed {
                        return Ok(Unsized);
                    }
                }
                Fixed
            }
            Type::TargetExt { .. } => match ty.target_extension_layout().unwrap() {
                Type::Pointer { .. } => Fixed,
                Type::Vector { scalable: true, .. } => Scalable,
                _ => Unsized,
            },
            _ => Fixed,
        })
    }

    fn homogeneous_scalable_vectors(&self, fields: &[TypeRef]) -> Result<bool, TypeQueryError> {
        let Some(first) = fields.first() else {
            return Ok(false);
        };
        let Type::Vector {
            count,
            scalable: true,
            element,
        } = self.resolve_type(&self.types[*first])?
        else {
            return Ok(false);
        };
        let element = self.resolve_type(&self.types[*element])?;
        for field in &fields[1..] {
            let Type::Vector {
                count: other_count,
                scalable: true,
                element: other_element,
            } = self.resolve_type(&self.types[*field])?
            else {
                return Ok(false);
            };
            if count != other_count || element != self.resolve_type(&self.types[*other_element])? {
                return Ok(false);
            }
        }
        Ok(true)
    }
}

fn valid_struct_element(ty: &Type) -> bool {
    !matches!(
        ty,
        Type::Void | Type::Label | Type::Metadata | Type::Function { .. } | Type::Token
    )
}
