//! Conservative inalloca call provenance and checks of affected pointer users.
use super::*;

/// A monotone cache, not part of the IR. Even a failed edit can set it, so
/// its state must not affect comparisons of the graph before and after rollback.
#[derive(Default)]
pub(super) struct InAllocaSeen(pub(super) bool);

impl std::fmt::Debug for InAllocaSeen {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("InAllocaSeen")
    }
}

impl Module {
    pub(super) fn check_inalloca_call(
        &self,
        id: InstructionId,
        view: StorageContractView<'_>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        if !instruction.opcode.is_call_like() {
            return Ok(());
        }
        let Some(properties) = view.call(self, id)? else {
            return if allow_pending {
                Ok(())
            } else {
                Err(IrError::InvalidCall)
            };
        };
        let Some(last) = properties.argument_types.len().checked_sub(1) else {
            return Ok(());
        };
        let callee = view.input(
            self,
            *instruction.operands().first().ok_or(IrError::InvalidCall)?,
        )?;
        if !view.call_attribute(self, properties, callee, last, AttributeKind::InAlloca)? {
            return Ok(());
        }
        // Inspect the actual marked argument. LLVM's verifier indexes the last
        // fixed parameter here, which underflows for a zero-fixed variadic call
        // and can check a different operand when the marked argument is variadic.
        let slot = *instruction
            .operands()
            .get(last + 1)
            .ok_or(IrError::InvalidCall)?;
        let Some(value) = view.input(self, slot)? else {
            return if allow_pending {
                Ok(())
            } else {
                Err(IrError::BrokenLink)
            };
        };
        let root = match self.strip_inbounds_offsets_with_view(value, view) {
            Ok(root) => root,
            Err(IrError::BrokenLink) if allow_pending => return Ok(()),
            Err(error) => return Err(error),
        };
        if let ValueKind::Instruction(alloca) = self.value(root)?.kind
            && self.instruction(alloca)?.opcode == Opcode::Alloca
        {
            match view.alloca(self, alloca)? {
                Some(properties) if properties.inalloca => {}
                None if allow_pending => {}
                _ => return Err(IrError::InvalidInAlloca),
            }
        }
        Ok(())
    }

    /// Check consumers reached through pointer-producing users. Forward walks
    /// decide which producers really transmit provenance; the reverse worklist
    /// is conservative and cycle-safe. Metadata/debug nodes are not traversed.
    pub(super) fn check_inalloca_users(
        &self,
        root: ValueId,
        view: StorageContractView<'_>,
    ) -> Result<(), IrError> {
        // StorageContractView::call_attribute can only find the marker on
        // a call argument or a callee parameter. Both go through prepare_attribute
        // before even a proposed edit is checked. Intrinsic resets also record
        // their generated parameters. Cloning and signature edits within this
        // module can only copy previously recorded markers.
        if !self.inalloca.0
            && !self.defer_type_binding
            && !self.defer_instruction_metadata_contracts
        {
            debug_assert_eq!(self.walk_inalloca_users(root, view), Ok(()));
            return Ok(());
        }
        self.walk_inalloca_users(root, view)
    }

    fn walk_inalloca_users(
        &self,
        root: ValueId,
        view: StorageContractView<'_>,
    ) -> Result<(), IrError> {
        let mut pending = vec![root];
        let mut seen = HashSet::default();
        let mut checked = HashSet::default();
        while let Some(value) = pending.pop() {
            if !seen.insert(value) {
                continue;
            }
            for slot in self.uses(value)? {
                match self.operand(slot)?.owner {
                    OperandOwner::Instruction(id) if checked.insert(id) => {
                        self.check_inalloca_call(id, view, true)?;
                        if let Some(result) = self.instruction(id)?.result
                            && self.is_storage_pointer(result)?
                        {
                            pending.push(result);
                        }
                    }
                    OperandOwner::Constant(value) if self.is_storage_pointer(value)? => {
                        pending.push(value)
                    }
                    _ => {}
                }
            }
        }
        Ok(())
    }

    pub(super) fn is_storage_pointer(&self, value: ValueId) -> Result<bool, IrError> {
        Ok(matches!(
            self.attribute_type(self.value_type(value)?)?,
            Some(Type::Pointer { .. } | Type::TypedPointer { .. })
        ))
    }
}
