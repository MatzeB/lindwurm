use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    Constant, GlobalId, GlobalProperties, InlineAsmProperties, IrError, Linkage, Module,
    ModuleItem, OperandOwner, Type,
};
use llparse::{llvm_parse, llvm_print};

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
fn global(module: &Module, name: &str) -> GlobalId {
    module
        .globals()
        .find(|(_, g)| module.name_str(g.value).unwrap() == Some(name))
        .unwrap()
        .0
}

#[test]
fn declaration_initializer_lifecycle_preserves_symbol_identity_and_external_users() {
    let mut module = llvm_parse::parse_module(
        "@g = external global i32, align 8\n@address = global ptr @g\n!0 = !{ptr @g}\n",
    )
    .unwrap();
    let g = global(&module, "g");
    let value = module.global(g).unwrap().value;
    let uses = module.value(value).unwrap().uses().to_vec();
    let items = module.items().to_vec();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    module.set_global_initializer(g, Some(one)).unwrap();
    let slot = module.global(g).unwrap().initializer.unwrap();
    assert_eq!(module.operand(slot).unwrap().owner, OperandOwner::Global(g));
    assert_eq!(module.value(one).unwrap().uses(), &[slot]);
    assert!(stable(&module).contains("@g = global i32 1, align 8"));
    module.set_global_initializer(g, Some(two)).unwrap();
    assert_eq!(module.global(g).unwrap().initializer, Some(slot));
    assert!(module.value(one).unwrap().uses().is_empty());
    assert_eq!(module.value(two).unwrap().uses(), &[slot]);
    module.set_global_initializer(g, None).unwrap();
    assert!(module.operand(slot).is_err());
    assert!(module.value(two).unwrap().uses().is_empty());
    assert!(stable(&module).contains("@g = external global i32, align 8"));
    module.set_global_initializer(g, Some(one)).unwrap();
    let fresh_slot = module.global(g).unwrap().initializer.unwrap();
    assert_ne!(fresh_slot, slot);
    assert_eq!(module.value(value).unwrap().uses(), uses);
    assert_eq!(module.items(), items);
    assert_eq!(module.named_global(b"g"), Some(value));
    stable(&module);
}

#[test]
fn linkage_and_initializer_edits_validate_the_final_configuration_atomically() {
    let mut module = Module::new();
    let g = module
        .add_global_declaration("g", Type::Integer(32), false)
        .unwrap();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let internal = GlobalProperties {
        linkage: Linkage::Internal,
        ..GlobalProperties::default()
    };
    assert_eq!(
        module.set_global_properties(g, internal.clone()),
        Err(IrError::InvalidGlobalProperties)
    );
    module
        .set_global_properties_and_initializer(g, internal.clone(), Some(one))
        .unwrap();
    let slot = module.global(g).unwrap().initializer.unwrap();
    let before = stable(&module);
    assert_eq!(
        module.set_global_initializer(g, None),
        Err(IrError::InvalidGlobalProperties)
    );
    assert_eq!(stable(&module), before);
    assert_eq!(module.global(g).unwrap().initializer, Some(slot));
    module
        .set_global_properties_and_initializer(g, GlobalProperties::default(), None)
        .unwrap();
    assert!(module.operand(slot).is_err());
    assert!(module.value(one).unwrap().uses().is_empty());
    assert_eq!(
        module.global(g).unwrap().properties().linkage,
        Linkage::External
    );
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn failed_inputs_do_not_allocate_slots_or_change_properties_uses_items_or_names() {
    let mut module = Module::new();
    let g = module
        .add_global_declaration("g", Type::Integer(32), false)
        .unwrap();
    let wrong = module.add_integer_constant(Type::Integer(64), 2).unwrap();
    let f = module
        .add_function_with_type("f", Type::Integer(32))
        .unwrap();
    let local = module.add_argument(f, Type::Integer(32), None).unwrap();
    let mut foreign = Module::new();
    let foreign_input = foreign.add_integer_constant(Type::Integer(32), 1).unwrap();
    let mut changed = GlobalProperties {
        section: Some(b"new-section".to_vec()),
        ..GlobalProperties::default()
    };
    let before = format!("{module:?}");
    for (input, error) in [
        (wrong, IrError::TypeMismatch),
        (local, IrError::CrossFunction),
        (foreign_input, IrError::ForeignHandle),
    ] {
        assert_eq!(
            module.set_global_properties_and_initializer(g, changed.clone(), Some(input)),
            Err(error)
        );
        assert_eq!(format!("{module:?}"), before);
    }
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    changed.address_space = 1;
    let before = format!("{module:?}");
    assert_eq!(
        module.set_global_properties_and_initializer(g, changed, Some(one)),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(format!("{module:?}"), before);
}

#[test]
fn ordinary_operand_assignment_and_new_setters_reject_inline_assembly_initializers() {
    let mut module = Module::new();
    let ptr = TypeRef::PTR;
    let g = module.add_global_definition("g", ptr, false).unwrap();
    let slot = module.global(g).unwrap().initializer.unwrap();
    let null = module.add_constant_value(ptr, Constant::Null).unwrap();
    module.set_operand(slot, null).unwrap();
    let asm = module
        .add_inline_asm(
            Type::Function {
                result: TypeRef::VOID,
                parameters: vec![],
                variadic: false,
            },
            0,
            InlineAsmProperties::default(),
        )
        .unwrap();
    let asm_value = module.inline_asm(asm).unwrap().value;
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(slot, asm_value),
        Err(IrError::InvalidConstant)
    );
    assert_eq!(
        module.set_global_initializer(g, Some(asm_value)),
        Err(IrError::InvalidConstant)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn unfilled_initializers_can_be_filled_or_retired_and_retired_globals_are_rejected() {
    let mut module = Module::new();
    let g = module
        .add_global_definition("g", Type::Integer(32), false)
        .unwrap();
    let old_slot = module.global(g).unwrap().initializer.unwrap();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    module.set_global_initializer(g, Some(zero)).unwrap();
    assert_eq!(module.global(g).unwrap().initializer, Some(old_slot));
    module.clear_operand(old_slot).unwrap();
    module.set_global_initializer(g, None).unwrap();
    assert!(module.operand(old_slot).is_err());
    module.erase_global(g).unwrap();
    assert_eq!(
        module.set_global_initializer(g, Some(zero)),
        Err(IrError::InvalidHandle)
    );
    stable(&module);
}

#[test]
fn noops_preserve_hints_and_use_order_while_changes_retire_only_the_removed_slot() {
    let mut module = llvm_parse::parse_module(
        "@g = global i32 1\n@other = global i32 1\nuselistorder i32 1, { 1, 0 }\n",
    )
    .unwrap();
    let g = global(&module, "g");
    let slot = module.global(g).unwrap().initializer.unwrap();
    let input = module.operand(slot).unwrap().value.unwrap();
    let uses = module.value(input).unwrap().uses().to_vec();
    let hint = module
        .items()
        .iter()
        .find_map(|item| match item {
            ModuleItem::UseListOrder(id) => Some(*id),
            _ => None,
        })
        .unwrap();
    let properties = module.global(g).unwrap().properties().clone();
    module
        .set_global_properties_and_initializer(g, properties, Some(input))
        .unwrap();
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(module.value(input).unwrap().uses(), uses);
    let bad = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    assert_eq!(
        module.set_global_initializer(g, Some(bad)),
        Err(IrError::TypeMismatch)
    );
    assert!(module.use_list_order_is_active(hint).unwrap());
    module.set_global_initializer(g, None).unwrap();
    assert!(!module.use_list_order_is_active(hint).unwrap());
    assert_eq!(
        module.value(input).unwrap().uses(),
        uses.into_iter().filter(|&s| s != slot).collect::<Vec<_>>()
    );
    stable(&module);
}
