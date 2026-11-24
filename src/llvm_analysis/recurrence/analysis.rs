//! Iterative value description with provisional header-PHI evaluation.
use super::*;
use crate::llvm_ir::{
    AttributeKind, BlockId, Constant, FunctionId, IcmpPredicate, InstructionId,
    InstructionOperands, IntegerConstantFold, LoopInfo, Opcode, OperandId, ValueKind,
};
use num_traits::ToPrimitive;
use std::collections::HashSet;
mod extensions;
mod ranges;

/// `base + start + iteration * step`, modulo the scalar width. A pointer
/// base is separate from its integer offset. No termination/no-wrap is implied.
/// describe_any may retain opaque current-iteration terms in the start/step;
/// describe filters those out using has_variant_terms.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct Expression {
    pub ty: Type,
    pub start: Linear,
    pub step: Linear,
    pub base: Option<ValueId>,
}
impl Expression {
    /// No modeled progression; opaque terms may still vary within the loop.
    /// Use LoopRecurrences::is_loop_invariant for a proven invariant.
    pub fn has_zero_step(&self) -> bool {
        self.step.is_zero()
    }
    pub fn is_constant(&self) -> bool {
        self.base.is_none() && self.has_zero_step() && self.start.is_constant()
    }
}

/// Shared native expressions and per-loop caches. The immutable module borrow
/// makes cached graph descriptions valid until this analysis is consumed.
/// Unsupported arithmetic remains an opaque value; describe filters opaque
/// terms defined within the loop, while describe_any retains them explicitly.
pub struct LoopRecurrences<'m> {
    expressions: RecurrenceExpressions<'m>,
    loops: LoopInfo<'m>,
    cache: HashMap<(bool, Read), Option<Expression>>,
    range_guards: HashMap<BlockId, super::ranges::Guards>,
    range_counts: super::ranges::Counts,
    /// The loops whose backedge counts are being found, innermost request last, each as its
    /// place in the order of [`Self::loop_order`].
    ranges_preparing: Vec<(usize, usize)>,
    /// What the warm-up of a description described without the result being kept.
    warmed_unkept: HashSet<Read>,
}
/// The cached descriptions of a [`LoopRecurrences`], without its terms.
#[derive(Default)]
pub struct RecurrenceCaches {
    cache: HashMap<(bool, Read), Option<Expression>>,
    range_guards: HashMap<BlockId, super::ranges::Guards>,
    range_counts: super::ranges::Counts,
    warmed_unkept: HashSet<Read>,
}
/// A suspended [`LoopRecurrences`]: its terms and caches, with no borrow of the module.
pub struct RecurrenceState {
    data: ExpressionData,
    caches: RecurrenceCaches,
}
impl RecurrenceState {
    pub fn new(data: ExpressionData, caches: RecurrenceCaches) -> Self {
        Self { data, caches }
    }
}
/// What a value's poison depends on: an opaque term, or the stride of an
/// enclosing loop's recurrence (its start contributes its own inputs).
#[derive(Clone, PartialEq, Eq, Hash)]
enum PoisonInput {
    Term(TermId),
    Recurrence(BlockId, Linear),
}
impl<'m> LoopRecurrences<'m> {
    pub fn new(
        module: &'m Module,
        function: FunctionId,
        layout: &'m DataLayout,
    ) -> Result<Self, RecurrenceError> {
        Ok(Self {
            expressions: RecurrenceExpressions::new(module, layout),
            loops: module.loop_info(function)?,
            cache: HashMap::new(),
            range_guards: HashMap::new(),
            range_counts: HashMap::new(),
            ranges_preparing: Vec::new(),
            warmed_unkept: HashSet::new(),
        })
    }
    /// Take the analysis up again where [`Self::suspend`] left it: the terms and every cached
    /// description stay, as Python's `Recurrences` keeps them while the function changes under
    /// it. A description made before a change is not made again. The loops are those of the
    /// function as it is now.
    pub fn resume(
        module: &'m Module,
        function: FunctionId,
        layout: &'m DataLayout,
        state: RecurrenceState,
    ) -> Result<Self, RecurrenceError> {
        let mut expressions = RecurrenceExpressions::for_expansion(module, layout, state.data);
        expressions.ensure_function(function)?;
        Ok(Self {
            expressions,
            loops: module.loop_info(function)?,
            cache: state.caches.cache,
            range_guards: state.caches.range_guards,
            range_counts: state.caches.range_counts,
            ranges_preparing: Vec::new(),
            warmed_unkept: state.caches.warmed_unkept,
        })
    }
    /// Release the module so that it can change, keeping the terms and the caches.
    pub fn suspend(mut self) -> RecurrenceState {
        let caches = self.take_caches();
        RecurrenceState {
            data: self.expressions.into_data(),
            caches,
        }
    }
    /// The caches alone, for a caller that hands the terms on (`into_data`).
    pub fn take_caches(&mut self) -> RecurrenceCaches {
        RecurrenceCaches {
            cache: std::mem::take(&mut self.cache),
            range_guards: std::mem::take(&mut self.range_guards),
            range_counts: std::mem::take(&mut self.range_counts),
            warmed_unkept: std::mem::take(&mut self.warmed_unkept),
        }
    }
    /// The immutable graph underlying these descriptions.
    pub fn module(&self) -> &'m Module {
        self.expressions.module
    }
    pub fn function(&self) -> FunctionId {
        self.loops.function()
    }
    pub fn loop_info(&self) -> &LoopInfo<'m> {
        &self.loops
    }
    /// Extend the shared algebra without changing cached descriptions or IR.
    pub fn expressions_mut(&mut self) -> &mut RecurrenceExpressions<'m> {
        &mut self.expressions
    }
    pub fn expressions(&self) -> &RecurrenceExpressions<'m> {
        &self.expressions
    }
    pub fn into_data(self) -> ExpressionData {
        self.expressions.into_data()
    }
    fn check_header(&self, header: BlockId) -> Result<(), RecurrenceError> {
        if self.loops.loop_for_header(header)?.is_none() {
            return Err(RecurrenceError::InvalidLoop(header));
        }
        Ok(())
    }
    fn local(&self, header: BlockId, value: ValueId) -> Result<bool, RecurrenceError> {
        if self
            .expressions
            .module
            .value_function(value)?
            .is_some_and(|function| function != self.loops.function())
        {
            return Err(IrError::CrossFunction.into());
        }
        Ok(match self.expressions.module.value(value)?.kind {
            ValueKind::Instruction(id) => self
                .loops
                .loop_for_header(header)?
                .unwrap()
                .contains(self.expressions.module.instruction(id)?.parent),
            _ => false,
        })
    }
    fn linear_varies(&self, header: BlockId, form: &Linear) -> Result<bool, RecurrenceError> {
        self.expressions.check(form)?;
        let mut pending: Vec<_> = form.terms.iter().map(|(term, _)| *term).collect();
        let mut seen = HashSet::new();
        let mut varies = false;
        while let Some(term) = pending.pop() {
            if !seen.insert(term) {
                continue;
            }
            match self.expressions.term(term)? {
                Term::Value(value) if self.local(header, *value)? => varies = true,
                Term::Value(_) => {}
                Term::Recurrence { header: outer, .. } => {
                    if *outer == header
                        || !self
                            .loops
                            .loop_for_header(*outer)?
                            .unwrap()
                            .contains(header)
                    {
                        varies = true;
                    }
                }
                Term::MinMax { operands, .. } => {
                    for operand in operands {
                        pending.extend(operand.terms.iter().map(|(term, _)| *term));
                    }
                }
                Term::Quotient { numerator, .. } => {
                    pending.extend(numerator.terms.iter().map(|(term, _)| *term))
                }
                Term::Product { factors, .. } => {
                    for factor in factors {
                        match factor {
                            Factor::Term(term) => pending.push(*term),
                            Factor::Sum(value) => {
                                pending.extend(value.terms.iter().map(|(term, _)| *term))
                            }
                        }
                    }
                }
                Term::Extended { value, .. } => {
                    pending.extend(value.terms.iter().map(|(term, _)| *term))
                }
            }
        }
        Ok(varies)
    }
    /// Whether opaque terms depend on values defined within this loop.
    /// A modeled nonzero step alone does not count as such a term.
    pub fn has_variant_terms(
        &self,
        header: BlockId,
        expression: &Expression,
    ) -> Result<bool, RecurrenceError> {
        self.check_header(header)?;
        self.expressions.check(&expression.start)?;
        self.expressions.check(&expression.step)?;
        let base_varies = match expression.base {
            Some(base) => self.local(header, base)?,
            None => false,
        };
        let start_varies = self.linear_varies(header, &expression.start)?;
        let step_varies = self.linear_varies(header, &expression.step)?;
        Ok(base_varies || start_varies || step_varies)
    }
    /// True only when the step is zero and no opaque term varies in the loop.
    pub fn is_loop_invariant(
        &self,
        header: BlockId,
        expression: &Expression,
    ) -> Result<bool, RecurrenceError> {
        let variant = self.has_variant_terms(header, expression)?;
        Ok(expression.has_zero_step() && !variant)
    }
    /// Describe an integer/pointer value using loop-invariant terms. Unsupported
    /// loop-local values return None; describe_any retains their opaque terms.
    pub fn describe(
        &mut self,
        header: BlockId,
        value: ValueId,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let result = self.describe_any(header, value)?;
        match result {
            Some(result) if !self.has_variant_terms(header, &result)? => Ok(Some(result)),
            _ => Ok(None),
        }
    }
    fn opaque(&mut self, value: ValueId) -> Result<Option<Expression>, RecurrenceError> {
        let Some(bits) = self.expressions.value_bits(value)? else {
            return Ok(None);
        };
        let ty = self.expressions.module.value(value)?.ty.clone();
        let pointer = matches!(
            self.expressions.module.resolve_type(&ty)?,
            Type::Pointer { .. } | Type::TypedPointer { .. }
        );
        Ok(Some(Expression {
            ty,
            start: if pointer {
                self.expressions.constant(bits, 0)?
            } else {
                self.expressions.unknown(value)?.unwrap()
            },
            step: self.expressions.constant(bits, 0)?,
            base: pointer.then_some(value),
        }))
    }
    fn input(&self, slot: OperandId) -> Result<ValueId, RecurrenceError> {
        Ok(self
            .expressions
            .module
            .operand(slot)?
            .value
            .ok_or(IrError::BrokenLink)?)
    }
    fn constant_integer(&self, value: ValueId) -> Result<Option<BigInt>, RecurrenceError> {
        if self.expressions.module.value(value)?.kind != ValueKind::Constant
            || !matches!(
                self.expressions
                    .module
                    .resolve_type(&self.expressions.module.value(value)?.ty)?,
                Type::Integer(_) | Type::Byte(_)
            )
        {
            return Ok(None);
        }
        Ok(
            match self.expressions.module.fold_integer_constant(value)? {
                IntegerConstantFold::Value(integer) => Some(integer.to_bigint()),
                _ => None,
            },
        )
    }
    /// The pointer and literal byte offset of a constant byte GEP that GEP lowering made (Python's
    /// `PtrAddConstantExpr`); the offset is none where it is not a literal integer.
    fn constant_byte_offset(
        &self,
        value: ValueId,
    ) -> Result<Option<(ValueId, Option<BigInt>)>, RecurrenceError> {
        let module = self.expressions.module;
        let Some(Constant::GetElementPtr {
            properties,
            operands,
        }) = &module.value(value)?.constant
        else {
            return Ok(None);
        };
        if !properties.ptr_add || operands.len() != 2 {
            return Ok(None);
        }
        let base = module
            .operand(operands[0])?
            .value
            .ok_or(IrError::BrokenLink)?;
        let offset = module
            .operand(operands[1])?
            .value
            .ok_or(IrError::BrokenLink)?;
        let literal = matches!(module.value(offset)?.constant, Some(Constant::Integer(_)));
        Ok(Some((
            base,
            if literal {
                self.constant_integer(offset)?
            } else {
                None
            },
        )))
    }
    fn combine(
        &mut self,
        ty: Type,
        a: &Expression,
        b: &Expression,
        factor: i32,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let mut base = a.base;
        if let Some(other) = b.base {
            if factor == -1 && a.base == Some(other) {
                base = None;
            } else if factor != 1 || a.base.is_some() {
                return Ok(None);
            } else {
                base = Some(other);
            }
        }
        Ok(Some(Expression {
            ty,
            start: self.expressions.add(&a.start, &b.start, factor)?,
            step: self.expressions.add(&a.step, &b.step, factor)?,
            base,
        }))
    }
    fn scaled(
        &mut self,
        ty: Type,
        a: &Expression,
        factor: BigInt,
    ) -> Result<Option<Expression>, RecurrenceError> {
        if a.base.is_some() {
            return Ok(None);
        }
        Ok(Some(Expression {
            ty,
            start: self.expressions.scale(&a.start, factor.clone())?,
            step: self.expressions.scale(&a.step, factor)?,
            base: None,
        }))
    }
    fn min_max_operands(
        &self,
        id: InstructionId,
    ) -> Result<Option<(MinMaxKind, ValueId, ValueId)>, RecurrenceError> {
        let module = self.expressions.module;
        let instruction = module.instruction(id)?;
        let Some(result) = instruction.result else {
            return Ok(None);
        };
        let Type::Integer(bits) = module.resolve_type(&module.value(result)?.ty)? else {
            return Ok(None);
        };
        if instruction.opcode == Opcode::Call {
            let Some(properties) = instruction.call_properties() else {
                return Ok(None);
            };
            let call = instruction.call_operands().ok_or(IrError::InvalidCall)?;
            if call.arguments.len() != 2 {
                return Ok(None);
            }
            let Some(callee) = module.operand(call.callee)?.value else {
                return Ok(None);
            };
            let target = match module.strip_constant_identities(callee) {
                Err(IrError::BrokenLink) => return Ok(None),
                result => result?,
            };
            let ValueKind::Function(function) = module.value(target)?.kind else {
                return Ok(None);
            };
            let Some(name) = module.value_name(target)?.and_then(|name| name.as_bytes()) else {
                return Ok(None);
            };
            let Some(kind) = MinMaxKind::ALL
                .iter()
                .copied()
                .find(|kind| name == format!("llvm.{}.i{}", kind.as_str(), bits).as_bytes())
            else {
                return Ok(None);
            };
            if properties.forward_varargs {
                return Ok(None);
            }
            if let Some(function_type) = &properties.function_type {
                let Type::Function {
                    result,
                    parameters,
                    variadic: false,
                } = module.resolve_type(function_type)?
                else {
                    return Ok(None);
                };
                if parameters.len() != 2 || module.resolve_type(result)? != &Type::Integer(*bits) {
                    return Ok(None);
                }
                for parameter in parameters {
                    if module.resolve_type(parameter)? != &Type::Integer(*bits) {
                        return Ok(None);
                    }
                }
            }
            for &argument in call.arguments {
                if module.resolve_type(&module.value(self.input(argument)?)?.ty)?
                    != &Type::Integer(*bits)
                {
                    return Ok(None);
                }
            }
            let function = module.function(function)?;
            if !function.declaration
                || function.variadic
                || function.arguments().len() != 2
                || module.resolve_type(&function.return_type)? != &Type::Integer(*bits)
            {
                return Ok(None);
            }
            for &argument in function.arguments() {
                if module.resolve_type(&module.value(argument)?.ty)? != &Type::Integer(*bits) {
                    return Ok(None);
                }
            }
            return Ok(Some((
                kind,
                self.input(call.arguments[0])?,
                self.input(call.arguments[1])?,
            )));
        }
        let Some(InstructionOperands::Select {
            condition,
            true_value,
            false_value,
        }) = instruction.operand_roles()
        else {
            return Ok(None);
        };
        let condition = self.input(condition)?;
        let ValueKind::Instruction(compare) = module.value(condition)?.kind else {
            return Ok(None);
        };
        let compare = module.instruction(compare)?;
        let kind = match compare.icmp_predicate() {
            Some(IcmpPredicate::Sgt | IcmpPredicate::Sge) => MinMaxKind::SMax,
            Some(IcmpPredicate::Slt | IcmpPredicate::Sle) => MinMaxKind::SMin,
            Some(IcmpPredicate::Ugt | IcmpPredicate::Uge) => MinMaxKind::UMax,
            Some(IcmpPredicate::Ult | IcmpPredicate::Ule) => MinMaxKind::UMin,
            _ => return Ok(None),
        };
        let [lhs, rhs] = compare.operands() else {
            return Err(IrError::InvalidOperandCount.into());
        };
        let (lhs, rhs) = (self.input(*lhs)?, self.input(*rhs)?);
        let (yes, no) = (self.input(true_value)?, self.input(false_value)?);
        if (yes, no) == (lhs, rhs) {
            Ok(Some((kind, lhs, rhs)))
        } else if (yes, no) == (rhs, lhs) {
            Ok(Some((kind.opposite(), lhs, rhs)))
        } else {
            Ok(None)
        }
    }
    fn structural(
        &mut self,
        header: BlockId,
        value: ValueId,
        id: InstructionId,
        inputs: &[Option<Expression>],
    ) -> Result<Option<Expression>, RecurrenceError> {
        let instruction = self.expressions.module.instruction(id)?;
        let ty = self.expressions.module.value(value)?.ty.clone();
        let bits = self.expressions.value_bits(value)?.unwrap();
        let Some(a) = inputs.first().and_then(Option::as_ref) else {
            return Ok(None);
        };
        if let Some((kind, _, _)) = self.min_max_operands(id)? {
            let Some(b) = inputs.get(1).and_then(Option::as_ref) else {
                return Ok(None);
            };
            if !a.has_zero_step()
                || !b.has_zero_step()
                || a.base.is_some()
                || b.base.is_some()
                || self.has_variant_terms(header, a)?
                || self.has_variant_terms(header, b)?
            {
                return Ok(None);
            }
            let start = self
                .expressions
                .min_max(kind, &[a.start.clone(), b.start.clone()])?;
            return Ok(Some(Expression {
                ty,
                start,
                step: self.expressions.constant(bits, 0)?,
                base: None,
            }));
        }
        match instruction.opcode {
            Opcode::UDiv | Opcode::LShr | Opcode::And => {
                if !a.has_zero_step() || a.base.is_some() || self.has_variant_terms(header, a)? {
                    return Ok(None);
                }
                let operand = *instruction
                    .operands()
                    .get(1)
                    .ok_or(IrError::InvalidOperandCount)?;
                let Some(constant) = self.constant_integer(self.input(operand)?)? else {
                    return Ok(None);
                };
                let result = match instruction.opcode {
                    Opcode::UDiv => self.expressions.unsigned_divide(&a.start, constant)?,
                    Opcode::LShr => self.expressions.logical_shift_right(&a.start, constant)?,
                    Opcode::And => self.expressions.mask_contiguous(&a.start, constant)?,
                    _ => unreachable!(),
                };
                let Some(start) = result else {
                    return Ok(None);
                };
                Ok(Some(Expression {
                    ty,
                    step: self.expressions.constant(bits, 0)?,
                    start,
                    base: None,
                }))
            }
            Opcode::Trunc => Ok(Some(Expression {
                ty,
                start: self.expressions.truncate(&a.start, bits)?,
                step: self.expressions.truncate(&a.step, bits)?,
                base: None,
            })),
            Opcode::PtrToInt => {
                let mut start = a.start.clone();
                if let Some(base) = a.base {
                    let base = self.expressions.unknown(base)?.unwrap();
                    start = self.expressions.add(&start, &base, 1)?;
                }
                let start = if bits <= start.bits {
                    self.expressions.truncate(&start, bits)?
                } else if a.has_zero_step() {
                    self.expressions.extend(&start, false, bits)?
                } else {
                    return Ok(None);
                };
                Ok(Some(Expression {
                    ty,
                    start,
                    step: if bits <= a.step.bits {
                        self.expressions.truncate(&a.step, bits)?
                    } else {
                        self.expressions.constant(bits, 0)?
                    },
                    base: None,
                }))
            }
            _ => {
                let Some(b) = inputs.get(1).and_then(Option::as_ref) else {
                    return Ok(None);
                };
                match instruction.opcode {
                    Opcode::Add | Opcode::Sub | Opcode::Or | Opcode::GetElementPtr => self.combine(
                        ty,
                        a,
                        b,
                        if instruction.opcode == Opcode::Sub {
                            -1
                        } else {
                            1
                        },
                    ),
                    Opcode::Mul if a.is_constant() => {
                        self.scaled(ty, b, a.start.constant.to_bigint())
                    }
                    Opcode::Mul if b.is_constant() => {
                        self.scaled(ty, a, b.start.constant.to_bigint())
                    }
                    Opcode::Mul => {
                        if a.base.is_some() || b.base.is_some() {
                            return Ok(None);
                        }
                        let (invariant, recurrence) =
                            if a.has_zero_step() { (a, b) } else { (b, a) };
                        if !invariant.has_zero_step()
                            || !recurrence.has_zero_step()
                                && self.linear_varies(header, &invariant.start)?
                        {
                            return Ok(None);
                        }
                        Ok(Some(Expression {
                            ty,
                            start: self
                                .expressions
                                .multiply(&recurrence.start, &invariant.start)?,
                            step: self
                                .expressions
                                .multiply(&recurrence.step, &invariant.start)?,
                            base: None,
                        }))
                    }
                    Opcode::Shl if b.is_constant() => {
                        let Some(shift) = b
                            .start
                            .constant
                            .as_bigint()
                            .to_u32()
                            .filter(|&shift| shift < bits)
                        else {
                            return Ok(None);
                        };
                        self.scaled(ty, a, BigInt::from(1) << shift)
                    }
                    Opcode::Xor
                        if b.is_constant() && b.start.constant.to_bigint() == BigInt::from(-1) =>
                    {
                        let minus_one = Expression {
                            ty: ty.clone(),
                            start: self.expressions.constant(bits, -1)?,
                            step: self.expressions.constant(bits, 0)?,
                            base: None,
                        };
                        self.combine(ty, &minus_one, a, -1)
                    }
                    _ => Ok(None),
                }
            }
        }
    }
    fn dependencies(&self, id: InstructionId) -> Result<Option<Vec<ValueId>>, RecurrenceError> {
        if let Some((_, lhs, rhs)) = self.min_max_operands(id)? {
            return Ok(Some(vec![lhs, rhs]));
        }
        let instruction = self.expressions.module.instruction(id)?;
        // The constant second operand of a binary operation, as Python's rules ask for it
        // before they describe the first.
        let constant = |this: &Self| -> Result<Option<BigInt>, RecurrenceError> {
            let Some(&slot) = instruction.operands().get(1) else {
                return Ok(None);
            };
            this.constant_integer(this.input(slot)?)
        };
        let modeled = match instruction.opcode {
            Opcode::Add
            | Opcode::Sub
            | Opcode::Mul
            | Opcode::Trunc
            | Opcode::SExt
            | Opcode::ZExt => true,
            // Python describes the operand of a quotient, a shift and a complement only once
            // it has seen the constant the rule needs (`_quotient`, `_arithmetic`): an operand
            // that is a header phi is not analysed for a rule that cannot apply.
            Opcode::UDiv | Opcode::LShr | Opcode::And => constant(self)?.is_some(),
            Opcode::Shl => {
                let bits = self
                    .expressions
                    .value_bits(instruction.result.ok_or(IrError::BrokenLink)?)?;
                match (constant(self)?, bits) {
                    (Some(shift), Some(bits)) => {
                        shift >= BigInt::from(0) && shift < BigInt::from(bits)
                    }
                    _ => false,
                }
            }
            // Python keeps `i1 true` as 1 (`signed_integer(1, 1)`), so its `_all_ones` never
            // holds for an `i1`: `xor i1 %x, true` stays a value of its own.
            Opcode::Xor => {
                constant(self)?.is_some_and(|ones| ones == BigInt::from(-1))
                    && self
                        .expressions
                        .value_bits(instruction.result.ok_or(IrError::BrokenLink)?)?
                        != Some(1)
            }
            Opcode::PtrToInt => {
                let slot = *instruction
                    .operands()
                    .first()
                    .ok_or(IrError::InvalidOperandCount)?;
                let value = self.input(slot)?;
                let ty = self
                    .expressions
                    .module
                    .resolve_type(&self.expressions.module.value(value)?.ty)?;
                !self.expressions.layout.is_non_integral_pointer_type(ty)
            }
            Opcode::Or => instruction
                .integer_flags()
                .is_some_and(|flags| flags.disjoint),
            Opcode::GetElementPtr => {
                if instruction.operands().len() != 2
                    || !instruction.gep_properties().is_some_and(|properties| {
                        properties.source_element_type == Type::Integer(8)
                    })
                {
                    return Ok(None);
                }
                let base = self.input(instruction.operands()[0])?;
                let index = self.input(instruction.operands()[1])?;
                let ty = self
                    .expressions
                    .module
                    .resolve_type(&self.expressions.module.value(base)?.ty)?;
                let space = match ty {
                    Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
                        *address_space
                    }
                    _ => return Ok(None),
                };
                self.expressions.value_bits(base)? == self.expressions.value_bits(index)?
                    && self.expressions.layout.index_size_bits(space)?
                        == self.expressions.layout.pointer_size_bits(space)?
            }
            _ => false,
        };
        if !modeled {
            return Ok(None);
        }
        instruction
            .operands()
            .iter()
            .map(|&slot| self.input(slot))
            .collect::<Result<Vec<_>, _>>()
            .map(Some)
    }
    /// Iterative evaluation keeps ordinary and extended instruction chains off
    /// the Rust stack. Range preparation uses its own cache phase.
    pub fn describe_any(
        &mut self,
        header: BlockId,
        value: ValueId,
    ) -> Result<Option<Expression>, RecurrenceError> {
        self.describe_read(Read {
            header,
            value,
            extension: None,
        })
    }
    fn describe_read(&mut self, read: Read) -> Result<Option<Expression>, RecurrenceError> {
        self.check_header(read.header)?;
        self.local(read.header, read.value)?; // Validate function ownership.
        let Some(bits) = self.expressions.value_bits(read.value)? else {
            return Ok(None);
        };
        if let Some(extension) = read.extension {
            RecurrenceExpressions::width(extension.bits)?;
            if !matches!(
                self.expressions
                    .module
                    .resolve_type(&self.expressions.module.value(read.value)?.ty)?,
                Type::Integer(_) | Type::Byte(_)
            ) {
                return Ok(None);
            }
            if extension.bits < bits {
                return Err(RecurrenceError::InvalidExtension {
                    from: bits,
                    to: extension.bits,
                });
            }
        }
        // A description made while a backedge count is being found does not extend by ranges.
        self.describe_iterative(read, self.ranges_preparing.is_empty())
    }
    fn describe_iterative(
        &mut self,
        root: Read,
        with_ranges: bool,
    ) -> Result<Option<Expression>, RecurrenceError> {
        let mut events = vec![Event::Enter(root)];
        let mut results = Vec::<Option<Expression>>::new();
        let mut visiting = HashSet::new();
        let mut pending_phis = HashSet::new();
        // Python keeps what is under analysis per loop (one `Recurrences` each): a description
        // made in the context of a loop around this one does not depend on the phis pending
        // here, and is kept.
        let mut active_phis = ActivePhis::default();
        // PHI-dependent descriptions can be shared within their evaluation
        // scope, but must not survive resolution of a provisional PHI.
        let mut provisional = ProvisionalDescriptions::default();
        while let Some(event) = events.pop() {
            let (event, warmed) = match event {
                Event::Warmed(read) => (Event::Enter(read), true),
                event => (event, false),
            };
            match event {
                Event::Discard(read) => {
                    results.pop();
                    // Python remembers every description, also that there is none; here some
                    // of those are not kept. The warm-up must not walk their operands again.
                    if !self.cache.contains_key(&(with_ranges, read))
                        && !provisional.entries.contains_key(&read)
                    {
                        self.warmed_unkept.insert(read);
                    }
                }
                Event::WarmUp(root, mut stack, mut seen) => {
                    // Python's `_warm_up`: the operands bottom-up, the last one first; what
                    // is described by then (also while this goes on) is left out.
                    let mut described = false;
                    while let Some((current, expanded)) = stack.pop() {
                        let known = |this: &Self, value: ValueId| {
                            let read = root.value(value);
                            this.cache.contains_key(&(with_ranges, read))
                                || provisional.entries.contains_key(&read)
                                || this.warmed_unkept.contains(&read)
                        };
                        if expanded {
                            if current != root.value && !known(self, current) {
                                events.push(Event::WarmUp(root, stack, seen));
                                events.push(Event::Discard(root.value(current)));
                                events.push(Event::Enter(root.value(current)));
                                described = true;
                                break;
                            }
                            continue;
                        }
                        stack.push((current, true));
                        let module = self.expressions.module;
                        let ValueKind::Instruction(id) = module.value(current)?.kind else {
                            continue;
                        };
                        for &slot in module.instruction(id)?.operands() {
                            let Some(operand) = module.operand(slot)?.value else {
                                continue;
                            };
                            if let ValueKind::Instruction(definition) = module.value(operand)?.kind
                                && module.instruction(definition)?.opcode != Opcode::Phi
                                && !seen.contains(&operand)
                                && !known(self, operand)
                            {
                                seen.insert(operand);
                                stack.push((operand, false));
                            }
                        }
                    }
                    if !described {
                        events.push(Event::Warmed(root));
                    }
                }
                Event::Warmed(_) => unreachable!("turned into an entry above"),
                Event::Enter(read) => {
                    let Read {
                        header,
                        value,
                        extension,
                    } = read;
                    if let Some(result) = self
                        .cache
                        .get(&(with_ranges, read))
                        .or_else(|| provisional.entries.get(&read))
                    {
                        results.push(result.clone());
                        continue;
                    }
                    if !warmed
                        && extension.is_none()
                        && let ValueKind::Instruction(id) =
                            self.expressions.module.value(value)?.kind
                        && self.expressions.module.instruction(id)?.opcode != Opcode::Phi
                    {
                        events.push(Event::WarmUp(
                            read,
                            vec![(value, false)],
                            HashSet::from([value]),
                        ));
                        continue;
                    }
                    if !warmed
                        && extension.is_none()
                        && let ValueKind::Instruction(id) =
                            self.expressions.module.value(value)?.kind
                        && self.expressions.module.instruction(id)?.opcode != Opcode::Phi
                    {
                        events.push(Event::WarmUp(
                            read,
                            vec![(value, false)],
                            HashSet::from([value]),
                        ));
                        continue;
                    }
                    if pending_phis.contains(&read)
                        || visiting.contains(&(read, active_phis.of(read.header)))
                    {
                        results.push(self.opaque_read_as(read, true)?);
                        continue;
                    }
                    self.local(header, value)?;
                    let Some(own_bits) = self.expressions.value_bits(value)? else {
                        results.push(None);
                        continue;
                    };
                    let node = self.expressions.module.value(value)?;
                    let bits = extension.map_or(own_bits, |extension| extension.bits);
                    if let Some(extension) = extension {
                        if !matches!(
                            self.expressions.module.resolve_type(&node.ty)?,
                            Type::Integer(_) | Type::Byte(_)
                        ) {
                            results.push(None);
                            continue;
                        }
                        if bits < own_bits {
                            return Err(RecurrenceError::InvalidExtension {
                                from: own_bits,
                                to: bits,
                            });
                        }
                        if bits == own_bits {
                            events.push(Event::Alias(read));
                            events.push(Event::Enter(Read {
                                extension: None,
                                ..read
                            }));
                            continue;
                        }
                        debug_assert_eq!(extension.bits, bits);
                    }
                    if node.kind == ValueKind::Constant {
                        let number = if matches!(node.constant, Some(Constant::Null)) {
                            Some(BigInt::zero())
                        } else {
                            self.constant_integer(value)?
                        };
                        if let Some(mut number) = number {
                            if extension.is_some_and(|extension| !extension.signed) {
                                number = RecurrenceExpressions::unsigned(number, own_bits);
                            }
                            events.push(Event::Store(
                                read,
                                Some(Expression {
                                    ty: extension
                                        .map_or_else(|| node.ty.clone(), |_| Type::Integer(bits)),
                                    start: self.expressions.constant(bits, number)?,
                                    step: self.expressions.constant(bits, 0)?,
                                    base: None,
                                }),
                            ));
                            continue;
                        }
                    }
                    // As SCEV, a constant byte offset from a global (the byte GEP constant of GEP
                    // lowering, Python's `PtrAddConstantExpr`) is the global plus the offset, so
                    // that addresses into one global share it.
                    if extension.is_none()
                        && let Some((base, offset)) = self.constant_byte_offset(value)?
                    {
                        match offset {
                            Some(offset) => {
                                events.push(Event::ConstantOffset(read, offset, bits));
                                events.push(Event::Enter(Read {
                                    extension: None,
                                    ..read.value(base)
                                }));
                            }
                            None => events.push(Event::Finish(read, None)),
                        }
                        continue;
                    }
                    let ValueKind::Instruction(id) = node.kind else {
                        events.push(Event::Finish(read, None));
                        continue;
                    };
                    let instruction = self.expressions.module.instruction(id)?;
                    visiting.insert((read, active_phis.of(read.header)));
                    let is_phi = instruction.opcode == Opcode::Phi;
                    events.push(Event::Leave(
                        read,
                        active_phis.of(read.header),
                        is_phi,
                        provisional.mark(read.header),
                    ));
                    if is_phi {
                        pending_phis.insert(read);
                    }
                    if is_phi
                        && instruction.parent != header
                        && self
                            .loops
                            .loop_for_header(instruction.parent)?
                            .is_some_and(|outer| outer.contains(header))
                    {
                        events.push(Event::Enclosing(read, instruction.parent));
                        events.push(Event::Enter(Read {
                            header: instruction.parent,
                            ..read
                        }));
                        continue;
                    }
                    if matches!(instruction.opcode, Opcode::SExt | Opcode::ZExt)
                        && extension.is_none_or(|extension| {
                            instruction.opcode == Opcode::ZExt || extension.signed
                        })
                    {
                        let operand = self.input(
                            *instruction
                                .operands()
                                .first()
                                .ok_or(IrError::InvalidOperandCount)?,
                        )?;
                        events.push(Event::Alias(read));
                        events.push(Event::Enter(Read {
                            value: operand,
                            extension: Some(Extension {
                                signed: instruction.opcode == Opcode::SExt,
                                bits,
                            }),
                            ..read
                        }));
                        continue;
                    }
                    if is_phi {
                        let mut entries = vec![];
                        let mut backs = vec![];
                        for incoming in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
                            let input = self.input(incoming.value)?;
                            let ValueKind::Block(block) = self
                                .expressions
                                .module
                                .value(self.input(incoming.predecessor)?)?
                                .kind
                            else {
                                return Err(IrError::InvalidPhi.into());
                            };
                            if self.loops.loop_for_header(header)?.unwrap().contains(block) {
                                backs.push(input);
                            } else {
                                entries.push(input);
                            }
                        }
                        if instruction.parent == header && !entries.is_empty() && !backs.is_empty()
                        {
                            let first = entries[0];
                            let mut agree = true;
                            for &other in &entries[1..] {
                                if other != first
                                    && self
                                        .constant_integer(other)?
                                        .zip(self.constant_integer(first)?)
                                        .is_none_or(|(a, b)| a != b)
                                {
                                    agree = false;
                                }
                            }
                            if agree {
                                events.push(Event::StartPhi(read, backs));
                                events.push(Event::Enter(read.value(first)));
                                continue;
                            }
                        } else if self.loops.loop_for_header(instruction.parent)?.is_none()
                            && (extension.is_none() || self.local(header, value)?)
                        {
                            let incoming: Vec<_> = instruction
                                .phi_incomings()
                                .unwrap()
                                .map(|incoming| self.input(incoming.value))
                                .collect::<Result<Vec<_>, _>>()?
                                .into_iter()
                                .filter(|&input| input != value)
                                .collect();
                            if !incoming.is_empty() {
                                // One incoming value at a time, as Python's `_merge`: the
                                // first one that differs settles the phi, and the others
                                // are not described at all.
                                *active_phis.0.entry(read.header).or_default() += 1;
                                // Python's `_merge` makes the phi's own term before it
                                // describes the incoming values.
                                self.opaque_read_as(read, true)?;
                                let first = incoming[0];
                                events.push(Event::MergePhi(read, incoming, 0, None));
                                events.push(Event::Enter(read.value(first)));
                                continue;
                            }
                        }
                        events.push(Event::Finish(read, None));
                    } else {
                        let inputs = if let Some(extension) = extension {
                            self.extended_dependencies(id, extension)?
                        } else {
                            self.dependencies(id)?
                        };
                        if let Some(inputs) = inputs {
                            events.push(Event::Structural(read, id, inputs.len()));
                            events.extend(
                                inputs
                                    .into_iter()
                                    .rev()
                                    .map(|value| Event::Enter(read.value(value))),
                            );
                        } else {
                            events.push(Event::Finish(read, None));
                        }
                    }
                }
                Event::StartPhi(read, backs) => {
                    let start = results.pop().unwrap();
                    if let Some(start) = start.filter(Expression::has_zero_step) {
                        // One back-edge value at a time, as Python's `_phi`: the first
                        // one that is no invariant step settles the phi.
                        *active_phis.0.entry(read.header).or_default() += 1;
                        // Python's `_phi` makes the phi's own term here, before it describes
                        // the values of the back edges: the terms get their order as they
                        // are first made.
                        self.opaque_read_as(read, true)?;
                        let first = backs[0];
                        events.push(Event::HeaderPhi(read, start, backs, 0, None));
                        events.push(Event::Enter(read.value(first)));
                    } else {
                        events.push(Event::Finish(read, None));
                    }
                }
                Event::HeaderPhi(read, start, backs, index, step) => {
                    let update = results.pop().unwrap();
                    let itself = self.opaque_read_as(read, true)?.unwrap();
                    let difference = update
                        .as_ref()
                        .map(|update| self.combine(start.ty.clone(), update, &itself, -1))
                        .transpose()?
                        .flatten();
                    let next = match difference {
                        Some(difference)
                            if difference.has_zero_step()
                                && difference.base.is_none()
                                && !self.linear_varies(read.header, &difference.start)?
                                && step.as_ref().is_none_or(|step| step == &difference.start) =>
                        {
                            Some(difference.start)
                        }
                        _ => None,
                    };
                    match next {
                        Some(step) if index + 1 < backs.len() => {
                            let value = backs[index + 1];
                            events.push(Event::HeaderPhi(
                                read,
                                start,
                                backs,
                                index + 1,
                                Some(step),
                            ));
                            events.push(Event::Enter(read.value(value)));
                        }
                        Some(step) => {
                            *active_phis.0.entry(read.header).or_default() -= 1;
                            events.push(Event::Finish(read, Some(Expression { step, ..start })));
                        }
                        None => {
                            *active_phis.0.entry(read.header).or_default() -= 1;
                            let result = match update.as_ref() {
                                Some(update) if backs.len() == 1 => {
                                    self.shifted_phi(read.header, &start, update)?
                                }
                                _ => None,
                            };
                            events.push(Event::Finish(read, result));
                        }
                    }
                }
                Event::MergePhi(read, incoming, index, first) => {
                    let described = results.pop().unwrap();
                    let valid = first.as_ref().is_none_or(|first| first == &described)
                        && described
                            .as_ref()
                            .is_some_and(|expression| !self.mentions(expression, read.value));
                    if !valid {
                        *active_phis.0.entry(read.header).or_default() -= 1;
                        events.push(Event::Finish(read, None));
                    } else if index + 1 < incoming.len() {
                        let value = incoming[index + 1];
                        events.push(Event::MergePhi(read, incoming, index + 1, Some(described)));
                        events.push(Event::Enter(read.value(value)));
                    } else {
                        *active_phis.0.entry(read.header).or_default() -= 1;
                        events.push(Event::Finish(read, described));
                    }
                }
                Event::Enclosing(read, outer) => {
                    let result = results.pop().unwrap();
                    let result = if let Some(result) =
                        result.filter(|result| !result.has_zero_step())
                    {
                        if !self.has_variant_terms(outer, &result)? {
                            let start =
                                self.expressions
                                    .recurrence(outer, &result.start, &result.step)?;
                            Some(Expression {
                                step: self.expressions.constant(start.bits, 0)?,
                                start,
                                ..result
                            })
                        } else {
                            None
                        }
                    } else {
                        None
                    };
                    events.push(Event::Finish(read, result));
                }
                Event::Alias(read) => {
                    let result = results.pop().unwrap();
                    events.push(Event::Finish(read, result));
                }
                Event::ConstantOffset(read, offset, bits) => {
                    let base = results.pop().unwrap();
                    let result = match base {
                        Some(base) => {
                            let ty = self.expressions.module.value(read.value)?.ty.clone();
                            let offset = Expression {
                                ty: ty.clone(),
                                start: self.expressions.constant(bits, offset)?,
                                step: self.expressions.constant(bits, 0)?,
                                base: None,
                            };
                            self.combine(ty, &base, &offset, 1)?
                        }
                        None => None,
                    };
                    events.push(Event::Finish(read, result));
                }
                Event::Structural(read, id, count) => {
                    let inputs = results.split_off(results.len() - count);
                    let result = if let Some(extension) = read.extension {
                        self.extended_structural(read.header, id, extension, &inputs)?
                    } else {
                        self.structural(read.header, read.value, id, &inputs)?
                    };
                    events.push(Event::Finish(read, result));
                }
                Event::Leave(read, depth, is_phi, mark) => {
                    visiting.remove(&(read, depth));
                    if is_phi {
                        pending_phis.remove(&read);
                        // The completed PHI belongs to the enclosing scope;
                        // its children's provisional descriptions do not.
                        let result = provisional.entries.get(&read).cloned();
                        provisional.rollback(read.header, mark);
                        if active_phis.of(read.header) != 0
                            && let Some(result) = result
                        {
                            provisional.insert(read, result);
                        }
                    }
                }
                Event::Finish(read, result) => {
                    if result.is_none() && read.extension.is_some() && with_ranges {
                        events.push(Event::Ranged(read));
                        events.push(Event::Enter(Read {
                            extension: None,
                            ..read
                        }));
                    } else {
                        let result = match result {
                            Some(result) => Some(result),
                            None => self.opaque_read(read)?,
                        };
                        events.push(Event::Store(read, result));
                    }
                }
                Event::Ranged(read) => {
                    let narrow = results.pop().unwrap();
                    let result = self.extend_by_range(read, narrow.as_ref())?;
                    let result = match result {
                        Some(result) => Some(result),
                        // The value itself was described just now: where it is opaque it
                        // has its rank, and where it is not, Python makes no term of it.
                        None => self.opaque_read_as(read, true)?,
                    };
                    events.push(Event::Store(read, result));
                }
                Event::Store(read, result) => {
                    if active_phis.of(read.header) == 0 {
                        self.cache.insert((with_ranges, read), result.clone());
                    } else {
                        provisional.insert(read, result.clone());
                    }
                    results.push(result);
                }
            }
        }
        Ok(results.pop().unwrap())
    }
    /// A single backedge may read an independently modeled counter one
    /// iteration late: {s + d,+,d} becomes {s,+,d}. Full-DAG invariance checks
    /// exclude opaque local values, including every provisional local PHI.
    fn shifted_phi(
        &mut self,
        header: BlockId,
        start: &Expression,
        update: &Expression,
    ) -> Result<Option<Expression>, RecurrenceError> {
        if update.has_zero_step()
            || update.base != start.base
            || !self.is_loop_invariant(header, start)?
            || self.has_variant_terms(header, update)?
        {
            return Ok(None);
        }
        if self.expressions.add(&update.start, &update.step, -1)? != start.start {
            return Ok(None);
        }
        // A lag can recover from poison that only its own initial expression
        // demands. A strict {start,+,step} PHI would keep that poison forever.
        // Preserve this temporal distinction rather than exposing an unsafe
        // affine replacement. Recurrences remain atomic: their future stride
        // dependencies do not imply poison in their current initial value.
        // Recurrences of one loop with the same stride are poison together
        // where their starts are: a constant offset between them, as between
        // an element and its predecessor, keeps the description (as Python).
        let initial = self.strict_poison_inputs(&start.start)?;
        let following = self.strict_poison_inputs(&update.start)?;
        if !initial.is_subset(&following) {
            return Ok(None);
        }
        Ok(Some(Expression {
            step: update.step.clone(),
            ..start.clone()
        }))
    }
    fn strict_poison_inputs(
        &self,
        value: &Linear,
    ) -> Result<HashSet<PoisonInput>, RecurrenceError> {
        let mut pending: Vec<_> = value.terms.iter().map(|(term, _)| *term).collect();
        let mut seen = HashSet::new();
        let mut inputs = HashSet::new();
        while let Some(term) = pending.pop() {
            if !seen.insert(term) {
                continue;
            }
            match self.expressions.term(term)? {
                Term::Value(value) => {
                    let non_poison = match self.module().value(*value)?.kind {
                        ValueKind::Argument { function, index } => self
                            .module()
                            .function(function)?
                            .argument_attributes(index)
                            .is_some_and(|attrs| {
                                attrs
                                    .iter()
                                    .any(|a| a.kind() == Some(AttributeKind::NoUndef))
                            }),
                        ValueKind::Instruction(id) => {
                            self.module().instruction(id)?.opcode == Opcode::Freeze
                        }
                        _ => false,
                    };
                    if !non_poison {
                        inputs.insert(PoisonInput::Term(term));
                    }
                }
                Term::Recurrence {
                    header,
                    start,
                    step,
                } => {
                    inputs.insert(PoisonInput::Recurrence(*header, step.clone()));
                    pending.extend(start.terms.iter().map(|(term, _)| *term));
                }
                Term::Extended { value, .. }
                | Term::Quotient {
                    numerator: value, ..
                } => pending.extend(value.terms.iter().map(|(term, _)| *term)),
                Term::MinMax { operands, .. } => {
                    for value in operands {
                        pending.extend(value.terms.iter().map(|(term, _)| *term));
                    }
                }
                Term::Product { factors, .. } => {
                    for factor in factors {
                        match factor {
                            Factor::Term(term) => pending.push(*term),
                            Factor::Sum(value) => {
                                pending.extend(value.terms.iter().map(|(term, _)| *term))
                            }
                        }
                    }
                }
            }
        }
        Ok(inputs)
    }
    fn mentions(&self, expression: &Expression, wanted: ValueId) -> bool {
        if expression.base == Some(wanted) {
            return true;
        }
        let mut pending: Vec<_> = expression
            .start
            .terms
            .iter()
            .chain(&expression.step.terms)
            .map(|(term, _)| *term)
            .collect();
        let mut seen = HashSet::new();
        while let Some(term) = pending.pop() {
            if !seen.insert(term) {
                continue;
            }
            match self.expressions.term(term).expect("owned expression") {
                Term::Value(value) if *value == wanted => return true,
                Term::Value(_) => {}
                Term::Recurrence { start, step, .. } => {
                    pending.extend(start.terms.iter().chain(&step.terms).map(|(term, _)| *term));
                }
                Term::MinMax { operands, .. } => {
                    for operand in operands {
                        pending.extend(operand.terms.iter().map(|(term, _)| *term));
                    }
                }
                Term::Quotient { numerator, .. } => {
                    pending.extend(numerator.terms.iter().map(|(term, _)| *term))
                }
                Term::Product { factors, .. } => {
                    for factor in factors {
                        match factor {
                            Factor::Term(term) => pending.push(*term),
                            Factor::Sum(value) => {
                                pending.extend(value.terms.iter().map(|(term, _)| *term))
                            }
                        }
                    }
                }
                Term::Extended { value, .. } => {
                    pending.extend(value.terms.iter().map(|(term, _)| *term))
                }
            }
        }
        false
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
struct Extension {
    signed: bool,
    bits: u32,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
struct Read {
    header: BlockId,
    value: ValueId,
    extension: Option<Extension>,
}
impl Read {
    fn value(self, value: ValueId) -> Self {
        Self { value, ..self }
    }
}
/// How many phis are under analysis in the context of each loop.
#[derive(Default)]
struct ActivePhis(HashMap<BlockId, usize>);
impl ActivePhis {
    fn of(&self, header: BlockId) -> usize {
        self.0.get(&header).copied().unwrap_or(0)
    }
}
/// The descriptions that rest on a phi under analysis, with a journal per loop context: a phi
/// drops those made since it began in its own context.
#[derive(Default)]
struct ProvisionalDescriptions {
    entries: HashMap<Read, Option<Expression>>,
    journal: HashMap<BlockId, Vec<Read>>,
}
impl ProvisionalDescriptions {
    fn insert(&mut self, read: Read, result: Option<Expression>) {
        if self.entries.insert(read, result).is_none() {
            self.journal.entry(read.header).or_default().push(read);
        }
    }
    fn mark(&self, header: BlockId) -> usize {
        self.journal.get(&header).map_or(0, Vec::len)
    }
    fn rollback(&mut self, header: BlockId, mark: usize) {
        if let Some(journal) = self.journal.get_mut(&header) {
            for read in journal.drain(mark..) {
                self.entries.remove(&read);
            }
        }
    }
}

enum Event {
    Enter(Read),
    /// `Enter` once the operands were described (`WarmUp`).
    Warmed(Read),
    /// Describe the operands of the value bottom-up before the value itself: the nodes still
    /// to visit, each with whether its operands were pushed, and those seen.
    WarmUp(Read, Vec<(ValueId, bool)>, HashSet<ValueId>),
    /// Drop the result of a description made for its effect on the order of terms.
    Discard(Read),
    Leave(Read, usize, bool, usize),
    Structural(Read, InstructionId, usize),
    StartPhi(Read, Vec<ValueId>),
    HeaderPhi(Read, Expression, Vec<ValueId>, usize, Option<Linear>),
    MergePhi(Read, Vec<ValueId>, usize, Option<Option<Expression>>),
    Enclosing(Read, BlockId),
    Alias(Read),
    /// A constant byte offset from a pointer constant, once its pointer was described.
    ConstantOffset(Read, BigInt, u32),
    Finish(Read, Option<Expression>),
    Ranged(Read),
    Store(Read, Option<Expression>),
}
