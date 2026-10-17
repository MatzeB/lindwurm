//! Shared LLVM Constant operand category checks, independent of source spelling.
use super::*;

impl Module {
    pub(super) fn check_constant_input(&self, value: ValueId) -> Result<(), IrError> {
        let candidate = self.value(value)?;
        // Retain the established diagnostic for function-local operands.
        if self.value_function(value)?.is_some() {
            return Err(IrError::CrossFunction);
        }
        if !candidate.is_constant()
            || candidate.kind == ValueKind::Constant && candidate.constant.is_none()
        {
            return Err(IrError::InvalidConstant);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn verification_rejects_nonconstant_operands_even_when_all_links_are_reciprocal() {
        let mut module = Module::new();
        let ptr = Type::Pointer { address_space: 0 };
        let null = module
            .add_constant_value(ptr.clone(), Constant::Null)
            .unwrap();
        let cast = module
            .add_cast_constant(ptr, Opcode::BitCast, null)
            .unwrap();
        let asm = module
            .add_inline_asm(
                Type::Function {
                    result: Box::new(Type::Void),
                    parameters: vec![],
                    variadic: false,
                },
                0,
                InlineAsmProperties::default(),
            )
            .unwrap();
        let asm_value = module.inline_asm(asm).unwrap().value;
        let slot = module
            .value(cast)
            .unwrap()
            .constant
            .as_ref()
            .unwrap()
            .operands()[0];
        // Reproduce the formerly accepted graph directly, bypassing API checks.
        module.values[null.slot].uses.retain(|&s| s != slot);
        module.operands[slot.slot].as_mut().unwrap().value = Some(asm_value);
        module.values[asm_value.slot].uses.push(slot);
        module.verify_links().unwrap();
        assert_eq!(module.verify(), Err(IrError::InvalidConstant));
    }
}
