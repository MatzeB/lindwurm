//! Selective constant-DAG remapping through the ordinary typed builders.
use super::*;

impl Module {
    /// Return constant roots with mapped values substituted throughout their
    /// constant-expression graphs. Globals/functions/aliases are leaves, not
    /// invitations to rewrite their definitions. Blockaddress function and block
    /// inputs participate in the map. Explicit substitutions stop traversal and
    /// apply once, including identity substitutions, chains and swaps.
    ///
    /// Every mapping entry must have matching types, even if unused. Identical
    /// duplicates are accepted; conflicting ones fail. Roots and their results
    /// must be constants (including global symbols). Local values are valid map
    /// entries only where the rebuilt constant permits them, e.g. block labels.
    /// Unchanged nodes retain identity; changed nodes use structural interning.
    /// Source graphs, users and names are unchanged. Errors restore new arenas,
    /// exact pre-existing use lists and use-order hints. No-op maps preserve all
    /// state. No source parsing, constant folding or publication is implicit.
    pub fn clone_constants_with_values(
        &mut self,
        roots: &[ValueId],
        mapping: &[(ValueId, ValueId)],
    ) -> Result<Vec<ValueId>, IrError> {
        let mut mapped = HashMap::default();
        for &(old, new) in mapping {
            if self.value(old)?.ty != self.value(new)?.ty {
                return Err(IrError::TypeMismatch);
            }
            if mapped.insert(old, new).is_some_and(|prior| prior != new) {
                return Err(IrError::ConflictingValueMapping);
            }
        }
        for &root in roots {
            self.check_constant_input(root)?;
            self.check_constant_input(mapped.get(&root).copied().unwrap_or(root))?;
        }
        // Explicit stack keeps deeply nested expressions off the Rust call stack.
        // Gray nodes detect cycles; black nodes and terminal symbols are shared.
        let mut states = HashMap::default();
        let mut plans = vec![];
        for &root in roots {
            let mut pending = vec![(root, false)];
            while let Some((id, finish)) = pending.pop() {
                if mapped.contains_key(&id) {
                    continue;
                }
                if finish {
                    states.insert(id, true);
                    let constant = self.value(id)?.constant.as_ref().unwrap();
                    let inputs = constant
                        .operands()
                        .iter()
                        .map(|&slot| self.operand(slot)?.value.ok_or(IrError::BrokenLink))
                        .collect::<Result<Vec<_>, _>>()?;
                    plans.push((id, inputs));
                    continue;
                }
                match states.get(&id) {
                    Some(true) => continue,
                    Some(false) => return Err(IrError::InvalidConstant),
                    None => {}
                }
                let value = self.value(id)?;
                if value.kind != ValueKind::Constant {
                    // Labels are legal only within blockaddresses; the source
                    // slot check and rebuilt constant enforce that distinction.
                    if !matches!(value.kind, ValueKind::Block(_)) {
                        self.check_constant_input(id)?;
                    }
                    states.insert(id, true);
                    continue;
                }
                let constant = value.constant.as_ref().ok_or(IrError::InvalidConstant)?;
                states.insert(id, false);
                pending.push((id, true));
                for (index, &slot) in constant.operands().iter().enumerate().rev() {
                    let operand = self.operand(slot)?;
                    let input = operand.value.ok_or(IrError::BrokenLink)?;
                    if operand.owner != OperandOwner::Constant(id)
                        || operand.index != index
                        || self
                            .value(input)?
                            .uses()
                            .iter()
                            .filter(|&&use_| use_ == slot)
                            .count()
                            != 1
                    {
                        return Err(IrError::BrokenLink);
                    }
                    self.check_operand_assignment(slot, input)?;
                    pending.push((input, false));
                }
            }
        }
        let counts = (self.values.len(), self.operands.len());
        let hints: Vec<_> = self
            .use_list_orders
            .iter()
            .map(|hint| hint.discarded)
            .collect();
        let mut uses = HashMap::default();
        let result: Result<Vec<ValueId>, IrError> = (|| {
            for (original, inputs) in plans {
                let remapped: Vec<_> = inputs
                    .iter()
                    .map(|input| mapped.get(input).copied().unwrap_or(*input))
                    .collect();
                if inputs == remapped {
                    continue;
                }
                // Rebuilders may find an existing interned expression outside
                // the source graph. Snapshot its uses if a later parent uses it.
                for &input in &remapped {
                    if input.slot() < counts.0 {
                        uses.entry(input)
                            .or_insert_with(|| self.values[input.slot()].uses.clone());
                    }
                }
                let new = self.rebuild_constant(original, &remapped)?;
                mapped.insert(original, new);
            }
            roots
                .iter()
                .map(|root| {
                    let result = mapped.get(root).copied().unwrap_or(*root);
                    self.check_constant_input(result)?;
                    Ok(result)
                })
                .collect()
        })();
        if result.is_err() {
            self.values.truncate(counts.0);
            self.operands.truncate(counts.1);
            for (value, prior) in uses {
                self.values[value.slot()].uses = prior;
            }
            for (hint, prior) in self.use_list_orders.iter_mut().zip(hints) {
                hint.discarded = prior;
            }
        }
        result
    }
}
