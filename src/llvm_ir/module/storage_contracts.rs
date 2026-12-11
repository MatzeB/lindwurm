//! Candidate properties shared by checked storage-contract edits.
use super::*;
use crate::llvm_ir::ValueName;

/// Read a proposed local edit without publishing properties or use links.
#[derive(Clone, Copy, Default)]
pub(super) struct StorageContractView<'a> {
    pub operand: Option<(OperandId, ValueId)>,
    pub alloca: Option<(InstructionId, &'a AllocaProperties)>,
    pub gep: Option<(InstructionId, &'a GepProperties)>,
    pub call: Option<(InstructionId, &'a CallProperties)>,
    pub parameter: Option<(FunctionId, usize, &'a [Attribute])>,
    pub name: Option<(ValueId, Option<&'a ValueName>)>,
    pub group: Option<(AttributeGroupId, &'a [Attribute])>,
}

impl StorageContractView<'_> {
    pub(super) fn name<'a>(
        &'a self,
        module: &'a Module,
        value: ValueId,
    ) -> Result<Option<&'a ValueName>, IrError> {
        if let Some((changed, name)) = self.name
            && changed == value
        {
            return Ok(name);
        }
        module.value_name(value)
    }

    pub(super) fn gep<'a>(
        &'a self,
        module: &'a Module,
        id: InstructionId,
    ) -> Result<Option<&'a GepProperties>, IrError> {
        if let Some((changed, properties)) = self.gep
            && changed == id
        {
            return Ok(Some(properties));
        }
        Ok(module.instruction(id)?.gep_properties())
    }

    pub(super) fn call_attribute(
        &self,
        module: &Module,
        properties: &CallProperties,
        callee: Option<ValueId>,
        index: usize,
        kind: AttributeKind,
    ) -> Result<bool, IrError> {
        if properties
            .argument_attributes
            .get(index)
            .is_some_and(|attributes| {
                attributes
                    .iter()
                    .any(|attribute| attribute.kind() == Some(kind))
            })
        {
            return Ok(true);
        }
        let Some(callee) = callee else {
            return Ok(false);
        };
        let Some(callee) = module.constant_identity_if_ready(callee)? else {
            return Ok(false);
        };
        let Some(function) = module.called_function_for_signature(properties, callee)? else {
            return Ok(false);
        };
        if !self
            .parameter(module, function, index)?
            .is_some_and(|attributes| {
                attributes
                    .iter()
                    .any(|attribute| attribute.kind() == Some(kind))
            })
        {
            return Ok(false);
        }
        Ok(true)
    }

    pub(super) fn returned_argument(
        &self,
        module: &Module,
        id: InstructionId,
    ) -> Result<Option<ValueId>, IrError> {
        if self.operand.is_none() && self.call.is_none() && self.parameter.is_none() {
            return module.call_returned_argument(id);
        }
        let instruction = module.instruction(id)?;
        let properties = self.call(module, id)?.ok_or(IrError::InvalidCall)?;
        for (index, attributes) in properties.argument_attributes.iter().enumerate() {
            if attributes
                .iter()
                .any(|attribute| attribute.kind() == Some(AttributeKind::Returned))
            {
                let slot = *instruction
                    .operands()
                    .get(index + 1)
                    .ok_or(IrError::InvalidCall)?;
                return self
                    .input(module, slot)?
                    .ok_or(IrError::BrokenLink)
                    .map(Some);
            }
        }
        let slot = *instruction.operands().first().ok_or(IrError::InvalidCall)?;
        let callee = self.input(module, slot)?.ok_or(IrError::BrokenLink)?;
        let Some(callee) = module.constant_identity_if_ready(callee)? else {
            return Ok(None);
        };
        let Some(function) = module.called_function_for_signature(properties, callee)? else {
            return Ok(None);
        };
        for index in 0..properties.argument_types.len() {
            if self
                .parameter(module, function, index)?
                .is_some_and(|attributes| {
                    attributes
                        .iter()
                        .any(|attribute| attribute.kind() == Some(AttributeKind::Returned))
                })
            {
                let slot = *instruction
                    .operands()
                    .get(index + 1)
                    .ok_or(IrError::InvalidCall)?;
                return self
                    .input(module, slot)?
                    .ok_or(IrError::BrokenLink)
                    .map(Some);
            }
        }
        Ok(None)
    }
    pub(super) fn input(
        &self,
        module: &Module,
        slot: OperandId,
    ) -> Result<Option<ValueId>, IrError> {
        if let Some((changed, value)) = self.operand
            && changed == slot
        {
            return Ok(Some(value));
        }
        Ok(module.operand(slot)?.value)
    }

    pub(super) fn parameter<'a>(
        &'a self,
        module: &'a Module,
        function: FunctionId,
        index: usize,
    ) -> Result<Option<&'a [Attribute]>, IrError> {
        if let Some((changed, argument, attributes)) = self.parameter
            && changed == function
            && argument == index
        {
            return Ok(Some(attributes));
        }
        Ok(module.function(function)?.argument_attributes(index))
    }

    pub(super) fn alloca<'a>(
        &'a self,
        module: &'a Module,
        id: InstructionId,
    ) -> Result<Option<&'a AllocaProperties>, IrError> {
        if let Some((changed, properties)) = self.alloca
            && changed == id
        {
            return Ok(Some(properties));
        }
        Ok(module.instruction(id)?.alloca_properties())
    }

    pub(super) fn call<'a>(
        &'a self,
        module: &'a Module,
        id: InstructionId,
    ) -> Result<Option<&'a CallProperties>, IrError> {
        if let Some((changed, properties)) = self.call
            && changed == id
        {
            return Ok(Some(properties));
        }
        Ok(module.instruction(id)?.call_properties())
    }
}
