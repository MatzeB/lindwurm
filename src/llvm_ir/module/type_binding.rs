//! Resolve reader type names to module-owned declaration handles.
use super::Handle;
use super::type_aliases::AliasResolver;
use super::{
    Attribute, AttributeKind, CallProperties, Constant, IntoTypeRef, IrError, MetadataAsValueData,
    MetadataNodeData, MetadataValue, Module, NamedTypeId, Type, TypeName, TypeRef, TypeTable,
    ValueKind,
};
use crate::hash::{HashMap, HashSet};
use crate::llvm_ir::types::PendingTypes;
use smallvec::smallvec;

/// `ty` with each name it mentions bound to its declaration in `names`.
pub(super) fn bind(
    types: &mut TypeTable,
    ty: TypeRef,
    module: u64,
    count: usize,
    names: &HashMap<TypeName, usize>,
    allow_unknown: bool,
) -> Result<TypeRef, IrError> {
    let bound = match &types[ty] {
        Type::Named(name) => {
            if let Some(&slot) = names.get(name) {
                Type::Identified(NamedTypeId::new(module, slot))
            } else if !allow_unknown {
                return Err(IrError::InvalidType);
            } else {
                return Ok(ty);
            }
        }
        Type::Identified(id) if !id.belongs_to(module) => return Err(IrError::ForeignHandle),
        Type::Identified(id) if id.slot() >= count => return Err(IrError::InvalidHandle),
        other if other.any_child(|_| true) => {
            let other = other.clone();
            let mapped = other
                .map_children(|child| bind(types, child, module, count, names, allow_unknown))?;
            if mapped == other {
                return Ok(ty);
            }
            mapped
        }
        _ => return Ok(ty),
    };
    Ok(types.intern(bound))
}

fn attributes<'a>(out: &mut Vec<&'a mut TypeRef>, attributes: &'a mut [Attribute]) {
    for attribute in attributes {
        if let Attribute::Type { ty, .. } = attribute {
            out.push(ty);
        }
    }
}
fn metadata<'a>(out: &mut Vec<&'a mut TypeRef>, value: &'a mut MetadataValue) {
    if let MetadataValue::TypedValue { ty, .. } = value {
        out.push(ty);
    }
}

impl Module {
    pub(crate) fn defer_type_names(&mut self) {
        self.defer_type_binding = true;
    }

    pub(crate) fn prepare_type(&mut self, ty: impl IntoTypeRef) -> Result<TypeRef, IrError> {
        let ty = ty.into_type_ref(&mut self.types);
        self.check_type_structure(&self.types[ty])?;
        self.prepare_checked_type(ty)
    }

    /// The fixed scalar handles denote the same validated types in every
    /// table. Widths and address spaces outside that set, composite types
    /// and all references to declarations still need full validation.
    pub(crate) fn prepare_parsed_type(&mut self, ty: impl IntoTypeRef) -> Result<TypeRef, IrError> {
        let ty = ty.into_type_ref(&mut self.types);
        if ty.is_fixed() {
            debug_assert_eq!(self.prepare_type(ty), Ok(ty));
            Ok(ty)
        } else {
            self.prepare_type(ty)
        }
    }

    /// [`Module::prepare_type`] of a type that passed [`Type::validate`] (or
    /// `check_type_structure`) already, as the reader's types have: only a type that names
    /// another needs its names bound and checking again; the others stay as they are.
    pub(crate) fn prepare_checked_type(
        &mut self,
        ty: impl IntoTypeRef,
    ) -> Result<TypeRef, IrError> {
        let ty = ty.into_type_ref(&mut self.types);
        if !self.mentions_names(&self.types[ty]) {
            return Ok(ty);
        }
        let mut resolver = AliasResolver::new(
            self.id,
            &self.named_types,
            &self.type_indices,
            true,
            self.defer_type_binding,
        );
        let ty = resolver.normalize(&mut self.types, ty)?;
        self.check_type_structure(&self.types[ty])?;
        Ok(ty)
    }

    pub(super) fn prepare_attribute(
        &mut self,
        mut attribute: Attribute,
    ) -> Result<Attribute, IrError> {
        // Includes attribute groups and every call-like opcode, even while
        // the parser defers checking the contracts.
        self.inalloca.0 |= attribute.kind() == Some(AttributeKind::InAlloca);
        if let Attribute::Type { ty, .. } = &mut attribute {
            *ty = self.prepare_type(*ty).map_err(|error| match error {
                IrError::InvalidType => IrError::InvalidAttribute,
                other => other,
            })?;
        }
        Ok(attribute)
    }

    pub(super) fn prepare_attributes(
        &mut self,
        list: Vec<Attribute>,
    ) -> Result<Vec<Attribute>, IrError> {
        list.into_iter()
            .map(|attribute| self.prepare_attribute(attribute))
            .collect()
    }

    pub(super) fn prepare_call_properties(
        &mut self,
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
        let attributes = &mut *properties;
        attributes.attributes =
            self.prepare_attributes(std::mem::take(&mut attributes.attributes))?;
        attributes.return_attributes =
            self.prepare_attributes(std::mem::take(&mut attributes.return_attributes))?;
        attributes.argument_attributes = std::mem::take(&mut attributes.argument_attributes)
            .into_iter()
            .map(|list| self.prepare_attributes(list))
            .collect::<Result<_, _>>()?;
        Ok(properties)
    }

    pub(super) fn prepare_metadata_data(
        &mut self,
        mut data: MetadataNodeData,
    ) -> Result<MetadataNodeData, IrError> {
        for value in data.values_mut() {
            if let MetadataValue::TypedValue { ty, .. } = value {
                *ty = self.prepare_type(*ty)?;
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
        self.type_indices.insert(name.clone(), id.slot());
        self.named_types[id.slot()].name = name;
        self.named_types_version += 1;
        Ok(())
    }

    /// Bind nominal structs and expand transparent aliases recursively.
    /// Unknown names, alias cycles, and foreign declaration handles fail.
    pub fn bind_type(&mut self, ty: impl IntoTypeRef) -> Result<TypeRef, IrError> {
        let ty = ty.into_type_ref(&mut self.types);
        self.types[ty]
            .validate(&self.types)
            .map_err(|_| IrError::InvalidType)?;
        let mut resolver =
            AliasResolver::new(self.id, &self.named_types, &self.type_indices, false, false);
        let bound = resolver.normalize(&mut self.types, ty)?;
        self.types[bound]
            .validate(&self.types)
            .map_err(|_| IrError::InvalidType)?;
        Ok(bound)
    }

    /// What `ty` binds to, as a sequence: each type with its contained types left out, in
    /// preorder, aliases expanded and nominal structs by identity. Two types bind to the same
    /// type exactly when their sequences are equal; unlike [`Module::bind_type`], this leaves
    /// the module as it is.
    pub(crate) fn bound_shape(&self, ty: &Type) -> Result<Vec<Type>, IrError> {
        ty.validate(&self.types).map_err(|_| IrError::InvalidType)?;
        let mut out = Vec::new();
        self.push_bound_shape(ty, &mut HashSet::default(), &mut out)?;
        Ok(out)
    }

    fn push_bound_shape(
        &self,
        ty: &Type,
        active: &mut HashSet<usize>,
        out: &mut Vec<Type>,
    ) -> Result<(), IrError> {
        let slot = match ty {
            Type::Named(name) => *self.type_indices.get(name).ok_or(IrError::InvalidType)?,
            Type::Identified(id) if !id.belongs_to(self.id) => return Err(IrError::ForeignHandle),
            Type::Identified(id) => id.slot(),
            _ => {
                let Ok(shape) = ty.map_children::<std::convert::Infallible>(|_| Ok(TypeRef::VOID));
                out.push(shape);
                let mut result = Ok(());
                ty.for_each_child(|child| {
                    if result.is_ok() {
                        result = self.push_bound_shape(&self.types[child], active, out);
                    }
                });
                return result;
            }
        };
        let definition = self.named_types.get(slot).ok_or(IrError::InvalidHandle)?;
        match definition.body {
            Some(body) if !matches!(self.types[body], Type::Struct { .. }) => {
                if !active.insert(slot) {
                    return Err(IrError::InvalidType);
                }
                let result = self.push_bound_shape(&self.types[body], active, out);
                active.remove(&slot);
                result
            }
            _ => {
                out.push(Type::Identified(NamedTypeId::new(self.id, slot)));
                Ok(())
            }
        }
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
        // The table is set aside while the stored refs are borrowed, and back before returning.
        let mut table = std::mem::take(&mut self.types);
        let literal_types: Vec<TypeRef> =
            self.literal_constants.keys().map(|(ty, _)| *ty).collect();
        let stored = self.stored_types_mut();
        // Each distinct stored type is bound once, all before any changes.
        let mut seen = HashSet::default();
        let mut resolver = AliasResolver::new(module, &definitions, &names, allow_unknown, false);
        let mut replacements: HashMap<TypeRef, TypeRef> = HashMap::default();
        for ty in stored.iter().map(|ty| **ty).chain(literal_types) {
            if seen.insert(ty) {
                match resolver.normalize(&mut table, ty) {
                    Ok(bound) if bound != ty => {
                        replacements.insert(ty, bound);
                    }
                    Ok(_) => {}
                    Err(error) => {
                        self.types = table;
                        return Err(error);
                    }
                }
            }
        }
        for ty in stored {
            if let Some(&bound) = replacements.get(ty) {
                *ty = bound;
            }
        }
        self.types = table;
        // Literal interning keys must use the same identities as value types.
        self.literal_constants = std::mem::take(&mut self.literal_constants)
            .into_iter()
            .map(|((ty, literal), value)| {
                (
                    (replacements.get(&ty).copied().unwrap_or(ty), literal),
                    value,
                )
            })
            .collect();
        self.defer_type_binding = false;
        Ok(())
    }

    // Validate ownership even for staged types containing unknown names.
    pub(super) fn check_type_structure(&self, ty: &Type) -> Result<(), IrError> {
        ty.validate(&self.types).map_err(|_| IrError::InvalidType)?;
        let (module, count) = (self.id, self.named_types.len());
        let mut pending: PendingTypes<'_> = smallvec![ty];
        while let Some(ty) = pending.pop() {
            match ty {
                Type::Identified(id) if !id.belongs_to(module) => {
                    return Err(IrError::ForeignHandle);
                }
                Type::Identified(id) if id.slot() >= count => return Err(IrError::InvalidHandle),
                _ => ty.for_each_child(|child| pending.push(&self.types[child])),
            }
        }
        Ok(())
    }

    /// Whether `ty` refers to a named or identified type anywhere: what alias normalization
    /// can change.
    pub(super) fn mentions_names(&self, ty: &Type) -> bool {
        match ty {
            Type::Named(_) | Type::Identified(_) => true,
            other => other.any_child(|child| self.mentions_names(&self.types[child])),
        }
    }

    fn stored_types_mut(&mut self) -> Vec<&mut TypeRef> {
        let mut out = Vec::new();
        let mut constants: Vec<_> = self.constants.iter_mut().map(Option::as_mut).collect();
        for value in &mut self.values {
            if value.kind == ValueKind::Erased {
                continue;
            }
            out.push(&mut value.ty);
            if let Some(Some(Constant::GetElementPtr { properties, .. })) = constants
                .get_mut(value.constant_row.slot())
                .map(Option::take)
            {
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
        let mut rows = self.payloads.rows_mut();
        for instruction in self.instructions.iter().flatten() {
            if let Some(properties) = rows.alloca(&instruction.data) {
                out.push(&mut properties.allocated_type);
            } else if let Some(properties) = rows.gep(&instruction.data) {
                out.push(&mut properties.source_element_type);
            } else if let Some(properties) = rows.call(&instruction.data) {
                out.push(&mut properties.return_type);
                out.extend(&mut properties.argument_types);
                out.extend(properties.function_type.iter_mut());
                for bundle in &mut properties.operand_bundles {
                    out.extend(&mut bundle.input_types);
                }
                let properties = std::sync::Arc::make_mut(&mut properties.call_attributes);
                attributes(&mut out, &mut properties.attributes);
                attributes(&mut out, &mut properties.return_attributes);
                for list in &mut properties.argument_attributes {
                    attributes(&mut out, list);
                }
            }
        }
        out
    }
}
