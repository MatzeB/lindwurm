//! Nonmutating scalar pointer identity walks for transformations and analyses.
use super::*;

#[derive(Clone, Copy, PartialEq, Eq)]
enum StripKind {
    Casts,
    CastsAndAliases,
    SameRepresentation,
    InBounds,
    InBoundsConstantIndices,
}

impl Module {
    /// Strip scalar pointer bitcasts, address-space casts, all-zero GEPs and
    /// calls' returned arguments. Stops at aliases, nonzero/dynamic GEPs,
    /// integer-pointer conversions, PHIs and other operations. Nonpointers
    /// return themselves. No offsets, provenance or dereferenceability are
    /// inferred; crossing address spaces need not preserve representation.
    /// Unfilled traversed links are BrokenLink. Cycles stop at the first
    /// repeated value. Handles, names, links and use-list hints are unchanged.
    pub fn strip_pointer_casts(&self, value: ValueId) -> Result<ValueId, IrError> {
        self.strip_pointer_casts_impl(value, StripKind::Casts)
    }

    /// Like strip_pointer_casts, also following aliases regardless of linkage.
    /// IFuncs remain endpoints: their resolver is not the runtime target.
    /// This is an identity walk, not proof that an alias is noninterposable.
    pub fn strip_pointer_casts_and_aliases(&self, value: ValueId) -> Result<ValueId, IrError> {
        self.strip_pointer_casts_impl(value, StripKind::CastsAndAliases)
    }

    /// Like strip_pointer_casts, retaining address-space casts so the pointer
    /// representation is preserved. Aliases remain endpoints.
    pub fn strip_pointer_casts_same_representation(
        &self,
        value: ValueId,
    ) -> Result<ValueId, IrError> {
        self.strip_pointer_casts_impl(value, StripKind::SameRepresentation)
    }

    /// Find a base by stripping pointer casts, inbounds GEPs (including dynamic
    /// offsets), and calls' returned arguments. Unlike strip_pointer_casts,
    /// even a zero-index GEP stops the walk unless it is inbounds. Aliases,
    /// PHIs, selects and integer-pointer conversions remain endpoints. This
    /// does not prove equal addresses, object identity or dereferenceability.
    /// Cycles, handles and required unfilled links follow strip_pointer_casts.
    pub fn strip_inbounds_offsets(&self, value: ValueId) -> Result<ValueId, IrError> {
        self.strip_pointer_casts_impl(value, StripKind::InBounds)
    }

    /// Like strip_inbounds_offsets, requiring concrete integer constant GEP
    /// indices. Undef, poison, symbolic integers and SSA indices stop the walk.
    /// Native foldable integer expressions count as concrete constants.
    pub fn strip_inbounds_constant_offsets(&self, value: ValueId) -> Result<ValueId, IrError> {
        self.strip_pointer_casts_impl(value, StripKind::InBoundsConstantIndices)
    }

    fn strip_pointer_casts_impl(
        &self,
        value: ValueId,
        kind: StripKind,
    ) -> Result<ValueId, IrError> {
        self.strip_pointer_casts_with_view(value, kind, StorageContractView::default())
    }

    pub(super) fn strip_inbounds_offsets_with_view(
        &self,
        value: ValueId,
        view: StorageContractView<'_>,
    ) -> Result<ValueId, IrError> {
        self.strip_pointer_casts_with_view(value, StripKind::InBounds, view)
    }

    fn strip_pointer_casts_with_view(
        &self,
        mut value: ValueId,
        kind: StripKind,
        view: StorageContractView<'_>,
    ) -> Result<ValueId, IrError> {
        let mut seen = HashSet::default();
        loop {
            let data = self.value(value)?;
            if !matches!(
                self.attribute_type(&self.types[data.ty])?,
                Some(Type::Pointer { .. })
            ) || !seen.insert(value)
            {
                return Ok(value);
            }
            let next = match data.kind {
                ValueKind::IndirectSymbol(id) if kind == StripKind::CastsAndAliases => {
                    let symbol = self.indirect_symbol(id)?;
                    if symbol.kind != IndirectSymbolKind::Alias {
                        return Ok(value);
                    }
                    self.linked_pointer_input(symbol.target)?
                }
                ValueKind::Constant => match data.constant.as_ref().ok_or(IrError::BrokenLink)? {
                    Constant::Cast { opcode, operand } if strip_cast(*opcode, kind) => {
                        view.input(self, *operand)?.ok_or(IrError::BrokenLink)?
                    }
                    Constant::GetElementPtr {
                        properties,
                        operands,
                    } => {
                        let (&base, indices) = operands.split_first().ok_or(IrError::BrokenLink)?;
                        if !self.strip_gep_indices(indices, Some(properties.inbounds), kind)? {
                            return Ok(value);
                        }
                        view.input(self, base)?.ok_or(IrError::BrokenLink)?
                    }
                    _ => return Ok(value),
                },
                ValueKind::Instruction(id) => {
                    let instruction = self.instruction(id)?;
                    if strip_cast(instruction.opcode, kind) {
                        let &[input] = instruction.operands() else {
                            return Err(IrError::InvalidOperandCount);
                        };
                        view.input(self, input)?.ok_or(IrError::BrokenLink)?
                    } else if instruction.opcode == Opcode::GetElementPtr {
                        let operands = instruction.gep_operands().ok_or(IrError::BrokenLink)?;
                        if !self.strip_gep_indices(
                            operands.indices,
                            view.gep(self, id)?.map(|properties| properties.inbounds),
                            kind,
                        )? {
                            return Ok(value);
                        }
                        view.input(self, operands.base)?
                            .ok_or(IrError::BrokenLink)?
                    } else if matches!(
                        instruction.opcode,
                        Opcode::Call | Opcode::Invoke | Opcode::CallBr
                    ) {
                        let Some(argument) = view.returned_argument(self, id)? else {
                            return Ok(value);
                        };
                        argument
                    } else {
                        return Ok(value);
                    }
                }
                _ => return Ok(value),
            };
            value = next;
        }
    }

    fn linked_pointer_input(&self, slot: OperandId) -> Result<ValueId, IrError> {
        self.operand(slot)?.value.ok_or(IrError::BrokenLink)
    }

    fn pointer_indices_are_zero(&self, indices: &[OperandId]) -> Result<bool, IrError> {
        for &slot in indices {
            let value = self.linked_pointer_input(slot)?;
            if self.value(value)?.kind != ValueKind::Constant
                || self.constant_is_null_value(value)? != Some(true)
            {
                return Ok(false);
            }
        }
        Ok(true)
    }

    fn strip_gep_indices(
        &self,
        indices: &[OperandId],
        inbounds: Option<bool>,
        kind: StripKind,
    ) -> Result<bool, IrError> {
        match kind {
            StripKind::InBounds => inbounds.ok_or(IrError::BrokenLink),
            StripKind::InBoundsConstantIndices => {
                if !inbounds.ok_or(IrError::BrokenLink)? {
                    return Ok(false);
                }
                for &slot in indices {
                    let value = self.linked_pointer_input(slot)?;
                    let bound = self.value(value)?;
                    if bound.kind != ValueKind::Constant
                        || !matches!(
                            self.attribute_type(&self.types[bound.ty])?,
                            Some(Type::Integer(_) | Type::Byte(_))
                        )
                        || !matches!(
                            self.fold_integer_constant(value)?,
                            IntegerConstantFold::Value(_)
                        )
                    {
                        return Ok(false);
                    }
                }
                Ok(true)
            }
            _ => self.pointer_indices_are_zero(indices),
        }
    }
}

fn strip_cast(opcode: Opcode, kind: StripKind) -> bool {
    opcode == Opcode::BitCast
        || opcode == Opcode::AddrSpaceCast && kind != StripKind::SameRepresentation
}
