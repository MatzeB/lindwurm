//! LLVM's intrinsic-only function types and fixed/variadic call boundaries.
use super::*;

impl Module {
    pub(super) fn check_special_function_signature(
        &self,
        name: Option<&super::super::ValueName>,
        result: &Type,
        parameters: &[&Type],
    ) -> Result<(), IrError> {
        if intrinsic_uses::intrinsic_name(name) {
            return Ok(());
        }
        if self
            .attribute_type(result)?
            .is_some_and(|ty| matches!(ty, Type::Token | Type::X86Amx))
        {
            return Err(IrError::InvalidType);
        }
        for ty in parameters {
            if self
                .attribute_type(ty)?
                .is_some_and(|ty| matches!(ty, Type::Metadata | Type::Token | Type::X86Amx))
            {
                return Err(IrError::InvalidType);
            }
        }
        Ok(())
    }

    pub(super) fn check_special_function_name(
        &self,
        function: FunctionId,
        name: Option<&super::super::ValueName>,
    ) -> Result<(), IrError> {
        // Initial naming precedes publication of a fresh Function record.
        let Some(Some(data)) = self.functions.get(function.slot()) else {
            return Ok(());
        };
        self.check_special_function_signature(
            name,
            &self.types[data.return_type],
            &self.function_parameter_types(function)?,
        )
    }

    pub(super) fn check_special_call_types(
        &self,
        properties: &CallProperties,
        callee: ValueId,
    ) -> Result<(), IrError> {
        // Staged construction may still be filling a nested constant callee.
        let Some(callee) = self.constant_identity_if_ready(callee)? else {
            return Ok(());
        };
        let intrinsic = match self.value(callee)?.kind {
            ValueKind::Function(function) => self.is_intrinsic_function(function)?,
            _ => false,
        };
        let fixed = match properties.function_type.map(|ty| &self.types[ty]) {
            Some(Type::Function { parameters, .. }) => parameters,
            _ => &properties.argument_types,
        };
        if !intrinsic {
            for ty in fixed {
                if self
                    .attribute_type(&self.types[*ty])?
                    .is_some_and(|ty| matches!(ty, Type::Metadata | Type::Token))
                {
                    return Err(IrError::InvalidCall);
                }
            }
        }
        if self
            .attribute_type(&self.types[properties.return_type])?
            .is_some_and(|ty| matches!(ty, Type::Token | Type::X86Amx))
            && self
                .called_function_for_signature(properties, callee)?
                .is_none()
        {
            return Err(IrError::InvalidCall);
        }
        Ok(())
    }

    pub(super) fn verify_special_function_types(&self) -> Result<(), IrError> {
        for (id, data) in self.functions() {
            self.check_special_function_signature(
                self.value_name(data.value)?,
                &self.types[data.return_type],
                &self.function_parameter_types(id)?,
            )?;
        }
        for instruction in self
            .instructions
            .iter()
            .flatten()
            .map(|i| self.instruction_ref(i))
        {
            if instruction.opcode.is_call_like()
                && let Some(properties) = instruction.call_properties()
            {
                let callee = self
                    .operand(instruction.operands()[0])?
                    .value
                    .ok_or(IrError::BrokenLink)?;
                self.check_special_call_types(properties, callee)?;
            }
        }
        Ok(())
    }
}
