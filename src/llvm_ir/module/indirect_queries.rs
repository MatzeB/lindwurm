//! Native resolver identity and validation through aliases and pointer casts.
use super::*;

enum ResolverResolution {
    Function(FunctionId),
    Pending,
    Other,
}

impl Module {
    pub(super) fn check_ifunc_function_return_type(
        &self,
        function: FunctionId,
        return_type: &Type,
    ) -> Result<(), IrError> {
        if self
            .attribute_type(return_type)?
            .is_some_and(|ty| !matches!(ty, Type::Pointer { .. }))
        {
            for (_, symbol) in self.indirect_symbols() {
                if symbol.kind == IndirectSymbolKind::IFunc
                    && matches!(self.resolve_ifunc_target(self.operand(symbol.target)?.value)?, ResolverResolution::Function(id) if id == function)
                {
                    return Err(IrError::InvalidIndirectSymbol);
                }
            }
        }
        Ok(())
    }

    /// Follow aliases, pointer casts and all-zero GEPs to an ifunc's resolver.
    /// Returns None for a filled target that does not resolve to a function,
    /// including cycles. Unfilled links are errors. This queries identity;
    /// verification additionally requires a definition returning a pointer.
    pub fn ifunc_resolver_function(
        &self,
        symbol: IndirectSymbolId,
    ) -> Result<Option<FunctionId>, IrError> {
        let symbol = self.indirect_symbol(symbol)?;
        if symbol.kind != IndirectSymbolKind::IFunc {
            return Err(IrError::InvalidIndirectSymbol);
        }
        match self.resolve_ifunc_target(self.operand(symbol.target)?.value)? {
            ResolverResolution::Function(function) => Ok(Some(function)),
            ResolverResolution::Pending => Err(IrError::BrokenLink),
            ResolverResolution::Other => Ok(None),
        }
    }

    fn resolve_ifunc_target(&self, target: Option<ValueId>) -> Result<ResolverResolution, IrError> {
        let Some(target) = target else {
            return Ok(ResolverResolution::Pending);
        };
        let target = match self.strip_pointer_casts_and_aliases(target) {
            Ok(target) => target,
            Err(IrError::BrokenLink) => return Ok(ResolverResolution::Pending),
            Err(error) => return Err(error),
        };
        Ok(match self.value(target)?.kind {
            ValueKind::Function(function) => ResolverResolution::Function(function),
            _ => ResolverResolution::Other,
        })
    }

    pub(super) fn check_ifunc_target(
        &self,
        target: Option<ValueId>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        match self.resolve_ifunc_target(target)? {
            ResolverResolution::Pending if allow_pending => Ok(()),
            ResolverResolution::Pending => Err(IrError::BrokenLink),
            ResolverResolution::Other => Err(IrError::InvalidIndirectSymbol),
            ResolverResolution::Function(id) => {
                let function = self.function(id)?;
                // Python, and the MIR data block it writes, take a declared resolver (the data
                // block declares the functions it defines elsewhere).
                let python = crate::llvm_ir::PYTHON_DECLARATIONS.with(std::cell::Cell::get);
                if (function.declaration && !function.definition_stripped && !python)
                    || function.properties.linkage == Linkage::AvailableExternally
                {
                    return Err(IrError::InvalidIndirectSymbol);
                }
                match self.attribute_type(&self.types[function.return_type])? {
                    Some(Type::Pointer { .. }) => Ok(()),
                    None if allow_pending => Ok(()),
                    _ => Err(IrError::InvalidIndirectSymbol),
                }
            }
        }
    }

    pub(super) fn check_ifunc_resolvers(&self, allow_pending: bool) -> Result<(), IrError> {
        for (_, symbol) in self.indirect_symbols() {
            if symbol.kind == IndirectSymbolKind::IFunc {
                self.check_ifunc_target(self.operand(symbol.target)?.value, allow_pending)?;
            }
        }
        Ok(())
    }

    pub(super) fn check_ifunc_function_linkage(
        &self,
        function: FunctionId,
        linkage: Linkage,
    ) -> Result<(), IrError> {
        if linkage == Linkage::AvailableExternally {
            for (_, symbol) in self.indirect_symbols() {
                if symbol.kind == IndirectSymbolKind::IFunc
                    && matches!(
                        self.resolve_ifunc_target(self.operand(symbol.target)?.value)?,
                        ResolverResolution::Function(id) if id == function
                    )
                {
                    return Err(IrError::InvalidIndirectSymbol);
                }
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn verifier_rejects_nonfunction_resolvers_with_reciprocal_links() {
        let mut module = Module::new();
        let ptr = Type::Pointer { address_space: 0 };
        let symbol = module
            .add_indirect_symbol(
                "dynamic",
                IndirectSymbolKind::IFunc,
                Type::Function {
                    result: TypeRef::VOID,
                    parameters: vec![],
                    variadic: false,
                },
                ptr.clone(),
                IndirectSymbolProperties::default(),
            )
            .unwrap();
        let null = module.add_constant_value(ptr, Constant::Null).unwrap();
        let slot = module.indirect_symbol(symbol).unwrap().target;
        // Model the previously accepted graph independently of checked setters.
        module.operands.set_value(slot.slot(), Some(null));
        module.link_use(null, slot);
        module.verify_links().unwrap();
        assert_eq!(module.ifunc_resolver_function(symbol), Ok(None));
        assert_eq!(module.verify(), Err(IrError::InvalidIndirectSymbol));
    }
}
