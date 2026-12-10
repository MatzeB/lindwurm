//! Reader upgrade of the older x86 PDEP/PEXT declarations to LLVM 23's
//! generic names (Python's `upgrade_deposit_extract_intrinsics`).
use super::*;

impl Module {
    /// Rename `llvm.x86.bmi.{pdep,pext}.{32,64}` declarations to
    /// `llvm.{pdep,pext}.i{32,64}`, or redirect their uses to an existing
    /// declaration of the same signature under that name.
    pub(crate) fn upgrade_deposit_extract_intrinsics(&mut self) -> Result<(), IrError> {
        for operation in ["pdep", "pext"] {
            for bits in [32_u32, 64] {
                let old_name = format!("llvm.x86.bmi.{operation}.{bits}");
                let Some(old) = self.named_function(&old_name)? else {
                    continue;
                };
                if !self.has_word_signature(old, bits)? {
                    continue;
                }
                let name = format!("llvm.{operation}.i{bits}");
                let old_value = self.function(old)?.value;
                match self.named_global(name.as_bytes()) {
                    None => {
                        self.set_value_name(old_value, Some(name.into()))?;
                    }
                    Some(value) => {
                        let ValueKind::Function(canonical) = self.value(value)?.kind else {
                            continue;
                        };
                        if !self.has_word_signature(canonical, bits)?
                            || self.function(canonical)?.properties.address_space
                                != self.function(old)?.properties.address_space
                        {
                            continue;
                        }
                        self.replace_all_uses(old_value, value)?;
                        self.erase_function_declaration(old)?;
                    }
                }
            }
        }
        Ok(())
    }

    fn named_function(&self, name: &str) -> Result<Option<FunctionId>, IrError> {
        let Some(value) = self.named_global(name.as_bytes()) else {
            return Ok(None);
        };
        match self.value(value)?.kind {
            ValueKind::Function(id) if self.function(id)?.blocks.is_empty() => Ok(Some(id)),
            _ => Ok(None),
        }
    }

    /// Whether `function` has the type `iN (iN, iN)`.
    fn has_word_signature(&self, function: FunctionId, bits: u32) -> Result<bool, IrError> {
        let f = self.function(function)?;
        let word = self.types.lookup(&Type::Integer(bits));
        Ok(!f.variadic
            && Some(f.return_type) == word
            && self
                .function_parameter_refs(function)?
                .iter()
                .all(|&parameter| Some(parameter) == word)
            && f.arguments.len() == 2)
    }
}
