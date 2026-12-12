//! Definition and initializer guarantees for native global values.
use super::*;

impl Linkage {
    /// Allows replacement by an arbitrary definition, even with dso_local.
    pub const fn is_interposable(self) -> bool {
        matches!(
            self,
            Self::Weak | Self::LinkOnce | Self::Common | Self::ExternWeak
        )
    }

    /// A definition may be discarded when unused in this compilation unit.
    pub const fn is_discardable_if_unused(self) -> bool {
        matches!(
            self,
            Self::Private
                | Self::Internal
                | Self::LinkOnce
                | Self::LinkOnceOdr
                | Self::AvailableExternally
        )
    }

    /// Linker replacement classification, including equivalent ODR definitions.
    /// IR optimizations should normally query interposability or exactness instead.
    pub const fn is_weak_for_linker(self) -> bool {
        matches!(
            self,
            Self::Weak
                | Self::WeakOdr
                | Self::LinkOnce
                | Self::LinkOnceOdr
                | Self::Common
                | Self::ExternWeak
        )
    }
}

impl Module {
    fn global_value_properties(&self, value: ValueId) -> Result<(Linkage, bool), IrError> {
        Ok(match self.value(value)?.kind {
            ValueKind::Global(id) => {
                let properties = &self.global(id)?.properties;
                (
                    properties.linkage,
                    properties.dso_local || properties.implicit_dso_local(),
                )
            }
            ValueKind::Function(id) => {
                let properties = &self.function(id)?.properties;
                (
                    properties.linkage,
                    properties.dso_local || properties.implicit_dso_local(),
                )
            }
            ValueKind::IndirectSymbol(id) => {
                let properties = &self.indirect_symbol(id)?.properties;
                (
                    properties.linkage,
                    properties.dso_local
                        || properties.linkage.is_local()
                        || properties.visibility != Visibility::Default
                            && properties.linkage != Linkage::ExternWeak,
                )
            }
            _ => return Err(IrError::InvalidGlobalValue),
        })
    }

    /// Linkage of a function, global variable, alias or ifunc.
    pub fn global_value_linkage(&self, value: ValueId) -> Result<Linkage, IrError> {
        Ok(self.global_value_properties(value)?.0)
    }

    /// Explicit or implicit DSO locality; no target-dependent inference.
    pub fn global_value_is_dso_local(&self, value: ValueId) -> Result<bool, IrError> {
        Ok(self.global_value_properties(value)?.1)
    }

    /// Stored declaration/definition intent. An unfinished native definition is
    /// still a definition; verify the module before analyzing executable bodies.
    /// Aliases and ifuncs are always definitions, even with staged target slots.
    pub fn global_value_is_declaration(&self, value: ValueId) -> Result<bool, IrError> {
        match self.value(value)?.kind {
            ValueKind::Global(id) => Ok(self.global(id)?.initializer.is_none()),
            // A stripped definition is still the module's definition.
            ValueKind::Function(id) => Ok(!self.function(id)?.defined_in_module()),
            ValueKind::IndirectSymbol(id) => {
                self.indirect_symbol(id)?;
                Ok(false)
            }
            _ => Err(IrError::InvalidGlobalValue),
        }
    }

    /// Available-externally definitions do not supply a linker definition.
    pub fn global_value_is_declaration_for_linker(&self, value: ValueId) -> Result<bool, IrError> {
        Ok(
            self.global_value_linkage(value)? == Linkage::AvailableExternally
                || self.global_value_is_declaration(value)?,
        )
    }

    /// Whether an arbitrary definition may replace this symbol at link/load time.
    /// Interposable linkage remains so even when the symbol is DSO-local.
    /// Otherwise the module's SemanticInterposition flag controls nonlocal symbols.
    pub fn global_value_is_interposable(&self, value: ValueId) -> Result<bool, IrError> {
        let (linkage, dso_local) = self.global_value_properties(value)?;
        Ok(linkage.is_interposable() || !dso_local && self.semantic_interposition()?)
    }

    /// Whether a visible definition would be exactly the runtime definition.
    /// ODR/available-externally variants may be differently optimized, and
    /// nobuiltin function definitions cannot supply exact IPO semantics.
    pub fn global_value_is_definition_exact(&self, value: ValueId) -> Result<bool, IrError> {
        if matches!(
            self.global_value_linkage(value)?,
            Linkage::WeakOdr | Linkage::LinkOnceOdr | Linkage::AvailableExternally
        ) || self.global_value_is_interposable(value)?
        {
            return Ok(false);
        }
        if let ValueKind::Function(id) = self.value(value)?.kind
            && !self.function(id)?.declaration
            && self
                .function_attributes(id)?
                .contains(&&Attribute::Flag(AttributeKind::NoBuiltin))
        {
            return Ok(false);
        }
        Ok(true)
    }

    /// A present definition whose semantics can be used for interprocedural
    /// transformations. This additionally excludes declarations.
    pub fn global_value_has_exact_definition(&self, value: ValueId) -> Result<bool, IrError> {
        Ok(!self.global_value_is_declaration(value)?
            && self.global_value_is_definition_exact(value)?)
    }

    /// Whether this definition will be selected by the linker. Prefer exactness
    /// for IPO; this linker query does not account for semantic interposition.
    pub fn global_value_is_strong_definition_for_linker(
        &self,
        value: ValueId,
    ) -> Result<bool, IrError> {
        Ok(!self.global_value_is_declaration_for_linker(value)?
            && !self.global_value_linkage(value)?.is_weak_for_linker())
    }

    fn global_initializer_is_present(&self, id: GlobalId) -> Result<bool, IrError> {
        let Some(slot) = self.global(id)?.initializer else {
            return Ok(false);
        };
        let value = self.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
        self.value(value)?;
        Ok(true)
    }

    /// All instances are guaranteed to have this initializer. This permits
    /// reasoning about its initial value, not assuming it is never later stored.
    /// An unfilled native initializer slot reports BrokenLink.
    pub fn global_has_definitive_initializer(&self, id: GlobalId) -> Result<bool, IrError> {
        let global = self.global(id)?;
        Ok(self.global_initializer_is_present(id)?
            && !global.properties.externally_initialized
            && !self.global_value_is_interposable(global.value)?)
    }

    /// Changes to this initializer will reach the final executable. ODR copies
    /// and externally-initialized globals do not provide this guarantee.
    /// An unfilled native initializer slot reports BrokenLink.
    pub fn global_has_unique_initializer(&self, id: GlobalId) -> Result<bool, IrError> {
        let global = self.global(id)?;
        Ok(self.global_initializer_is_present(id)?
            && !global.properties.externally_initialized
            && self.global_value_is_strong_definition_for_linker(global.value)?)
    }
}
