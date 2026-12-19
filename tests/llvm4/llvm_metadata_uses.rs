use llparse::{llvm_ir::*, llvm_parse, llvm_print};

const SOURCE: &str = "@g = global i8 0, !test !0\n@p = global ptr @g\n@a = alias i8, ptr @g\n@dyn = ifunc void (), ptr @resolve, !test !0\ndefine void @f() !test !0 !test !0 {\nentry:\n ret void, !test !0\n}\ndefine ptr @resolve() {\n ret ptr null\n}\n!0 = !{}\n!1 = !{!0, !0}\n!2 = !{!\"new\"}\n!roots = !{!0, !0, !1}\nuselistorder ptr @g, { 1, 0 }\n";

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(
            &llvm_parse::parse_module(&text).unwrap_or_else(|error| panic!("{error:?}\n{text}"))
        )
        .unwrap(),
        text
    );
    text
}

#[test]
fn queries_and_replacement_cover_every_immediate_owner_and_repeated_edge() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let old = module.metadata_reference(0);
    let new = module.metadata_reference(2);
    let function = module.functions().next().unwrap().0;
    let wrapper = module
        .add_metadata_as_value(Some(function), MetadataAsValueData::Node(old))
        .unwrap();
    let wrapper_value = module.metadata_as_value(wrapper).unwrap().value;
    let before = format!("{module:?}");
    let uses = module.metadata_uses(old).unwrap();
    assert_eq!(uses.len(), 10);
    assert_eq!(module.metadata_users(old).unwrap().len(), 7);
    assert_eq!(
        uses.iter()
            .filter(|u| matches!(u.owner, MetadataUseOwner::Metadata(_)))
            .count(),
        2
    );
    assert_eq!(
        uses.iter()
            .filter(|u| matches!(u.owner, MetadataUseOwner::NamedMetadata(_)))
            .count(),
        2
    );
    assert_eq!(
        uses.iter()
            .filter(|u| matches!(u.owner, MetadataUseOwner::Function(_)))
            .count(),
        2
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(module.replace_all_metadata_uses(old, old), Ok(0));
    assert_eq!(
        module.replace_metadata_uses_where(old, new, |_, _| false),
        Ok(0)
    );
    assert_eq!(format!("{module:?}"), before);
    let value_uses: Vec<_> = module
        .values()
        .map(|(id, _)| (id, module.uses(id).unwrap().to_vec()))
        .collect();
    assert_eq!(module.replace_all_metadata_uses(old, new), Ok(10));
    assert!(module.metadata_uses(old).unwrap().is_empty());
    assert_eq!(module.metadata_uses(new).unwrap().len(), 10);
    assert_eq!(
        module.metadata_as_value(wrapper).unwrap().data(),
        &MetadataAsValueData::Node(new)
    );
    assert_eq!(
        module.metadata_as_value(wrapper).unwrap().value,
        wrapper_value
    );
    assert_eq!(
        module
            .values()
            .map(|(id, _)| (id, module.uses(id).unwrap().to_vec()))
            .collect::<Vec<_>>(),
        value_uses
    );
    let text = stable(&module);
    assert!(text.contains("!0 = !{}")); // definition identity is not a use
    assert!(text.contains("!1 = !{!2, !2}"));
    assert!(!text.contains("uselistorder"));
}

#[test]
fn selective_and_batch_edits_check_snapshots_conflicts_duplicates_and_noops() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let old = module.metadata_reference(0);
    let new = module.metadata_reference(2);
    let uses = module.metadata_uses(old).unwrap();
    let original = format!("{module:?}");
    let mut visits = 0;
    assert_eq!(
        module.replace_metadata_uses_where(old, old, |_, _| {
            visits += 1;
            true
        }),
        Ok(0)
    );
    assert_eq!(visits, 0);
    assert_eq!(format!("{module:?}"), original);
    let other = module
        .add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_metadata_uses(&[(uses[0], new), (uses[0], other)]),
        Err(IrError::ConflictingMetadataAssignment)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(module.set_metadata_uses(&[(uses[0], old)]), Ok(0));
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.set_metadata_uses(&[(uses[0], new), (uses[0], new)]),
        Ok(1)
    );
    let before = format!("{module:?}");
    assert_eq!(
        module.set_metadata_uses(&[(uses[0], new)]),
        Err(IrError::BrokenLink)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.replace_metadata_uses_where(old, new, |module, use_| {
            assert!(module.metadata_uses(old).unwrap().contains(use_));
            matches!(use_.owner, MetadataUseOwner::Instruction(_))
        }),
        Ok(1)
    );
    stable(&module);
}

#[test]
fn specialized_fields_use_actual_sparse_field_positions() {
    let mut module = llvm_parse::parse_module("!0 = !DIFile(filename: \"old\", directory: \"\")\n!1 = !DIFile(filename: \"new\", directory: \"\")\n!2 = distinct !DICompileUnit(language: DW_LANG_C, file: !0, producer: \"compiler\", isOptimized: false, runtimeVersion: 0, emissionKind: FullDebug)\n!llvm.dbg.cu = !{!2}\n").unwrap();
    let old = module.metadata_reference(0);
    let new = module.metadata_reference(1);
    let cu = module.metadata_reference(2);
    assert_eq!(
        module.metadata_uses(old),
        Ok(vec![MetadataUse {
            node: old,
            owner: MetadataUseOwner::Metadata(cu),
            index: 1
        }])
    );
    assert_eq!(module.replace_all_metadata_uses(old, new), Ok(1));
    assert_eq!(
        module
            .metadata_node(cu)
            .unwrap()
            .data
            .as_ref()
            .unwrap()
            .debug_field(DebugField::File),
        Some(&MetadataValue::Node(new))
    );
    stable(&module);
}

#[test]
fn function_header_inline_metadata_is_not_a_body_and_retains_constant_operands() {
    let mut module = llvm_parse::parse_module("define void @empty() !test !{} { ret void }\ndefine void @f(i32 %x) !test !{!{i32 7}} { ret void }\ndefine void @g(i32 %x) !test !{!{i32 9}} { ret void }\n").unwrap();
    let functions: Vec<_> = module.functions().map(|(id, _)| id).collect();
    for (function, expected) in functions[1..].iter().zip([7, 9]) {
        let first = module.function(*function).unwrap().metadata()[0].node;
        let MetadataNodeData::Tuple { operands } =
            module.metadata_node(first).unwrap().data.as_ref().unwrap()
        else {
            panic!()
        };
        let MetadataValue::Node(local) = operands[0] else {
            panic!()
        };
        let MetadataNodeData::Tuple { operands } =
            module.metadata_node(local).unwrap().data.as_ref().unwrap()
        else {
            panic!()
        };
        let MetadataValue::TypedValue { operand, .. } = operands[0] else {
            panic!()
        };
        let value = module.operand(operand).unwrap().value.unwrap();
        assert_eq!(
            module.value(value).unwrap().constant(),
            Some(&Constant::Integer(expected.into()))
        );
    }
    // Ordinary LLVM metadata nodes cannot contain SSA locals.
    assert!(
        llvm_parse::parse_module("define void @f(i32 %x) !test !{i32 %x} { ret void }\n").is_err()
    );
    stable(&module);
    let new = module
        .add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    let old = module.function(functions[0]).unwrap().metadata()[0].node;
    assert_eq!(module.replace_all_metadata_uses(old, new), Ok(1));
    stable(&module);
}

fn local_node(module: &mut Module, value: ValueId) -> MetadataId {
    let node = module.reserve_inline_metadata(false);
    let slot = module.add_metadata_value_operand(node, 0).unwrap();
    let ty = module.value(value).unwrap().ty;
    module
        .rewrite_metadata_data(
            node,
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::TypedValue { ty, operand: slot }],
            },
            &[(slot, value)],
        )
        .unwrap();
    node
}

fn function(module: &mut Module, name: &str) -> (FunctionId, ValueId) {
    let f = module.add_function(name);
    let value = module
        .add_argument(f, Type::Integer(32), Some("x".into()))
        .unwrap();
    let block = module.append_block(f, Some("entry".into())).unwrap();
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    (f, value)
}

#[test]
fn joint_graph_edits_can_move_local_scopes_when_individual_edits_cannot() {
    let mut module = Module::new();
    let (f, x) = function(&mut module, "f");
    let (g, y) = function(&mut module, "g");
    let xf = local_node(&mut module, x);
    let yg = local_node(&mut module, y);
    let a = module
        .add_inline_metadata(
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::Node(xf)],
            },
        )
        .unwrap();
    let b = module
        .add_inline_metadata(
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::Node(yg)],
            },
        )
        .unwrap();
    let md_test = module.metadata_kinds.register("test");
    module.attach_function_metadata(f, md_test, a).unwrap();
    module.attach_function_metadata(g, md_test, b).unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    let a_use = module.metadata_uses(xf).unwrap()[0];
    let b_use = module.metadata_uses(yg).unwrap()[0];
    let f_use = module.metadata_uses(a).unwrap()[0];
    let g_use = module.metadata_uses(b).unwrap()[0];
    let before = format!("{module:?}");
    assert_eq!(
        module.set_metadata_uses(&[(a_use, yg)]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.set_metadata_uses(&[(a_use, yg), (b_use, xf), (f_use, b), (g_use, a)]),
        Ok(4)
    );
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    assert_eq!(module.function(f).unwrap().metadata()[0].node, b);
    assert_eq!(module.function(g).unwrap().metadata()[0].node, a);
    assert_eq!(module.uses(x).unwrap().len(), 1);
    assert_eq!(module.uses(y).unwrap().len(), 1);
    // Local tuples exercise provisional native scope contracts. Ordinary LLVM
    // MDNodes cannot contain local values; clear them before source I/O.
    module
        .set_metadata_data(xf, false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    module
        .set_metadata_data(yg, false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    stable(&module);
}

#[test]
fn global_publication_shared_roots_and_cross_function_wrappers_roll_back() {
    let mut module = Module::new();
    let (f, x) = function(&mut module, "f");
    let (g, _) = function(&mut module, "g");
    let old = module
        .add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    let local = local_node(&mut module, x);
    let parent = module
        .add_inline_metadata(
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::Node(old)],
            },
        )
        .unwrap();
    let md_test = module.metadata_kinds.register("test");
    module.attach_function_metadata(f, md_test, parent).unwrap();
    let root = module
        .add_named_metadata("global".into(), vec![parent])
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.replace_all_metadata_uses(old, local),
        Err(IrError::CrossFunction)
    );
    assert_eq!(format!("{module:?}"), before);
    module.erase_named_metadata(root).unwrap();
    let wrapper = module
        .add_metadata_as_value(Some(g), MetadataAsValueData::Node(parent))
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.replace_all_metadata_uses(old, local),
        Err(IrError::CrossFunction)
    );
    assert_eq!(format!("{module:?}"), before);
    // Replace just the other function's wrapper reference, then local publication is legal.
    let empty = module
        .add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    assert_eq!(
        module.replace_metadata_uses_where(parent, empty, |_, use_| use_.owner
            == MetadataUseOwner::MetadataAsValue(wrapper)),
        Ok(1)
    );
    assert_eq!(module.replace_all_metadata_uses(old, local), Ok(1));
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
}

#[cfg(debug_assertions)]
#[test]
fn cycles_forward_targets_and_foreign_or_retired_owners_are_supported_safely() {
    let mut module = Module::new();
    let old = module
        .add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    let new = module
        .add_inline_metadata(
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::Node(old)],
            },
        )
        .unwrap();
    let root = module
        .add_named_metadata("cycle".into(), vec![old])
        .unwrap();
    assert_eq!(module.replace_all_metadata_uses(old, new), Ok(2));
    assert_eq!(module.metadata_uses(new).unwrap().len(), 2);
    stable(&module);
    let snapshot = module
        .metadata_uses(new)
        .unwrap()
        .into_iter()
        .find(|use_| use_.owner == MetadataUseOwner::NamedMetadata(root))
        .unwrap();
    module.erase_named_metadata(root).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_metadata_uses(&[(snapshot, old)]),
        Err(IrError::InvalidHandle)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut other = Module::new();
    let foreign = other.reserve_inline_metadata(false);
    assert_eq!(module.metadata_uses(foreign), Err(IrError::ForeignHandle));
    assert_eq!(
        module.replace_all_metadata_uses(old, foreign),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(format!("{module:?}"), before);
    let forward = module.reserve_inline_metadata(false);
    module
        .add_named_metadata("forward".into(), vec![old])
        .unwrap();
    assert_eq!(module.replace_all_metadata_uses(old, forward), Ok(1));
    assert!(module.verify().is_err());
    module
        .set_metadata_data(forward, false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    stable(&module);
}

#[test]
fn debug_record_consumers_keep_their_value_operands_when_expression_nodes_change() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_debug_records.ll")).unwrap();
    let f = module.functions().next().unwrap().1;
    let record = module
        .block(f.blocks()[0])
        .unwrap()
        .items()
        .iter()
        .find_map(|item| {
            if let BlockItem::DebugRecord(id) = item {
                Some(*id)
            } else {
                None
            }
        })
        .unwrap();
    let operands = module.debug_record(record).unwrap().operands().to_vec();
    let expression_value = module.operand(operands[2]).unwrap().value.unwrap();
    let ValueKind::MetadataAsValue(wrapper) = module.value(expression_value).unwrap().kind else {
        panic!()
    };
    let MetadataAsValueData::Node(old) = *module.metadata_as_value(wrapper).unwrap().data() else {
        panic!()
    };
    let new = module
        .add_debug_expression(DebugExpression::from_operations([
            DebugExpressionOperation::new(DebugSymbol::DwOpPlusUconst, vec![4]).unwrap(),
        ]))
        .unwrap();
    assert!(module.replace_all_metadata_uses(old, new).unwrap() > 0);
    assert_eq!(module.debug_record(record).unwrap().operands(), operands);
    assert_eq!(
        module.operand(operands[2]).unwrap().value,
        Some(expression_value)
    );
    assert_eq!(
        module.metadata_as_value(wrapper).unwrap().data(),
        &MetadataAsValueData::Node(new)
    );
    stable(&module);
}
