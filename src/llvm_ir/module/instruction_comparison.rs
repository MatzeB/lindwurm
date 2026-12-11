//! Representation comparisons for native instructions, without text or names.
use super::*;

impl Module {
    /// Compare opcode, typed properties, result type/presence, operand count and
    /// operand types. Operand values, block placement, names and metadata are
    /// excluded. Types and property annotations use native identity/equality;
    /// this does not expand attribute groups or prove algebraic equivalence.
    ///
    /// This is an operation-shape query, not a substitution or CSE proof.
    /// Matching calls, allocations, loads and freezes can produce different
    /// values. Control, effects, dominance and metadata require separate checks.
    /// Filled operand slots are required when comparing matching shapes.
    pub fn instructions_have_same_operation(
        &self,
        left: InstructionId,
        right: InstructionId,
    ) -> Result<bool, IrError> {
        let left = self.instruction(left)?;
        let right = self.instruction(right)?;
        if left.opcode != right.opcode
            || !left.same_data(right)
            || left.operands().len() != right.operands().len()
        {
            return Ok(false);
        }
        let result_type = |instruction: InstructionRef<'_>| {
            instruction
                .result
                .map(|v| self.value(v).map(|v| &v.ty))
                .transpose()
        };
        if result_type(left)? != result_type(right)? {
            return Ok(false);
        }
        for (&a, &b) in left.operands().iter().zip(right.operands()) {
            let a = self.operand(a)?.value.ok_or(IrError::BrokenLink)?;
            let b = self.operand(b)?.value.ok_or(IrError::BrokenLink)?;
            if self.value(a)?.ty != self.value(b)?.ty {
                return Ok(false);
            }
        }
        Ok(true)
    }

    /// Compare an operation plus ordered operand value identities and all
    /// attachments except dbg. Attachment order, instruction/result names,
    /// result identity, placement and neighboring debug records are ignored.
    /// Metadata nodes retain identity: distinct or merely similar nodes do not
    /// match. Annotation and unknown metadata attachments are compared too.
    ///
    /// Commuted operands and reordered PHI pairs deliberately do not match.
    /// This is representation identity, not permission to merge executions:
    /// independently evaluated calls, loads, allocations or freezes can match.
    pub fn instructions_are_identical(
        &self,
        left: InstructionId,
        right: InstructionId,
    ) -> Result<bool, IrError> {
        if !self.instructions_have_same_operation(left, right)? {
            return Ok(false);
        }
        let left = self.instruction(left)?;
        let right = self.instruction(right)?;
        for (&a, &b) in left.operands().iter().zip(right.operands()) {
            if self.operand(a)?.value != self.operand(b)?.value {
                return Ok(false);
            }
        }
        Ok(metadata(left) == metadata(right))
    }
}

fn metadata(instruction: InstructionRef<'_>) -> HashMap<(&[u8], MetadataId), usize> {
    let mut entries = HashMap::default();
    for attachment in instruction
        .metadata()
        .iter()
        .filter(|m| m.kind.as_bytes() != b"dbg")
    {
        *entries
            .entry((attachment.kind.as_bytes(), attachment.node))
            .or_default() += 1;
    }
    entries
}
