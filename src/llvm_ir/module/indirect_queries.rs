//! Native resolver identity and validation through aliases and pointer casts.
use super::*;

enum ResolverResolution {
    Function(FunctionId),
    Pending,
    Other,
}

impl Module {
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

    fn resolve_ifunc_target(
        &self,
        mut target: Option<ValueId>,
    ) -> Result<ResolverResolution, IrError> {
        let mut seen = HashSet::new();
        loop {
            let Some(id) = target else {
                return Ok(ResolverResolution::Pending);
            };
            if !seen.insert(id) {
                return Ok(ResolverResolution::Other);
            }
            let value = self.value(id)?;
            if !matches!(self.attribute_type(&value.ty)?, Some(Type::Pointer { .. })) {
                return Ok(ResolverResolution::Other);
            }
            match value.kind {
                ValueKind::Function(function) => return Ok(ResolverResolution::Function(function)),
                ValueKind::IndirectSymbol(symbol) => {
                    let symbol = self.indirect_symbol(symbol)?;
                    if symbol.kind != IndirectSymbolKind::Alias {
                        return Ok(ResolverResolution::Other);
                    }
                    target = self.operand(symbol.target)?.value;
                }
                ValueKind::Constant => match value.constant.as_ref() {
                    Some(Constant::Cast {
                        opcode: Opcode::BitCast | Opcode::AddrSpaceCast,
                        operand,
                    }) => target = self.operand(*operand)?.value,
                    Some(Constant::GetElementPtr { operands, .. }) => {
                        let Some((&base, indices)) = operands.split_first() else {
                            return Ok(ResolverResolution::Pending);
                        };
                        for &index in indices {
                            let Some(index) = self.operand(index)?.value else {
                                return Ok(ResolverResolution::Pending);
                            };
                            if self.constant_is_null_value(index)? != Some(true) {
                                return Ok(ResolverResolution::Other);
                            }
                        }
                        target = self.operand(base)?.value;
                    }
                    None => return Ok(ResolverResolution::Pending),
                    _ => return Ok(ResolverResolution::Other),
                },
                _ => return Ok(ResolverResolution::Other),
            }
        }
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
                if function.declaration
                    || function.properties.linkage == Linkage::AvailableExternally
                {
                    return Err(IrError::InvalidIndirectSymbol);
                }
                match self.attribute_type(&function.return_type)? {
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
                    result: Box::new(Type::Void),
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
        module.operands[slot.slot].as_mut().unwrap().value = Some(null);
        module.values[null.slot].uses.push(slot);
        module.verify_links().unwrap();
        assert_eq!(module.ifunc_resolver_function(symbol), Ok(None));
        assert_eq!(module.verify(), Err(IrError::InvalidIndirectSymbol));
    }
}
