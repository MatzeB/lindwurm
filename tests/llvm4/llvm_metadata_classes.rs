use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

const DEBUG: &str = "source_filename = \"debug.c\"\ndefine void @f(i32 %x) !dbg !4 {\nentry:\n #dbg_value(!DIArgList(i32 %x), !7, !DIExpression(DW_OP_LLVM_arg, 0), !8)\n ret void, !dbg !8\n}\n!llvm.dbg.cu = !{!0}\n!llvm.module.flags = !{!9, !10}\n!0 = distinct !DICompileUnit(language: DW_LANG_C11, file: !1, producer: \"test\", isOptimized: false, runtimeVersion: 0, emissionKind: FullDebug)\n!1 = !DIFile(filename: \"debug.c\", directory: \"\")\n!2 = !{null}\n!3 = !DISubroutineType(types: !2)\n!4 = distinct !DISubprogram(name: \"f\", scope: !1, file: !1, line: 1, type: !3, scopeLine: 1, spFlags: DISPFlagDefinition, unit: !0, retainedNodes: !5)\n!5 = !{!7}\n!6 = !DIBasicType(name: \"int\", size: 32, encoding: DW_ATE_signed)\n!7 = !DILocalVariable(name: \"x\", arg: 1, scope: !4, file: !1, line: 1, type: !6)\n!8 = !DILocation(line: 1, column: 1, scope: !4)\n!9 = !{i32 2, !\"Dwarf Version\", i32 5}\n!10 = !{i32 2, !\"Debug Info Version\", i32 3}\n";

fn args(fields: Vec<MetadataValue>) -> MetadataNodeData {
    MetadataNodeData::Specialized {
        kind: DebugNodeKind::ArgumentList,
        fields: fields.into_iter().map(|value| (None, value)).collect(),
    }
}
fn tuple(operands: Vec<MetadataValue>) -> MetadataNodeData {
    MetadataNodeData::Tuple { operands }
}
fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}
fn function(module: &mut Module) -> (FunctionId, ValueId, InstructionId) {
    let function = module.add_function("f");
    let x = module
        .add_argument(function, Type::Integer(32), Some("x".into()))
        .unwrap();
    let block = module.append_block(function, Some("entry".into())).unwrap();
    let ret = module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    (function, x, ret)
}

#[test]
fn real_debug_argument_lists_are_local_metadata_and_not_ordinary_nodes() {
    let module = llvm_parse::parse_module(DEBUG).unwrap();
    let mut lists = 0;
    for (id, node) in module.metadata_nodes() {
        let class = node.data.as_ref().unwrap().class();
        assert_eq!(module.metadata_class(id), Ok(Some(class)));
        if class == MetadataClass::ArgumentList {
            lists += 1;
            assert_eq!(node.number, None);
            assert!(
                module
                    .metadata_users(id)
                    .unwrap()
                    .iter()
                    .all(|owner| matches!(owner, MetadataUseOwner::MetadataAsValue(_)))
            );
            let slot = module
                .owner_operands(OperandOwner::Metadata(id))
                .unwrap()
                .next()
                .unwrap();
            assert!(
                module
                    .value_function(module.operand(slot).unwrap().value.unwrap())
                    .unwrap()
                    .is_some()
            );
        }
    }
    assert_eq!(lists, 1);
    stable(&module);
}

#[test]
fn native_argument_list_replacement_and_edits_roundtrip_in_real_debug_records() {
    let mut module = llvm_parse::parse_module(DEBUG).unwrap();
    let list = module
        .metadata_nodes()
        .find_map(|(id, node)| {
            (node.data.as_ref().unwrap().class() == MetadataClass::ArgumentList).then_some(id)
        })
        .unwrap();
    let x = module.debug_argument_list(list).unwrap().unwrap()[0];
    let constant = module.add_integer_constant(Type::Integer(64), 12).unwrap();
    let replacement = module.add_debug_argument_list(&[x, constant, x]).unwrap();
    assert_eq!(module.replace_all_metadata_uses(list, replacement), Ok(1));
    stable(&module);
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("!DIArgList(i32 %x, i64 12, i32 %x)")
    );
    let before = format!("{module:?}");
    module
        .set_debug_argument_list(replacement, &[x, constant, x])
        .unwrap();
    assert_eq!(format!("{module:?}"), before);
    module
        .set_debug_argument_list(replacement, &[constant])
        .unwrap();
    stable(&module);
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("!DIArgList(i64 12)")
    );
}

#[test]
fn shared_constant_argument_lists_stay_inline_instead_of_becoming_numbered_nodes() {
    let mut module = llvm_parse::parse_module(DEBUG).unwrap();
    let list = module
        .metadata_nodes()
        .find_map(|(id, node)| {
            (node.data.as_ref().unwrap().class() == MetadataClass::ArgumentList).then_some(id)
        })
        .unwrap();
    let slot = module
        .owner_operands(OperandOwner::Metadata(list))
        .unwrap()
        .next()
        .unwrap();
    let constant = module.add_integer_constant(Type::Integer(32), 7).unwrap();
    module.set_operand(slot, constant).unwrap();
    let block = module.functions().next().unwrap().1.blocks()[0];
    let record = module
        .block(block)
        .unwrap()
        .items()
        .iter()
        .find_map(|item| match item {
            BlockItem::DebugRecord(id) => Some(*id),
            _ => None,
        })
        .unwrap();
    let values: Vec<_> = module
        .debug_record(record)
        .unwrap()
        .operands()
        .iter()
        .map(|&slot| module.operand(slot).unwrap().value.unwrap())
        .collect();
    let ret = *module.block(block).unwrap().instructions().last().unwrap();
    let copy = module
        .insert_debug_record_before(ret, DebugRecordKind::Value)
        .unwrap();
    let slots = module.debug_record(copy).unwrap().operands().to_vec();
    module
        .set_operands(&slots.into_iter().zip(values).collect::<Vec<_>>())
        .unwrap();
    module.verify().unwrap();
    let text = llvm_print::print_module(&module).unwrap();
    assert_eq!(text.matches("!DIArgList(i32 7)").count(), 2);
    assert!(!text.lines().any(|line| line.contains(" = !DIArgList")));
    stable(&module);
}

#[test]
fn provisional_local_tuples_fail_verification_and_can_be_repaired_without_changing_slots() {
    let mut module = Module::new();
    let (function, x, _) = function(&mut module);
    let node = module.reserve_inline_metadata(false);
    let slot = module.add_metadata_value_operand(node, 0).unwrap();
    let value = MetadataValue::TypedValue {
        ty: TypeRef::I32,
        operand: slot,
    };
    module
        .rewrite_metadata_data(node, false, tuple(vec![value.clone()]), &[(slot, x)])
        .unwrap();
    module
        .add_metadata_as_value(Some(function), MetadataAsValueData::Node(node))
        .unwrap();
    assert_eq!(module.metadata_class(node), Ok(Some(MetadataClass::Node)));
    module.verify_links().unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    module
        .set_metadata_data(node, false, args(vec![value]))
        .unwrap();
    assert_eq!(
        module.metadata_class(node),
        Ok(Some(MetadataClass::ArgumentList))
    );
    assert_eq!(
        module
            .owner_operands(OperandOwner::Metadata(node))
            .unwrap()
            .collect::<Vec<_>>(),
        vec![slot]
    );
    assert_eq!(module.operand(slot).unwrap().value, Some(x));
    stable(&module);
    for source in [
        "define void @f(i32 %x) {\n ret void, !test !{i32 %x}\n}\n",
        "!0 = !DIArgList(i32 7)\n",
        "!roots = !{!0}\n!0 = !{!DIArgList(i32 7)}\n",
    ] {
        assert!(llvm_parse::parse_module(source).is_err(), "{source}");
    }
}

#[test]
fn argument_lists_cannot_be_numbered_nested_or_attached_and_replacement_rolls_back() {
    let mut module = Module::new();
    let (function, _, ret) = function(&mut module);
    let node = module.add_inline_metadata(false, tuple(vec![])).unwrap();
    let list = module.add_inline_metadata(false, args(vec![])).unwrap();
    let root = module
        .add_named_metadata("root".into(), vec![node])
        .unwrap();
    let md_test = module.metadata_kinds.register("test");
    module
        .attach_function_metadata(function, md_test, node)
        .unwrap();
    module
        .attach_instruction_metadata(ret, md_test, node)
        .unwrap();
    let wrapper = module
        .add_metadata_as_value(Some(function), MetadataAsValueData::Node(node))
        .unwrap();
    let md_bad = module.metadata_kinds.register("bad");
    let before = format!("{module:?}");
    assert_eq!(
        module.add_named_metadata("bad".into(), vec![list]),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.set_named_metadata_operands(root, vec![list]),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.add_inline_metadata(false, tuple(vec![MetadataValue::Node(list)])),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.define_metadata(8, false, args(vec![])),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.add_module_flag(
            ModuleFlagBehavior::Error,
            b"bad".to_vec(),
            ModuleFlagValue::Node(list)
        ),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.attach_function_metadata(function, md_bad, list),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.attach_instruction_metadata(ret, md_bad, list),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.replace_all_metadata_uses(node, list),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.replace_metadata_uses_where(node, list, |_, use_| use_.owner
            == MetadataUseOwner::MetadataAsValue(wrapper)),
        Ok(1)
    );
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn forward_class_completion_and_payload_edits_recheck_existing_users() {
    let mut module = Module::new();
    let node = module.reserve_inline_metadata(false);
    module
        .add_named_metadata("root".into(), vec![node])
        .unwrap();
    assert_eq!(module.metadata_class(node), Ok(None));
    let before = format!("{module:?}");
    assert_eq!(
        module.set_metadata_data(node, false, args(vec![])),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .set_metadata_data(node, false, tuple(vec![]))
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_metadata_data(node, false, args(vec![])),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    let numbered = module.metadata_reference(9);
    assert_eq!(
        module.define_metadata(9, false, args(vec![])),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(module.metadata_class(numbered), Ok(None));
    module.define_metadata(9, false, tuple(vec![])).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_metadata_data(numbered, false, args(vec![])),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        Module::new().metadata_class(node),
        Err(IrError::ForeignHandle)
    );
    stable(&module);
}

#[test]
fn metadata_values_cannot_be_wrapped_again_as_value_as_metadata() {
    let mut module = Module::new();
    let (function, _, _) = function(&mut module);
    let empty = module.add_inline_metadata(false, tuple(vec![])).unwrap();
    let wrapper = module
        .add_metadata_as_value(Some(function), MetadataAsValueData::Node(empty))
        .unwrap();
    let value = module.metadata_as_value(wrapper).unwrap().value;
    let list = module.reserve_inline_metadata(false);
    let slot = module.add_metadata_value_operand(list, 0).unwrap();
    module
        .rewrite_metadata_data(
            list,
            false,
            args(vec![MetadataValue::TypedValue {
                ty: TypeRef::METADATA,
                operand: slot,
            }]),
            &[(slot, value)],
        )
        .unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    module.set_metadata_data(list, false, args(vec![])).unwrap();
    stable(&module);
}
