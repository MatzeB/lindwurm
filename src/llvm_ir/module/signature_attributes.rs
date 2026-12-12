//! Attribute constraints involving multiple parameters or the return type.
use super::preallocated_protocol::PreallocatedIntrinsic;
use super::*;
use crate::llvm_ir::attributes::AttributeKindSet;
use smallvec::SmallVec;

#[derive(Clone, Copy)]
pub(super) enum SignatureAttributeContext {
    Function,
    Call {
        fixed_parameters: usize,
        /// None while the callee operand has not been linked yet.
        statepoint: Option<bool>,
    },
}

pub(super) fn is_statepoint_name(name: Option<&super::super::ValueName>) -> bool {
    name.and_then(super::super::ValueName::as_bytes)
        .is_some_and(|name| {
            name == b"llvm.experimental.gc.statepoint"
                || name.starts_with(b"llvm.experimental.gc.statepoint.")
        })
}

impl Module {
    pub(super) fn check_function_name_change(
        &self,
        value: ValueId,
        name: Option<&super::super::ValueName>,
    ) -> Result<(), IrError> {
        let data = self.value(value)?;
        let ValueKind::Function(function) = data.kind else {
            return Ok(());
        };
        if !self.defer_instruction_metadata_contracts {
            self.check_intrinsic_name_change(value, name)?;
            self.check_assume_name_change(value, name)?;
        }
        if PreallocatedIntrinsic::from_name(name)
            != PreallocatedIntrinsic::from_name(self.value_name(value)?)
            && !self.defer_instruction_metadata_contracts
        {
            let view = StorageContractView {
                name: Some((value, name)),
                ..StorageContractView::default()
            };
            self.check_preallocated_users(value, view)?;
        }
        let statepoint = is_statepoint_name(name);
        if statepoint == is_statepoint_name(self.value_name(value)?) {
            return if self.defer_instruction_metadata_contracts {
                Ok(())
            } else {
                self.check_special_function_name(function, name)
            };
        }
        let function_value = value;
        let mut pending = vec![value];
        let mut seen = HashSet::default();
        while let Some(value) = pending.pop() {
            if !seen.insert(value) {
                continue;
            }
            for slot in self.uses(value)? {
                if let OperandOwner::Constant(owner) = self.operand(slot)?.owner {
                    pending.push(owner);
                }

                let operand = self.operand(slot)?;
                if operand.index == 0
                    && let OperandOwner::Instruction(instruction) = operand.owner
                    && let Some(properties) = self.instruction(instruction)?.call_properties()
                    && self.strip_constant_identities(value)? == function_value
                {
                    self.check_call_signature_attributes(properties, Some(statepoint))?;
                }
            }
        }
        if !self.defer_instruction_metadata_contracts {
            self.check_special_function_name(function, name)?;
        }
        Ok(())
    }

    // LLVM's returned attribute uses Type::canLosslesslyBitCastTo rather than
    // general bitcast legality: equal-width integer/FP scalars are not enough.
    fn returned_types_are_compatible(&self, source: &Type, dest: &Type) -> Result<bool, IrError> {
        let (Some(source_type), Some(dest_type)) =
            (self.attribute_type(source)?, self.attribute_type(dest)?)
        else {
            return Ok(true); // Deferred aliases are checked again by verify.
        };
        if self.bound_shape(source).map_err(|_| IrError::InvalidType)?
            == self.bound_shape(dest).map_err(|_| IrError::InvalidType)?
        {
            return Ok(true);
        }
        // Identified structs retain nominal identity even with equal bodies.
        let nominal = |original: &Type, resolved: &Type| {
            matches!(original, Type::Named(_) | Type::Identified(_))
                && matches!(
                    resolved,
                    Type::Struct { .. } | Type::Identified(_) | Type::Named(_)
                )
        };
        if nominal(source, source_type) || nominal(dest, dest_type) {
            return Ok(false);
        }
        if source_type == dest_type {
            return Ok(true);
        }
        if !source_type.is_first_class() || !dest_type.is_first_class() {
            return Ok(false);
        }
        match (source_type, dest_type) {
            (Type::Vector { .. }, Type::Vector { .. }) => {
                let width = |ty: &Type| -> Result<Option<(u128, bool)>, IrError> {
                    let Type::Vector {
                        count,
                        scalable,
                        element,
                    } = ty
                    else {
                        unreachable!()
                    };
                    let Some(element) = self.attribute_type(&self.types[*element])? else {
                        return Ok(None);
                    };
                    // LLVM's primitive size query reports zero for pointers;
                    // this is a type query, independent of target data layout.
                    let bits = match element {
                        Type::Integer(bits) | Type::Byte(bits) => *bits,
                        _ => super::float_width(element).unwrap_or(0),
                    };
                    Ok(Some((u128::from(bits) * u128::from(*count), *scalable)))
                };
                Ok(match (width(source_type)?, width(dest_type)?) {
                    (Some(a), Some(b)) => a == b,
                    _ => true,
                })
            }
            (
                Type::Vector {
                    scalable: false,
                    count,
                    element,
                },
                Type::X86Mmx | Type::X86Amx,
            )
            | (
                Type::X86Mmx | Type::X86Amx,
                Type::Vector {
                    scalable: false,
                    count,
                    element,
                },
            ) => {
                let Some(element) = self.attribute_type(&self.types[*element])? else {
                    return Ok(true);
                };
                let bits = match element {
                    Type::Integer(bits) | Type::Byte(bits) => *bits,
                    _ => super::float_width(element).unwrap_or(0),
                };
                let special =
                    if matches!(source_type, Type::X86Mmx) || matches!(dest_type, Type::X86Mmx) {
                        64
                    } else {
                        8192
                    };
                Ok(u128::from(bits) * u128::from(*count) == special)
            }
            _ => Ok(false),
        }
    }

    pub(super) fn check_parameter_attribute_signature(
        &self,
        return_type: &Type,
        parameter_types: &[&Type],
        attributes: &[&[Attribute]],
        context: SignatureAttributeContext,
    ) -> Result<(), IrError> {
        use AttributeKind::*;
        if attributes.len() != parameter_types.len() {
            return Err(IrError::BrokenLink);
        }
        let (fixed, statepoint) = match context {
            SignatureAttributeContext::Function => (parameter_types.len(), Some(false)),
            SignatureAttributeContext::Call {
                fixed_parameters,
                statepoint,
            } => (fixed_parameters, statepoint),
        };
        let mut unique = AttributeKindSet::default();
        for (index, (&ty, &attributes)) in parameter_types.iter().zip(attributes).enumerate() {
            let kinds: AttributeKindSet = attributes.iter().filter_map(Attribute::kind).collect();
            let anywhere = [Nest, Returned];
            let in_fixed = [StructRet, SwiftSelf, SwiftAsync, SwiftError];
            let in_fixed = if index < fixed { &in_fixed[..] } else { &[] };
            for &kind in anywhere.iter().chain(in_fixed) {
                if kinds.contains(kind) && !unique.insert(kind) {
                    return Err(IrError::InvalidAttribute);
                }
            }
            if kinds.contains(Returned) && !self.returned_types_are_compatible(ty, return_type)? {
                return Err(IrError::InvalidAttribute);
            }
            if kinds.contains(StructRet) {
                if index < fixed {
                    if index > 1 {
                        return Err(IrError::InvalidAttribute);
                    }
                } else if statepoint == Some(false) {
                    // Statepoint's variadic operands describe its wrapped call.
                    return Err(IrError::InvalidAttribute);
                }
                if matches!(context, SignatureAttributeContext::Function)
                    && self
                        .attribute_type(return_type)?
                        .is_some_and(|ty| *ty != Type::Void)
                {
                    return Err(IrError::InvalidAttribute);
                }
            }
            if kinds.contains(InAlloca) {
                let end = if index < fixed {
                    fixed
                } else {
                    parameter_types.len()
                };
                if index + 1 != end {
                    return Err(IrError::InvalidAttribute);
                }
            }
        }
        Ok(())
    }

    pub(super) fn check_function_signature_attributes(
        &self,
        id: FunctionId,
        replacement: Option<(usize, &[Attribute])>,
    ) -> Result<(), IrError> {
        // The reader installs attributes while still building the signature.
        if self.defer_type_binding {
            return Ok(());
        }
        let function = self.function(id)?;
        let parameters = self.function_parameter_types(id)?;
        let mut attributes: Vec<_> = function
            .argument_attributes
            .iter()
            .map(Vec::as_slice)
            .collect();
        if let Some((index, proposed)) = replacement {
            *attributes.get_mut(index).ok_or(IrError::InvalidHandle)? = proposed;
        }
        self.check_parameter_attribute_signature(
            &self.types[function.return_type],
            &parameters,
            &attributes,
            SignatureAttributeContext::Function,
        )
    }

    pub(super) fn check_call_signature_attributes(
        &self,
        properties: &CallProperties,
        statepoint: Option<bool>,
    ) -> Result<(), IrError> {
        let fixed_parameters = match properties.function_type.map(|ty| &self.types[ty]) {
            Some(Type::Function { parameters, .. }) => parameters.len(),
            _ => properties.argument_types.len(),
        };
        self.check_parameter_attribute_signature(
            &self.types[properties.return_type],
            &properties
                .argument_types
                .iter()
                .map(|&ty| &self.types[ty])
                .collect::<SmallVec<[_; 8]>>(),
            &properties
                .argument_attributes
                .iter()
                .map(Vec::as_slice)
                .collect::<SmallVec<[_; 8]>>(),
            SignatureAttributeContext::Call {
                fixed_parameters,
                statepoint,
            },
        )
    }
}
