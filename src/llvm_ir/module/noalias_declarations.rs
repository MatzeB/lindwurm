//! Native noalias scope declaration identity, argument contracts and edits.
use super::*;

const NAME: &[u8] = b"llvm.experimental.noalias.scope.decl";

/// Snapshot of one declaration's wrapper, one-element list and declared scope.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct NoAliasScopeDeclaration {
    pub metadata: MetadataAsValueId,
    pub list: MetadataId,
    pub scope: MetadataId,
}

impl Module {
    fn is_noalias_scope_intrinsic(&self, function: FunctionId) -> Result<bool, IrError> {
        Ok(self
            .value_name(self.function(function)?.value)?
            .and_then(super::super::ValueName::as_bytes)
            == Some(NAME))
    }

    fn check_noalias_scope_intrinsic_signature(&self, function: FunctionId) -> Result<(), IrError> {
        let data = self.function(function)?;
        if !data.declaration
            || data.return_type != TypeRef::VOID
            || data.variadic
            || self
                .function_parameter_types(function)?
                .into_iter()
                .ne([&Type::Metadata])
        {
            return Err(IrError::InvalidNoAliasScopeDeclaration);
        }
        Ok(())
    }

    /// Reuse or create the void(metadata) intrinsic declaration. A conflicting
    /// symbol/prototype errors before allocation. No attributes are inferred.
    pub fn declare_noalias_scope_intrinsic(&mut self) -> Result<FunctionId, IrError> {
        if let Some(value) = self.named_global(NAME) {
            let ValueKind::Function(function) = self.value(value)?.kind else {
                return Err(IrError::InvalidNoAliasScopeDeclaration);
            };
            self.check_noalias_scope_intrinsic_signature(function)?;
            return Ok(function);
        }
        let function = self.add_function_signature(
            "llvm.experimental.noalias.scope.decl",
            Type::Void,
            false,
            true,
        )?;
        self.add_argument(function, Type::Metadata, None)?;
        Ok(function)
    }

    fn noalias_scope_argument(
        &self,
        instruction: InstructionRef<'_>,
        allow_pending: bool,
        replacement: Option<(OperandId, ValueId)>,
    ) -> Result<Option<OperandId>, IrError> {
        if !instruction.opcode.is_call_like() {
            return Ok(None);
        }
        let operands = instruction.call_operands().ok_or(IrError::InvalidCall)?;
        let callee = if let Some((slot, value)) = replacement
            && slot == operands.callee
        {
            Some(value)
        } else {
            self.operand(operands.callee)?.value
        };
        let Some(callee) = callee else {
            return if allow_pending {
                Ok(None)
            } else {
                Err(IrError::BrokenLink)
            };
        };
        let callee = match self.strip_constant_identities(callee) {
            Ok(callee) => callee,
            Err(IrError::BrokenLink) if allow_pending => return Ok(None),
            Err(error) => return Err(error),
        };
        let ValueKind::Function(function) = self.value(callee)?.kind else {
            return Ok(None);
        };
        if !self.is_noalias_scope_intrinsic(function)? {
            return Ok(None);
        }
        self.check_noalias_scope_intrinsic_signature(function)?;
        let properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
        if instruction.opcode != Opcode::Call || properties.return_type != TypeRef::VOID
            || properties.argument_types != [TypeRef::METADATA]
            || properties.function_type.is_some_and(|ty| !matches!(&self.types[ty],
                Type::Function { result, parameters, variadic: false } if *result == TypeRef::VOID && parameters == &[TypeRef::METADATA])) {
            return Err(IrError::InvalidNoAliasScopeDeclaration);
        }
        Ok(Some(
            *operands.arguments.first().ok_or(IrError::InvalidCall)?,
        ))
    }

    pub(super) fn read_noalias_scope_declaration(
        &self,
        instruction: InstructionRef<'_>,
        allow_pending: bool,
        replacement: Option<(OperandId, ValueId)>,
    ) -> Result<Option<NoAliasScopeDeclaration>, IrError> {
        let Some(argument) =
            self.noalias_scope_argument(instruction, allow_pending, replacement)?
        else {
            return Ok(None);
        };
        let value = if let Some((slot, value)) = replacement
            && slot == argument
        {
            Some(value)
        } else {
            self.operand(argument)?.value
        };
        let Some(value) = value else {
            return if allow_pending {
                Ok(None)
            } else {
                Err(IrError::BrokenLink)
            };
        };
        let ValueKind::MetadataAsValue(metadata) = self.value(value)?.kind else {
            return Err(IrError::InvalidNoAliasScopeDeclaration);
        };
        let MetadataAsValueData::Node(list) = *self.metadata_as_value(metadata)?.data() else {
            return Err(IrError::InvalidNoAliasScopeDeclaration);
        };
        let Some(scopes) = self.read_alias_scope_list(list, allow_pending)? else {
            return Ok(None);
        };
        let [scope] = scopes.as_slice() else {
            return Err(IrError::InvalidNoAliasScopeDeclaration);
        };
        Ok(Some(NoAliasScopeDeclaration {
            metadata,
            list,
            scope: *scope,
        }))
    }

    /// Direct declaration identity and complete scope graph; ordinary calls and
    /// indirect/aliased callees return None. Malformed known declarations error.
    /// No declaration-lifetime or no-alias proof is inferred.
    pub fn noalias_scope_declaration(
        &self,
        instruction: InstructionId,
    ) -> Result<Option<NoAliasScopeDeclaration>, IrError> {
        self.read_noalias_scope_declaration(self.instruction(instruction)?, false, None)
    }

    /// Change one declaration to a native scope ID, keeping its instruction
    /// and argument-slot identity. Fresh wrapper/list nodes leave shared old
    /// consumers intact. Equal scopes are exact no-ops; forward graphs can be
    /// staged. Failed edits restore fresh arena entries and formatting hints.
    pub fn set_noalias_scope_declaration(
        &mut self,
        instruction: InstructionId,
        scope: MetadataId,
    ) -> Result<(), IrError> {
        let data = self.instruction(instruction)?;
        let argument = self
            .noalias_scope_argument(data, false, None)?
            .ok_or(IrError::InvalidNoAliasScopeDeclaration)?;
        self.read_alias_scope(scope, true)?;
        if self
            .read_noalias_scope_declaration(data, true, None)
            .ok()
            .flatten()
            .is_some_and(|old| old.scope == scope)
        {
            return Ok(());
        }
        let counts = (
            self.metadata_nodes.len(),
            self.metadata_values.len(),
            self.values.len(),
        );
        let hints: Vec<_> = self
            .use_list_orders
            .iter()
            .map(|order| order.discarded)
            .collect();
        let result = (|| {
            let list = self.add_alias_scope_list(&[scope])?;
            let wrapper = self.add_metadata_as_value(None, MetadataAsValueData::Node(list))?;
            self.set_operand(argument, self.metadata_as_value(wrapper)?.value)
        })();
        if result.is_err() {
            self.metadata_nodes.truncate(counts.0);
            self.metadata_values.truncate(counts.1);
            self.values.truncate(counts.2);
            for (order, discarded) in self.use_list_orders.iter_mut().zip(hints) {
                order.discarded = discarded;
            }
        }
        result
    }

    pub(super) fn verify_noalias_scope_intrinsic_signatures(&self) -> Result<(), IrError> {
        for (id, _) in self.functions() {
            if self.is_noalias_scope_intrinsic(id)? {
                self.check_noalias_scope_intrinsic_signature(id)?;
            }
        }
        Ok(())
    }

    // Find argument roots without assuming their schemas are already valid,
    // then check only declarations reached by the changed metadata node.
    pub(super) fn check_noalias_scope_declaration_consumers(
        &self,
        changed: MetadataId,
    ) -> Result<(), IrError> {
        for instruction in self
            .instructions
            .iter()
            .flatten()
            .map(|i| self.instruction_ref(i))
        {
            let Some(operands) = instruction.call_operands() else {
                continue;
            };
            let Some(callee) = self.operand(operands.callee)?.value else {
                continue;
            };
            let Some(callee) = self.constant_identity_if_ready(callee)? else {
                continue;
            };
            let ValueKind::Function(function) = self.value(callee)?.kind else {
                continue;
            };
            if !self.is_noalias_scope_intrinsic(function)? {
                continue;
            }
            let Some(&argument) = operands.arguments.first() else {
                continue;
            };
            let Some(value) = self.operand(argument)?.value else {
                continue;
            };
            let ValueKind::MetadataAsValue(wrapper) = self.value(value)?.kind else {
                continue;
            };
            let MetadataAsValueData::Node(list) = *self.metadata_as_value(wrapper)?.data() else {
                continue;
            };
            if self.alias_scope_list_depends_on(list, changed)? {
                self.read_noalias_scope_declaration(instruction, true, None)?;
            }
        }
        Ok(())
    }
}

// Its test passes handles of another module, which only debug builds detect.
#[cfg(all(test, debug_assertions))]
mod tests {
    use super::*;

    #[test]
    fn late_link_failure_restores_fresh_lists_wrappers_values_and_active_hints() {
        let mut module = crate::llvm_parse::parse_module("declare void @llvm.experimental.noalias.scope.decl(metadata)\ndefine void @f(i32 %x) {\nentry:\n call void @llvm.experimental.noalias.scope.decl(metadata !0)\n %sum = add i32 %x, %x\n ret void\n uselistorder i32 %x, {1, 0}\n}\n!0 = !{!1}\n!1 = distinct !{!1, !2}\n!2 = distinct !{!2}\n!3 = distinct !{!3, !2}\n").unwrap();
        let function = module
            .functions()
            .find(|(_, f)| !f.blocks().is_empty())
            .unwrap()
            .0;
        let call = module
            .block(module.function(function).unwrap().blocks()[0])
            .unwrap()
            .instructions()[0];
        let hint = module.function(function).unwrap().use_list_orders()[0];
        assert!(module.use_list_order_is_active(hint).unwrap());
        let scope = module.metadata_reference(3);
        let mut foreign = Module::new();
        let f = foreign.add_function("other");
        let bad_parent = foreign.append_block(f, None).unwrap();
        // Corrupt just the parent so the role preflight succeeds and the final
        // set_operand rejects after fresh wrapper/list allocation.
        module.instructions[call.slot()].as_mut().unwrap().parent = bad_parent;
        let before = format!("{module:?}");
        assert_eq!(
            module.set_noalias_scope_declaration(call, scope),
            Err(IrError::ForeignHandle)
        );
        assert_eq!(format!("{module:?}"), before);
        assert!(module.use_list_order_is_active(hint).unwrap());
    }
}
