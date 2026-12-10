//! Python's `_arithmetic`, `_product` and `_quotient`.
use super::*;

impl LoopRecurrences<'_> {
    /// Whether an instruction is Python's `PtrAdd`: the byte GEP of one index as wide as the
    /// pointer that GEP lowering makes.
    fn is_ptr_add(&self, id: InstructionId) -> Result<bool, RecurrenceError> {
        let instruction = self.expressions.module.instruction(id)?;
        if instruction.opcode != Opcode::GetElementPtr
            || instruction.operands().len() != 2
            || !instruction.gep_properties().is_some_and(|properties| {
                properties.source_element_type == crate::llvm_ir::TypeRef::I8
            })
        {
            return Ok(false);
        }
        let base = self.operand(id, 0)?;
        let space = match self
            .expressions
            .module
            .resolve_type(self.expressions.module.value_type(base)?)?
        {
            Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
                *address_space
            }
            _ => return Ok(false),
        };
        Ok(self.expressions.layout.index_size_bits(space)?
            == self.expressions.layout.pointer_size_bits(space)?)
    }
    /// Python's `_arithmetic`: add, sub, mul, shl, disjoint or, the complement and PtrAdd,
    /// possibly extended: extending distributes over them where the flags rule out wrapping.
    pub(super) fn arithmetic(
        &mut self,
        header: BlockId,
        value: ValueId,
        id: InstructionId,
        extension: Option<Extension>,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let instruction = self.expressions.module.instruction(id)?;
        let opcode = instruction.opcode;
        let flags = instruction.integer_flags().unwrap_or_default();
        let ptr_add = self.is_ptr_add(id)?;
        let ty = match extension {
            None => self.expressions.module.value_type(value)?.clone(),
            Some(extension) => Type::Integer(extension.bits),
        };
        if let Some(extension) = extension {
            let flag = if extension.signed {
                flags.nsw
            } else {
                flags.nuw
            };
            if !flag || opcode == Opcode::Or || ptr_add {
                return Ok(None);
            }
        }
        if ptr_add {
            let base = self.describe_key(header, self.operand(id, 0)?, None)?;
            let offset = self.describe_key(header, self.operand(id, 1)?, None)?;
            let (Some(base), Some(offset)) = (base, offset) else {
                return Ok(None);
            };
            if offset.start.bits != base.start.bits || offset.base.is_some() {
                return Ok(None);
            }
            return self.combine(ty, &base, &offset, 1);
        }
        if matches!(opcode, Opcode::Add | Opcode::Sub) || opcode == Opcode::Or && flags.disjoint {
            let lhs = self.describe_key(header, self.operand(id, 0)?, extension)?;
            let rhs = self.describe_key(header, self.operand(id, 1)?, extension)?;
            let (Some(lhs), Some(rhs)) = (lhs, rhs) else {
                return Ok(None);
            };
            let factor = if opcode == Opcode::Sub { -1 } else { 1 };
            return self.combine(ty, &lhs, &rhs, factor);
        }
        // All ones, as LLVM's `isAllOnes()`: -1 in every width, `true` for `i1`.
        if opcode == Opcode::Xor
            && self.constant_integer(self.operand(id, 1)?)? == Some(BigInt::from(-1))
        {
            // ~x is -1 - x, and commutes with sign extension.
            if extension.is_some_and(|extension| !extension.signed) {
                return Ok(None);
            }
            let operand = self.describe_key(header, self.operand(id, 0)?, extension)?;
            let Some(operand) = operand.filter(|operand| operand.base.is_none()) else {
                return Ok(None);
            };
            let bits = operand.start.bits;
            let minus_one = self.constant_expression(ty.clone(), bits, -1)?;
            return self.combine(ty, &minus_one, &operand, -1);
        }
        if extension.is_none() && matches!(opcode, Opcode::UDiv | Opcode::LShr | Opcode::And) {
            return self.quotient(header, value, id);
        }
        if matches!(opcode, Opcode::Mul | Opcode::Shl) {
            let (mut lhs, mut rhs) = (self.operand(id, 0)?, self.operand(id, 1)?);
            if opcode == Opcode::Mul && self.constant_int(lhs)?.is_some() {
                std::mem::swap(&mut lhs, &mut rhs);
            }
            let constant = self.constant_int(rhs)?;
            if opcode == Opcode::Mul && constant.is_none() {
                return self.product(header, ty, lhs, rhs, extension);
            }
            let Some(constant) = constant else {
                return Ok(None);
            };
            let own_bits = self.expressions.value_bits(value)?.expect("an integer");
            let factor = if opcode == Opcode::Shl {
                if constant < BigInt::zero() || constant >= BigInt::from(own_bits) {
                    return Ok(None);
                }
                BigInt::from(1) << constant.to_u32().expect("a small shift")
            } else if extension.is_none_or(|extension| extension.signed) {
                // The signed value of the width (Python's `wrap`): `i1 true` is -1.
                self.constant_integer(rhs)?.expect("a constant")
            } else {
                RecurrenceExpressions::unsigned(constant, own_bits)
            };
            let Some(operand) = self.describe_key(header, lhs, extension)? else {
                return Ok(None);
            };
            return Ok(Some(Expression {
                ty,
                start: self.expressions.scale(&operand.start, factor.clone())?,
                step: self.expressions.scale(&operand.step, factor)?,
                base: None,
            }));
        }
        Ok(None)
    }
    /// Python's `_product`: `lhs * rhs` where at most one of them varies in the loop, the
    /// recurrence taking the invariant into its start and step.
    fn product(
        &mut self,
        header: BlockId,
        ty: Type,
        lhs: ValueId,
        rhs: ValueId,
        extension: Option<Extension>,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let a = self.describe_key(header, lhs, extension)?;
        let b = self.describe_key(header, rhs, extension)?;
        let (Some(mut a), Some(mut b)) = (a, b) else {
            return Ok(None);
        };
        if a.base.is_some() || b.base.is_some() {
            return Ok(None);
        }
        if !a.has_zero_step() {
            std::mem::swap(&mut a, &mut b);
        }
        if !a.has_zero_step() {
            return Ok(None);
        }
        if !b.has_zero_step() && self.linear_varies(header, &a.start)? {
            // A recurrence times a value that varies is none.
            return Ok(None);
        }
        let start = self.expressions.multiply(&b.start, &a.start)?;
        let step = self.expressions.multiply(&b.step, &a.start)?;
        Ok(Some(Expression {
            ty,
            start,
            step,
            base: None,
        }))
    }
    /// Python's `_quotient`: `udiv`/`lshr` by a constant and `and` with a run of ones, of
    /// invariants, as SCEV has them.
    fn quotient(
        &mut self,
        header: BlockId,
        value: ValueId,
        id: InstructionId,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let Some(constant) = self.constant_int(self.operand(id, 1)?)? else {
            return Ok(None);
        };
        let operand = self.describe(header, self.operand(id, 0)?)?;
        let Some(operand) =
            operand.filter(|operand| operand.has_zero_step() && operand.base.is_none())
        else {
            return Ok(None);
        };
        let ty = self.expressions.module.value_type(value)?.clone();
        let bits = operand.start.bits;
        let start = match self.opcode(id)? {
            Opcode::UDiv => self.expressions.unsigned_divide(&operand.start, constant)?,
            Opcode::LShr => self
                .expressions
                .logical_shift_right(&operand.start, constant)?,
            _ => self.expressions.mask_contiguous(&operand.start, constant)?,
        };
        let Some(start) = start else {
            return Ok(None);
        };
        if start == operand.start {
            // A division by one or an all-ones mask is the operand itself.
            return Ok(Some(operand));
        }
        Ok(Some(Expression {
            ty,
            start,
            step: self.expressions.constant(bits, 0)?,
            base: None,
        }))
    }
}
