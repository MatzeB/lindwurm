//! Reader compatibility conversion on a fresh, not-yet-exposed native module.
use super::*;
use num_traits::ToPrimitive;

#[derive(Clone, Copy, PartialEq, Eq)]
enum MemoryIntrinsic {
    Copy,
    Move,
    Set,
}

impl MemoryIntrinsic {
    fn from_name(name: &[u8]) -> Option<Self> {
        if name.starts_with(b"llvm.memcpy.") {
            Some(Self::Copy)
        } else if name.starts_with(b"llvm.memmove.") {
            Some(Self::Move)
        } else if name.starts_with(b"llvm.memset.") {
            Some(Self::Set)
        } else {
            None
        }
    }

    fn signature(self, types: &[Type]) -> Result<String, IrError> {
        let [
            Type::Pointer {
                address_space: dest,
            },
            source,
            Type::Integer(length),
            Type::Integer(1),
        ] = types
        else {
            return Err(IrError::InvalidCall);
        };
        let name = match (self, source) {
            (Self::Set, Type::Integer(8)) => format!("llvm.memset.p{dest}.i{length}"),
            (Self::Copy | Self::Move, Type::Pointer { address_space: src }) => {
                let op = if self == Self::Copy {
                    "memcpy"
                } else {
                    "memmove"
                };
                format!("llvm.{op}.p{dest}.p{src}.i{length}")
            }
            _ => return Err(IrError::InvalidCall),
        };
        Ok(name)
    }
}

impl Module {
    fn memory_intrinsic_attributes(&mut self, function: FunctionId, kind: MemoryIntrinsic) {
        let data = self.functions[function.slot].as_mut().unwrap();
        data.attributes = vec![
            Attribute::Flag(AttributeKind::NoCallback),
            Attribute::Flag(AttributeKind::NoFree),
            Attribute::Flag(AttributeKind::NoUnwind),
            Attribute::Flag(AttributeKind::WillReturn),
            Attribute::Memory(super::super::MemoryEffects {
                default: super::super::MemoryAccess::None,
                locations: vec![(
                    super::super::MemoryLocation::Argument,
                    if kind == MemoryIntrinsic::Set {
                        super::super::MemoryAccess::Write
                    } else {
                        super::super::MemoryAccess::ReadWrite
                    },
                )],
            }),
        ];
        data.attribute_groups.clear();
        data.return_attributes.clear();
        data.argument_attributes = vec![vec![]; 4];
        for index in 0..if kind == MemoryIntrinsic::Set { 1 } else { 2 } {
            let attrs = &mut data.argument_attributes[index];
            if kind == MemoryIntrinsic::Copy {
                attrs.push(Attribute::Flag(AttributeKind::NoAlias));
            }
            attrs.push(Attribute::Flag(AttributeKind::NoCapture));
            attrs.push(Attribute::Flag(if index == 0 {
                AttributeKind::WriteOnly
            } else {
                AttributeKind::ReadOnly
            }));
        }
        data.argument_attributes[3].push(Attribute::Flag(AttributeKind::ImmArg));
    }

    /// Used only while the reader owns the fresh module. Failure discards that
    /// module, so intermediate edits are never exposed to a caller.
    pub(crate) fn upgrade_legacy_memory_intrinsics(&mut self) -> Result<usize, IrError> {
        let mut legacy = Vec::new();
        let mut modern = Vec::new();
        for (id, function) in self.functions() {
            let Some(name) = self
                .value_name(function.value)?
                .and_then(super::super::ValueName::as_bytes)
            else {
                continue;
            };
            let Some(kind) = MemoryIntrinsic::from_name(name) else {
                continue;
            };
            let mut types: Vec<_> = function
                .arguments
                .iter()
                .map(|&id| self.value(id).map(|v| v.ty.clone()))
                .collect::<Result<_, _>>()?;
            if types.len() != 4 && types.len() != 5 {
                continue;
            }
            if types.len() == 5 {
                // LLVM recognizes the old form by fixed parameter count and
                // constructs its replacement from just the first three types.
                types.truncate(3);
                types.push(Type::Integer(1));
                if !function.declaration {
                    return Err(IrError::InvalidDeclaration);
                }
                legacy.push((id, kind, kind.signature(&types)?, types, name.to_vec()));
            } else if let Ok(canonical) = kind.signature(&types)
                && canonical.as_bytes() == name
            {
                if !function.declaration || function.variadic || function.return_type != Type::Void
                {
                    return Err(IrError::InvalidCall);
                }
                modern.push((id, kind));
            }
        }
        // LLVM also refreshes default attributes on existing modern intrinsics.
        for (id, kind) in modern {
            self.memory_intrinsic_attributes(id, kind);
        }
        if legacy.is_empty() {
            return Ok(0);
        }
        for (old, _, _, _, name) in &legacy {
            let mut name = name.clone();
            name.extend_from_slice(b".old");
            self.set_value_name(
                self.function(*old)?.value,
                Some(super::super::ValueName::Named(name)),
            )?;
        }
        let program_space = self.data_layout().program_address_space();
        let mut upgraded = 0;
        for (old, kind, canonical, types, _) in legacy {
            let new = if let Some(value) = self.named_global(canonical.as_bytes()) {
                let ValueKind::Function(id) = self.value(value)?.kind else {
                    return Err(IrError::InvalidCall);
                };
                let f = self.function(id)?;
                let actual: Vec<_> = f
                    .arguments
                    .iter()
                    .map(|&id| self.value(id).map(|v| v.ty.clone()))
                    .collect::<Result<_, _>>()?;
                if !f.declaration || f.variadic || f.return_type != Type::Void || actual != types {
                    return Err(IrError::InvalidCall);
                }
                id
            } else {
                let id = self.add_function_signature(canonical, Type::Void, false, true)?;
                let properties = FunctionProperties {
                    address_space: program_space,
                    ..Default::default()
                };
                self.set_function_properties(id, properties)?;
                for ty in &types {
                    self.add_argument(id, ty.clone(), None)?;
                }
                id
            };
            self.memory_intrinsic_attributes(new, kind);
            let old_value = self.function(old)?.value;
            let new_value = self.function(new)?.value;
            let mut calls = Vec::new();
            for &slot in self.value(old_value)?.uses() {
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
            for call in calls {
                let instruction = self.instruction(call)?;
                let operands = instruction.call_operands().ok_or(IrError::InvalidCall)?;
                let mut properties = instruction
                    .call_properties()
                    .ok_or(IrError::InvalidCall)?
                    .clone();
                if operands.arguments.len() != 5 || properties.return_type != Type::Void {
                    return Err(IrError::InvalidCall);
                }
                let alignment = self
                    .operand(operands.arguments[3])?
                    .value
                    .ok_or(IrError::BrokenLink)?;
                let alignment = self.value(alignment)?;
                let align = match (&alignment.ty, &alignment.constant) {
                    (Type::Integer(1), Some(Constant::Bool(value))) => u64::from(*value),
                    (Type::Integer(bits), Some(Constant::Integer(integer))) => {
                        let raw = integer.to_bigint();
                        let raw = if raw < BigInt::from(0) {
                            if *bits > 64 {
                                return Err(IrError::InvalidAlignment);
                            }
                            raw + (BigInt::from(1_u8) << bits)
                        } else {
                            raw
                        };
                        raw.to_u64().ok_or(IrError::InvalidAlignment)?
                    }
                    _ => return Err(IrError::InvalidConstant),
                };
                if align != 0 && !valid_alignment(align) {
                    return Err(IrError::InvalidAlignment);
                }
                let mut values = vec![new_value];
                for index in [0, 1, 2, 4] {
                    values.push(
                        self.operand(operands.arguments[index])?
                            .value
                            .ok_or(IrError::BrokenLink)?,
                    );
                }
                for &slot in operands.bundle_inputs {
                    values.push(self.operand(slot)?.value.ok_or(IrError::BrokenLink)?);
                }
                properties.argument_types.remove(3);
                if properties.argument_types != types {
                    return Err(IrError::InvalidCall);
                }
                properties.argument_attributes.remove(3);
                for index in 0..if kind == MemoryIntrinsic::Set { 1 } else { 2 } {
                    let attrs = &mut properties.argument_attributes[index];
                    attrs.retain(|attr| attr.kind() != Some(AttributeKind::Alignment));
                    if align != 0 {
                        attrs.push(Attribute::Integer {
                            kind: AttributeKind::Alignment,
                            value: align,
                        });
                    }
                }
                if properties.function_type.is_some() {
                    properties.function_type = Some(Type::Function {
                        result: Box::new(Type::Void),
                        parameters: types.clone(),
                        variadic: false,
                    });
                }
                properties.forward_varargs = false;
                properties.address_space = self.function(new)?.properties.address_space;
                properties.calling_convention = super::super::CallingConvention::C;
                properties.tail_kind = TailCallKind::None;
                self.set_call_properties_and_operands(call, properties, &values)?;
                upgraded += 1;
            }
            self.retire_upgraded_intrinsic_declaration(old)?;
        }
        Ok(upgraded)
    }
    /// Complete reader compatibility conversion after all executable users
    /// have been rewritten. Metadata references follow LLVM deletion rules.
    pub(super) fn retire_upgraded_intrinsic_declaration(
        &mut self,
        old: FunctionId,
    ) -> Result<(), IrError> {
        let old_value = self.function(old)?.value;
        self.remove_dead_constant_users(old_value)?;
        // LLVM deletion nulls weak metadata references to the old function.
        // Keep the native wrapper identities, but retire their old value
        // input slots; metadata-as-value canonicalizes null to an empty node.
        let uses = self.value(old_value)?.uses().to_vec();
        for &slot in &uses {
            let operand = *self.operand(slot)?;
            if operand.value != Some(old_value) {
                return Err(IrError::BrokenLink);
            }
            match operand.owner {
                OperandOwner::Metadata(id) => {
                    let data = self.metadata_nodes[id.slot]
                        .data
                        .as_mut()
                        .ok_or(IrError::InvalidMetadata)?;
                    let field = match data {
                        MetadataNodeData::Tuple { operands, .. } => &mut operands[operand.index],
                        MetadataNodeData::Specialized { fields, .. } => {
                            &mut fields[operand.index].1
                        }
                    };
                    if !matches!(field, MetadataValue::TypedValue { operand: actual, .. } if *actual == slot)
                    {
                        return Err(IrError::BrokenLink);
                    }
                    *field = MetadataValue::Null;
                }
                OperandOwner::MetadataAsValue(id) => {
                    let empty = self.add_inline_metadata(
                        false,
                        MetadataNodeData::Tuple {
                            operands: Vec::new(),
                        },
                    )?;
                    let wrapper = self.metadata_values[id.slot]
                        .as_mut()
                        .ok_or(IrError::InvalidHandle)?;
                    if !matches!(wrapper.data, MetadataAsValueData::Value { operand: actual, .. } if actual == slot)
                    {
                        return Err(IrError::BrokenLink);
                    }
                    wrapper.data = MetadataAsValueData::Node(empty);
                    if wrapper.scope == Some(old) {
                        wrapper.scope = None;
                    }
                }
                _ => return Err(IrError::InvalidCall),
            }
            self.operands[slot.slot] = None;
        }
        self.values[old_value.slot].uses.clear();
        self.erase_function_declaration(old)?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn native_upgrade_preserves_instruction_bundle_metadata_and_surviving_argument_identities() {
        let mut module = crate::llvm_parse::parse_module("declare void @old(ptr, i8, i64, i32, i1)\ndefine void @f(ptr %p) {\nentry:\n call void @old(ptr %p, i8 0, i64 8, i32 4, i1 false) [\"deopt\"(ptr %p)], !annotation !0\n ret void\n}\n!0 = !{!\"annotation\"}\n").unwrap();
        let old = module.functions().find(|(_, f)| f.declaration).unwrap().0;
        let old_value = module.function(old).unwrap().value;
        let arguments = module.function(old).unwrap().arguments.clone();
        let f = module.functions().find(|(_, f)| !f.declaration).unwrap().0;
        let block = module.function(f).unwrap().blocks[0];
        let call = module.block(block).unwrap().instructions[0];
        let p = module.function(f).unwrap().arguments[0];
        let instruction = module.instruction(call).unwrap();
        let slots = instruction.operands.clone();
        let metadata = instruction.metadata.clone();
        let bundle = instruction.bundle_inputs(0).unwrap()[0];
        // Renaming into a known intrinsic now requires its immediate
        // contract to be present, including this legacy alignment position.
        module
            .set_argument_attributes(old, 3, vec![Attribute::Flag(AttributeKind::ImmArg)])
            .unwrap();
        module
            .set_name(old_value, Some("llvm.memset.p0.i64".into()))
            .unwrap();
        assert_eq!(module.upgrade_legacy_memory_intrinsics(), Ok(1));
        let instruction = module.instruction(call).unwrap();
        assert_eq!(instruction.parent, block);
        assert_eq!(instruction.metadata, metadata);
        assert_eq!(instruction.bundle_inputs(0), Some(&[bundle][..]));
        assert_eq!(&instruction.operands[..5], &slots[..5]);
        assert!(matches!(
            module.operand(slots[5]),
            Err(IrError::InvalidHandle)
        ));
        assert!(matches!(module.function(old), Err(IrError::InvalidHandle)));
        for arg in arguments {
            assert!(matches!(module.value(arg), Err(IrError::InvalidHandle)));
        }
        assert_eq!(module.block(block).unwrap().instructions[0], call);
        module.verify().unwrap();
        let hint = module.reserve_use_list_order(Some(f), vec![1, 0]).unwrap();
        module
            .set_use_list_target(hint, UseListTarget::Value(p))
            .unwrap();
        assert_eq!(module.upgrade_legacy_memory_intrinsics(), Ok(0));
        assert!(module.use_list_order_is_active(hint).unwrap());
        module.verify().unwrap();
    }
}
