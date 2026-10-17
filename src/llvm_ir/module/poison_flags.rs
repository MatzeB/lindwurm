//! Poison-generating instruction promises, independently of source spelling.
use super::*;

impl Instruction {
    /// Whether explicit instruction flags can produce poison from non-poison
    /// inputs. Includes integer/cast/GEP promises and fast-math nnan/ninf.
    /// Does not infer intrinsic argument semantics or inspect attributes,
    /// metadata, or operands. Unfinished optional properties contribute none.
    pub fn has_poison_generating_flags(&self) -> bool {
        let integer = self
            .integer_flags()
            .is_some_and(|flags| flags.nuw || flags.nsw || flags.exact || flags.disjoint);
        let cast = self
            .cast_flags()
            .is_some_and(|flags| flags.nuw || flags.nsw || flags.nneg || flags.nonnull);
        let gep = self
            .gep_properties()
            .is_some_and(|properties| properties.inbounds || properties.nusw || properties.nuw);
        integer
            || cast
            || gep
            || self
                .icmp_properties()
                .is_some_and(|properties| properties.samesign)
            || self
                .fast_math_flags()
                .is_some_and(|flags| flags.nnan || flags.ninf)
    }
}

impl Module {
    /// Remove explicit poison-generating instruction flags, returning whether
    /// anything changed. Result/operand identities, links, ordering, names and
    /// attachments survive. Other fast-math permissions survive. No-op/errors
    /// preserve all state; actual edits conservatively invalidate use-list hints.
    ///
    /// This weakens promises; it does not prove an instruction can be moved or
    /// speculated. Immediate UB (for example division by zero), operand poison,
    /// call attributes, metadata and intrinsic control arguments are unchanged.
    pub fn drop_poison_generating_flags(&mut self, id: InstructionId) -> Result<bool, IrError> {
        if !self.instruction(id)?.has_poison_generating_flags() {
            return Ok(false);
        }
        let instruction = self.instructions[id.slot].as_mut().unwrap();
        match &mut instruction.data {
            InstructionData::IntegerArithmetic(flags) => *flags = IntegerFlags::default(),
            InstructionData::Cast(properties) => properties.flags = CastFlags::default(),
            InstructionData::IntegerCompare(Some(properties)) => properties.samesign = false,
            InstructionData::GetElementPtr(Some(properties)) => {
                properties.inbounds = false;
                properties.nusw = false;
                properties.nuw = false;
            }
            _ => {}
        }
        let fast_math = match &mut instruction.data {
            InstructionData::FloatingArithmetic(flags)
            | InstructionData::Phi(flags)
            | InstructionData::Select(flags) => Some(flags),
            InstructionData::Cast(properties) => Some(&mut properties.fast_math),
            InstructionData::FloatingCompare(Some(properties)) => Some(&mut properties.flags),
            InstructionData::Call(Some(properties)) => Some(&mut properties.fast_math),
            _ => None,
        };
        if let Some(flags) = fast_math {
            flags.nnan = false;
            flags.ninf = false;
        }
        debug_assert!(!instruction.has_poison_generating_flags());
        self.discard_use_list_orders();
        Ok(true)
    }
}
