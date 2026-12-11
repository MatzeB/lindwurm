use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn function(module: &mut Module, name: &str) -> (FunctionId, ValueId) {
    let function = module.add_function(name);
    let value = module
        .add_argument(function, Type::Integer(32), Some("x".into()))
        .unwrap();
    let block = module.append_block(function, None).unwrap();
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    (function, value)
}

fn slots(module: &Module, node: MetadataId) -> Vec<OperandId> {
    module
        .owner_operands(OperandOwner::Metadata(node))
        .unwrap()
        .collect()
}

fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}

#[test]
fn native_arguments_retain_order_duplicates_types_and_value_uses() {
    let mut module = Module::new();
    let (function, x) = function(&mut module, "f");
    let wide = module.add_integer_constant(Type::Integer(128), 7).unwrap();
    let list = module.add_debug_argument_list(&[x, wide, x]).unwrap();
    let wrapper = module
        .add_metadata_as_value(Some(function), MetadataAsValueData::Node(list))
        .unwrap();
    assert_eq!(module.debug_argument_list(list), Ok(Some(vec![x, wide, x])));
    let old = slots(&module, list);
    assert_eq!(module.value(x).unwrap().uses(), &[old[0], old[2]]);
    module.set_debug_argument_list(list, &[wide, x]).unwrap();
    assert_eq!(slots(&module, list), old[..2]);
    assert!(module.operand(old[2]).is_err());
    assert_eq!(module.value(x).unwrap().uses(), &[old[1]]);
    assert_eq!(module.debug_argument_list(list), Ok(Some(vec![wide, x])));
    assert_eq!(
        module.metadata_users(list).unwrap(),
        vec![MetadataUseOwner::MetadataAsValue(wrapper)]
    );
    module
        .set_debug_argument_list(list, &[x, wide, x, wide])
        .unwrap();
    let grown = slots(&module, list);
    assert_eq!(grown[..2], old[..2]);
    assert!(!grown.contains(&old[2]));
    let before = format!("{module:?}");
    module
        .set_debug_argument_list(list, &[x, wide, x, wide])
        .unwrap();
    assert_eq!(format!("{module:?}"), before);
    module.set_debug_argument_list(list, &[]).unwrap();
    assert_eq!(module.debug_argument_list(list), Ok(Some(vec![])));
    assert!(module.value(x).unwrap().uses().is_empty());
    assert!(module.value(wide).unwrap().uses().is_empty());
    stable(&module);
}

#[test]
fn late_publication_scope_failure_restores_growth_and_reverse_uses() {
    let mut module = Module::new();
    let (f, x) = function(&mut module, "f");
    let (_, y) = function(&mut module, "g");
    let constant = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let list = module.add_debug_argument_list(&[x]).unwrap();
    module
        .add_metadata_as_value(Some(f), MetadataAsValueData::Node(list))
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_debug_argument_list(list, &[y, constant, y]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.add_debug_argument_list(&[x, y]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn shells_and_installed_unfilled_inputs_can_be_completed() {
    let mut module = Module::new();
    let value = module.add_integer_constant(Type::Integer(32), 9).unwrap();
    let shell = module.reserve_inline_metadata(false);
    assert_eq!(module.debug_argument_list(shell), Err(IrError::BrokenLink));
    module.set_debug_argument_list(shell, &[value]).unwrap();
    let staged = module.reserve_inline_metadata(false);
    let slot = module.add_metadata_value_operand(staged, 0).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_debug_argument_list(staged, &[value]),
        Err(IrError::BrokenLink)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .set_metadata_data(
            staged,
            false,
            MetadataNodeData::Specialized {
                kind: DebugNodeKind::ArgumentList,
                fields: vec![(
                    None,
                    MetadataValue::TypedValue {
                        ty: TypeRef::I32,
                        operand: slot,
                    },
                )],
            },
        )
        .unwrap();
    assert_eq!(module.debug_argument_list(staged), Err(IrError::BrokenLink));
    module.set_debug_argument_list(staged, &[value]).unwrap();
    assert_eq!(slots(&module, staged), vec![slot]);
    assert_eq!(module.debug_argument_list(staged), Ok(Some(vec![value])));
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn invalid_categories_foreign_handles_and_wrong_node_kinds_do_not_mutate() {
    let mut module = Module::new();
    let list = module.add_debug_argument_list(&[]).unwrap();
    let wrapper = module
        .add_metadata_as_value(None, MetadataAsValueData::Node(list))
        .unwrap();
    let metadata = module.metadata_as_value(wrapper).unwrap().value;
    let other = module
        .add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    let distinct = module.reserve_inline_metadata(true);
    let mut foreign = Module::new();
    let foreign_value = foreign.add_integer_constant(Type::Integer(32), 1).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.add_debug_argument_list(&[metadata]),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.set_debug_argument_list(list, &[metadata]),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.set_debug_argument_list(list, &[foreign_value]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(module.debug_argument_list(other), Ok(None));
    assert_eq!(
        module.set_debug_argument_list(other, &[]),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.set_debug_argument_list(distinct, &[]),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
}
