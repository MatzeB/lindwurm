//! Reader upgrades for legacy intrinsic signatures with added trailing inputs.
use super::*;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Family {
    LeadingZeros,
    TrailingZeros,
    ObjectSize,
    CoroutineEnd,
}
impl Family {
    fn from_name(name: &[u8]) -> Option<Self> {
        if name.starts_with(b"llvm.ctlz.") {
            Some(Self::LeadingZeros)
        } else if name.starts_with(b"llvm.cttz.") {
            Some(Self::TrailingZeros)
        } else if name.starts_with(b"llvm.objectsize.") {
            Some(Self::ObjectSize)
        } else if name == b"llvm.coro.end" {
            Some(Self::CoroutineEnd)
        } else {
            None
        }
    }
    fn signature(
        self,
        table: &TypeTable,
        result: &Type,
        parameters: &[Type],
    ) -> Result<(String, Vec<Type>), IrError> {
        let mut types = parameters.to_vec();
        let name = match self {
            Self::LeadingZeros | Self::TrailingZeros => {
                if types.len() != 1 || &types[0] != result {
                    return Err(IrError::InvalidCall);
                }
                let suffix = suffix(result, table, false).ok_or(IrError::InvalidCall)?;
                types.push(Type::Integer(1));
                format!(
                    "llvm.{}.{}",
                    if self == Self::LeadingZeros {
                        "ctlz"
                    } else {
                        "cttz"
                    },
                    suffix
                )
            }
            Self::ObjectSize => {
                if !(2..=4).contains(&types.len())
                    || types[1..].iter().any(|t| *t != Type::Integer(1))
                {
                    return Err(IrError::InvalidCall);
                }
                let result = suffix(result, table, false).ok_or(IrError::InvalidCall)?;
                let pointer = suffix(&types[0], table, true).ok_or(IrError::InvalidCall)?;
                types.resize(4, Type::Integer(1));
                format!("llvm.objectsize.{result}.{pointer}")
            }
            Self::CoroutineEnd => {
                if *result != Type::Integer(1)
                    || types != [Type::Pointer { address_space: 0 }, Type::Integer(1)]
                {
                    return Err(IrError::InvalidCall);
                }
                types.push(Type::Token);
                "llvm.coro.end".into()
            }
        };
        Ok((name, types))
    }
}

// Intrinsic overload names are semantic symbol data, independent of type
// assembly spelling. Integer/vector and pointer/vector overloads suffice here.
fn suffix(ty: &Type, types: &TypeTable, pointer: bool) -> Option<String> {
    match ty {
        Type::Integer(bits) | Type::Byte(bits) if !pointer => Some(format!("i{bits}")),
        Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } if pointer => {
            Some(format!("p{address_space}"))
        }
        Type::Vector {
            count,
            scalable,
            element,
        } => Some(format!(
            "{}{count}{}",
            if *scalable { "nxv" } else { "v" },
            suffix(&types[*element], types, pointer)?
        )),
        _ => None,
    }
}
struct Plan {
    old: FunctionId,
    name: String,
    result: TypeRef,
    parameters: Vec<Type>,
}
impl Module {
    /// Operates only on an unpublished reader module. Failure discards that
    /// module; earlier compatibility edits need not be rolled back here.
    pub(crate) fn upgrade_legacy_trailing_intrinsics(&mut self) -> Result<usize, IrError> {
        let mut plans = Vec::new();
        for (id, function) in self.functions() {
            let Some(name) = self
                .value_name(function.value)?
                .and_then(crate::llvm_ir::ValueName::as_bytes)
            else {
                continue;
            };
            let Some(family) = Family::from_name(name) else {
                continue;
            };
            let parameters: Vec<_> = function
                .arguments
                .iter()
                .map(|&a| self.value(a).map(|a| self.types[a.ty].clone()))
                .collect::<Result<_, _>>()?;
            let legacy = match family {
                Family::LeadingZeros | Family::TrailingZeros => parameters.len() == 1,
                Family::CoroutineEnd => parameters.len() == 2,
                Family::ObjectSize => (2..=4).contains(&parameters.len()),
            };
            if !legacy {
                continue;
            }
            let (canonical, parameters) =
                family.signature(&self.types, &self.types[function.return_type], &parameters)?;
            if family == Family::ObjectSize
                && function.arguments.len() == 4
                && canonical.as_bytes() == name
            {
                continue;
            }
            if !function.declaration {
                return Err(IrError::InvalidDeclaration);
            }
            plans.push(Plan {
                old: id,
                name: canonical,
                result: function.return_type,
                parameters,
            });
        }
        // Free canonical names before resolving declarations shared by several
        // legacy spellings. Temporary names avoid reclassifying old signatures
        // through the modern intrinsic constraint registry.
        let mut serial = 0;
        for plan in &plans {
            let name = loop {
                let name = format!("llparse.upgrade.{serial}");
                serial += 1;
                if self.named_global(name.as_bytes()).is_none() {
                    break name;
                }
            };
            self.set_value_name(self.function(plan.old)?.value, Some(name.into()))?;
        }
        let mut count = 0;
        for plan in plans {
            let parameters: Vec<TypeRef> = plan
                .parameters
                .into_iter()
                .map(|ty| self.types.intern(ty))
                .collect();
            let new = if let Some(value) = self.named_global(plan.name.as_bytes()) {
                let ValueKind::Function(id) = self.value(value)?.kind else {
                    return Err(IrError::InvalidCall);
                };
                let f = self.function(id)?;
                if !f.declaration
                    || f.variadic
                    || f.return_type != plan.result
                    || self.function_parameter_refs(id)? != parameters
                {
                    return Err(IrError::InvalidCall);
                }
                id
            } else {
                let id = self.add_function_signature(plan.name, plan.result, false, true)?;
                let properties = FunctionProperties {
                    address_space: self.data_layout().program_address_space(),
                    ..FunctionProperties::default()
                };
                self.set_function_properties(id, properties)?;
                for &ty in &parameters {
                    self.add_argument(id, ty, None)?;
                }
                id
            };
            self.reset_intrinsic_attributes(new)?;
            let old = self.function(plan.old)?.value;
            let target = self.function(new)?.value;
            let mut calls = Vec::new();
            for slot in self.uses(old)? {
                let operand = self.operand(slot)?;
                if let OperandOwner::Instruction(id) = operand.owner
                    && self
                        .instruction(id)?
                        .call_operands()
                        .is_some_and(|call| call.callee == slot)
                {
                    calls.push(id);
                }
            }
            for id in calls {
                let instruction = self.instruction(id)?;
                let operands = instruction.call_operands().ok_or(IrError::InvalidCall)?;
                let old_properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
                let old_count = self.function(plan.old)?.arguments.len();
                if operands.arguments.len() != old_count
                    || old_properties.argument_types != parameters[..old_count]
                    || old_properties.return_type != plan.result
                {
                    return Err(IrError::InvalidCall);
                }
                let mut values = vec![target];
                for &slot in operands.arguments {
                    values.push(self.operand(slot)?.value.ok_or(IrError::BrokenLink)?);
                }
                let bundle_values = operands
                    .bundle_inputs
                    .iter()
                    .map(|&s| self.operand(s)?.value.ok_or(IrError::BrokenLink))
                    .collect::<Result<Vec<_>, _>>()?;
                let mut properties = CallProperties::new(plan.result, parameters.clone());
                properties.operand_bundles = old_properties.operand_bundles.clone();
                properties.address_space = self.function(new)?.properties.address_space;
                if old_properties.function_type.is_some() {
                    properties.function_type = Some(self.types.intern(Type::Function {
                        result: plan.result,
                        parameters: parameters.clone(),
                        variadic: false,
                    }));
                }
                while values.len() < parameters.len() + 1 {
                    let ty = parameters[values.len() - 1];
                    let constant = if ty == TypeRef::TOKEN {
                        Constant::TokenNone
                    } else {
                        Constant::Bool(false)
                    };
                    values.push(self.add_constant_value(ty, constant)?);
                }
                values.extend(bundle_values);
                self.set_call_properties_and_operands(id, properties, &values)?;
                count += 1;
            }
            self.retire_upgraded_intrinsic_declaration(plan.old)?;
        }
        Ok(count)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn upgrade_retains_call_result_source_slots_bundles_and_metadata_wrapper_identity() {
        let mut m = Module::new();
        let old = m
            .add_function_signature("llvm.ctlz.i32", Type::Integer(32), false, true)
            .unwrap();
        let old_argument = m.add_argument(old, Type::Integer(32), None).unwrap();
        let old_value = m.function(old).unwrap().value;
        let wrapper = m.add_value_as_metadata(old_value).unwrap();
        let wrapper_value = m.metadata_as_value(wrapper).unwrap().value;
        let f = m
            .add_function_signature("f", Type::Integer(32), false, false)
            .unwrap();
        let x = m
            .add_argument(f, Type::Integer(32), Some("x".into()))
            .unwrap();
        let block = m.append_block(f, Some("entry".into())).unwrap();
        let mut properties = CallProperties::new(TypeRef::I32, vec![TypeRef::I32]);
        properties.function_type = Some(m.intern(Type::Function {
            result: TypeRef::I32,
            parameters: vec![TypeRef::I32],
            variadic: false,
        }));
        properties.operand_bundles.push(OperandBundle::new(
            crate::llvm_ir::OperandBundleKind::Deopt,
            vec![TypeRef::I32],
        ));
        let call = m
            .append_instruction_with_operands(
                block,
                Opcode::Call,
                Some((TypeRef::I32, Some("count".into()))),
                InstructionData::Call(Some(properties)),
                &[old_value, x, x],
            )
            .unwrap();
        let result = m.instruction(call).unwrap().result.unwrap();
        let ret = m
            .append_instruction_with_operands(
                block,
                Opcode::Ret,
                None,
                InstructionData::Plain,
                &[result],
            )
            .unwrap();
        let annotation = m
            .add_inline_metadata(
                false,
                MetadataNodeData::Tuple {
                    operands: vec![MetadataValue::String(b"upgrade".as_slice().into())],
                },
            )
            .unwrap();
        m.attach_instruction_metadata(call, "annotation".into(), annotation)
            .unwrap();
        let operands = m.instruction(call).unwrap().call_operands().unwrap();
        let (callee, argument, bundle) = (
            operands.callee,
            operands.arguments[0],
            operands.bundle_inputs[0],
        );
        let return_slot = m.instruction(ret).unwrap().operands()[0];
        assert_eq!(m.upgrade_legacy_trailing_intrinsics(), Ok(1));
        let instruction = m.instruction(call).unwrap();
        assert_eq!(instruction.result, Some(result));
        assert_eq!(instruction.parent, block);
        assert_eq!(
            instruction.metadata(),
            &[MetadataAttachment {
                kind: "annotation".into(),
                node: annotation
            }]
        );
        let operands = instruction.call_operands().unwrap();
        assert_eq!(operands.callee, callee);
        assert_eq!(operands.arguments[0], argument);
        assert_eq!(operands.bundle_inputs, &[bundle]);
        assert_eq!(m.operand(argument).unwrap().value, Some(x));
        assert_eq!(m.operand(bundle).unwrap().value, Some(x));
        let flag = m.operand(operands.arguments[1]).unwrap().value.unwrap();
        assert_eq!(
            m.value(flag).unwrap().constant(),
            Some(&Constant::Bool(false))
        );
        assert_eq!(m.instruction(ret).unwrap().operands(), &[return_slot]);
        assert_eq!(m.operand(return_slot).unwrap().value, Some(result));
        assert_eq!(m.function(old).unwrap_err(), IrError::InvalidHandle);
        assert_eq!(m.value(old_argument).unwrap_err(), IrError::InvalidHandle);
        assert_eq!(m.metadata_as_value(wrapper).unwrap().value, wrapper_value);
        assert!(matches!(
            m.metadata_as_value(wrapper).unwrap().data,
            MetadataAsValueData::Node(_)
        ));
        m.verify().unwrap();
        let text = crate::llvm_print::print_module(&m).unwrap();
        assert_eq!(m.upgrade_legacy_trailing_intrinsics(), Ok(0));
        assert_eq!(crate::llvm_print::print_module(&m).unwrap(), text);
    }
}
