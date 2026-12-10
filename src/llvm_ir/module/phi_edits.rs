//! Replacement of a PHI's complete incoming list against its final state.
use super::*;

impl Module {
    /// Replace a PHI's ordered (value, predecessor) pairs atomically.
    /// Result, flags, metadata, and instruction position stay unchanged;
    /// operand slots survive by position, with extra slots added or retired.
    /// Repeated predecessors must have the same incoming value. Types and
    /// function scopes are checked, including self/forward values.
    ///
    /// Empty lists are allowed for construction and predecessor-free blocks.
    /// CFG edge multiplicity, placement, and dominance still require repair
    /// by the caller before module verification. Failure preserves all state;
    /// identical input retains use ordering and formatting hints too.
    pub fn set_phi_incomings(
        &mut self,
        phi: InstructionId,
        incoming: &[(ValueId, BlockId)],
    ) -> Result<(), IrError> {
        let instruction = self.instruction(phi)?;
        if instruction.opcode != Opcode::Phi {
            return Err(IrError::UnsupportedOpcode);
        }
        let function = self.block(instruction.parent)?.parent;
        let result = instruction.result.ok_or(IrError::TypeMismatch)?;
        let ty = self.value_type(result)?;
        let mut predecessors = HashMap::default();
        let mut values = Vec::new();
        for &(value, predecessor) in incoming {
            if self.value_type(value)? != ty {
                return Err(IrError::TypeMismatch);
            }
            let block = self.block(predecessor)?;
            if block.parent != function
                || self
                    .value_function(value)?
                    .is_some_and(|owner| owner != function)
            {
                return Err(IrError::CrossFunction);
            }
            if let Some(previous) = predecessors.insert(predecessor, value)
                && !self.same_value(previous, value)?
            {
                return Err(IrError::InvalidPhi);
            }
            values.extend([value, block.value]);
        }
        let data = instruction.data.clone();
        self.replace_instruction_state(phi, Opcode::Phi, data, &values, false)?;
        Ok(())
    }
}
