//! Poison-generating instruction promises, independently of source spelling.
use super::*;

fn poison_metadata(kind: &MetadataName) -> bool {
    matches!(kind.as_bytes(), b"range" | b"nonnull" | b"align")
}

fn ub_implying_attribute(attribute: &Attribute) -> bool {
    matches!(
        attribute.kind(),
        Some(
            AttributeKind::NoUndef
                | AttributeKind::Dereferenceable
                | AttributeKind::DereferenceableOrNull
        )
    )
}

impl<'a> InstructionRef<'a> {
    /// Whether an attachment can produce poison from otherwise defined inputs.
    /// Matches LLVM's range, nonnull and align metadata classification; this
    /// does not inspect call attributes or immediate-UB metadata such as noundef.
    pub fn has_poison_generating_metadata(self) -> bool {
        self.instruction
            .metadata
            .iter()
            .any(|entry| poison_metadata(&entry.kind))
    }

    pub fn has_poison_generating_flags_or_metadata(self) -> bool {
        self.has_poison_generating_flags() || self.has_poison_generating_metadata()
    }

    /// Whether explicit instruction flags can produce poison from non-poison
    /// inputs. Includes integer/cast/GEP promises and fast-math nnan/ninf.
    /// Does not infer intrinsic argument semantics or inspect attributes,
    /// metadata, or operands. Unfinished optional properties contribute none.
    pub fn has_poison_generating_flags(self) -> bool {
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
    /// Detach range, nonnull and align metadata, preserving all other
    /// attachments, shared nodes and their operand links. Does not remove flags,
    /// call attributes or immediate-UB metadata. Returns whether anything changed.
    pub fn drop_poison_generating_metadata(&mut self, id: InstructionId) -> Result<bool, IrError> {
        if !self.instruction(id)?.has_poison_generating_metadata() {
            return Ok(false);
        }
        self.instructions[id.slot()]
            .as_mut()
            .unwrap()
            .metadata
            .retain(|entry| !poison_metadata(&entry.kind));
        self.discard_use_list_orders();
        Ok(true)
    }

    /// Weaken both poison-generating flags and metadata. This does not prove
    /// speculation safety or remove immediate UB, including call contracts.
    pub fn drop_poison_generating_flags_and_metadata(
        &mut self,
        id: InstructionId,
    ) -> Result<bool, IrError> {
        let flags = self.drop_poison_generating_flags(id)?;
        let metadata = self.drop_poison_generating_metadata(id)?;
        Ok(flags || metadata)
    }

    /// Drop unknown nondebug attachments and explicit call-site parameter/return
    /// noundef, dereferenceable and dereferenceable_or_null attributes. Retain
    /// the supplied metadata kinds plus dbg and DIAssignID. Does not alter
    /// declarations, inherited contracts, function attributes, flags or bundles.
    /// The caller must justify retained metadata and instruction movement.
    /// Works on staged graphs; invalid handles fail before any mutation.
    pub fn drop_ub_implying_attributes_and_unknown_metadata(
        &mut self,
        id: InstructionId,
        known: &[MetadataName],
    ) -> Result<bool, IrError> {
        self.instruction(id)?;
        let instruction = self.instructions[id.slot()].as_mut().unwrap();
        let mut changed = false;
        instruction.metadata.retain(|entry| {
            let retain = matches!(entry.kind.as_bytes(), b"dbg" | b"DIAssignID")
                || known.contains(&entry.kind);
            changed |= !retain;
            retain
        });
        if let Some(properties) = self.payloads.call_mut(&instruction.data) {
            for attributes in std::iter::once(&mut properties.return_attributes)
                .chain(properties.argument_attributes.iter_mut())
            {
                attributes.retain(|attribute| {
                    let retain = !ub_implying_attribute(attribute);
                    changed |= !retain;
                    retain
                });
            }
        }
        if changed {
            self.discard_use_list_orders();
        }
        Ok(changed)
    }

    /// Drop UB-implying call-site attributes and metadata, retaining annotation,
    /// range, nonnull and align attachments as LLVM does, plus debug attachments.
    /// Poison-producing facts deliberately survive; this is distinct from
    /// drop_poison_generating_flags_and_metadata and is not a motion proof.
    pub fn drop_ub_implying_attributes_and_metadata(
        &mut self,
        id: InstructionId,
    ) -> Result<bool, IrError> {
        self.drop_ub_implying_attributes_and_unknown_metadata(
            id,
            &[
                "annotation".into(),
                "range".into(),
                "nonnull".into(),
                "align".into(),
            ],
        )
    }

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
        let mut data = self.instruction(id)?.data();
        match &mut data {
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
        let fast_math = match &mut data {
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
        self.set_instruction_data(id, data)?;
        debug_assert!(!self.instruction(id)?.has_poison_generating_flags());
        self.discard_use_list_orders();
        Ok(true)
    }
}
