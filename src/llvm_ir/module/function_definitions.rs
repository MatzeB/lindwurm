//! Checked function body lifecycle preserving symbol and parameter identity.
use super::*;

impl Module {
    /// Remove a definition's body, function-data inputs and metadata attachments,
    /// retaining the function symbol, parameters, signature and attributes.
    /// Default final properties use external linkage and no comdat. Already
    /// declared functions are no-ops. Returns the number of retired blocks.
    /// A staged empty definition still becomes a declaration with a zero count.
    /// Outside references to locals/blockaddresses and aliases/ifuncs requiring
    /// this definition must be repaired first. Failures preserve the whole graph.
    pub fn delete_function_body(&mut self, function: FunctionId) -> Result<usize, IrError> {
        let original = self.function(function)?;
        if original.declaration {
            if !original.blocks.is_empty() {
                return Err(IrError::InvalidDeclaration);
            }
            return Ok(0);
        }
        let mut properties = original.properties.clone();
        properties.linkage = Linkage::External;
        properties.comdat = None;
        self.delete_function_body_with_properties(function, properties)
    }

    /// Delete a body with final declaration properties checked atomically.
    /// Entry/non-entry blocks, instructions, debug records and dependent context
    /// constants/wrappers retire together when no outside uses remain. Metadata
    /// nodes remain context-owned; their local-value references can pin a body.
    /// Argument-only wrappers may survive because the function and args survive.
    /// On an existing declaration, this edits properties without detaching data.
    pub fn delete_function_body_with_properties(
        &mut self,
        function: FunctionId,
        properties: FunctionProperties,
    ) -> Result<usize, IrError> {
        let original = self.function(function)?;
        if original.declaration {
            if !original.blocks.is_empty() {
                return Err(IrError::InvalidDeclaration);
            }
            self.set_function_properties(function, properties)?;
            return Ok(0);
        }
        self.check_function_property_assignment(function, true, &properties)?;
        self.check_definition_users(function)?;
        let count = original.blocks.len();
        let value = original.value;
        self.erase_function_body_contents(function)?;
        self.values[value.slot()].ty = self.types.intern(Type::Pointer {
            address_space: properties.address_space,
        });
        let declaration = self.functions[function.slot()].as_mut().unwrap();
        declaration.declaration = true;
        declaration.properties = properties;
        Ok(count)
    }

    /// Make a defined function its declaration once it has been transferred (Python's
    /// `strip_definition`): drop the body, the metadata attachments and the personality, prefix
    /// and prologue, with the uses they made of other values. The properties and attributes
    /// stay, as a declaration has them for its callers. A block that a `blockaddress` names
    /// stays, empty, as a label of the declaration (as [`Self::add_detached_block_label`]
    /// makes one), named by the label it had, so that the constant keeps its spelling: Python's
    /// `BlockLabel`.
    pub fn strip_definition(&mut self, function: FunctionId) -> Result<(), IrError> {
        let data = self.function(function)?;
        if data.declaration {
            return Ok(());
        }
        let mut labels = HashSet::default();
        let mut names = Vec::new();
        let mut numbering = None;
        for &block in data.blocks() {
            let value = self.block(block)?.value;
            let addressed = self.uses(value)?.any(|slot| {
                self.operand(slot)
                    .is_ok_and(|operand| matches!(operand.owner, OperandOwner::Constant(_)))
            });
            if !addressed {
                continue;
            }
            labels.insert(block);
            if !matches!(
                self.value_name(value)?,
                Some(super::super::ValueName::Named(_))
            ) {
                if numbering.is_none() {
                    numbering = Some(super::super::verify::block_labels(self, function)?);
                }
                let label = &numbering.as_ref().unwrap()[&block];
                let number = label.parse().map_err(|_| IrError::BrokenLink)?;
                names.push((value, super::super::ValueName::Number(number)));
            }
        }
        // Metadata that names a value of the body (an argument list of a debug record) is
        // function-local and nothing reads it after the transfer: it lets go of the value, where
        // Python's goes on naming the dead instruction.
        let mut local_metadata = Vec::new();
        for &block in self.function(function)?.blocks() {
            for &instruction in self.block(block)?.instructions() {
                let Some(result) = self.instruction(instruction)?.result else {
                    continue;
                };
                for slot in self.uses(result)? {
                    if matches!(self.operand(slot)?.owner, OperandOwner::Metadata(_)) {
                        local_metadata.push((result, slot));
                    }
                }
            }
        }
        for (value, slot) in local_metadata {
            self.unlink_use(value, slot);
            self.operands.set_value(slot.slot(), None);
        }
        self.strip_function_body(function, &labels)?;
        for (value, name) in names {
            self.names.insert(value, name);
        }
        let stripped = self.functions[function.slot()].as_mut().unwrap();
        stripped.declaration = true;
        stripped.definition_stripped = true;
        self.stripped_definitions += 1;
        Ok(())
    }

    fn check_definition_users(&self, function: FunctionId) -> Result<(), IrError> {
        let mut pending = vec![self.function(function)?.value];
        let mut seen = HashSet::default();
        while let Some(value) = pending.pop() {
            if !seen.insert(value) {
                continue;
            }
            for slot in self.uses(value)? {
                let operand = self.operand(slot)?;
                if operand.value != Some(value) {
                    return Err(IrError::BrokenLink);
                }
                match operand.owner {
                    OperandOwner::Constant(constant) => pending.push(constant),
                    OperandOwner::IndirectSymbol(_) => return Err(IrError::LiveUses),
                    _ => {}
                }
            }
        }
        Ok(())
    }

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
        self.values[value.slot()].ty = self.types.intern(Type::Pointer {
            address_space: properties.address_space,
        });
        let definition = self.functions[function.slot()].as_mut().unwrap();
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
            // Python writes the declaration of a defined local function as `declare internal`.
            || declaration
                && !crate::llvm_ir::PYTHON_DECLARATIONS.with(std::cell::Cell::get)
                && !matches!(properties.linkage, Linkage::External | Linkage::ExternWeak)
            || !declaration && properties.linkage == Linkage::ExternWeak
            || (declaration && !crate::llvm_ir::PYTHON_DECLARATIONS.with(std::cell::Cell::get)
                || properties.linkage == Linkage::AvailableExternally)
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
        if !declaration
            && !self.defer_instruction_metadata_contracts
            && self.is_intrinsic_function(function)?
        {
            return Err(IrError::InvalidIntrinsicUse);
        }
        self.check_function_properties(declaration, properties)?;
        if *self.value_type(value)?
            != (Type::Pointer {
                address_space: properties.address_space,
            })
            && !self.uses(value)?.is_empty()
        {
            return Err(IrError::LiveUses);
        }
        self.check_ifunc_function_linkage(function, properties.linkage)?;
        let original = self.function(function)?;
        if original.declaration != declaration || original.properties.linkage != properties.linkage
        {
            self.check_alias_definition_change(value, properties.linkage, declaration)?;
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_stripped_definition_keeps_the_properties_of_a_definition() {
        let mut module = crate::llvm_parse::parse_module(
            "@g = global ptr blockaddress(@f, %next)\n\
             define internal i32 @f(i32 %x) {\nentry:\n  br label %next\nnext:\n  ret i32 %x\n}\n",
        )
        .unwrap();
        let (f, _) = module.functions().next().unwrap();
        module.strip_definition(f).unwrap();
        let function = module.function(f).unwrap();
        assert!(function.declaration && function.defined_in_module());
        assert!(!module.global_value_is_declaration(function.value).unwrap());
        // Internal linkage and the label of the block `@g` names stay valid for it, and passes
        // after the transfer still change its properties (`x86_align_hot_entry`), whatever the
        // last parse read.
        crate::llvm_ir::PYTHON_DECLARATIONS.with(|flag| flag.set(false));
        module.verify().unwrap();
        let mut properties = module.function(f).unwrap().properties().clone();
        properties.preferred_alignment = Some(64);
        module.set_function_properties(f, properties).unwrap();
        assert_eq!(
            module.function(f).unwrap().properties().preferred_alignment,
            Some(64)
        );
        module.verify().unwrap();
    }

    #[test]
    fn late_body_input_link_failures_preserve_symbols_arguments_arenas_and_properties() {
        let mut module = Module::new();
        let f = module.add_function("f");
        let x = module
            .add_argument(f, Type::Integer(32), Some("x".into()))
            .unwrap();
        let entry = module.append_block(f, Some("entry".into())).unwrap();
        let add = module
            .append_instruction_with_operands(
                entry,
                Opcode::Add,
                Some((TypeRef::I32, Some("sum".into()))),
                InstructionData::IntegerArithmetic(IntegerFlags::default()),
                &[x, x],
            )
            .unwrap();
        module
            .append_instruction_with_operands(entry, Opcode::Ret, None, InstructionData::Plain, &[])
            .unwrap();
        let slot = module.instruction(add).unwrap().operands()[1];
        module.unlink_use(x, slot);
        let before = format!("{module:?}");
        assert_eq!(module.delete_function_body(f), Err(IrError::BrokenLink));
        assert_eq!(format!("{module:?}"), before);
    }

    #[test]
    fn final_verification_checks_properties_independently_of_checked_setters() {
        let mut module = Module::new();
        let f = module.add_function("f");
        let entry = module.append_block(f, None).unwrap();
        module
            .append_instruction_with_operands(entry, Opcode::Ret, None, InstructionData::Plain, &[])
            .unwrap();
        module.verify().unwrap();
        module.functions[f.slot()]
            .as_mut()
            .unwrap()
            .properties
            .linkage = Linkage::Common;
        module.verify_links().unwrap();
        assert_eq!(module.verify(), Err(IrError::InvalidFunctionProperties));
    }
}
