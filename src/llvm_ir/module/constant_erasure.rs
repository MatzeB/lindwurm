//! Checked constant retirement and cleanup of unused constant-user graphs.
use super::*;

impl Module {
    /// Erase a set of constant values and their input slots. Every use must
    /// belong to another selected constant; executable, global, metadata and
    /// debug references must be repaired first. Duplicate IDs are ignored.
    /// Input constants outside the set are retained, even if they become unused.
    ///
    /// All handle/link checks precede mutation. Unfilled inputs may be torn
    /// down. Retired value/operand handles become invalid and are never reused.
    /// Immutable literal cache entries are removed too, so recreating an erased
    /// literal reuses a surviving equivalent handle (possible after type-alias
    /// binding), or gets a fresh handle. A nonempty edit invalidates use hints;
    /// failure and empty edits preserve them. Returns the distinct erased count.
    pub fn erase_constants(&mut self, constants: &[ValueId]) -> Result<usize, IrError> {
        let mut selected = HashSet::default();
        let mut ordered = Vec::new();
        for &id in constants {
            let value = self.value(id)?;
            if value.kind != ValueKind::Constant || value.constant().is_none() {
                return Err(IrError::InvalidConstant);
            }
            if selected.insert(id) {
                ordered.push(id);
            }
        }
        let mut slots = Vec::new();
        let mut disconnect: HashMap<ValueId, HashSet<OperandId>> = HashMap::default();
        let mut literals = Vec::new();
        for &id in &ordered {
            let value = self.value(id)?;
            let constant = value.constant().unwrap();
            if let Some(key) = LiteralConstantKey::new(constant) {
                let key = (value.ty, key);
                // Alias binding can give separate stable literal handles the
                // same normalized key. Only retire a mapping owned by this ID.
                if self.literal_constants.get(&key) == Some(&id) {
                    literals.push(key);
                }
            }
            for slot in self.checked_uses(id)? {
                let operand = self.operand(slot)?;
                if operand.value != Some(id) {
                    return Err(IrError::BrokenLink);
                }
                let OperandOwner::Constant(owner) = operand.owner else {
                    return Err(IrError::LiveUses);
                };
                if !selected.contains(&owner) {
                    return Err(IrError::LiveUses);
                }
                let owner = self.value(owner)?.constant().unwrap();
                if owner.operands().get(operand.index) != Some(&slot) {
                    return Err(IrError::BrokenLink);
                }
            }
            for (index, &slot) in constant.operands().iter().enumerate() {
                let operand = self.operand(slot)?;
                if operand.owner != OperandOwner::Constant(id) || operand.index != index {
                    return Err(IrError::BrokenLink);
                }
                slots.push(slot);
                if let Some(input) = operand.value {
                    self.value(input)?;
                    disconnect.entry(input).or_default().insert(slot);
                }
            }
        }
        // Check and later filter each referenced value's reverse uses once.
        // Repeated inputs in a large aggregate must not cause quadratic scans.
        for (&input, removed) in &disconnect {
            let mut found = HashSet::default();
            for slot in self.checked_uses(input)? {
                if removed.contains(&slot) && !found.insert(slot) {
                    return Err(IrError::BrokenLink);
                }
            }
            if found.len() != removed.len() {
                return Err(IrError::BrokenLink);
            }
        }
        // If a removed cache representative has a surviving equivalent value,
        // reuse that handle. Type-alias binding preserves such duplicates rather
        // than merging externally visible identities. Composite-only retirement
        // (including parser pruning) does not need an arena scan here.
        let mut literal_replacements: HashMap<_, Option<ValueId>> =
            literals.into_iter().map(|key| (key, None)).collect();
        if !literal_replacements.is_empty() {
            let types: HashSet<_> = literal_replacements.keys().map(|(ty, _)| *ty).collect();
            for (slot, value) in self.values.iter().enumerate() {
                let id = ValueId::new(self.id, slot);
                if value.kind != ValueKind::Constant
                    || selected.contains(&id)
                    || !types.contains(&value.ty)
                {
                    continue;
                }
                if let Some(key) = self
                    .value_ref(value)
                    .constant()
                    .and_then(LiteralConstantKey::new)
                    && let Some(replacement) = literal_replacements.get_mut(&(value.ty, key))
                    && replacement.is_none()
                {
                    *replacement = Some(id);
                }
            }
        }
        if ordered.is_empty() {
            return Ok(0);
        }
        self.discard_use_list_orders();
        for (input, removed) in disconnect {
            self.retain_uses(input, |slot| !removed.contains(slot));
        }
        for slot in slots {
            self.operands.set(slot.slot(), None);
        }
        for (key, replacement) in literal_replacements {
            match replacement {
                Some(id) => {
                    self.literal_constants.insert(key, id);
                }
                None => {
                    self.literal_constants.remove(&key);
                }
            }
        }
        for &id in &ordered {
            debug_assert!(self.values[id.slot()].uses.is_empty());
            self.values[id.slot()].kind = ValueKind::Erased;
            self.clear_constant(id);
            self.names.remove(&id);
        }
        Ok(ordered.len())
    }

    /// Erase one unused constant, retaining its input values.
    pub fn erase_constant(&mut self, constant: ValueId) -> Result<(), IrError> {
        self.erase_constants(&[constant]).map(|_| ())
    }

    /// Remove unused transitive constant users of a value. The queried value
    /// itself survives, as do constant users feeding any non-constant owner.
    /// Global, function, instruction, metadata and debug references all pin a
    /// graph; no metadata salvage/replacement is implicit. Unrelated constants
    /// and input dependencies outside the discovered user graph are retained.
    ///
    /// Discovery and liveness propagation are iterative. Checks and retirement
    /// use the erase_constants transaction, returning the erased count. No-op
    /// and failure preserve links, caches, use ordering and hints. This accepts
    /// any value, including block labels with otherwise unused blockaddresses.
    pub fn remove_dead_constant_users(&mut self, value: ValueId) -> Result<usize, IrError> {
        self.value(value)?;
        let mut candidates = HashSet::default();
        let mut ordered = Vec::new();
        let mut pending = vec![value];
        while let Some(input) = pending.pop() {
            for slot in self.checked_uses(input)? {
                let operand = self.operand(slot)?;
                if operand.value != Some(input) {
                    return Err(IrError::BrokenLink);
                }
                if let OperandOwner::Constant(owner) = operand.owner {
                    let data = self.value(owner)?;
                    if data.kind != ValueKind::Constant {
                        return Err(IrError::BrokenLink);
                    }
                    let constant = data.constant().ok_or(IrError::InvalidConstant)?;
                    if constant.operands().get(operand.index) != Some(&slot) {
                        return Err(IrError::BrokenLink);
                    }
                    if owner != value && candidates.insert(owner) {
                        ordered.push(owner);
                        pending.push(owner);
                    }
                }
            }
        }
        // A candidate feeding a non-candidate is live. Propagate that fact back
        // through its inputs, keeping shared dependencies of retained users.
        let mut live = HashSet::default();
        for &id in &ordered {
            for slot in self.checked_uses(id)? {
                if !matches!(self.operand(slot)?.owner,
                    OperandOwner::Constant(owner) if candidates.contains(&owner))
                {
                    live.insert(id);
                    pending.push(id);
                    break;
                }
            }
        }
        while let Some(id) = pending.pop() {
            for slot in self.value_operands(id)? {
                let input = self.operand(slot)?.value;
                if let Some(input) = input
                    && candidates.contains(&input)
                    && live.insert(input)
                {
                    pending.push(input);
                }
            }
        }
        let dead: Vec<_> = ordered
            .into_iter()
            .filter(|id| !live.contains(id))
            .collect();
        self.erase_constants(&dead)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn late_reciprocal_link_failures_preserve_entire_selected_graph_and_literal_cache() {
        for duplicate in [false, true] {
            let mut module = Module::new();
            let root = module.add_integer_constant(Type::Integer(32), 2).unwrap();
            let other = module.add_integer_constant(Type::Integer(32), 3).unwrap();
            let spare = module.add_integer_constant(Type::Integer(32), 99).unwrap();
            let first = module
                .add_binary_constant(
                    Type::Integer(32),
                    Opcode::Add,
                    Default::default(),
                    [root, root],
                )
                .unwrap();
            let second = module
                .add_binary_constant(
                    Type::Integer(32),
                    Opcode::Mul,
                    Default::default(),
                    [root, other],
                )
                .unwrap();
            let slot = module.value_operands(second).unwrap().nth(1).unwrap();
            if duplicate {
                module.link_use(other, slot);
            } else {
                module.clear_uses(other);
            }
            let cache = module.literal_constants.clone();
            let operands = module.operands.clone();
            let values: Vec<_> = module
                .values
                .iter()
                .map(|v| {
                    (
                        v.kind,
                        module.value_ref(v).constant().cloned(),
                        module.use_list(v.uses).to_vec(),
                    )
                })
                .collect();
            for cleanup in [false, true] {
                let result = if cleanup {
                    module.remove_dead_constant_users(root)
                } else {
                    module.erase_constants(&[spare, first, second])
                };
                assert_eq!(result, Err(IrError::BrokenLink));
                assert_eq!(module.literal_constants, cache);
                assert_eq!(module.operands, operands);
                assert_eq!(
                    module
                        .values
                        .iter()
                        .map(|v| (
                            v.kind,
                            module.value_ref(v).constant().cloned(),
                            module.use_list(v.uses).to_vec()
                        ))
                        .collect::<Vec<_>>(),
                    values
                );
            }
        }
    }
}
