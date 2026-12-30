//! Aliasee object identity and completed alias definition validation.
use super::*;

enum ObjectTask {
    Visit(ValueId),
    Leave(ValueId),
    Add,
    SubLeft(ValueId),
}

impl Module {
    /// Preflight definition/linkage changes through constant-expression users.
    pub(super) fn check_alias_definition_change(
        &self,
        value: ValueId,
        linkage: Linkage,
        declaration: bool,
    ) -> Result<(), IrError> {
        let mut pending = vec![value];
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
                    OperandOwner::Constant(owner) => pending.push(owner),
                    OperandOwner::IndirectSymbol(owner) => {
                        let alias = self.indirect_symbol(owner)?;
                        if alias.kind != IndirectSymbolKind::Alias {
                            continue;
                        }
                        if alias.properties.linkage == Linkage::AvailableExternally {
                            if linkage != Linkage::AvailableExternally {
                                return Err(IrError::InvalidIndirectSymbol);
                            }
                        } else if declaration {
                            return Err(IrError::LiveUses);
                        } else if linkage == Linkage::AvailableExternally {
                            return Err(IrError::InvalidIndirectSymbol);
                        }
                        pending.push(alias.value);
                    }
                    _ => {}
                }
            }
        }
        Ok(())
    }

    /// Find the underlying global variable, function or ifunc, following aliases,
    /// GEP bases and bitcast/ptrtoint/inttoptr expressions. Add permits one object
    /// base; Sub requires an object-free right operand. Other operations (including
    /// addrspacecast), cycles and multiple bases return None, like LLVM's
    /// GlobalAlias::getAliaseeObject. Unfilled traversed inputs report BrokenLink.
    /// This is object identity, not a proof of equal addresses/interposability.
    pub fn alias_aliasee_object(
        &self,
        alias: IndirectSymbolId,
    ) -> Result<Option<ValueId>, IrError> {
        let alias = self.indirect_symbol(alias)?;
        if alias.kind != IndirectSymbolKind::Alias {
            return Err(IrError::InvalidIndirectSymbol);
        }
        let mut aliases = HashSet::default();
        let mut tasks = vec![ObjectTask::Visit(
            self.operand(alias.target)?
                .value
                .ok_or(IrError::BrokenLink)?,
        )];
        let mut results: Vec<Option<ValueId>> = vec![];
        let mut active = HashSet::default();
        while let Some(task) = tasks.pop() {
            match task {
                ObjectTask::Leave(value) => {
                    active.remove(&value);
                }
                ObjectTask::SubLeft(left) => {
                    if results.pop().unwrap().is_some() {
                        results.push(None);
                    } else {
                        tasks.push(ObjectTask::Visit(left));
                    }
                }
                ObjectTask::Add => {
                    let right = results.pop().unwrap();
                    let left = results.pop().unwrap();
                    results.push(match (left, right) {
                        (Some(_), Some(_)) => None,
                        (left, right) => left.or(right),
                    });
                }
                ObjectTask::Visit(value) => {
                    if !active.insert(value) {
                        results.push(None);
                        continue;
                    }
                    tasks.push(ObjectTask::Leave(value));
                    let data = self.value(value)?;
                    let next = match data.kind {
                        ValueKind::Global(_) | ValueKind::Function(_) => {
                            results.push(Some(value));
                            continue;
                        }
                        ValueKind::IndirectSymbol(id) => {
                            let symbol = self.indirect_symbol(id)?;
                            if symbol.kind == IndirectSymbolKind::IFunc {
                                results.push(Some(value));
                                continue;
                            }
                            if !aliases.insert(id) {
                                results.push(None);
                                continue;
                            }
                            Some(symbol.target)
                        }
                        ValueKind::Constant => match data.constant().ok_or(IrError::BrokenLink)? {
                            Constant::Cast {
                                opcode: Opcode::BitCast | Opcode::PtrToInt | Opcode::IntToPtr,
                                operand,
                            } => Some(*operand),
                            Constant::GetElementPtr { operands, .. } => {
                                Some(*operands.first().ok_or(IrError::BrokenLink)?)
                            }
                            Constant::Binary {
                                opcode: Opcode::Add | Opcode::Sub,
                                operands,
                                ..
                            } => {
                                let left = self
                                    .operand(operands[0])?
                                    .value
                                    .ok_or(IrError::BrokenLink)?;
                                let right = self
                                    .operand(operands[1])?
                                    .value
                                    .ok_or(IrError::BrokenLink)?;
                                let Constant::Binary { opcode, .. } = data.constant().unwrap()
                                else {
                                    unreachable!()
                                };
                                if *opcode == Opcode::Add {
                                    tasks.push(ObjectTask::Add);
                                    tasks.push(ObjectTask::Visit(right));
                                    tasks.push(ObjectTask::Visit(left));
                                } else {
                                    tasks.push(ObjectTask::SubLeft(left));
                                    tasks.push(ObjectTask::Visit(right));
                                }
                                continue;
                            }
                            _ => None,
                        },
                        _ => None,
                    };
                    if let Some(slot) = next {
                        tasks.push(ObjectTask::Visit(
                            self.operand(slot)?.value.ok_or(IrError::BrokenLink)?,
                        ));
                    } else {
                        results.push(None);
                    }
                }
            }
        }
        Ok(results.pop().unwrap())
    }

    pub(crate) fn check_aliases(&self, allow_pending: bool) -> Result<(), IrError> {
        self.alias_failure(allow_pending)
            .map_or(Ok(()), |(_, err)| Err(err))
    }

    // Keep the global IrError fieldless. A diagnostic can recover the alias
    // by repeating just this check on failure.
    pub(crate) fn alias_failure(&self, allow_pending: bool) -> Option<(ValueId, IrError)> {
        for (id, symbol) in self.indirect_symbols() {
            if symbol.kind == IndirectSymbolKind::Alias
                && let Err(err) = self
                    .operand(symbol.target)
                    .and_then(|operand| self.check_alias_target(id, operand.value, allow_pending))
            {
                return Some((symbol.value, err));
            }
        }
        None
    }

    pub(super) fn check_alias_target(
        &self,
        alias: IndirectSymbolId,
        target: Option<ValueId>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        let root = self.indirect_symbol(alias)?;
        let Some(target) = target else {
            return if allow_pending {
                Ok(())
            } else {
                Err(IrError::BrokenLink)
            };
        };
        let target_data = self.value(target)?;
        if !matches!(
            target_data.kind,
            ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_)
        ) && !matches!(
            target_data.constant(),
            Some(
                Constant::GetElementPtr { .. }
                    | Constant::Cast { .. }
                    | Constant::Binary { .. }
                    | Constant::Compare { .. }
                    | Constant::VectorOperation { .. }
            )
        ) {
            return Err(IrError::InvalidIndirectSymbol);
        }
        let available = root.properties.linkage == Linkage::AvailableExternally;
        let mut pending = vec![(target, false)];
        let mut active = HashSet::from_iter([root.value]);
        let mut finished = HashSet::default();
        while let Some((value, leaving)) = pending.pop() {
            if leaving {
                active.remove(&value);
                finished.insert(value);
                continue;
            }
            if active.contains(&value) {
                return Err(IrError::InvalidIndirectSymbol);
            }
            if finished.contains(&value) {
                continue;
            }
            let data = self.value(value)?;
            let symbol = matches!(
                data.kind,
                ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_)
            );
            if available
                && (!symbol || self.global_value_linkage(value)? != Linkage::AvailableExternally)
            {
                return Err(IrError::InvalidIndirectSymbol);
            }
            if symbol {
                if !available
                    && self.global_value_is_declaration_for_linker(value)?
                    && !(allow_pending && self.global_value_is_declaration(value)?)
                {
                    return Err(IrError::InvalidIndirectSymbol);
                }
                let ValueKind::IndirectSymbol(id) = data.kind else {
                    continue;
                };
                let symbol = self.indirect_symbol(id)?;
                if symbol.kind != IndirectSymbolKind::Alias {
                    continue;
                }
                // Only the direct target must be non-interposable. Keep walking
                // through expressions to reject cycles and declarations.
                if value == target && symbol.properties.linkage.is_interposable() {
                    return Err(IrError::InterposableAlias);
                }
                // While resolving aliases the module flag slots may still be empty.
                // Only defer that lookup. check_aliases repeats it on the final graph.
                if value == target && !self.global_value_is_dso_local(value)? {
                    match self.semantic_interposition() {
                        Ok(true) => return Err(IrError::InterposableAlias),
                        Ok(false) => {}
                        Err(IrError::BrokenLink) if allow_pending => {}
                        Err(err) => return Err(err),
                    }
                }
                active.insert(value);
                pending.push((value, true));
                if let Some(target) = self.operand(symbol.target)?.value {
                    pending.push((target, false));
                } else if !allow_pending {
                    return Err(IrError::BrokenLink);
                }
            } else if let Some(constant) = data.constant() {
                active.insert(value);
                pending.push((value, true));
                for &slot in constant.operands().iter().rev() {
                    if let Some(input) = self.operand(slot)?.value {
                        pending.push((input, false));
                    } else if !allow_pending {
                        return Err(IrError::BrokenLink);
                    }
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
    fn reciprocal_alias_cycles_are_rejected_and_object_queries_terminate() {
        let mut module = Module::new();
        let alias = module
            .add_indirect_symbol(
                "a",
                IndirectSymbolKind::Alias,
                Type::Integer(8),
                Type::Pointer { address_space: 0 },
                IndirectSymbolProperties::default(),
            )
            .unwrap();
        let symbol = module.indirect_symbol(alias).unwrap();
        let (value, slot) = (symbol.value, symbol.target);
        module.operands.set_value(slot.slot(), Some(value));
        module.link_use(value, slot);
        module.verify_links().unwrap();
        let before = format!("{module:?}");
        assert_eq!(module.alias_aliasee_object(alias), Ok(None));
        assert_eq!(module.verify(), Err(IrError::InvalidIndirectSymbol));
        assert_eq!(format!("{module:?}"), before);
    }
}
