//! Native instruction emission and placement for general LSR expansion.
//! The expression-DAG scheduler is a separate layer; this emitter owns the
//! exclusive module borrow so its CFG/dominance snapshot cannot go stale.
use crate::llvm_analysis::recurrence::MinMaxKind;
use crate::llvm_ir::{
    BlockId, CastProperties, Constant, DataLayout, FastMathFlags, FunctionId, GepProperties,
    IcmpPredicate, IcmpProperties, InstructionData, InstructionId, IntegerFlags, IrError,
    LayoutError, Module, Opcode, Type, TypeQueryError, ValueId, ValueKind,
};
use num_bigint::BigInt;
use num_traits::ToPrimitive;
use std::cell::Cell;
use std::collections::{HashMap, HashSet};
mod placement;
use placement::Placement;
mod chain_definedness;
mod expressions;
mod reuse;
mod scheduler;
mod tested;
pub use reuse::ExpansionInputs;
pub use scheduler::{
    ApplicationError, ApplicationPlan, ApplicationReport, ChainExpansionError, ChainExpansionPlan,
    ChainExpansionReport, ExpansionOptions, ExpressionExpander,
};

/// Stability excludes independent undef choices, but can retain common poison.
/// Callers must separately preserve poison dependencies before borrowing it.
pub(super) fn stable_value_for_congruence(
    module: &Module,
    value: ValueId,
) -> Result<bool, ExpansionError> {
    chain_definedness::stable(module, value)
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ExpansionError {
    Recurrence(crate::llvm_analysis::recurrence::RecurrenceError),
    Ir(IrError),
    Type(TypeQueryError),
    Layout(LayoutError),
    UnsupportedType(Type),
    InvalidAnchor(InstructionId),
    UnavailableValue {
        value: ValueId,
        before: InstructionId,
    },
    NonCanonicalLoop(BlockId),
    NonIntegralPointer(Type),
    PointerIndexWidth {
        address_space: u32,
        pointer_bits: u64,
        index_bits: u64,
    },
    InvalidConversion {
        from: Box<Type>,
        to: Box<Type>,
    },
}
impl From<crate::llvm_analysis::recurrence::RecurrenceError> for ExpansionError {
    fn from(e: crate::llvm_analysis::recurrence::RecurrenceError) -> Self {
        Self::Recurrence(e)
    }
}
impl From<IrError> for ExpansionError {
    fn from(e: IrError) -> Self {
        Self::Ir(e)
    }
}
impl From<LayoutError> for ExpansionError {
    fn from(e: LayoutError) -> Self {
        Self::Layout(e)
    }
}
impl From<TypeQueryError> for ExpansionError {
    fn from(e: TypeQueryError) -> Self {
        Self::Type(e)
    }
}
impl std::fmt::Display for ExpansionError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for ExpansionError {}
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum IncrementDirection {
    Add,
    Subtract,
}
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct RecurrenceRequest {
    pub header: BlockId,
    pub ty: Type,
    pub start: ValueId,
    pub step: ValueId,
    pub direction: IncrementDirection,
    pub increment_before: Option<InstructionId>,
}
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct EmittedCounter {
    phi: InstructionId,
    increment: InstructionId,
    step: ValueId,
    ty: Type,
    direction: IncrementDirection,
}
impl EmittedCounter {
    pub fn phi(&self) -> InstructionId {
        self.phi
    }
    pub fn increment(&self) -> InstructionId {
        self.increment
    }
}
thread_local! {
    /// Blocks numbered from here on were created by the running pipeline.
    static ORIGINAL_BLOCKS: std::cell::Cell<usize> = const { std::cell::Cell::new(usize::MAX) };
}

/// Marks the blocks existing now as the function's original ones until the
/// guard is dropped.
pub(crate) struct OriginalBlocks(usize);
impl OriginalBlocks {
    pub(crate) fn mark(module: &Module, function: FunctionId) -> Result<Self, IrError> {
        let mut limit = 0;
        for &block in module.function(function)?.blocks() {
            limit = limit.max(block.creation_index() + 1);
        }
        Ok(Self(ORIGINAL_BLOCKS.with(|cell| cell.replace(limit))))
    }
}
impl Drop for OriginalBlocks {
    fn drop(&mut self) {
        ORIGINAL_BLOCKS.with(|cell| cell.set(self.0));
    }
}

/// Emits plain wrapping scalar instructions, with constant folding and inverse
/// constant-offset cancellation. Binary operations scan six earlier instructions;
/// casts share dominating plain casts and hoist when operands are available.
/// Errors roll back newly inserted instructions/uses; interned constants may
/// remain. No CFG edges or existing instruction operands are changed.
pub struct InstructionEmitter<'m, 'l> {
    module: &'m mut Module,
    layout: &'l DataLayout,
    placement: Placement,
    inserted: Vec<InstructionId>,
    counters: HashMap<RecurrenceRequest, EmittedCounter>,
    /// Emit at the requested point itself, as Python does for a counter's
    /// update: no hoisting, reuse of nearby instructions or folding.
    exact: bool,
    /// Emit at the requested point rather than hoisting, but still reuse
    /// nearby instructions.
    no_hoist: bool,
    /// The name of the next binary instruction, where the site decides it (`lsr.iv.next`).
    name_override: Option<&'static str>,
}
impl<'m, 'l> InstructionEmitter<'m, 'l> {
    pub fn new(
        module: &'m mut Module,
        function: FunctionId,
        layout: &'l DataLayout,
    ) -> Result<Self, ExpansionError> {
        let placement = Placement::new(module, function)?;
        Ok(Self {
            module,
            layout,
            placement,
            inserted: Vec::new(),
            counters: HashMap::new(),
            exact: false,
            no_hoist: false,
            name_override: None,
        })
    }
    pub fn module(&self) -> &Module {
        self.module
    }
    pub fn integer_constant(
        &mut self,
        bits: u32,
        value: impl Into<BigInt>,
    ) -> Result<ValueId, ExpansionError> {
        Ok(self
            .module
            .add_integer_constant(Type::Integer(bits), value.into())?)
    }
    pub fn null_pointer(&mut self, ty: Type) -> Result<ValueId, ExpansionError> {
        Ok(self.module.add_constant_value(ty, Constant::Null)?)
    }
    pub fn inserted(&self) -> &[InstructionId] {
        &self.inserted
    }
    pub fn function(&self) -> FunctionId {
        self.placement.function
    }
    pub fn into_inserted(self) -> Vec<InstructionId> {
        self.inserted
    }
    fn atomic<T>(
        &mut self,
        work: impl FnOnce(&mut Self) -> Result<T, ExpansionError>,
    ) -> Result<T, ExpansionError> {
        let mark = self.inserted.len();
        match work(self) {
            Ok(value) => Ok(value),
            Err(error) => {
                self.rollback(mark)?;
                Err(error)
            }
        }
    }
    fn rollback(&mut self, mark: usize) -> Result<(), ExpansionError> {
        let erased: HashSet<_> = self.inserted[mark..].iter().copied().collect();
        self.module.erase_instructions(&self.inserted[mark..])?;
        self.inserted.truncate(mark);
        self.counters
            .retain(|_, c| !erased.contains(&c.phi) && !erased.contains(&c.increment));
        Ok(())
    }
    fn bits(&self, ty: &Type) -> Result<u32, ExpansionError> {
        match self.module.resolve_type(ty)? {
            Type::Integer(bits) | Type::Byte(bits) => Ok(*bits),
            Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
                u32::try_from(self.layout.pointer_size_bits(*address_space)?)
                    .map_err(|_| ExpansionError::UnsupportedType(ty.clone()))
            }
            _ => Err(ExpansionError::UnsupportedType(ty.clone())),
        }
    }
    fn pointer(&self, ty: &Type) -> Result<Option<u32>, ExpansionError> {
        Ok(match self.module.resolve_type(ty)? {
            Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
                Some(*address_space)
            }
            _ => None,
        })
    }
    fn integer(&self, value: ValueId) -> Result<Option<BigInt>, ExpansionError> {
        Ok(match &self.module.value(value)?.constant {
            Some(Constant::Integer(number)) => Some(number.to_bigint()),
            Some(Constant::Bool(value)) => Some(BigInt::from(u8::from(*value))),
            _ => None,
        })
    }
    fn available(&self, value: ValueId, before: InstructionId) -> Result<(), ExpansionError> {
        if self.placement.available(self.module, value, before)? {
            Ok(())
        } else {
            Err(ExpansionError::UnavailableValue { value, before })
        }
    }
    fn emit(
        &mut self,
        opcode: Opcode,
        ty: Type,
        data: InstructionData,
        values: &[ValueId],
        before: InstructionId,
        name: &str,
    ) -> Result<ValueId, ExpansionError> {
        self.placement
            .anchor(self.module, before, opcode == Opcode::Phi)?;
        let instruction = self.module.insert_instruction_with_operands_before(
            before,
            opcode,
            Some((ty, Some(name.into()))),
            data,
            values,
        )?;
        self.inserted.push(instruction);
        Ok(self
            .module
            .instruction(instruction)?
            .result
            .ok_or(IrError::BrokenLink)?)
    }
    fn operands(
        &self,
        before: InstructionId,
        values: &[ValueId],
    ) -> Result<InstructionId, ExpansionError> {
        self.placement.anchor(self.module, before, false)?;
        for &value in values {
            self.available(value, before)?;
        }
        if self.exact || self.no_hoist {
            return Ok(before);
        }
        self.placement.hoisted(self.module, before, values)
    }
    pub fn binary(
        &mut self,
        opcode: Opcode,
        lhs: ValueId,
        rhs: ValueId,
        before: InstructionId,
    ) -> Result<ValueId, ExpansionError> {
        self.atomic(|e| e.binary_inner(opcode, lhs, rhs, before))
    }
    fn binary_inner(
        &mut self,
        opcode: Opcode,
        lhs: ValueId,
        rhs: ValueId,
        before: InstructionId,
    ) -> Result<ValueId, ExpansionError> {
        let override_name = self.name_override.take();
        if !matches!(
            opcode,
            Opcode::Add | Opcode::Sub | Opcode::Mul | Opcode::Shl | Opcode::LShr | Opcode::UDiv
        ) {
            return Err(IrError::UnsupportedOpcode.into());
        }
        let mut at = self.operands(before, &[lhs, rhs])?;
        // Unlike wrapping arithmetic, division by zero is immediate UB. A
        // conditional use cannot speculate a possibly-zero divisor outward.
        if opcode == Opcode::UDiv && self.integer(rhs)?.is_none_or(|n| n == BigInt::from(0)) {
            at = before;
        }
        let ty = self.module.value(lhs)?.ty.clone();
        if self.module.resolve_type(&ty)?
            != self.module.resolve_type(&self.module.value(rhs)?.ty)?
            || self.pointer(&ty)?.is_some()
        {
            return Err(IrError::TypeMismatch.into());
        }
        self.bits(&ty)?;
        if let (Some(a), Some(b)) = (self.integer(lhs)?, self.integer(rhs)?) {
            let bits = self.bits(&ty)?;
            let mask = (BigInt::from(1) << bits) - 1;
            let ua = &a & &mask;
            let ub = &b & &mask;
            let folded = match opcode {
                Opcode::Add => Some(a + b),
                Opcode::Sub => Some(a - b),
                Opcode::Mul => Some(a * b),
                Opcode::Shl if ub < BigInt::from(bits) => Some(ua << ub.to_usize().unwrap()),
                Opcode::LShr if ub < BigInt::from(bits) => Some(ua >> ub.to_usize().unwrap()),
                Opcode::UDiv if ub != BigInt::from(0) => Some(ua / ub),
                _ => None,
            };
            return Ok(if let Some(value) = folded {
                self.module.add_integer_constant(ty, value)?
            } else {
                self.module.add_constant_value(ty, Constant::Poison)?
            });
        }
        if !self.exact
            && matches!(opcode, Opcode::Add | Opcode::Sub)
            && self.integer(rhs)?.is_some_and(|n| {
                let bits = self.bits(&ty).unwrap_or(64);
                (n & ((BigInt::from(1) << bits) - 1)) == BigInt::from(0)
            })
        {
            return Ok(lhs);
        }
        if !self.exact {
            if !self.no_hoist {
                if let Some(value) = self.cancel_offsets(opcode, lhs, rhs)? {
                    return Ok(value);
                }
                if let Some(value) = self.reusable_binary(opcode, lhs, rhs, &ty, at)? {
                    return Ok(value);
                }
            }
            if let Some(value) = self.scan(before, opcode, lhs, rhs)? {
                return Ok(value);
            }
        }
        let name = override_name.unwrap_or(match opcode {
            Opcode::Add => "lsr.add",
            Opcode::Sub if self.integer(lhs)?.is_some_and(|n| n == BigInt::from(0)) => "lsr.neg",
            Opcode::Sub => "lsr.sub",
            Opcode::Mul => "lsr.mul",
            Opcode::Shl => "lsr.shl",
            _ => "lsr.udiv",
        });
        self.emit(
            opcode,
            ty,
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            &[lhs, rhs],
            at,
            name,
        )
    }
    // Cancel only plain scalar constant offsets; a source promise must not
    // disappear merely because the requested new operation is unflagged.
    fn cancel_offsets(
        &self,
        opcode: Opcode,
        lhs: ValueId,
        rhs: ValueId,
    ) -> Result<Option<ValueId>, ExpansionError> {
        if !matches!(opcode, Opcode::Add | Opcode::Sub) {
            return Ok(None);
        }
        let Some(outer) = self.integer(rhs)? else {
            return Ok(None);
        };
        let ValueKind::Instruction(id) = self.module.value(lhs)?.kind else {
            return Ok(None);
        };
        let instruction = self.module.instruction(id)?;
        if !matches!(instruction.opcode, Opcode::Add | Opcode::Sub)
            || !reuse::plain_properties(instruction)
            || instruction.operands().len() != 2
        {
            return Ok(None);
        }
        let base = self
            .module
            .operand(instruction.operands()[0])?
            .value
            .ok_or(IrError::BrokenLink)?;
        let offset = self
            .module
            .operand(instruction.operands()[1])?
            .value
            .ok_or(IrError::BrokenLink)?;
        let Some(inner) = self.integer(offset)? else {
            return Ok(None);
        };
        let delta = (if instruction.opcode == Opcode::Sub {
            -inner
        } else {
            inner
        }) + (if opcode == Opcode::Sub { -outer } else { outer });
        let bits = self.bits(&self.module.value(lhs)?.ty)?;
        let mask = (BigInt::from(1) << bits) - 1;
        Ok(((delta & mask) == BigInt::from(0)).then_some(base))
    }
    fn reusable_binary(
        &self,
        opcode: Opcode,
        lhs: ValueId,
        rhs: ValueId,
        ty: &Type,
        before: InstructionId,
    ) -> Result<Option<ValueId>, ExpansionError> {
        let Type::Integer(bits) = *self.module.resolve_type(ty)? else {
            return Ok(None);
        };
        if !chain_definedness::stable(self.module, lhs)?
            || !chain_definedness::stable(self.module, rhs)?
        {
            return Ok(None);
        }
        let mask = (BigInt::from(1) << bits) - 1;
        let equal = |a: ValueId, b: ValueId| -> Result<bool, ExpansionError> {
            if a == b {
                return Ok(true);
            }
            Ok(match (self.integer(a)?, self.integer(b)?) {
                (Some(a), Some(b)) => (a & &mask) == (b & &mask),
                _ => false,
            })
        };
        // Both-constant requests were folded above. Start with the operand
        // whose identity cannot differ merely through literal spelling.
        let root = if self.integer(lhs)?.is_some() {
            rhs
        } else {
            lhs
        };
        let mut candidates = Vec::new();
        for &slot in self.module.value(root)?.uses() {
            let crate::llvm_ir::OperandOwner::Instruction(id) = self.module.operand(slot)?.owner
            else {
                continue;
            };
            let inst = self.module.instruction(id)?;
            if inst.opcode != opcode
                || inst.operands().len() != 2
                || inst.integer_flags() != Some(IntegerFlags::default())
                || !inst.metadata().is_empty()
            {
                continue;
            }
            let (Some(a), Some(b)) = (
                self.module.operand(inst.operands()[0])?.value,
                self.module.operand(inst.operands()[1])?.value,
            ) else {
                continue;
            };
            if equal(a, lhs)? && equal(b, rhs)? {
                candidates.push(id);
            }
        }
        // Check the chosen emission point, including any hoisting, rather
        // than relying on availability only at a later original request.
        self.first_available(candidates, ty, before)
    }
    fn first_available(
        &self,
        candidates: Vec<InstructionId>,
        ty: &Type,
        before: InstructionId,
    ) -> Result<Option<ValueId>, ExpansionError> {
        let mut ordered = Vec::new();
        for id in candidates {
            let instruction = self.module.instruction(id)?;
            let Some(result) = instruction.result else {
                continue;
            };
            if self.module.block(instruction.parent)?.parent != self.function()
                || &self.module.value(result)?.ty != ty
                || !self.placement.available(self.module, result, before)?
            {
                continue;
            }
            let block = self
                .module
                .function(self.function())?
                .blocks()
                .iter()
                .position(|&b| b == instruction.parent)
                .ok_or(IrError::BrokenLink)?;
            let position = self
                .module
                .block(instruction.parent)?
                .instructions()
                .iter()
                .position(|&i| i == id)
                .ok_or(IrError::BrokenLink)?;
            ordered.push((block, position, result));
        }
        ordered.sort_unstable_by_key(|&(block, position, _)| (block, position));
        Ok(ordered.first().map(|&(_, _, result)| result))
    }
    fn scan_cast(
        &self,
        before: InstructionId,
        opcode: Opcode,
        value: ValueId,
        ty: &Type,
    ) -> Result<Option<ValueId>, ExpansionError> {
        let block = self.module.instruction(before)?.parent;
        let instructions = self.module.block(block)?.instructions();
        let index = instructions
            .iter()
            .position(|&id| id == before)
            .ok_or(IrError::BrokenLink)?;
        for &candidate in instructions[index.saturating_sub(6)..index].iter().rev() {
            let instruction = self.module.instruction(candidate)?;
            if instruction.opcode == opcode
                && instruction.operands().len() == 1
                && reuse::plain_properties(instruction)
                && self.module.operand(instruction.operands()[0])?.value == Some(value)
                && instruction
                    .result
                    .is_some_and(|result| self.module.value(result).is_ok_and(|v| &v.ty == ty))
            {
                return Ok(instruction.result);
            }
        }
        Ok(None)
    }
    fn scan(
        &self,
        before: InstructionId,
        opcode: Opcode,
        lhs: ValueId,
        rhs: ValueId,
    ) -> Result<Option<ValueId>, ExpansionError> {
        let block = self.module.instruction(before)?.parent;
        let instructions = self.module.block(block)?.instructions();
        let index = instructions
            .iter()
            .position(|&id| id == before)
            .ok_or(IrError::BrokenLink)?;
        for &candidate in instructions[index.saturating_sub(6)..index].iter().rev() {
            let instruction = self.module.instruction(candidate)?;
            if instruction.opcode != opcode || instruction.operands().len() != 2 {
                continue;
            }
            let flags_ok = if opcode == Opcode::GetElementPtr {
                instruction.gep_properties().is_some_and(|p| {
                    p.source_element_type == Type::Integer(8)
                        && !p.inbounds
                        && !p.nuw
                        && !p.nusw
                        && p.inrange.is_none()
                })
            } else {
                instruction.integer_flags() == Some(IntegerFlags::default())
            };
            let first = self.module.operand(instruction.operands()[0])?.value;
            let second = self.module.operand(instruction.operands()[1])?.value;
            // An `add` or `mul` matches with its operands either way round.
            let commuted = matches!(opcode, Opcode::Add | Opcode::Mul)
                && first == Some(rhs)
                && second == Some(lhs);
            if flags_ok && ((first == Some(lhs) && second == Some(rhs)) || commuted) {
                return Ok(instruction.result);
            }
        }
        Ok(None)
    }
    pub fn cast(
        &mut self,
        opcode: Opcode,
        value: ValueId,
        ty: Type,
        before: InstructionId,
    ) -> Result<ValueId, ExpansionError> {
        self.atomic(|e| e.cast_inner(opcode, value, ty, before))
    }
    fn cast_inner(
        &mut self,
        opcode: Opcode,
        value: ValueId,
        ty: Type,
        before: InstructionId,
    ) -> Result<ValueId, ExpansionError> {
        if !matches!(
            opcode,
            Opcode::Trunc
                | Opcode::ZExt
                | Opcode::SExt
                | Opcode::PtrToInt
                | Opcode::IntToPtr
                | Opcode::BitCast
        ) {
            return Err(IrError::UnsupportedOpcode.into());
        }
        let at = self.operands(before, &[value])?;
        let from = self.module.value(value)?.ty.clone();
        if opcode == Opcode::PtrToInt
            && self
                .layout
                .is_non_integral_pointer_type(self.module.resolve_type(&from)?)
        {
            return Err(ExpansionError::NonIntegralPointer(from));
        }
        if opcode == Opcode::IntToPtr
            && self
                .layout
                .is_non_integral_pointer_type(self.module.resolve_type(&ty)?)
        {
            return Err(ExpansionError::NonIntegralPointer(ty));
        }
        // Delegate cast legality to the native constant/instruction validators.
        if let Some(number) = self.integer(value)?
            && matches!(opcode, Opcode::Trunc | Opcode::ZExt | Opcode::SExt)
        {
            if self.pointer(&ty)?.is_some() {
                return Err(ExpansionError::InvalidConversion {
                    from: Box::new(from),
                    to: Box::new(ty),
                });
            }
            let own = self.bits(&from)?;
            let destination = self.bits(&ty)?;
            if (opcode == Opcode::Trunc && own <= destination)
                || (opcode != Opcode::Trunc && own >= destination)
            {
                return Err(ExpansionError::InvalidConversion {
                    from: Box::new(from),
                    to: Box::new(ty),
                });
            }
            let modulus = BigInt::from(1) << own;
            let unsigned = number & (&modulus - 1);
            let number = if opcode == Opcode::SExt && unsigned >= (&modulus >> 1) {
                unsigned - modulus
            } else {
                unsigned
            };
            return Ok(self.module.add_integer_constant(ty, number)?);
        }
        // Python's `_cast`: out of the loops the operand allows, reusing an
        // identical cast among the six instructions just before.
        if let Some(result) = self.scan_cast(at, opcode, value, &ty)? {
            return Ok(result);
        }
        self.emit(
            opcode,
            ty,
            InstructionData::Cast(CastProperties {
                flags: Default::default(),
                fast_math: Default::default(),
            }),
            &[value],
            at,
            "lsr.cast",
        )
    }
    pub fn convert(
        &mut self,
        value: ValueId,
        ty: Type,
        before: InstructionId,
    ) -> Result<ValueId, ExpansionError> {
        self.atomic(|e| e.convert_inner(value, ty, before))
    }
    fn convert_inner(
        &mut self,
        mut value: ValueId,
        ty: Type,
        before: InstructionId,
    ) -> Result<ValueId, ExpansionError> {
        let ty = self.module.prepare_type(ty)?;
        self.operands(before, &[value])?;
        let from = self.module.value(value)?.ty.clone();
        if from == ty {
            return Ok(value);
        }
        if let Some(space) = self.pointer(&ty)? {
            if let Some(from_space) = self.pointer(&from)? {
                if from_space != space {
                    return Err(ExpansionError::InvalidConversion {
                        from: Box::new(from),
                        to: Box::new(ty),
                    });
                }
                return self.cast_inner(Opcode::BitCast, value, ty, before);
            }
            return self.cast_inner(Opcode::IntToPtr, value, ty, before);
        }
        if self.pointer(&from)?.is_some() {
            let bits = self.bits(&from)?;
            value = self.cast_inner(Opcode::PtrToInt, value, Type::Integer(bits), before)?;
        }
        let own = self.bits(&self.module.value(value)?.ty)?;
        let bits = self.bits(&ty)?;
        if own > bits {
            self.cast_inner(Opcode::Trunc, value, ty, before)
        } else if self.module.value(value)?.ty == ty {
            Ok(value)
        } else {
            Err(ExpansionError::InvalidConversion {
                from: Box::new(from),
                to: Box::new(ty),
            })
        }
    }
    pub fn byte_gep(
        &mut self,
        base: ValueId,
        offset: ValueId,
        before: InstructionId,
    ) -> Result<ValueId, ExpansionError> {
        self.atomic(|e| e.byte_gep_inner(base, offset, before))
    }
    fn byte_gep_inner(
        &mut self,
        base: ValueId,
        offset: ValueId,
        before: InstructionId,
    ) -> Result<ValueId, ExpansionError> {
        let mut at = self.operands(before, &[base, offset])?;
        let original = self.module.value(base)?.ty.clone();
        let space = self
            .pointer(&original)?
            .ok_or_else(|| ExpansionError::UnsupportedType(original.clone()))?;
        let offset_type = self.module.value(offset)?.ty.clone();
        if self.pointer(&offset_type)?.is_some() {
            return Err(IrError::TypeMismatch.into());
        }
        self.bits(&offset_type)?;
        let byte_type = if matches!(
            self.module.resolve_type(&original)?,
            Type::TypedPointer { .. }
        ) {
            Type::TypedPointer {
                pointee: Box::new(Type::Integer(8)),
                address_space: space,
            }
        } else {
            original.clone()
        };
        let base = self.convert_inner(base, byte_type.clone(), at)?;
        at = self.operands(at, &[base, offset])?;
        let scanned = if self.exact {
            None
        } else {
            self.scan(at, Opcode::GetElementPtr, base, offset)?
        };
        let result = if let Some(value) = scanned {
            value
        } else {
            self.emit(
                Opcode::GetElementPtr,
                byte_type,
                InstructionData::GetElementPtr(Some(GepProperties {
                    source_element_type: Type::Integer(8),
                    inbounds: false,
                    nusw: false,
                    nuw: false,
                    inrange: None,
                    ptr_add: true,
                })),
                &[base, offset],
                at,
                "scevgep",
            )?
        };
        self.convert_inner(result, original, at)
    }
    pub fn min_max(
        &mut self,
        kind: MinMaxKind,
        values: &[ValueId],
        before: InstructionId,
    ) -> Result<ValueId, ExpansionError> {
        self.atomic(|e| e.min_max_inner(kind, values, before))
    }
    fn min_max_inner(
        &mut self,
        kind: MinMaxKind,
        values: &[ValueId],
        before: InstructionId,
    ) -> Result<ValueId, ExpansionError> {
        let Some(&last) = values.last() else {
            return Err(IrError::InvalidOperandCount.into());
        };
        self.operands(before, values)?;
        let ty = self.module.value(last)?.ty.clone();
        if self.pointer(&ty)?.is_some() {
            return Err(ExpansionError::UnsupportedType(ty));
        }
        self.bits(&ty)?;
        for &value in values {
            if self.module.value(value)?.ty != ty {
                return Err(IrError::TypeMismatch.into());
            }
        }
        let predicate = match kind {
            MinMaxKind::SMax => IcmpPredicate::Sgt,
            MinMaxKind::UMax => IcmpPredicate::Ugt,
            MinMaxKind::SMin => IcmpPredicate::Slt,
            MinMaxKind::UMin => IcmpPredicate::Ult,
        };
        let name = match kind {
            MinMaxKind::SMax => "smax",
            MinMaxKind::UMax => "umax",
            MinMaxKind::SMin => "smin",
            MinMaxKind::UMin => "umin",
        };
        let mut total = last;
        for &value in values[..values.len() - 1].iter().rev() {
            let at = self.operands(before, &[total, value])?;
            let compare = self.emit(
                Opcode::ICmp,
                Type::Integer(1),
                InstructionData::IntegerCompare(Some(IcmpProperties {
                    predicate,
                    samesign: false,
                })),
                &[total, value],
                at,
                name,
            )?;
            total = self.emit(
                Opcode::Select,
                ty.clone(),
                InstructionData::Select(FastMathFlags::default()),
                &[compare, total, value],
                at,
                name,
            )?;
        }
        Ok(total)
    }
    pub fn recurrence(
        &mut self,
        request: RecurrenceRequest,
    ) -> Result<EmittedCounter, ExpansionError> {
        self.atomic(|e| e.recurrence_inner(request))
    }
    fn recurrence_inner(
        &mut self,
        request: RecurrenceRequest,
    ) -> Result<EmittedCounter, ExpansionError> {
        let request = RecurrenceRequest {
            ty: self.module.prepare_type(request.ty)?,
            ..request
        };
        if self.module.block(request.header)?.parent != self.placement.function {
            return Err(IrError::CrossFunction.into());
        }
        let loop_ = self
            .placement
            .loops
            .get(&request.header)
            .ok_or(ExpansionError::NonCanonicalLoop(request.header))?;
        let (Some(predecessor), Some(latch)) = (loop_.entry, loop_.latch) else {
            return Err(ExpansionError::NonCanonicalLoop(request.header));
        };
        let before = request
            .increment_before
            .unwrap_or(self.placement.terminator(self.module, latch)?);
        if !loop_
            .members
            .contains(&self.module.instruction(before)?.parent)
        {
            return Err(ExpansionError::InvalidAnchor(before));
        }
        let entry = self.placement.terminator(self.module, predecessor)?;
        self.placement.anchor(self.module, before, false)?;
        self.available(request.start, entry)?;
        self.available(request.step, before)?;
        if let Some(counter) = self.counters.get(&request) {
            return Ok(counter.clone());
        }
        let pointer = self.pointer(&request.ty)?.is_some();
        if pointer && request.direction == IncrementDirection::Subtract {
            return Err(IrError::UnsupportedOpcode.into());
        }
        let bits = self.bits(&request.ty)?;
        let start = self.convert_inner(request.start, request.ty.clone(), entry)?;
        let step = if pointer {
            let ty = self.module.value(request.step)?.ty.clone();
            if self.pointer(&ty)?.is_some() {
                return Err(IrError::TypeMismatch.into());
            }
            self.bits(&ty)?;
            request.step
        } else {
            self.convert_inner(request.step, Type::Integer(bits), before)?
        };
        let first = *self
            .module
            .block(request.header)?
            .instructions()
            .first()
            .ok_or(IrError::BrokenLink)?;
        let phi_value = self.emit(
            Opcode::Phi,
            request.ty.clone(),
            InstructionData::Phi(FastMathFlags::default()),
            &[],
            first,
            "lsr.iv",
        )?;
        let ValueKind::Instruction(phi) = self.module.value(phi_value)?.kind else {
            unreachable!()
        };
        self.exact = true;
        let increment_value = if pointer {
            self.byte_gep_inner(phi_value, step, before)
        } else {
            self.name_override = Some("lsr.iv.next");
            self.binary_inner(
                if request.direction == IncrementDirection::Subtract {
                    Opcode::Sub
                } else {
                    Opcode::Add
                },
                phi_value,
                step,
                before,
            )
        };
        self.exact = false;
        let increment_value = increment_value?;
        let ValueKind::Instruction(increment) = self.module.value(increment_value)?.kind else {
            return Err(IrError::InvalidInstructionData.into());
        };
        // A user-specified update point must supply every latch backedge.
        self.available(
            increment_value,
            self.placement.terminator(self.module, latch)?,
        )?;
        // Python reads the header's predecessors in use order, which lists the
        // backedge before the preheader that loop preparation added.
        let mut predecessors = self.placement.loops[&request.header].predecessors.clone();
        // Blocks the pipeline created come after the original ones.
        let original = ORIGINAL_BLOCKS.with(Cell::get);
        predecessors.sort_by_key(|&predecessor| {
            (
                predecessor.creation_index() >= original,
                predecessor != latch,
            )
        });
        for predecessor in predecessors {
            self.module.append_phi_incoming(
                phi,
                if predecessor == latch {
                    increment_value
                } else {
                    start
                },
                predecessor,
            )?;
        }
        let counter = EmittedCounter {
            phi,
            increment,
            step,
            ty: request.ty.clone(),
            direction: request.direction,
        };
        self.counters.insert(request, counter.clone());
        Ok(counter)
    }
    pub fn counter_value(
        &mut self,
        counter: &EmittedCounter,
        before: InstructionId,
        post_increment: bool,
    ) -> Result<ValueId, ExpansionError> {
        self.atomic(|e| {
            e.placement.anchor(e.module, before, false)?;
            let value = e
                .module
                .instruction(counter.phi)?
                .result
                .ok_or(IrError::BrokenLink)?;
            if !post_increment {
                e.available(value, before)?;
                return Ok(value);
            }
            let increment = e
                .module
                .instruction(counter.increment)?
                .result
                .ok_or(IrError::BrokenLink)?;
            if e.placement.available(e.module, increment, before)? {
                return Ok(increment);
            }
            e.available(value, before)?;
            e.available(counter.step, before)?;
            if e.pointer(&counter.ty)?.is_some() {
                e.byte_gep_inner(value, counter.step, before)
            } else {
                e.name_override = Some("lsr.iv.next");
                e.binary_inner(
                    if counter.direction == IncrementDirection::Subtract {
                        Opcode::Sub
                    } else {
                        Opcode::Add
                    },
                    value,
                    counter.step,
                    before,
                )
            }
        })
    }
}
