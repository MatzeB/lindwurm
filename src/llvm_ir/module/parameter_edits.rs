//! Checked selection/reordering of existing function parameters.
use super::*;

fn remap_attributes(
    attributes: &[Attribute],
    mapping: &[Option<usize>],
) -> Result<Vec<Attribute>, IrError> {
    let index = |old: u32| -> Result<Option<u32>, IrError> {
        mapping
            .get(old as usize)
            .ok_or(IrError::InvalidAttribute)?
            .map(|new| u32::try_from(new).map_err(|_| IrError::InvalidAttribute))
            .transpose()
    };
    let mut remapped = Vec::new();
    for attribute in attributes {
        if let Attribute::AllocationSize {
            element_size_argument,
            number_of_elements_argument,
        } = attribute
        {
            let Some(element_size_argument) = index(*element_size_argument)? else {
                continue;
            };
            let number_of_elements_argument = if let Some(old) = number_of_elements_argument {
                let Some(new) = index(*old)? else { continue };
                Some(new)
            } else {
                None
            };
            remapped.push(Attribute::AllocationSize {
                element_size_argument,
                number_of_elements_argument,
            });
        } else {
            remapped.push(attribute.clone());
        }
    }
    Ok(remapped)
}

enum GroupPlan {
    Retain(AttributeGroupId),
    Copy {
        number: u64,
        attributes: Vec<Attribute>,
    },
}

impl Module {
    /// Select/reorder this function's existing arguments and set variadicness.
    /// Every supplied value must be a distinct current argument of the function.
    /// Removed arguments must have no uses, including metadata/debug references.
    /// Surviving values, types, names, uses and parameter attributes keep their
    /// identity; their Argument indices follow the new order. Removed handles
    /// are retired. Returns old-index -> optional new-index for call-site repair.
    ///
    /// Allocsize indices follow argument identity; the attribute is dropped if
    /// a referenced argument is removed. A changed shared attribute group is
    /// cloned for this function; other users and unchanged groups keep identity.
    /// Position-sensitive parameter attributes and known intrinsic immediate
    /// requirements are checked at their new indices before any mutation.
    /// A no-op preserves use hints; real edits invalidate them conservatively.
    ///
    /// Return type, function value, body, metadata and other properties remain
    /// intact. Call-site signatures/arguments, ABI-dependent metadata and
    /// semantics are the caller's responsibility; opaque-pointer calls may
    /// remain verifiable while no longer matching the new function prototype.
    pub fn set_function_parameters(
        &mut self,
        function: FunctionId,
        arguments: &[ValueId],
        variadic: bool,
    ) -> Result<Vec<Option<usize>>, IrError> {
        let original = self.function(function)?;
        if original.arguments.len() != original.argument_attributes.len() {
            return Err(IrError::BrokenLink);
        }
        let mut mapping = vec![None; original.arguments.len()];
        let mut parameter_types = Vec::new();
        let mut parameter_refs = Vec::new();
        let mut parameter_attributes = Vec::new();
        for (new, &argument) in arguments.iter().enumerate() {
            let value = self.value(argument)?;
            let ValueKind::Argument {
                function: owner,
                index,
            } = value.kind
            else {
                return Err(IrError::InvalidArgumentList);
            };
            if owner != function {
                return Err(IrError::CrossFunction);
            }
            if original.arguments.get(index) != Some(&argument) {
                return Err(IrError::BrokenLink);
            }
            if mapping[index].replace(new).is_some() {
                return Err(IrError::InvalidArgumentList);
            }
            parameter_types.push(&self.types[value.ty]);
            parameter_refs.push(value.ty);
            parameter_attributes.push(original.argument_attributes[index].clone());
        }
        if original.arguments == arguments && original.variadic == variadic {
            return Ok(mapping);
        }
        let removed: Vec<_> = original
            .arguments
            .iter()
            .enumerate()
            .filter(|(old, _)| mapping[*old].is_none())
            .map(|(_, &id)| id)
            .collect();
        for &argument in &removed {
            if !self.value(argument)?.uses.is_empty() {
                return Err(IrError::LiveUses);
            }
        }
        let attributes = remap_attributes(&original.attributes, &mapping)?;
        let mut effective = attributes.clone();
        let mut groups = Vec::new();
        let mut occupied = HashSet::default();
        let mut number =
            u64::try_from(self.attribute_groups.len()).map_err(|_| IrError::InvalidAttribute)?;
        let mut copies = HashMap::default();
        for &group in &original.attribute_groups {
            let original = self
                .attribute_group(group)?
                .attributes
                .as_deref()
                .ok_or(IrError::InvalidAttribute)?;
            let remapped = remap_attributes(original, &mapping)?;
            effective.extend(remapped.iter().cloned());
            if remapped == original {
                groups.push(GroupPlan::Retain(group));
            } else if !remapped.is_empty() {
                let number = if let Some(&number) = copies.get(&group) {
                    number
                } else {
                    while self.attribute_group_numbers.contains_key(&number)
                        || occupied.contains(&number)
                    {
                        number = number.checked_add(1).ok_or(IrError::InvalidAttribute)?;
                    }
                    occupied.insert(number);
                    copies.insert(group, number);
                    number
                };
                groups.push(GroupPlan::Copy {
                    number,
                    attributes: remapped,
                });
            }
        }
        let attribute_slices: Vec<_> = parameter_attributes.iter().map(Vec::as_slice).collect();
        self.check_parameter_attribute_signature(
            &self.types[original.return_type],
            &parameter_types,
            &attribute_slices,
            SignatureAttributeContext::Function,
        )?;
        for (attributes, ty) in parameter_attributes.iter().zip(&parameter_types) {
            self.check_value_attributes(attributes, AttributePosition::Parameter, ty)?;
        }
        super::intrinsic_uses::check_immediate_parameter_attributes(
            self.value_name(original.value)?,
            &parameter_attributes,
        )?;
        // Check the planned effective list without allocating any group handles.
        self.check_function_attribute_set(&effective, &[], Some(&parameter_refs), true, None)?;

        // Everything below is an infallible commit of the prevalidated plan.
        let mut group_ids = Vec::new();
        for group in groups {
            match group {
                GroupPlan::Retain(id) => group_ids.push(id),
                GroupPlan::Copy { number, attributes } => {
                    if let Some(&id) = self.attribute_group_numbers.get(&number) {
                        group_ids.push(id);
                        continue;
                    }
                    let id = AttributeGroupId {
                        module: self.id,
                        slot: self.attribute_groups.len(),
                    };
                    self.attribute_groups.push(AttributeGroup {
                        number,
                        attributes: Some(attributes),
                    });
                    self.attribute_group_numbers.insert(number, id);
                    self.items.push(ModuleItem::AttributeGroup(id));
                    group_ids.push(id);
                }
            }
        }
        for (index, &argument) in arguments.iter().enumerate() {
            self.values[argument.slot].kind = ValueKind::Argument { function, index };
        }
        for argument in removed {
            self.names.remove(&argument);
            self.values[argument.slot].kind = ValueKind::Erased;
        }
        let data = self.functions[function.slot].as_mut().unwrap();
        data.arguments = arguments.to_vec();
        data.argument_attributes = parameter_attributes;
        data.variadic = variadic;
        data.attributes = attributes;
        data.attribute_groups = group_ids;
        self.discard_use_list_orders();
        Ok(mapping)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn invalid_position_attributes_leave_planned_group_copies_and_signature_uncommitted() {
        let source = "declare ptr @f(i64 %size, i64 %padding, ptr inalloca(i32) %frame) #0\nattributes #0 = { allocsize(0) nounwind }\n";
        let mut module = crate::llvm_parse::parse_module(source).unwrap();
        let (f, data) = module.functions().next().unwrap();
        let args = data.arguments.clone();
        let groups = data.attribute_groups.clone();
        let counts = (
            module.values.len(),
            module.operands.len(),
            module.attribute_groups.len(),
            module.items.len(),
        );
        let numbers = module.attribute_group_numbers.clone();
        let kinds: Vec<_> = module.values.iter().map(|v| v.kind).collect();
        let before = crate::llvm_print::print_module(&module).unwrap();
        // Allocsize would need a cloned group, but moving inalloca away from
        // the last formal parameter must fail before that clone is allocated.
        assert_eq!(
            module.set_function_parameters(f, &[args[2], args[1], args[0]], false),
            Err(IrError::InvalidAttribute)
        );
        assert_eq!(
            (
                module.values.len(),
                module.operands.len(),
                module.attribute_groups.len(),
                module.items.len()
            ),
            counts
        );
        assert_eq!(module.attribute_group_numbers, numbers);
        assert_eq!(
            module.values.iter().map(|v| v.kind).collect::<Vec<_>>(),
            kinds
        );
        assert_eq!(module.function(f).unwrap().arguments, args);
        assert_eq!(module.function(f).unwrap().attribute_groups, groups);
        assert_eq!(crate::llvm_print::print_module(&module).unwrap(), before);
    }

    #[test]
    fn intrinsic_parameter_reordering_checks_immediates_before_committing_groups_or_handles() {
        let mut module = Module::new();
        let f = module
            .add_function_signature(
                "llvm.localrecover",
                Type::Pointer { address_space: 0 },
                false,
                true,
            )
            .unwrap();
        let first = module
            .add_argument(
                f,
                Type::Pointer { address_space: 0 },
                Some("function".into()),
            )
            .unwrap();
        let second = module
            .add_argument(f, Type::Pointer { address_space: 0 }, Some("frame".into()))
            .unwrap();
        let index = module
            .add_argument(f, Type::Integer(32), Some("index".into()))
            .unwrap();
        let group = module
            .define_attribute_group(
                17,
                vec![
                    Attribute::AllocationSize {
                        element_size_argument: 2,
                        number_of_elements_argument: None,
                    },
                    Attribute::Flag(AttributeKind::NoUnwind),
                ],
            )
            .unwrap();
        module.add_function_attribute_group(f, group).unwrap();
        module.verify().unwrap();
        let before = format!("{module:?}");
        let counts = (
            module.values.len(),
            module.operands.len(),
            module.attribute_groups.len(),
            module.items.len(),
        );
        let numbers = module.attribute_group_numbers.clone();
        // Removing the immediate would remap allocsize away and copy the
        // remaining nounwind group. Reordering would move ImmArg to slot zero.
        for arguments in [vec![first, second], vec![index, first, second]] {
            assert_eq!(
                module.set_function_parameters(f, &arguments, false),
                Err(IrError::InvalidAttribute)
            );
            assert_eq!(format!("{module:?}"), before);
            assert_eq!(
                (
                    module.values.len(),
                    module.operands.len(),
                    module.attribute_groups.len(),
                    module.items.len()
                ),
                counts
            );
            assert_eq!(module.attribute_group_numbers, numbers);
            module.verify().unwrap();
        }
        assert_eq!(
            module
                .set_function_parameters(f, &[second, first, index], false)
                .unwrap(),
            vec![Some(1), Some(0), Some(2)]
        );
        assert_eq!(module.function(f).unwrap().attribute_groups(), &[group]);
        assert_eq!(
            module.function(f).unwrap().arguments(),
            &[second, first, index]
        );
        assert_eq!(
            module.value(first).unwrap().kind,
            ValueKind::Argument {
                function: f,
                index: 1
            }
        );
        assert_eq!(
            module.value(second).unwrap().kind,
            ValueKind::Argument {
                function: f,
                index: 0
            }
        );
        module.verify().unwrap();
    }
}
