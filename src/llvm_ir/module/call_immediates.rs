//! Explicit scalar constant materialization and declared immarg normalization.
use super::integer_folding::IntegerFolder;
use super::*;
use num_traits::ToPrimitive;

/// A nonmutating scalar constructor fold. Literal results have no operands;
/// Value identifies an operand preserved by a same-type constructor identity.
/// Unevaluated retains the source DAG.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ScalarConstantFold {
    Literal(Constant),
    Value(ValueId),
    Unevaluated,
}

impl Module {
    /// Follow constant constructor identities to their existing value without
    /// allocating or changing the graph. Stops at a nonidentity expression or
    /// literal fold: only identity results with an existing handle are followed.
    /// Does not follow aliases, instruction casts or layout-offset cancellation.
    /// Missing inputs and cyclic identities are errors.
    pub fn strip_constant_identities(&self, mut value: ValueId) -> Result<ValueId, IrError> {
        let mut seen = HashSet::default();
        while self.value(value)?.kind == ValueKind::Constant {
            if !seen.insert(value) {
                return Err(IrError::InvalidConstant);
            }
            match self.fold_scalar_constant(value)? {
                ScalarConstantFold::Value(input) => value = input,
                ScalarConstantFold::Literal(_) | ScalarConstantFold::Unevaluated => break,
            }
        }
        Ok(value)
    }

    // Checked construction defers missing nested inputs just as it defers an
    // unfilled callee slot. Public analyses and final verification stay strict.
    pub(super) fn constant_identity_if_ready(
        &self,
        value: ValueId,
    ) -> Result<Option<ValueId>, IrError> {
        match self.strip_constant_identities(value) {
            Ok(value) => Ok(Some(value)),
            Err(IrError::BrokenLink) => Ok(None),
            Err(error) => Err(error),
        }
    }

    /// Inspect the same folds used by materialize_scalar_constant, without
    /// allocating values, changing links/cache state or invalidating hints.
    pub fn fold_scalar_constant(&self, root: ValueId) -> Result<ScalarConstantFold, IrError> {
        let value = self.value(root)?;
        if value.kind != ValueKind::Constant {
            return Err(IrError::InvalidConstant);
        }
        let constant = value.constant.as_ref().ok_or(IrError::InvalidConstant)?;
        if let Constant::Cast {
            opcode: Opcode::BitCast,
            operand,
        } = constant
        {
            let input = self.operand(*operand)?.value.ok_or(IrError::BrokenLink)?;
            if self.value(input)?.ty == value.ty {
                if input == root {
                    return Err(IrError::InvalidConstant);
                }
                return Ok(ScalarConstantFold::Value(input));
            }
        }
        if let Constant::Cast {
            opcode: Opcode::AddrSpaceCast,
            operand,
        } = constant
        {
            let mut input = self.operand(*operand)?.value.ok_or(IrError::BrokenLink)?;
            let mut seen = HashSet::from_iter([root]);
            while let Some(Constant::Cast {
                opcode: Opcode::AddrSpaceCast,
                operand,
            }) = &self.value(input)?.constant
            {
                if !seen.insert(input) {
                    return Err(IrError::InvalidConstant);
                }
                let original = self.operand(*operand)?.value.ok_or(IrError::BrokenLink)?;
                if self.value(original)?.ty == value.ty {
                    if original == root {
                        return Err(IrError::InvalidConstant);
                    }
                    return Ok(ScalarConstantFold::Value(original));
                }
                input = original;
            }
        }
        if let Constant::GetElementPtr {
            properties,
            operands,
        } = constant
            && matches!(
                self.types[value.ty],
                Type::Pointer { .. } | Type::TypedPointer { .. }
            )
        {
            let (&base, indices) = operands.split_first().ok_or(IrError::InvalidGep)?;
            let input = self.operand(base)?.value.ok_or(IrError::BrokenLink)?;
            if self.value(input)?.ty == value.ty
                && (indices.is_empty() || properties.inrange.is_none())
            {
                let mut folder = IntegerFolder::new(self);
                let mut identity = true;
                for &index in indices {
                    let index = self.operand(index)?.value.ok_or(IrError::BrokenLink)?;
                    identity &= match folder.fold(index)? {
                        IntegerConstantFold::Value(integer) => integer.is_zero(),
                        IntegerConstantFold::Undef | IntegerConstantFold::Poison => true,
                        IntegerConstantFold::Unevaluated => false,
                    };
                    if !identity {
                        break;
                    }
                }
                if identity {
                    // The reader retires folded construction temporaries. Do
                    // not let normalization erase an invalid source type.
                    if !self
                        .is_type_sized(&self.types[properties.source_element_type])
                        .map_err(|_| IrError::InvalidType)?
                    {
                        return Err(IrError::UnsizedType);
                    }
                    if input == root {
                        return Err(IrError::InvalidConstant);
                    }
                    return Ok(ScalarConstantFold::Value(input));
                }
            }
        }
        if constant.operands().is_empty() && !matches!(constant, Constant::ZeroInitializer) {
            return Ok(if LiteralConstantKey::new(constant).is_some() {
                ScalarConstantFold::Literal(constant.clone())
            } else {
                ScalarConstantFold::Unevaluated
            });
        }
        let ty = &self.types[value.ty];
        let mut folder = IntegerFolder::new(self);
        let replacement = if matches!(ty, Type::Integer(_) | Type::Byte(_)) {
            match folder.fold(root)? {
                IntegerConstantFold::Value(integer) if *ty == Type::Integer(1) => {
                    Some(Constant::Bool(!integer.is_zero()))
                }
                IntegerConstantFold::Value(integer) => Some(Constant::Integer(integer)),
                IntegerConstantFold::Undef => Some(Constant::Undef),
                IntegerConstantFold::Poison => Some(Constant::Poison),
                IntegerConstantFold::Unevaluated => None,
            }
        } else if float_width(ty).is_some() {
            self.fold_immediate_float(root, &mut folder)?
        } else {
            None
        };
        Ok(replacement.map_or(ScalarConstantFold::Unevaluated, ScalarConstantFold::Literal))
    }

    /// Materialize a supported scalar integer or floating constant fold.
    /// Returns the original handle for unsupported/symbolic forms. Supported
    /// integer folds may refine undef or poison, following LLVM constructors.
    /// Same-type bitcasts return their input for all supported types, including
    /// global/function pointers and vectors. Inverse address-space casts return
    /// the original same-typed input. Scalar-pointer GEPs return their same-typed
    /// base when indices are zero/undef/poison and no inrange information is lost;
    /// an empty index list is an identity even with inrange. Choosing zero for
    /// undef/poison indices is an explicit constructor refinement. These are
    /// syntactic constructor folds, not target-layout offset cancellation.
    /// The original graph and its uses
    /// remain intact; callers choose which uses
    /// to replace. Literal replacements share the module's constant cache.
    pub fn materialize_scalar_constant(&mut self, root: ValueId) -> Result<ValueId, IrError> {
        let value = self.value(root)?;
        if value.kind != ValueKind::Constant {
            return Err(IrError::InvalidConstant);
        }
        let constant = value.constant.as_ref().ok_or(IrError::InvalidConstant)?;
        // Keep stable literal handles even when type binding made equivalent
        // cache entries. Only expression/zero normalization needs allocation.
        if constant.operands().is_empty() && !matches!(constant, Constant::ZeroInitializer) {
            return Ok(root);
        }
        let ty = value.ty;
        match self.fold_scalar_constant(root)? {
            ScalarConstantFold::Literal(literal) => self.add_constant_value(ty, literal),
            ScalarConstantFold::Value(value) => Ok(value),
            ScalarConstantFold::Unevaluated => Ok(root),
        }
    }

    /// Retire unused construction temporaries while the parser owns the entire
    /// fresh context. Native materialization intentionally retains old handles.
    /// Immutable operand-free constants stay interned even without users.
    pub(crate) fn prune_parsed_constant_temporary(
        &mut self,
        root: ValueId,
        result: ValueId,
    ) -> Result<(), IrError> {
        let mut pending = vec![root];
        while let Some(id) = pending.pop() {
            // A constructor identity can return an operandful input before its
            // eventual user has been linked. Its graph is the result, not trash.
            if id == result {
                continue;
            }
            let value = &self.values[id.slot()];
            if value.kind != ValueKind::Constant || !value.uses.is_empty() {
                continue;
            }
            let Some(constant) = &value.constant else {
                continue;
            };
            if constant.operands().is_empty() {
                continue;
            }
            let inputs = constant
                .operands()
                .iter()
                .map(|&slot| self.operand(slot).map(|o| o.value))
                .collect::<Result<Vec<_>, _>>()?;
            self.erase_constant(id)?;
            pending.extend(inputs.into_iter().flatten());
        }
        Ok(())
    }
    /// Materialize supported constant-expression folds at this call's declared
    /// immarg arguments. Existing literal, dynamic, symbolic, poison, undef and
    /// unsupported inputs remain unchanged. The verifier still requires actual
    /// scalar literals and checks explicit immarg against the declaration.
    ///
    /// Uses the shared integer folder and scalar integer-to-FP bitcasts, without
    /// target-dependent nonzero PPC double-double reinterpretation. Only the
    /// selected argument slots change; original constants stay context-owned.
    /// Failure preserves links, use order, hints and literal-cache/arena state.
    /// Returns the number of slots changed. No-op calls preserve use hints.
    pub fn materialize_call_immediates(&mut self, call: InstructionId) -> Result<usize, IrError> {
        let instruction = self.instruction(call)?;
        let operands = instruction.call_operands().ok_or(IrError::InvalidCall)?;
        let callee = self.called_function_for_instruction(instruction)?;
        let mut folder = IntegerFolder::new(self);
        let mut plan = Vec::new();
        for (index, &slot) in operands.arguments.iter().enumerate() {
            if !self.direct_callee_argument_has_attribute(callee, index, AttributeKind::ImmArg)? {
                continue;
            }
            let value = self.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
            let root = self.value(value)?;
            if root.kind != ValueKind::Constant
                || matches!(
                    root.constant,
                    Some(Constant::Integer(_) | Constant::Bool(_) | Constant::Floating(_))
                )
            {
                continue;
            }
            let literal = if matches!(self.types[root.ty], Type::Integer(_) | Type::Byte(_)) {
                match folder.fold(value)? {
                    IntegerConstantFold::Value(integer) => Some(Constant::Integer(integer)),
                    _ => None,
                }
            } else if float_width(&self.types[root.ty]).is_some() {
                self.fold_immediate_float(value, &mut folder)?
            } else {
                None
            };
            if let Some(
                literal @ (Constant::Integer(_) | Constant::Bool(_) | Constant::Floating(_)),
            ) = literal
            {
                if !self.constant_fits_type(&literal, &self.types[root.ty]) {
                    return Err(IrError::InvalidConstant);
                }
                plan.push((slot, root.ty, literal));
            }
        }
        let value_count = self.values.len();
        let result = (|| {
            let mut assignments = Vec::new();
            for (slot, ty, literal) in plan {
                let value = self.add_constant_value(ty, literal)?;
                if self.operand(slot)?.value != Some(value) {
                    assignments.push((slot, value));
                }
            }
            self.set_operands(&assignments)?;
            Ok(assignments.len())
        })();
        if result.is_err() {
            self.values.truncate(value_count);
            self.literal_constants
                .retain(|_, value| value.slot() < value_count);
        }
        result
    }

    fn fold_immediate_float(
        &self,
        root: ValueId,
        folder: &mut IntegerFolder<'_>,
    ) -> Result<Option<Constant>, IrError> {
        let ty = self.value_type(root)?;
        let bits = float_width(ty).ok_or(IrError::TypeMismatch)?;
        let mut current = root;
        let mut seen = HashSet::default();
        while seen.insert(current) {
            let value = self.value(current)?;
            match &value.constant {
                Some(Constant::Floating(bits)) => return Ok(Some(Constant::Floating(*bits))),
                Some(Constant::ZeroInitializer) => return Ok(Some(Constant::Floating(0))),
                Some(Constant::Undef) => return Ok(Some(Constant::Undef)),
                Some(Constant::Poison) => return Ok(Some(Constant::Poison)),
                Some(Constant::Cast {
                    opcode: Opcode::BitCast,
                    operand,
                }) => {
                    let input = self.operand(*operand)?.value.ok_or(IrError::BrokenLink)?;
                    let source = self.value(input)?;
                    if matches!(source.constant, Some(Constant::Undef | Constant::Poison)) {
                        return Ok(source.constant.clone());
                    }
                    if &self.types[source.ty] == ty {
                        current = input;
                        continue;
                    }
                    if matches!(self.types[source.ty], Type::Integer(width) | Type::Byte(width) if width == bits)
                    {
                        match folder.fold(input)? {
                            IntegerConstantFold::Undef => return Ok(Some(Constant::Undef)),
                            IntegerConstantFold::Poison => return Ok(Some(Constant::Poison)),
                            IntegerConstantFold::Unevaluated => return Ok(None),
                            IntegerConstantFold::Value(integer) => {
                                let raw = integer.to_bigint();
                                let raw = if raw < BigInt::from(0) {
                                    raw + (BigInt::from(1_u8) << bits)
                                } else {
                                    raw
                                };
                                let raw = raw.to_u128().ok_or(IrError::InvalidConstant)?;
                                if *ty != Type::PpcFp128 || raw == 0 {
                                    let raw = if *ty == Type::X86Fp80 {
                                        super::super::floating::canonical_x86_fp80_bits(raw)
                                    } else {
                                        raw
                                    };
                                    return Ok(Some(Constant::Floating(raw)));
                                }
                            }
                        }
                    } else if float_width(&self.types[source.ty]) == Some(bits)
                        && matches!(
                            source.constant,
                            Some(Constant::Floating(0) | Constant::ZeroInitializer)
                        )
                    {
                        return Ok(Some(Constant::Floating(0)));
                    }
                    return Ok(None);
                }
                _ => return Ok(None),
            }
        }
        Err(IrError::InvalidConstant)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn failed_fold_preflight_keeps_literals_uses_operands_and_hints_unchanged() {
        let mut module = crate::llvm_parse::parse_module("declare void @llvm.test(i32 immarg, i32 immarg)\ndefine void @f(i32 %x) {\nentry:\n %unused = add i32 %x, %x\n call void @llvm.test(i32 0, i32 0)\n ret void\n}\n").unwrap();
        let (f, data) = module.functions().find(|(_, f)| !f.declaration).unwrap();
        let x = data.arguments()[0];
        let call = module.block(data.blocks()[0]).unwrap().instructions()[1];
        let ty = Type::Integer(32);
        let two = module.add_integer_constant(ty.clone(), 2).unwrap();
        let three = module.add_integer_constant(ty.clone(), 3).unwrap();
        let first = module
            .add_binary_constant(ty.clone(), Opcode::Add, Default::default(), [two, three])
            .unwrap();
        let second = module
            .add_binary_constant(ty, Opcode::Mul, Default::default(), [two, three])
            .unwrap();
        let args = module
            .instruction(call)
            .unwrap()
            .call_operands()
            .unwrap()
            .arguments
            .to_vec();
        module
            .set_operands(&[(args[0], first), (args[1], second)])
            .unwrap();
        let Constant::Binary { operands, .. } =
            module.value(second).unwrap().constant.as_ref().unwrap()
        else {
            panic!()
        };
        module.clear_operand(operands[1]).unwrap();
        let hint = module.reserve_use_list_order(Some(f), vec![1, 0]).unwrap();
        module
            .set_use_list_target(hint, UseListTarget::Value(x))
            .unwrap();
        let operands = module.operands.clone();
        let count = module.values.len();
        let cache = module.literal_constants.clone();
        let uses: Vec<_> = module
            .values
            .iter()
            .map(|v| module.use_list(v.uses).to_vec())
            .collect();
        assert_eq!(
            module.materialize_call_immediates(call),
            Err(IrError::BrokenLink)
        );
        assert_eq!(module.operands, operands);
        assert_eq!(module.values.len(), count);
        assert_eq!(module.literal_constants, cache);
        assert_eq!(
            module
                .values
                .iter()
                .map(|v| module.use_list(v.uses).to_vec())
                .collect::<Vec<_>>(),
            uses
        );
        assert!(module.use_list_order_is_active(hint).unwrap());
    }
}
