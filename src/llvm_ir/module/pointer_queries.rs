//! Nonmutating scalar pointer identity walks for transformations and analyses.
use super::*;

#[derive(Clone, Copy, PartialEq, Eq)]
enum StripKind {
    Casts,
    CastsAndAliases,
    SameRepresentation,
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

    fn strip_pointer_casts_impl(
        &self,
        mut value: ValueId,
        kind: StripKind,
    ) -> Result<ValueId, IrError> {
        let mut seen = HashSet::new();
        loop {
            let data = self.value(value)?;
            if !matches!(self.attribute_type(&data.ty)?, Some(Type::Pointer { .. }))
                || !seen.insert(value)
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
                        self.linked_pointer_input(*operand)?
                    }
                    Constant::GetElementPtr { operands, .. } => {
                        let (&base, indices) = operands.split_first().ok_or(IrError::BrokenLink)?;
                        if !self.pointer_indices_are_zero(indices)? {
                            return Ok(value);
                        }
                        self.linked_pointer_input(base)?
                    }
                    _ => return Ok(value),
                },
                ValueKind::Instruction(id) => {
                    let instruction = self.instruction(id)?;
                    if strip_cast(instruction.opcode, kind) {
                        let &[input] = instruction.operands() else {
                            return Err(IrError::InvalidOperandCount);
                        };
                        self.linked_pointer_input(input)?
                    } else if instruction.opcode == Opcode::GetElementPtr {
                        let operands = instruction.gep_operands().ok_or(IrError::BrokenLink)?;
                        if !self.pointer_indices_are_zero(operands.indices)? {
                            return Ok(value);
                        }
                        self.linked_pointer_input(operands.base)?
                    } else if matches!(
                        instruction.opcode,
                        Opcode::Call | Opcode::Invoke | Opcode::CallBr
                    ) {
                        let Some(argument) = self.call_returned_argument(id)? else {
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
}

fn strip_cast(opcode: Opcode, kind: StripKind) -> bool {
    opcode == Opcode::BitCast
        || opcode == Opcode::AddrSpaceCast && kind != StripKind::SameRepresentation
}
