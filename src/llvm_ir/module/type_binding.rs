//! Resolve reader type names to module-owned declaration handles.
use super::type_aliases::AliasResolver;
use super::{
    Attribute, CallProperties, Constant, InstructionData, IrError, MetadataAsValueData,
    MetadataNodeData, MetadataValue, Module, NamedTypeId, Type, TypeName, ValueKind,
};
use crate::hash::HashMap;

fn remap_type(
    ty: &mut Type,
    visitor: &mut impl FnMut(&mut Type) -> Result<(), IrError>,
) -> Result<(), IrError> {
    match ty {
        Type::Array { element, .. } | Type::Vector { element, .. } => remap_type(element, visitor)?,
        Type::TypedPointer { pointee, .. } => remap_type(pointee, visitor)?,
        Type::Struct { fields, .. } => {
            for field in fields {
                remap_type(field, visitor)?;
            }
        }
        Type::Function {
            result, parameters, ..
        } => {
            remap_type(result, visitor)?;
            for parameter in parameters {
                remap_type(parameter, visitor)?;
            }
        }
        Type::TargetExt {
            type_parameters, ..
        } => {
            for parameter in type_parameters {
                remap_type(parameter, visitor)?;
            }
        }
        _ => {}
    }
    visitor(ty)
}

pub(super) fn bind(
    ty: &mut Type,
    module: u64,
    count: usize,
    names: &HashMap<TypeName, usize>,
    allow_unknown: bool,
) -> Result<(), IrError> {
    remap_type(ty, &mut |ty| {
        match ty {
            Type::Named(name) => {
                if let Some(&slot) = names.get(name) {
                    *ty = Type::Identified(NamedTypeId { module, slot });
                } else if !allow_unknown {
                    return Err(IrError::InvalidType);
                }
            }
            Type::Identified(id) if id.module != module => return Err(IrError::ForeignHandle),
            Type::Identified(id) if id.slot >= count => return Err(IrError::InvalidHandle),
            _ => {}
        }
        Ok(())
    })
}

fn attributes<'a>(out: &mut Vec<&'a mut Type>, attributes: &'a mut [Attribute]) {
    for attribute in attributes {
        if let Attribute::Type { ty, .. } = attribute {
            out.push(ty);
        }
    }
}
fn metadata<'a>(out: &mut Vec<&'a mut Type>, value: &'a mut MetadataValue) {
    if let MetadataValue::TypedValue { ty, .. } = value {
        out.push(ty);
    }
}

impl Module {
    pub(crate) fn defer_type_names(&mut self) {
        self.defer_type_binding = true;
    }

    pub(crate) fn prepare_type(&self, ty: Type) -> Result<Type, IrError> {
        self.check_type_structure(&ty)?;
        self.prepare_checked_type(ty)
    }

    /// [`Module::prepare_type`] of a type that passed [`Type::validate`] (or
    /// `check_type_structure`) already, as the reader's types have: only a type that names
    /// another needs its names bound and checking again; the others stay as they are.
    pub(crate) fn prepare_checked_type(&self, ty: Type) -> Result<Type, IrError> {
        if !mentions_names(&ty) {
            return Ok(ty);
        }
        let mut resolver = AliasResolver::new(
            self.id,
            &self.named_types,
            &self.type_indices,
            true,
            self.defer_type_binding,
        );
        let ty = resolver.normalize(&ty)?;
        self.check_type_structure(&ty)?;
        Ok(ty)
    }

    pub(super) fn prepare_attribute(&self, mut attribute: Attribute) -> Result<Attribute, IrError> {
        if let Attribute::Type { ty, .. } = &mut attribute {
            *ty = self.prepare_type(ty.clone()).map_err(|error| match error {
                IrError::InvalidType => IrError::InvalidAttribute,
                other => other,
            })?;
        }
        Ok(attribute)
    }

    pub(super) fn prepare_attributes(
        &self,
        list: Vec<Attribute>,
    ) -> Result<Vec<Attribute>, IrError> {
        list.into_iter()
            .map(|attribute| self.prepare_attribute(attribute))
            .collect()
    }

    pub(super) fn prepare_call_properties(
        &self,
        mut properties: CallProperties,
    ) -> Result<CallProperties, IrError> {
        properties.return_type = self.prepare_type(properties.return_type)?;
        properties.argument_types = properties
            .argument_types
            .into_iter()
            .map(|ty| self.prepare_type(ty))
            .collect::<Result<_, _>>()?;
        properties.function_type = properties
            .function_type
            .map(|ty| self.prepare_type(ty))
            .transpose()?;
        for bundle in &mut properties.operand_bundles {
            bundle.input_types = std::mem::take(&mut bundle.input_types)
                .into_iter()
                .map(|ty| self.prepare_type(ty))
                .collect::<Result<_, _>>()?;
        }
        properties.attributes = self.prepare_attributes(properties.attributes)?;
        properties.return_attributes = self.prepare_attributes(properties.return_attributes)?;
        properties.argument_attributes = properties
            .argument_attributes
            .into_iter()
            .map(|list| self.prepare_attributes(list))
            .collect::<Result<_, _>>()?;
        Ok(properties)
    }

    pub(super) fn prepare_metadata_data(
        &self,
        mut data: MetadataNodeData,
    ) -> Result<MetadataNodeData, IrError> {
        let values: Vec<_> = match &mut data {
            MetadataNodeData::Tuple { operands, .. } => operands.iter_mut().collect(),
            MetadataNodeData::Specialized { fields, .. } => {
                fields.iter_mut().map(|(_, value)| value).collect()
            }
        };
        for value in values {
            if let MetadataValue::TypedValue { ty, .. } = value {
                *ty = self.prepare_type(ty.clone())?;
            }
        }
        Ok(data)
    }

    /// Rename a type declaration without changing the identity of its uses.
    /// Reader-style references already stored in this module are bound first;
    /// unresolved names or a duplicate destination name reject the whole edit.
    pub fn rename_named_type(
        &mut self,
        id: NamedTypeId,
        name: impl Into<TypeName>,
    ) -> Result<(), IrError> {
        let old = self.named_type(id)?.name.clone();
        let name = name.into();
        if !name.is_valid() {
            return Err(IrError::InvalidName);
        }
        if name == old {
            return Ok(());
        }
        if self.type_indices.contains_key(&name) {
            return Err(IrError::DuplicateName);
        }
        self.bind_type_names()?;
        self.type_indices.remove(&old);
        self.type_indices.insert(name.clone(), id.slot);
        self.named_types[id.slot].name = name;
        self.named_types_version += 1;
        Ok(())
    }

    /// Bind nominal structs and expand transparent aliases recursively.
    /// Unknown names, alias cycles, and foreign declaration handles fail.
    pub fn bind_type(&self, ty: &Type) -> Result<Type, IrError> {
        ty.validate().map_err(|_| IrError::InvalidType)?;
        let mut resolver =
            AliasResolver::new(self.id, &self.named_types, &self.type_indices, false, false);
        let bound = resolver.normalize(ty)?;
        bound.validate().map_err(|_| IrError::InvalidType)?;
        Ok(bound)
    }

    /// Bind every stored type annotation in one preflighted operation. Values,
    /// instructions, operands, use lists, and declaration handles remain stable.
    pub fn bind_type_names(&mut self) -> Result<(), IrError> {
        self.bind_stored_types(false)
    }

    pub(crate) fn bind_known_type_names(&mut self) -> Result<(), IrError> {
        self.bind_stored_types(true)
    }

    fn bind_stored_types(&mut self, allow_unknown: bool) -> Result<(), IrError> {
        let module = self.id;
        let definitions = self.named_types.clone();
        let names = self.type_indices.clone();
        let mut resolver = AliasResolver::new(module, &definitions, &names, allow_unknown, false);
        let types = self.stored_types_mut();
        let mut replacements = Vec::with_capacity(types.len());
        for ty in &types {
            replacements.push(resolver.normalize(ty)?);
        }
        for (ty, bound) in types.into_iter().zip(replacements) {
            *ty = bound;
        }
        // Literal interning keys must use the same identities as value types.
        self.literal_constants = std::mem::take(&mut self.literal_constants)
            .into_iter()
            .map(|((ty, literal), value)| {
                let ty = resolver
                    .normalize(&ty)
                    .expect("preflighted literal value type");
                ((ty, literal), value)
            })
            .collect();
        self.defer_type_binding = false;
        Ok(())
    }

    // Validate ownership even for staged types containing unknown names.
    pub(super) fn check_type_structure(&self, ty: &Type) -> Result<(), IrError> {
        ty.validate().map_err(|_| IrError::InvalidType)?;
        fn check(ty: &Type, module: u64, count: usize) -> Result<(), IrError> {
            match ty {
                Type::Identified(id) if id.module != module => return Err(IrError::ForeignHandle),
                Type::Identified(id) if id.slot >= count => return Err(IrError::InvalidHandle),
                Type::Array { element, .. } | Type::Vector { element, .. } => {
                    check(element, module, count)?
                }
                Type::TypedPointer { pointee, .. } => check(pointee, module, count)?,
                Type::Struct { fields, .. }
                | Type::TargetExt {
                    type_parameters: fields,
                    ..
                } => {
                    for field in fields {
                        check(field, module, count)?;
                    }
                }
                Type::Function {
                    result, parameters, ..
                } => {
                    check(result, module, count)?;
                    for parameter in parameters {
                        check(parameter, module, count)?;
                    }
                }
                _ => {}
            }
            Ok(())
        }
        check(ty, self.id, self.named_types.len())
    }

    fn stored_types_mut(&mut self) -> Vec<&mut Type> {
        let mut out = Vec::new();
        for value in &mut self.values {
            if value.kind == ValueKind::Erased {
                continue;
            }
            out.push(&mut value.ty);
            if let Some(Constant::GetElementPtr { properties, .. }) = &mut value.constant {
                out.push(&mut properties.source_element_type);
            }
        }
        self.named_types_version += 1;
        for definition in &mut self.named_types {
            out.extend(definition.body.iter_mut());
        }
        for function in self.functions.iter_mut().flatten() {
            out.push(&mut function.return_type);
            for data in &mut function.data {
                out.push(&mut data.ty);
            }
            attributes(&mut out, &mut function.attributes);
            attributes(&mut out, &mut function.return_attributes);
            for list in &mut function.argument_attributes {
                attributes(&mut out, list);
            }
        }
        for global in self.globals.iter_mut().flatten() {
            out.push(&mut global.value_type);
            attributes(&mut out, &mut global.attributes);
        }
        for symbol in self.indirect_symbols.iter_mut().flatten() {
            out.push(&mut symbol.value_type);
        }
        for assembly in &mut self.inline_asm {
            out.push(&mut assembly.function_type);
        }
        for group in &mut self.attribute_groups {
            if let Some(list) = &mut group.attributes {
                attributes(&mut out, list);
            }
        }
        for wrapper in self.metadata_values.iter_mut().flatten() {
            if let MetadataAsValueData::Value { ty, .. } = &mut wrapper.data {
                out.push(ty);
            }
        }
        for node in &mut self.metadata_nodes {
            if let Some(data) = &mut node.data {
                match data {
                    MetadataNodeData::Tuple { operands, .. } => {
                        for value in operands {
                            metadata(&mut out, value);
                        }
                    }
                    MetadataNodeData::Specialized { fields, .. } => {
                        for (_, value) in fields {
                            metadata(&mut out, value);
                        }
                    }
                }
            }
        }
        for instruction in self.instructions.iter_mut().flatten() {
            match &mut instruction.data {
                InstructionData::Alloca(Some(properties)) => {
                    out.push(&mut properties.allocated_type)
                }
                InstructionData::GetElementPtr(Some(properties)) => {
                    out.push(&mut properties.source_element_type)
                }
                InstructionData::Call(Some(properties)) => {
                    out.push(&mut properties.return_type);
                    out.extend(&mut properties.argument_types);
                    out.extend(properties.function_type.iter_mut());
                    for bundle in &mut properties.operand_bundles {
                        out.extend(&mut bundle.input_types);
                    }
                    attributes(&mut out, &mut properties.attributes);
                    attributes(&mut out, &mut properties.return_attributes);
                    for list in &mut properties.argument_attributes {
                        attributes(&mut out, list);
                    }
                }
                _ => {}
            }
        }
        out
    }
}

/// Whether `ty` refers to a named or identified type anywhere: what alias normalization can
/// change.
fn mentions_names(ty: &Type) -> bool {
    match ty {
        Type::Named(_) | Type::Identified(_) => true,
        Type::Array { element, .. } | Type::Vector { element, .. } => mentions_names(element),
        Type::TypedPointer { pointee, .. } => mentions_names(pointee),
        Type::Struct { fields, .. }
        | Type::TargetExt {
            type_parameters: fields,
            ..
        } => fields.iter().any(mentions_names),
        Type::Function {
            result, parameters, ..
        } => mentions_names(result) || parameters.iter().any(mentions_names),
        _ => false,
    }
}
