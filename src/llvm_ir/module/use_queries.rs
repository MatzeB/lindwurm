//! Traversal snapshots and selective replacement of linked value uses.
use super::*;

/// One linked use at the time of a query. Repeated operands of one owner are
/// distinct uses. This owned record is a snapshot; inspect its operand handle
/// again after mutations rather than assuming the link is still current.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ValueUse {
    pub operand: OperandId,
    pub value: ValueId,
    pub owner: OperandOwner,
    pub index: usize,
}

impl Module {
    fn linked_value_use(&self, value: ValueId, id: OperandId) -> Result<ValueUse, IrError> {
        let operand = self.operand(id)?;
        if operand.value != Some(value) {
            return Err(IrError::BrokenLink);
        }
        Ok(ValueUse {
            operand: id,
            value,
            owner: operand.owner,
            index: operand.index,
        })
    }

    /// Snapshot uses in reverse-use-list order, including constant, metadata,
    /// debug, and symbol-property users as well as instruction operands.
    pub fn value_uses(&self, value: ValueId) -> Result<Vec<ValueUse>, IrError> {
        self.value(value)?
            .uses()
            .iter()
            .map(|&id| self.linked_value_use(value, id))
            .collect()
    }

    /// Distinct immediate users, preserving their first reverse-use occurrence.
    /// A user consuming a value twice appears once; no transitive traversal is
    /// performed. Metadata and debug users retain their own owner tags.
    pub fn value_users(&self, value: ValueId) -> Result<Vec<OperandOwner>, IrError> {
        let mut seen = HashSet::default();
        let mut users = Vec::new();
        for &id in self.value(value)?.uses() {
            let owner = self.linked_value_use(value, id)?.owner;
            if seen.insert(owner) {
                users.push(owner);
            }
        }
        Ok(users)
    }

    /// Replace selected uses against their final state, returning their count.
    /// The predicate sees the unchanged module and each original use once, in
    /// reverse-use-list order. Validation failure restores all links, use-list
    /// order, and formatting hints through the ordinary operand transaction.
    /// Types must match even if no uses are selected. Replacing a value with
    /// itself returns zero without invoking the predicate. CFG/SSA repair still
    /// belongs to the caller, as with replace_all_uses and set_operands.
    pub fn replace_uses_where(
        &mut self,
        old: ValueId,
        new: ValueId,
        mut predicate: impl FnMut(&Module, &ValueUse) -> bool,
    ) -> Result<usize, IrError> {
        if self.value(old)?.ty != self.value(new)?.ty {
            return Err(IrError::TypeMismatch);
        }
        if old == new {
            return Ok(0);
        }
        let mut assignments = Vec::new();
        for &id in self.value(old)?.uses() {
            let use_ = self.linked_value_use(old, id)?;
            if predicate(self, &use_) {
                assignments.push((id, new));
            }
        }
        self.set_operands(&assignments)?;
        Ok(assignments.len())
    }
}
