//! Context-sensitive attribute checks shared by native edits and verification.
use super::*;
use crate::llvm_ir::attributes::AttributeKindSet;

type GroupReplacement<'a> = Option<(AttributeGroupId, &'a [Attribute])>;

/// The token reader only appends references until it finishes the module.
/// Keep distinct users in slot order, even when a declaration is revisited.
/// Attribute lists themselves retain every occurrence of a group.
#[derive(Default)]
pub(crate) struct GroupUsers {
    pub(crate) globals: Vec<usize>,
    pub(crate) functions: Vec<usize>,
    pub(crate) calls: Vec<usize>,
}

fn rows<'a, T>(
    table: &'a [Option<T>],
    slots: Option<&'a [usize]>,
) -> impl Iterator<Item = (usize, &'a T)> {
    (0..slots.map_or(table.len(), <[_]>::len)).filter_map(move |index| {
        let slot = slots.map_or(index, |slots| slots[index]);
        Some((slot, table[slot].as_ref()?))
    })
}

impl Module {
    pub(super) fn effective_attributes<'a>(
        &'a self,
        attributes: &'a [Attribute],
        groups: &[AttributeGroupId],
        replacement: GroupReplacement<'a>,
    ) -> Result<Vec<&'a Attribute>, IrError> {
        let mut result: Vec<_> = attributes.iter().collect();
        for &id in groups {
            let group = self.attribute_group(id)?;
            let attributes = if let Some((changed, attributes)) = replacement
                && changed == id
            {
                Some(attributes)
            } else {
                group.attributes.as_deref()
            };
            // Forward references are allowed during construction. verify checks
            // that definitions exist before checking their uses.
            if let Some(attributes) = attributes {
                result.extend(attributes);
            }
        }
        Ok(result)
    }

    pub(super) fn resolved_attributes<'a>(
        &'a self,
        attributes: &'a [Attribute],
        groups: &[AttributeGroupId],
    ) -> Result<Vec<&'a Attribute>, IrError> {
        for &group in groups {
            if self.attribute_group(group)?.attributes.is_none() {
                return Err(IrError::InvalidAttribute);
            }
        }
        self.effective_attributes(attributes, groups, None)
    }

    /// Inline and group-provided function attributes followed by referenced groups, without
    /// deduplicating entries. Unresolved groups are errors, not empty sets.
    pub fn function_attributes(&self, id: FunctionId) -> Result<Vec<&Attribute>, IrError> {
        let function = self.function(id)?;
        self.resolved_attributes(&function.attributes, &function.attribute_groups)
    }

    /// Inline and group-provided call attributes. Return and argument attributes
    /// remain separate properties of the call's signature.
    pub fn call_attributes(&self, id: InstructionId) -> Result<Vec<&Attribute>, IrError> {
        let call = self
            .instruction(id)?
            .call_properties()
            .ok_or(IrError::InvalidCall)?;
        self.resolved_attributes(&call.attributes, &call.attribute_groups)
    }

    /// Inline and group-provided global attributes; fails on unresolved groups.
    pub fn global_attributes(&self, id: GlobalId) -> Result<Vec<&Attribute>, IrError> {
        let global = self.global(id)?;
        self.resolved_attributes(&global.attributes, &global.attribute_groups)
    }

    pub(super) fn attribute_type<'a>(&'a self, ty: &'a Type) -> Result<Option<&'a Type>, IrError> {
        match self.resolve_type(ty) {
            Ok(ty) => Ok(Some(ty)),
            // Native builders and the reader may stage unresolved aliases.
            Err(TypeQueryError::UnknownName(_)) => Ok(None),
            Err(_) => Err(IrError::InvalidType),
        }
    }

    fn check_attribute_list<'a>(
        &self,
        attributes: impl ExactSizeIterator<Item = &'a Attribute>,
        position: AttributePosition,
        ty: Option<&Type>,
        allow_function_alignment: bool,
    ) -> Result<(), IrError> {
        use AttributeKind::*;
        let count = attributes.len();
        let mut kinds = AttributeKindSet::default();
        for attribute in attributes {
            if !attribute.is_well_formed() {
                return Err(IrError::InvalidAttribute);
            }
            let Some(kind) = attribute.kind() else {
                continue;
            };
            // LLVM's reader also accepts function alignment in an attribute
            // group and interprets it as the function's alignment field.
            if !(kind.supports_position(position) || allow_function_alignment && kind == Alignment)
            {
                return Err(IrError::InvalidAttribute);
            }
            kinds.insert(kind);
            let Some(ty) = ty else { continue };
            let Some(ty) = self.attribute_type(ty)? else {
                continue;
            };
            let pointer = matches!(ty, Type::Pointer { .. } | Type::TypedPointer { .. });
            let scalar = match ty {
                Type::Vector { element, .. } => self.attribute_type(&self.types[*element])?,
                _ => Some(ty),
            };
            let compatible = match kind {
                AllocAlign | SExt | ZExt => matches!(ty, Type::Integer(_) | Type::Byte(_)),
                Range => match scalar {
                    Some(Type::Integer(bits) | Type::Byte(bits)) => {
                        matches!(attribute, Attribute::Range { bit_width, .. } if bit_width == bits)
                    }
                    None => true,
                    _ => false,
                },
                NoAlias
                | NoCapture
                | NonNull
                | ReadNone
                | ReadOnly
                | WriteOnly
                | Dereferenceable
                | DereferenceableOrNull
                | Writable
                | DeadOnUnwind
                | DeadOnReturn
                | Nest
                | SwiftError
                | Preallocated
                | InAlloca
                | ByVal
                | StructRet
                | ByRef
                | ElementType
                | AllocatedPointer
                | Captures
                | Initializes => pointer,
                Alignment => scalar.is_none_or(|ty| {
                    matches!(ty, Type::Pointer { .. } | Type::TypedPointer { .. })
                }),
                NoFPClass => self.nofpclass_type_is_compatible(ty)?,
                NoUndef => *ty != Type::Void,
                _ => true,
            };
            if !compatible {
                return Err(IrError::InvalidAttribute);
            }
        }
        let conflict = |a, b| kinds.contains(a) && kinds.contains(b);
        if conflict(NoInline, AlwaysInline) || conflict(SanitizeRealtime, SanitizeRealtimeBlocking)
        {
            return Err(IrError::InvalidAttribute);
        }
        if position != AttributePosition::Function {
            if conflict(SExt, ZExt)
                || conflict(ReadNone, ReadOnly)
                || conflict(ReadNone, WriteOnly)
                || conflict(ReadOnly, WriteOnly)
                || conflict(Writable, ReadNone)
                || conflict(Writable, ReadOnly)
                || conflict(InAlloca, ReadOnly)
                || conflict(StructRet, Returned)
                // LLVM: `immarg` is incompatible with other attributes except `range`.
                || kinds.contains(ImmArg)
                    && !(count == 1 || count == 2 && kinds.contains(Range))
            {
                return Err(IrError::InvalidAttribute);
            }
            let abi_count = [ByVal, InAlloca, Preallocated, Nest, ByRef]
                .iter()
                .filter(|&&kind| kinds.contains(kind))
                .count()
                + usize::from(kinds.contains(StructRet) || kinds.contains(InReg));
            if abi_count > 1 {
                return Err(IrError::InvalidAttribute);
            }
        }
        Ok(())
    }

    fn nofpclass_type_is_compatible<'a>(&'a self, mut ty: &'a Type) -> Result<bool, IrError> {
        let mut seen = HashSet::default();
        loop {
            if !seen.insert(ty as *const Type) {
                return Err(IrError::InvalidType);
            }
            let Some(resolved) = self.attribute_type(ty)? else {
                return Ok(true);
            };
            match resolved {
                Type::Array { element, .. } => ty = &self.types[*element],
                Type::Vector { element, .. } => {
                    return Ok(self
                        .attribute_type(&self.types[*element])?
                        .is_none_or(|ty| super::float_width(ty).is_some()));
                }
                _ => return Ok(super::float_width(resolved).is_some()),
            }
        }
    }

    pub(super) fn check_value_attributes(
        &self,
        attributes: &[Attribute],
        position: AttributePosition,
        ty: &Type,
    ) -> Result<(), IrError> {
        self.check_attribute_list(attributes.iter(), position, Some(ty), false)
    }

    pub(super) fn check_global_attribute_set(
        &self,
        attributes: &[Attribute],
        groups: &[AttributeGroupId],
        replacement: GroupReplacement<'_>,
    ) -> Result<(), IrError> {
        self.check_attribute_list(attributes.iter(), AttributePosition::Function, None, false)?;
        // LLVM retains legacy alignment from global attribute groups as an
        // attribute, distinct from the global's explicit alignment field.
        self.check_function_attribute_set(attributes, groups, None, true, replacement)
    }

    pub(super) fn check_function_attribute_set(
        &self,
        attributes: &[Attribute],
        groups: &[AttributeGroupId],
        parameter_types: Option<&[TypeRef]>,
        allow_function_alignment: bool,
        replacement: GroupReplacement<'_>,
    ) -> Result<(), IrError> {
        let effective = self.effective_attributes(attributes, groups, replacement)?;
        self.check_attribute_list(
            effective.iter().copied(),
            AttributePosition::Function,
            None,
            allow_function_alignment,
        )?;
        if let Some(parameters) = parameter_types {
            for attribute in effective {
                if let Attribute::AllocationSize {
                    element_size_argument,
                    number_of_elements_argument,
                } = attribute
                {
                    for index in
                        std::iter::once(*element_size_argument).chain(*number_of_elements_argument)
                    {
                        let ty = parameters
                            .get(index as usize)
                            .ok_or(IrError::InvalidAttribute)?;
                        if self
                            .attribute_type(&self.types[*ty])?
                            .is_some_and(|ty| !matches!(ty, Type::Integer(_) | Type::Byte(_)))
                        {
                            return Err(IrError::InvalidAttribute);
                        }
                    }
                }
            }
        }
        Ok(())
    }

    /// The parameter types of `function`, as references into the module's type table.
    pub(super) fn function_parameter_refs(
        &self,
        function: FunctionId,
    ) -> Result<Vec<TypeRef>, IrError> {
        self.function(function)?
            .arguments
            .iter()
            .map(|&value| self.value(value).map(|value| value.ty))
            .collect()
    }

    /// Whether the parameter types of `function` are `types`.
    pub(super) fn function_parameters_are(
        &self,
        function: FunctionId,
        types: &[TypeRef],
    ) -> Result<bool, IrError> {
        let arguments = &self.function(function)?.arguments;
        let mut equal = arguments.len() == types.len();
        for (index, &argument) in arguments.iter().enumerate() {
            equal &= types.get(index) == Some(&self.value(argument)?.ty);
        }
        Ok(equal)
    }

    pub(super) fn function_parameter_types(
        &self,
        function: FunctionId,
    ) -> Result<Vec<&Type>, IrError> {
        self.function(function)?
            .arguments
            .iter()
            .map(|&value| self.value(value).map(|value| &self.types[value.ty]))
            .collect()
    }

    pub(super) fn check_call_attributes(
        &self,
        properties: &CallProperties,
        replacement: GroupReplacement<'_>,
    ) -> Result<(), IrError> {
        let parameter_types = match properties.function_type.map(|ty| &self.types[ty]) {
            Some(Type::Function { parameters, .. }) => parameters.as_slice(),
            _ => properties.argument_types.as_slice(),
        };
        self.check_function_attribute_set(
            &properties.attributes,
            &properties.attribute_groups,
            Some(parameter_types),
            false,
            replacement,
        )?;
        self.check_value_attributes(
            &properties.return_attributes,
            AttributePosition::Return,
            &self.types[properties.return_type],
        )?;
        for (index, attributes) in properties.argument_attributes.iter().enumerate() {
            let ty = properties
                .argument_types
                .get(index)
                .ok_or(IrError::InvalidCall)?;
            self.check_value_attributes(
                attributes,
                AttributePosition::Parameter,
                &self.types[*ty],
            )?;
        }
        self.check_call_signature_attributes(properties, None)?;
        Ok(())
    }

    pub(super) fn check_attribute_uses(
        &self,
        replacement: GroupReplacement<'_>,
    ) -> Result<(), IrError> {
        self.check_indexed_attribute_uses(replacement, None)
    }

    pub(super) fn check_indexed_attribute_uses(
        &self,
        replacement: GroupReplacement<'_>,
        users: Option<&GroupUsers>,
    ) -> Result<(), IrError> {
        for (_, global) in rows(&self.globals, users.map(|u| u.globals.as_slice())) {
            if replacement.is_none_or(|(id, _)| global.attribute_groups.contains(&id)) {
                self.check_global_attribute_set(
                    &global.attributes,
                    &global.attribute_groups,
                    replacement,
                )?;
            }
        }
        for (slot, function) in rows(&self.functions, users.map(|u| u.functions.as_slice())) {
            let id = FunctionId::new(self.id, slot);
            if replacement.is_none_or(|(id, _)| function.attribute_groups.contains(&id)) {
                let parameters = self.function_parameter_refs(id)?;
                self.check_function_signature_attributes(id, None)?;
                self.check_function_attribute_set(
                    &function.attributes,
                    &function.attribute_groups,
                    (!self.defer_type_binding).then_some(parameters.as_slice()),
                    true,
                    replacement,
                )?;
                self.check_value_attributes(
                    &function.return_attributes,
                    AttributePosition::Return,
                    &self.types[function.return_type],
                )?;
                for (attributes, ty) in function.argument_attributes.iter().zip(parameters) {
                    self.check_value_attributes(
                        attributes,
                        AttributePosition::Parameter,
                        &self.types[ty],
                    )?;
                }
            }
        }
        for (slot, instruction) in rows(&self.instructions, users.map(|u| u.calls.as_slice())) {
            if let Some(properties) = self.instruction_ref(instruction).call_properties()
                && replacement.is_none_or(|(id, _)| properties.attribute_groups.contains(&id))
            {
                self.check_call_attributes(properties, replacement)?;
                if replacement.is_some() && !self.defer_instruction_metadata_contracts {
                    self.check_preallocated_instruction(
                        InstructionId::new(self.id, slot),
                        StorageContractView {
                            group: replacement,
                            ..StorageContractView::default()
                        },
                    )?;
                }
            }
        }
        Ok(())
    }
}
