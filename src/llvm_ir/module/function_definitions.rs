//! Checked declaration-to-definition transitions preserving function identity.
use super::*;

impl Module {
    /// Begin defining an existing declaration and return its empty entry block.
    /// Function/argument/value handles, callers, signature, attributes, metadata,
    /// item order and existing use-list hints survive. The caller must finish
    /// the block before verification. An existing definition is an error.
    /// Current properties must permit a definition; use the joint variant to
    /// change declaration-only linkage/storage. Failure leaves the graph intact.
    pub fn begin_function_definition(
        &mut self,
        function: FunctionId,
        entry_name: Option<super::super::ValueName>,
    ) -> Result<BlockId, IrError> {
        let properties = self.function(function)?.properties.clone();
        self.begin_function_definition_with_properties(function, properties, entry_name)
    }

    /// Define a declaration with properties validated against the final state.
    /// This permits, for example, extern_weak -> internal without an invalid
    /// intermediate declaration. Address-space changes with live function uses
    /// remain forbidden. Attributes, parameters and calling convention persist.
    pub fn begin_function_definition_with_properties(
        &mut self,
        function: FunctionId,
        properties: FunctionProperties,
        entry_name: Option<super::super::ValueName>,
    ) -> Result<BlockId, IrError> {
        let original = self.function(function)?;
        if !original.declaration || !original.blocks.is_empty() {
            return Err(IrError::InvalidDeclaration);
        }
        self.check_function_property_assignment(function, false, &properties)?;
        let value = original.value;
        self.values[value.slot].ty = Type::Pointer {
            address_space: properties.address_space,
        };
        let definition = self.functions[function.slot].as_mut().unwrap();
        definition.properties = properties;
        definition.declaration = false;
        Ok(self.allocate_function_block(function, entry_name))
    }

    pub(super) fn check_function_properties(
        &self,
        declaration: bool,
        properties: &FunctionProperties,
    ) -> Result<(), IrError> {
        if properties
            .alignment
            .is_some_and(|alignment| !valid_alignment(alignment))
        {
            return Err(IrError::InvalidAlignment);
        }
        if let Some(comdat) = properties.comdat {
            self.named_comdat(comdat)?;
        }
        self.check_type_structure(&Type::Pointer {
            address_space: properties.address_space,
        })?;
        if matches!(properties.linkage, Linkage::Common | Linkage::Appending)
            || declaration && !matches!(properties.linkage, Linkage::External | Linkage::ExternWeak)
            || !declaration && properties.linkage == Linkage::ExternWeak
            || (declaration || properties.linkage == Linkage::AvailableExternally)
                && properties.comdat.is_some()
            || properties.linkage.is_local()
                && (properties.visibility != Visibility::Default
                    || properties.dll_storage != DllStorage::Default)
            || properties.dll_storage == DllStorage::Export
                && properties.visibility == Visibility::Hidden
            || properties.dll_storage == DllStorage::Import
                && (properties.visibility != Visibility::Default
                    || properties.dso_local
                    || !declaration && properties.linkage != Linkage::AvailableExternally)
        {
            return Err(IrError::InvalidFunctionProperties);
        }
        Ok(())
    }

    pub(super) fn check_function_property_assignment(
        &self,
        function: FunctionId,
        declaration: bool,
        properties: &FunctionProperties,
    ) -> Result<(), IrError> {
        let value = self.function(function)?.value;
        self.check_function_properties(declaration, properties)?;
        if self.value(value)?.ty
            != (Type::Pointer {
                address_space: properties.address_space,
            })
            && !self.value(value)?.uses.is_empty()
        {
            return Err(IrError::LiveUses);
        }
        self.check_ifunc_function_linkage(function, properties.linkage)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn final_verification_checks_properties_independently_of_checked_setters() {
        let mut module = Module::new();
        let f = module.add_function("f");
        let entry = module.append_block(f, None).unwrap();
        module
            .append_instruction_with_operands(entry, Opcode::Ret, None, InstructionData::Plain, &[])
            .unwrap();
        module.verify().unwrap();
        module.functions[f.slot]
            .as_mut()
            .unwrap()
            .properties
            .linkage = Linkage::Common;
        module.verify_links().unwrap();
        assert_eq!(module.verify(), Err(IrError::InvalidFunctionProperties));
    }
}
