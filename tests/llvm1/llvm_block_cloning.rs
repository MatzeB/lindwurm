use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn block(module: &Module, f: FunctionId, index: usize) -> BlockId {
    module.function(f).unwrap().blocks()[index]
}
fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}
fn mapped(copy: &BlockClone, value: ValueId) -> ValueId {
    copy.values
        .iter()
        .find(|&&(old, _)| old == value)
        .unwrap()
        .1
}

#[test]
fn native_self_loop_phi_and_forward_definitions_map_to_fresh_local_values() {
    let mut module = Module::new();
    let f = module.add_function("f");
    let entry = module.append_block(f, Some("entry".into())).unwrap();
    module
        .append_instruction_with_operands(entry, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    let source = module.append_block(f, Some("loop".into())).unwrap();
    let phi = module
        .append_instruction(
            source,
            Opcode::Phi,
            Some((TypeRef::I32, Some("i".into()))),
            2,
        )
        .unwrap();
    let value = module.instruction(phi).unwrap().result.unwrap();
    let label = module.block(source).unwrap().value;
    let slots = module.instruction(phi).unwrap().operands().to_vec();
    module
        .set_operands(&[(slots[0], value), (slots[1], label)])
        .unwrap();
    module
        .append_instruction_with_operands(
            source,
            Opcode::Br,
            None,
            InstructionData::Plain,
            &[label],
        )
        .unwrap();
    let source_data = format!("{:?}", module.block(source).unwrap());
    let copy = module
        .clone_block_to_end(source, f, Some("copy".into()), &[])
        .unwrap();
    assert_eq!(copy.instructions.len(), 2);
    assert_eq!(copy.values.len(), 2);
    assert_ne!(mapped(&copy, value), value);
    assert_eq!(
        module.value_function(mapped(&copy, value)).unwrap(),
        Some(f)
    );
    let cloned_phi = copy.instructions[0].1;
    let operands = module
        .instruction(cloned_phi)
        .unwrap()
        .phi_incomings()
        .unwrap()
        .next()
        .unwrap();
    assert_eq!(
        module.operand(operands.value).unwrap().value,
        Some(mapped(&copy, value))
    );
    assert_eq!(
        module.operand(operands.predecessor).unwrap().value,
        Some(mapped(&copy, label))
    );
    assert_eq!(module.successors(copy.block).unwrap(), vec![copy.block]);
    assert_eq!(format!("{:?}", module.block(source).unwrap()), source_data);
    stable(&module);
}

#[test]
fn cross_function_records_wrappers_and_argument_lists_follow_forward_result_maps() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_debug_records.ll")).unwrap();
    let f = function(&module, "records");
    let source = block(&module, f, 0);
    let args = module.function(f).unwrap().arguments().to_vec();
    let original_items = module.block(source).unwrap().items().to_vec();
    let original_records: Vec<_> = original_items
        .iter()
        .filter_map(|item| match item {
            BlockItem::DebugRecord(id) => {
                Some((*id, module.debug_record(*id).unwrap().operands().to_vec()))
            }
            _ => None,
        })
        .collect();
    let g = module
        .add_function_with_type("g", Type::Integer(32))
        .unwrap();
    let x = module
        .add_argument(g, Type::Integer(32), Some("x".into()))
        .unwrap();
    let p = module
        .add_argument(g, Type::Pointer { address_space: 0 }, Some("p".into()))
        .unwrap();
    let copy = module
        .clone_block_to_end(
            source,
            g,
            Some("entry".into()),
            &[(args[0], x), (args[1], p)],
        )
        .unwrap();
    assert_eq!(copy.debug_records.len(), original_records.len());
    let new_items = module.block(copy.block).unwrap().items();
    assert_eq!(new_items.len(), original_items.len());
    for (old, new) in original_items.iter().zip(new_items) {
        assert_eq!(
            matches!(old, BlockItem::Instruction(_)),
            matches!(new, BlockItem::Instruction(_))
        );
    }
    // The first record precedes the result definition it describes.
    let record = module.debug_record(copy.debug_records[0].1).unwrap();
    let wrapper_value = module.operand(record.operands()[0]).unwrap().value.unwrap();
    let ValueKind::MetadataAsValue(wrapper) = module.value(wrapper_value).unwrap().kind else {
        panic!()
    };
    let MetadataAsValueData::Value { operand, .. } =
        module.metadata_as_value(wrapper).unwrap().data()
    else {
        panic!()
    };
    let later = module
        .instruction(copy.instructions[0].0)
        .unwrap()
        .result
        .unwrap();
    assert_eq!(
        module.operand(*operand).unwrap().value,
        Some(mapped(&copy, later))
    );
    let mut found_list = false;
    for &(_, id) in &copy.debug_records {
        for &slot in module.debug_record(id).unwrap().operands() {
            let value = module.operand(slot).unwrap().value.unwrap();
            let ValueKind::MetadataAsValue(wrapper) = module.value(value).unwrap().kind else {
                panic!()
            };
            if let MetadataAsValueData::Node(node) =
                module.metadata_as_value(wrapper).unwrap().data()
                && let Some(values) = module.debug_argument_list(*node).unwrap()
            {
                found_list = true;
                assert!(values.iter().all(|&v| {
                    module
                        .value_function(v)
                        .unwrap()
                        .is_none_or(|owner| owner == g)
                }));
            }
        }
    }
    assert!(found_list);
    assert_eq!(module.block(source).unwrap().items(), original_items);
    for (id, slots) in original_records {
        assert_eq!(module.debug_record(id).unwrap().operands(), slots);
    }
    stable(&module);
}

#[test]
fn assignment_identity_is_fresh_consistent_and_propagates_through_metadata_parents() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/block_clone_assignment.ll")).unwrap();
    let f = function(&module, "f");
    let source = block(&module, f, 0);
    let store = module.block(source).unwrap().instructions()[0];
    let old = module.instruction(store).unwrap().metadata()[0].node;
    let old_container = module.instruction(store).unwrap().metadata()[1].node;
    let copy = module.clone_block_to_end(source, f, None, &[]).unwrap();
    let metadata = module
        .instruction(copy.instructions[0].1)
        .unwrap()
        .metadata();
    let fresh = metadata[0].node;
    assert_eq!(copy.assignment_ids, vec![(old, fresh)]);
    assert_ne!(fresh, old);
    assert!(module.metadata_node(fresh).unwrap().distinct);
    let container = module
        .metadata_node(metadata[1].node)
        .unwrap()
        .data
        .as_ref()
        .unwrap();
    assert!(
        container
            .values()
            .all(|field| *field == MetadataValue::Node(fresh))
    );
    let record = module.debug_record(copy.debug_records[0].1).unwrap();
    let value = module.operand(record.operands()[3]).unwrap().value.unwrap();
    let ValueKind::MetadataAsValue(wrapper) = module.value(value).unwrap().kind else {
        panic!()
    };
    assert_eq!(
        module.metadata_as_value(wrapper).unwrap().data(),
        &MetadataAsValueData::Node(fresh)
    );
    assert_eq!(module.instruction(store).unwrap().metadata()[0].node, old);
    assert_eq!(
        module.instruction(store).unwrap().metadata()[1].node,
        old_container
    );
    stable(&module);
}

#[test]
fn callers_can_repair_external_successor_phis_with_returned_value_and_block_maps() {
    let mut module = llvm_parse::parse_module("define i32 @f(i32 %x) {\nentry: br label %body\nbody:\n %sum = add i32 %x, 1\n br label %join\njoin:\n %phi = phi i32 [%sum, %body]\n ret i32 %phi\n}\n").unwrap();
    let f = function(&module, "f");
    let source = block(&module, f, 1);
    let join = block(&module, f, 2);
    let sum = module
        .instruction(module.block(source).unwrap().instructions()[0])
        .unwrap()
        .result
        .unwrap();
    let phi = module.block(join).unwrap().instructions()[0];
    let copy = module
        .clone_block_to_end(source, f, Some("copy".into()), &[])
        .unwrap();
    assert_eq!(module.successors(copy.block).unwrap(), vec![join]);
    module
        .set_phi_incomings(phi, &[(sum, source), (mapped(&copy, sum), copy.block)])
        .unwrap();
    stable(&module);
}

#[test]
fn late_return_type_failure_rolls_back_all_arenas_layout_names_uses_and_hints() {
    let source_text = include_str!("../fixtures/value_graph_debug_records.ll").replacen(
        "}\n",
        " uselistorder i32 %x, {1, 0}\n}\n",
        1,
    );
    let mut module = llvm_parse::parse_module(&source_text).unwrap();
    let f = function(&module, "records");
    let source = block(&module, f, 0);
    let args = module.function(f).unwrap().arguments().to_vec();
    let hint = module.function(f).unwrap().use_list_orders()[0];
    assert!(module.use_list_order_is_active(hint).unwrap());
    let g = module
        .add_function_with_type("g", Type::Integer(64))
        .unwrap();
    let x = module.add_argument(g, Type::Integer(32), None).unwrap();
    let p = module
        .add_argument(g, Type::Pointer { address_space: 0 }, None)
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.clone_block_to_end(
            source,
            g,
            Some("failed".into()),
            &[(args[0], x), (args[1], p)]
        ),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(format!("{module:?}"), before);
    assert!(module.use_list_order_is_active(hint).unwrap());
    // g is deliberately still a staged definition, exactly as before the call.
    assert!(module.function(g).unwrap().blocks().is_empty());
}

#[test]
fn global_argument_list_wrappers_become_local_when_constants_map_to_destination_values() {
    let mut module = Module::new();
    let f = module.add_function("f");
    let source = module.append_block(f, None).unwrap();
    let constant = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let list = module.add_debug_argument_list(&[constant]).unwrap();
    let wrapper = module
        .add_metadata_as_value(None, MetadataAsValueData::Node(list))
        .unwrap();
    let value = module.metadata_as_value(wrapper).unwrap().value;
    let other = module
        .add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    let other = module
        .add_metadata_as_value(None, MetadataAsValueData::Node(other))
        .unwrap();
    let other = module.metadata_as_value(other).unwrap().value;
    let record = module
        .append_debug_record(source, DebugRecordKind::Value)
        .unwrap();
    let slots = module.debug_record(record).unwrap().operands().to_vec();
    module
        .set_operands(
            &slots
                .into_iter()
                .zip([value, other, other, other])
                .collect::<Vec<_>>(),
        )
        .unwrap();
    module
        .append_instruction_with_operands(source, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    let g = module.add_function("g");
    let x = module.add_argument(g, Type::Integer(32), None).unwrap();
    let copy = module
        .clone_block_to_end(source, g, None, &[(constant, x)])
        .unwrap();
    let copied_wrapper_value = mapped(&copy, value);
    let ValueKind::MetadataAsValue(copied_wrapper) =
        module.value(copied_wrapper_value).unwrap().kind
    else {
        panic!()
    };
    assert_eq!(
        module.metadata_as_value(copied_wrapper).unwrap().scope(),
        Some(g)
    );
    let MetadataAsValueData::Node(copied_list) =
        module.metadata_as_value(copied_wrapper).unwrap().data()
    else {
        panic!()
    };
    assert_eq!(
        module.debug_argument_list(*copied_list).unwrap(),
        Some(vec![x])
    );
    assert_eq!(module.metadata_as_value(wrapper).unwrap().scope(), None);
    assert_eq!(
        module.debug_argument_list(list).unwrap(),
        Some(vec![constant])
    );
    stable(&module);
}

#[test]
fn exception_pad_blocks_preserve_clauses_and_remap_resume_aggregates() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_landingpad.ll")).unwrap();
    let f = function(&module, "exception");
    let source = block(&module, f, 2);
    let pad = module.block(source).unwrap().instructions()[0];
    let old = module.instruction(pad).unwrap().result.unwrap();
    let properties = module.instruction(pad).unwrap().data().clone();
    let copy = module
        .clone_block_to_end(source, f, Some("pad.copy".into()), &[])
        .unwrap();
    assert_eq!(
        module.instruction(copy.instructions[0].1).unwrap().data(),
        &properties
    );
    let resume = module.instruction(copy.instructions[1].1).unwrap();
    assert_eq!(
        module.operand(resume.operands()[0]).unwrap().value,
        Some(mapped(&copy, old))
    );
    stable(&module);
}

#[test]
fn callbr_blocks_can_target_explicitly_mapped_external_exits() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/callbr_result_edges.ll")).unwrap();
    let f = function(&module, "f");
    let source = block(&module, f, 0);
    let old_a = module.block(block(&module, f, 1)).unwrap().value;
    let old_b = module.block(block(&module, f, 2)).unwrap().value;
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let mut exits = vec![];
    for _ in 0..2 {
        let exit = module.append_block(f, None).unwrap();
        module
            .append_instruction_with_operands(
                exit,
                Opcode::Ret,
                None,
                InstructionData::Plain,
                &[zero],
            )
            .unwrap();
        exits.push(exit);
    }
    let copy = module
        .clone_block_to_end(
            source,
            f,
            None,
            &[
                (old_a, module.block(exits[0]).unwrap().value),
                (old_b, module.block(exits[1]).unwrap().value),
            ],
        )
        .unwrap();
    assert_eq!(module.successors(copy.block).unwrap(), exits);
    assert_eq!(
        module.instruction(copy.instructions[0].1).unwrap().opcode,
        Opcode::CallBr
    );
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn invalid_maps_foreign_targets_and_unmapped_cross_function_inputs_are_readonly_failures() {
    let mut module = llvm_parse::parse_module("define i32 @f(i32 %x) {\n %y = add i32 %x, %x\n ret i32 %y\n uselistorder i32 %x, {1, 0}\n}\ndefine i32 @g(i32 %x) { ret i32 %x }\ndeclare void @decl()\n").unwrap();
    let f = function(&module, "f");
    let g = function(&module, "g");
    let decl = function(&module, "decl");
    let source = block(&module, f, 0);
    let x = module.function(f).unwrap().arguments()[0];
    let y = module.function(g).unwrap().arguments()[0];
    let result = module
        .instruction(module.block(source).unwrap().instructions()[0])
        .unwrap()
        .result
        .unwrap();
    let hint = module.function(f).unwrap().use_list_orders()[0];
    let mut other = Module::new();
    let foreign = other.add_function("foreign");
    let before = format!("{module:?}");
    assert_eq!(
        module.clone_block_to_end(source, foreign, None, &[]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.clone_block_to_end(source, decl, None, &[]),
        Err(IrError::InvalidDeclaration)
    );
    assert_eq!(
        module.clone_block_to_end(source, g, None, &[]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        module.clone_block_to_end(source, g, None, &[(x, y), (x, x)]),
        Err(IrError::ConflictingValueMapping)
    );
    assert_eq!(
        module.clone_block_to_end(source, g, None, &[(result, y)]),
        Err(IrError::ConflictingValueMapping)
    );
    assert_eq!(format!("{module:?}"), before);
    assert!(module.use_list_order_is_active(hint).unwrap());
    stable(&module);
}
