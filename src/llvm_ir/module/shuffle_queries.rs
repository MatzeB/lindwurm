//! Typed shuffle-mask queries and shared operand validation.
use super::integer_folding::IntegerFolder;
use super::{
    Constant, IntegerConstantFold, IrError, Module, Opcode, OperandId, OperandOwner, Type, TypeRef,
    ValueId,
};
use num_traits::ToPrimitive;

/// One decoded mask lane. Indices use their unsigned i32 bit pattern.
/// The input vector's length determines whether an index is in range.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ShuffleMaskLane {
    Index(u32),
    Undef,
    Poison,
}

impl Module {
    /// Decode one lane without modifying the mask or its constant expressions.
    /// The mask must be a constant vector of i32. For scalable vectors, `lane`
    /// addresses the known minimum group; a splat describes every runtime lane.
    /// This checks only the requested lane, not input-vector bounds or other
    /// lanes. Unsupported/symbolic expressions and out-of-range lane numbers
    /// produce InvalidShuffleMask; non-vector/i32 types produce TypeMismatch.
    pub fn shuffle_mask_lane(&self, mask: ValueId, lane: u64) -> Result<ShuffleMaskLane, IrError> {
        self.shuffle_mask_lane_with_replacement(mask, lane, None, &mut IntegerFolder::new(self))
    }

    fn shuffle_mask_lane_with_replacement(
        &self,
        mask: ValueId,
        lane: u64,
        replacement: Option<(OperandId, ValueId)>,
        folder: &mut IntegerFolder<'_>,
    ) -> Result<ShuffleMaskLane, IrError> {
        let value = self.value(mask)?;
        let Type::Vector {
            count,
            scalable,
            element,
        } = &self.types[value.ty]
        else {
            return Err(IrError::TypeMismatch);
        };
        if *element != TypeRef::I32 {
            return Err(IrError::TypeMismatch);
        }
        if lane >= *count {
            return Err(IrError::InvalidShuffleMask);
        }
        let slot = match &value.constant {
            Some(Constant::ZeroInitializer) => return Ok(ShuffleMaskLane::Index(0)),
            Some(Constant::Undef) => return Ok(ShuffleMaskLane::Undef),
            Some(Constant::Poison) => return Ok(ShuffleMaskLane::Poison),
            Some(Constant::Splat(slot)) if *scalable => *slot,
            Some(Constant::Aggregate(elements)) if !scalable => *elements
                .get(usize::try_from(lane).map_err(|_| IrError::InvalidShuffleMask)?)
                .ok_or(IrError::InvalidShuffleMask)?,
            Some(
                Constant::Binary { .. }
                | Constant::Compare { .. }
                | Constant::Cast { .. }
                | Constant::VectorOperation {
                    opcode: Opcode::InsertElement | Opcode::ShuffleVector,
                    ..
                },
            ) => {
                return Self::decoded_shuffle_lane(folder.fold_lane(mask, lane)?);
            }
            _ => return Err(IrError::InvalidShuffleMask),
        };
        let child = if let Some((changed, value)) = replacement
            && changed == slot
        {
            value
        } else {
            self.operand(slot)?.value.ok_or(IrError::BrokenLink)?
        };
        if self.value(child)?.ty != TypeRef::I32 {
            return Err(IrError::TypeMismatch);
        }
        Self::decoded_shuffle_lane(folder.fold(child)?)
    }

    fn decoded_shuffle_lane(folded: IntegerConstantFold) -> Result<ShuffleMaskLane, IrError> {
        match folded {
            IntegerConstantFold::Value(integer) => integer
                .to_bigint()
                .to_i32()
                .map(|index| ShuffleMaskLane::Index(index as u32))
                .ok_or(IrError::InvalidShuffleMask),
            IntegerConstantFold::Undef => Ok(ShuffleMaskLane::Undef),
            IntegerConstantFold::Poison => Ok(ShuffleMaskLane::Poison),
            IntegerConstantFold::Unevaluated => Err(IrError::InvalidShuffleMask),
        }
    }

    pub(super) fn check_shuffle_mask(&self, mask: ValueId, source: &Type) -> Result<(), IrError> {
        self.check_shuffle_mask_with_replacement(mask, source, None)
    }

    pub(super) fn check_shuffle_mask_users_with_replacement(
        &self,
        mask: ValueId,
        slot: OperandId,
        value: ValueId,
    ) -> Result<(), IrError> {
        for &use_slot in self.value(mask)?.uses() {
            let use_operand = self.operand(use_slot)?;
            if use_operand.index != 2 {
                continue;
            }
            let source = match use_operand.owner {
                OperandOwner::Instruction(user)
                    if self.instruction(user)?.opcode == Opcode::ShuffleVector =>
                {
                    self.instruction(user)?.operands()[0]
                }
                OperandOwner::Constant(user) => {
                    let Some(Constant::VectorOperation {
                        opcode: Opcode::ShuffleVector,
                        operands,
                    }) = self.value(user)?.constant.as_ref()
                    else {
                        continue;
                    };
                    operands[0]
                }
                _ => continue,
            };
            if let Some(source) = self.operand(source)?.value {
                self.check_shuffle_mask_with_replacement(
                    mask,
                    self.value_type(source)?,
                    Some((slot, value)),
                )?;
            }
        }
        Ok(())
    }

    fn check_shuffle_mask_with_replacement(
        &self,
        mask: ValueId,
        source: &Type,
        replacement: Option<(OperandId, ValueId)>,
    ) -> Result<(), IrError> {
        let Type::Vector {
            count, scalable, ..
        } = source
        else {
            return Err(IrError::TypeMismatch);
        };
        let value = self.value(mask)?;
        if !matches!(self.types[value.ty], Type::Vector { scalable: mask_scalable, element, .. }
            if mask_scalable == *scalable && element == TypeRef::I32)
        {
            return Err(IrError::TypeMismatch);
        }
        match value.constant.as_ref() {
            Some(Constant::ZeroInitializer | Constant::Undef | Constant::Poison) => Ok(()),
            Some(
                Constant::Splat(_)
                | Constant::Binary { .. }
                | Constant::Compare { .. }
                | Constant::Cast { .. }
                | Constant::VectorOperation {
                    opcode: Opcode::ShuffleVector,
                    ..
                },
            ) if *scalable => {
                let mut folder = IntegerFolder::new(self);
                if !folder.uniform_vector_expression(mask)? {
                    return Err(IrError::InvalidShuffleMask);
                }
                match self.shuffle_mask_lane_with_replacement(mask, 0, replacement, &mut folder)? {
                    ShuffleMaskLane::Index(0)
                    | ShuffleMaskLane::Undef
                    | ShuffleMaskLane::Poison => Ok(()),
                    ShuffleMaskLane::Index(_) => Err(IrError::InvalidShuffleMask),
                }
            }
            Some(
                Constant::Aggregate(_)
                | Constant::Binary { .. }
                | Constant::Compare { .. }
                | Constant::Cast { .. }
                | Constant::VectorOperation {
                    opcode: Opcode::InsertElement | Opcode::ShuffleVector,
                    ..
                },
            ) if !scalable => {
                let Type::Vector { count: lanes, .. } = self.types[value.ty] else {
                    unreachable!()
                };
                let limit = count.checked_mul(2).ok_or(IrError::InvalidShuffleMask)?;
                let mut folder = IntegerFolder::new(self);
                for lane in 0..lanes {
                    if let ShuffleMaskLane::Index(index) = self.shuffle_mask_lane_with_replacement(
                        mask,
                        lane,
                        replacement,
                        &mut folder,
                    )? && u64::from(index) >= limit
                    {
                        return Err(IrError::InvalidShuffleMask);
                    }
                }
                Ok(())
            }
            _ => Err(IrError::InvalidShuffleMask),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::llvm_ir::InstructionData;

    #[test]
    fn final_verification_checks_actual_instruction_and_constant_mask_consumers() {
        for (constant_user, scalable) in
            [(false, false), (false, true), (true, false), (true, true)]
        {
            let mut module = Module::new();
            let ty = Type::Vector {
                count: 2,
                scalable,
                element: TypeRef::I32,
            };
            let source = module
                .add_constant_value(ty.clone(), Constant::Undef)
                .unwrap();
            let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
            let bad = module
                .add_integer_constant(Type::Integer(32), if scalable { 1 } else { 4 })
                .unwrap();
            let mask = if scalable {
                module.add_splat_constant(ty.clone(), zero).unwrap()
            } else {
                module
                    .add_aggregate_constant(ty.clone(), vec![zero, zero])
                    .unwrap()
            };
            if constant_user {
                module
                    .add_vector_operation_constant(
                        ty.clone(),
                        Opcode::ShuffleVector,
                        vec![source, source, mask],
                    )
                    .unwrap();
            } else {
                let f = module.add_function("f");
                let block = module.append_block(f, None).unwrap();
                let ty = module.intern(ty);
                module
                    .append_instruction_with_operands(
                        block,
                        Opcode::ShuffleVector,
                        Some((ty, None)),
                        InstructionData::Plain,
                        &[source, source, mask],
                    )
                    .unwrap();
                module
                    .append_instruction_with_operands(
                        block,
                        Opcode::Ret,
                        None,
                        InstructionData::Plain,
                        &[],
                    )
                    .unwrap();
            }
            module.verify().unwrap();
            let slot = module
                .value(mask)
                .unwrap()
                .constant
                .as_ref()
                .unwrap()
                .operands()[0];
            // Bypass mutation checks while preserving reciprocal links. The
            // verifier must diagnose the installed mask at its actual consumer.
            module.values[zero.slot()].uses.retain(|&use_| use_ != slot);
            module.operands[slot.slot()].as_mut().unwrap().value = Some(bad);
            module.values[bad.slot()].uses.push(slot);
            module.verify_links().unwrap();
            assert_eq!(module.verify(), Err(IrError::InvalidShuffleMask));
        }
    }
}
