//! Explicit generated attributes installed as ordinary, editable native facts.
use super::*;
use crate::llvm_ir::IntrinsicAttributes;

impl Module {
    /// Construction defaults for the current intrinsic family. This does not
    /// inspect installed attributes or validate the complete intrinsic signature.
    pub fn intrinsic_attributes(
        &self,
        function: FunctionId,
    ) -> Result<Option<IntrinsicAttributes>, IrError> {
        Ok(self
            .name(self.function(function)?.value)?
            .and_then(|name| std::str::from_utf8(name).ok())
            .and_then(IntrinsicAttributes::lookup))
    }

    /// Replace function/return/parameter attributes with generated defaults,
    /// detaching this function from attribute groups without changing the groups
    /// or their other users. Unknown names are no-ops. All checks precede edits;
    /// failure and exact no-ops preserve state. Returns whether anything changed.
    /// This restores declaration facts, not operand types or intrinsic mangling.
    /// Ordinary attribute setters may subsequently weaken editable defaults.
    pub fn reset_intrinsic_attributes(&mut self, function: FunctionId) -> Result<bool, IrError> {
        let Some(schema) = self.intrinsic_attributes(function)? else {
            return Ok(false);
        };
        let data = self.function(function)?;
        let attributes = schema.function_attributes();
        let parameters = self.function_parameter_types(function)?;
        let returns = schema.return_attributes(&self.types, &self.types[data.return_type])?;
        let arguments: Vec<_> = parameters
            .iter()
            .enumerate()
            .map(|(i, ty)| schema.parameter_attributes(&self.types, i, ty))
            .collect::<Result<_, _>>()?;
        self.check_function_attribute_set(
            &attributes,
            &[],
            Some(&self.function_parameter_refs(function)?),
            true,
            None,
        )?;
        self.check_value_attributes(
            &returns,
            AttributePosition::Return,
            &self.types[data.return_type],
        )?;
        for (ty, attrs) in parameters.iter().zip(&arguments) {
            self.check_value_attributes(attrs, AttributePosition::Parameter, ty)?;
        }
        self.check_parameter_attribute_signature(
            &self.types[data.return_type],
            &parameters,
            &arguments.iter().map(Vec::as_slice).collect::<Vec<_>>(),
            SignatureAttributeContext::Function,
        )?;
        intrinsic_uses::check_immediate_parameter_attributes(
            self.value_name(data.value)?,
            &arguments,
        )?;
        if data.attributes == attributes
            && data.return_attributes == returns
            && data.argument_attributes == arguments
            && data.attribute_groups.is_empty()
        {
            return Ok(false);
        }
        let data = self.functions[function.slot()].as_mut().unwrap();
        data.attributes = attributes;
        data.return_attributes = returns;
        self.inalloca.0 |= arguments
            .iter()
            .flatten()
            .any(|a| a.kind() == Some(AttributeKind::InAlloca));
        data.argument_attributes = arguments;
        data.attribute_groups.clear();
        Ok(true)
    }

    /// LLVM's reader replaces complete known intrinsic attribute lists after
    /// compatibility conversion. The fresh module is not yet published.
    pub(crate) fn normalize_intrinsic_attributes(&mut self) -> Result<(), IrError> {
        let functions: Vec<_> = self.functions().map(|(id, _)| id).collect();
        for function in functions {
            self.reset_intrinsic_attributes(function)?;
        }
        Ok(())
    }
}
