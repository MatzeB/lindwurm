//! Atomic edits to call signatures, arguments and bundles without changing CFG edges.
use super::*;

impl Module {
    /// Set a call/invoke/callbr's properties and data operands together.
    /// `values` contains the callee, ordinary arguments, then flattened bundle
    /// inputs, matching CallProperties::input_types. CFG destinations are not
    /// supplied and retain their values, order and operand handles.
    ///
    /// Instruction/result identity, result type, position, names and metadata
    /// remain unchanged. Callee and ordinary argument slots survive by argument
    /// position; bundle slots survive by (bundle index, input index). New roles
    /// allocate fresh slots; removed roles retire their slots. Semantic
    /// validity and metadata facts remain the caller's responsibility.
    ///
    /// The final local types, scopes, flags and call contracts are checked
    /// together, including immarg, musttail and built-in bundles. Dominance,
    /// function-wide convergence and CFG/EH verification remain final gates.
    /// Failure restores links, use order, arena length and formatting hints;
    /// identical input is a no-op preserving use-list directives.
    pub fn set_call_properties_and_operands(
        &mut self,
        id: InstructionId,
        properties: CallProperties,
        values: &[ValueId],
    ) -> Result<(), IrError> {
        if !self.instruction(id)?.opcode.is_call_like() {
            return Err(IrError::InvalidCall);
        }
        let properties = self.prepare_call_properties(properties)?;
        let instruction = self.instruction(id)?;
        let input_count = properties
            .input_types()
            .count()
            .checked_add(1)
            .ok_or(IrError::InvalidOperandCount)?;
        if values.len() != input_count {
            return Err(IrError::InvalidOperandCount);
        }
        let old = instruction.call_operands().ok_or(IrError::InvalidCall)?;
        let mut slots = vec![Some(old.callee)];
        slots.extend((0..properties.argument_types.len()).map(|i| old.arguments.get(i).copied()));
        for (index, bundle) in properties.operand_bundles.iter().enumerate() {
            let previous = instruction.bundle_inputs(index).unwrap_or_default();
            slots.extend((0..bundle.input_types.len()).map(|i| previous.get(i).copied()));
        }
        let mut values = values.to_vec();
        for &destination in old.destinations {
            slots.push(Some(destination));
            values.push(
                self.operand(destination)?
                    .value
                    .ok_or(IrError::BrokenLink)?,
            );
        }
        let opcode = instruction.opcode;
        self.replace_instruction_state_with_slots(
            id,
            opcode,
            InstructionData::Call(Some(properties)),
            &values,
            &slots,
            false,
        )?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn late_failure_restores_exact_operand_arena_after_role_growth_and_shrinkage() {
        for grow in [false, true] {
            let mut module = crate::llvm_parse::parse_module(include_str!(
                "../../../tests/fixtures/call_edits.ll"
            ))
            .unwrap();
            let (function, data) = module
                .functions()
                .find(|(_, f)| module.name(f.value).unwrap() == Some(&b"ordinary"[..]))
                .unwrap();
            let x = data.arguments()[0];
            let hint = data.use_list_orders()[0];
            let id = module.block(data.blocks()[0]).unwrap().instructions()[0];
            let callee = module.named_global(b"old").unwrap();
            let original = module.instruction(id).unwrap();
            let slots = original.operands().to_vec();
            let mut properties = original.call_properties().unwrap().clone();
            let metadata = original.metadata().to_vec();
            let operands = module.operands.clone();
            let uses: Vec<_> = module
                .values
                .iter()
                .map(|v| module.use_list(v.uses).to_vec())
                .collect();
            let before = crate::llvm_print::print_module(&module).unwrap();
            let values = if grow {
                properties.argument_types.push(TypeRef::I64);
                properties.argument_attributes.push(vec![]);
                vec![callee, x, x, x, x]
            } else {
                properties.argument_types.clear();
                properties.argument_attributes.clear();
                properties.operand_bundles[0].input_types[0] = TypeRef::I64;
                vec![callee, x]
            };
            assert_eq!(
                module.set_call_properties_and_operands(id, properties, &values),
                Err(IrError::TypeMismatch)
            );
            assert_eq!(module.operands, operands);
            assert_eq!(
                module
                    .values
                    .iter()
                    .map(|v| module.use_list(v.uses).to_vec())
                    .collect::<Vec<_>>(),
                uses
            );
            assert_eq!(module.instruction(id).unwrap().operands(), slots);
            assert_eq!(module.instruction(id).unwrap().metadata(), metadata);
            assert!(module.use_list_order_is_active(hint).unwrap());
            assert_eq!(module.function(function).unwrap().blocks().len(), 1);
            assert_eq!(crate::llvm_print::print_module(&module).unwrap(), before);
        }
    }
}

#[cfg(test)]
mod call_attribute_tests {
    use std::sync::Arc;

    #[test]
    fn identical_groups_share_until_an_edit_and_distinct_groups_stay_distinct() {
        let module = crate::llvm_parse::parse_module(
            r#"
declare void @g(i32, ptr)
define void @f(ptr %p) {
  call void @g(i32 1, ptr nonnull %p) #0
  call void @g(i32 2, ptr nonnull %p) #0
  call void @g(i32 3, ptr nonnull %p) #1
  ret void
}
attributes #0 = { nounwind }
attributes #1 = { nounwind }
"#,
        )
        .unwrap();
        let (_, f) = module
            .functions()
            .find(|(_, f)| !f.blocks().is_empty())
            .unwrap();
        let ids = module.block(f.blocks()[0]).unwrap().instructions();
        let call = |index: usize| {
            module
                .instruction(ids[index])
                .unwrap()
                .call_properties()
                .unwrap()
        };
        let mut changed = call(0).clone();
        assert!(Arc::ptr_eq(
            &changed.call_attributes,
            &call(1).call_attributes
        ));
        assert_ne!(changed.attribute_groups, call(2).attribute_groups);
        changed.argument_attributes[1].clear();
        assert!(call(1).argument_attributes[0].is_empty());
        assert_eq!(call(1).argument_attributes[1].len(), 1);
        assert!(!Arc::ptr_eq(
            &changed.call_attributes,
            &call(1).call_attributes
        ));
    }
}
