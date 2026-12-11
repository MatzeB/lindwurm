use llparse::llvm_ir::TypeTable;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn declaration(module: &mut Module, name: &str) -> FunctionId {
    module
        .add_function_signature(name, Type::Void, false, true)
        .unwrap()
}

fn alignment(value: u64) -> Attribute {
    Attribute::Integer {
        kind: AttributeKind::Alignment,
        value,
    }
}

fn set_alignment(module: &mut Module, function: FunctionId, alignment: Option<u64>) {
    let mut properties = module.function(function).unwrap().properties().clone();
    properties.alignment = alignment;
    module
        .set_function_properties(function, properties)
        .unwrap();
}

fn stable(module: &Module) -> Module {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    let reparsed = llvm_parse::parse_module(&text).unwrap();
    reparsed.verify().unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), text);
    reparsed
}

#[test]
fn effective_alignment_follows_llvm_attribute_merge_order_without_mutation() {
    let mut module = Module::new();
    let first = declaration(&mut module, "first");
    let second = declaration(&mut module, "second");
    assert_eq!(module.function_alignment(first), Ok(None));
    set_alignment(&mut module, first, Some(64));
    assert_eq!(module.function_alignment(first), Ok(Some(64)));
    module
        .set_function_attributes(first, vec![alignment(32), alignment(16)])
        .unwrap();
    assert_eq!(module.function_alignment(first), Ok(Some(16)));
    let reparsed = stable(&module);
    let first_reparsed = reparsed.functions().next().unwrap().0;
    assert_eq!(reparsed.function_alignment(first_reparsed), Ok(Some(16)));
    let a = module
        .define_attribute_group(0, vec![alignment(8)])
        .unwrap();
    let b = module
        .define_attribute_group(1, vec![alignment(4), alignment(2)])
        .unwrap();
    for (function, groups) in [(first, [a, b]), (second, [b, a])] {
        for group in groups {
            module
                .add_function_attribute_group(function, group)
                .unwrap();
        }
    }
    let before = format!("{module:?}");
    assert_eq!(module.function_alignment(first), Ok(Some(2)));
    assert_eq!(module.function_alignment(second), Ok(Some(8)));
    assert_eq!(format!("{module:?}"), before);
    // A repeated group reference wins at its last position; this is not max().
    module.add_function_attribute_group(first, a).unwrap();
    assert_eq!(module.function_alignment(first), Ok(Some(8)));
    // Editing a shared group remains observable to both functions.
    module
        .define_attribute_group(0, vec![alignment(1)])
        .unwrap();
    assert_eq!(module.function_alignment(first), Ok(Some(1)));
    assert_eq!(module.function_alignment(second), Ok(Some(1)));
    assert_eq!(
        module.function(first).unwrap().properties().alignment,
        Some(64)
    );
    let reparsed = stable(&module);
    for (id, _) in reparsed.functions() {
        assert_eq!(reparsed.function_alignment(id), Ok(Some(1)));
    }
}

#[test]
fn forward_groups_are_unknown_until_resolved_even_with_an_explicit_property() {
    let mut module = Module::new();
    let function = declaration(&mut module, "f");
    set_alignment(&mut module, function, Some(64));
    let group = module.attribute_group_reference(17);
    module
        .add_function_attribute_group(function, group)
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.function_alignment(function),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(
        module.function_pointer_alignment(function),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .define_attribute_group(17, vec![Attribute::Flag(AttributeKind::NoUnwind)])
        .unwrap();
    assert_eq!(module.function_alignment(function), Ok(Some(64)));
    module
        .define_attribute_group(17, vec![alignment(MAX_ALIGNMENT)])
        .unwrap();
    assert_eq!(module.function_alignment(function), Ok(Some(MAX_ALIGNMENT)));
    stable(&module);
}

#[test]
fn function_pointer_alignment_obeys_independent_and_multiple_rules_natively() {
    let mut module = Module::new();
    let function = declaration(&mut module, "f");
    let mut layout = DataLayout::default();
    assert_eq!(module.function_pointer_alignment(function), Ok(1));
    for explicit in [None, Some(1), Some(64), Some(MAX_ALIGNMENT)] {
        set_alignment(&mut module, function, explicit);
        // The default is independent even when the function is aligned.
        assert_eq!(module.function_pointer_alignment(function), Ok(1));
        for kind in [
            FunctionPointerAlignmentKind::Independent,
            FunctionPointerAlignmentKind::MultipleOfFunctionAlignment,
        ] {
            for minimum in [None, Some(1), Some(4), Some(128), Some(1 << 60)] {
                layout
                    .set_function_pointer_alignment(FunctionPointerAlignment {
                        alignment: minimum,
                        kind,
                    })
                    .unwrap();
                let expected = if kind == FunctionPointerAlignmentKind::Independent {
                    minimum.unwrap_or(1)
                } else {
                    minimum.unwrap_or(1).max(explicit.unwrap_or(1))
                };
                assert_eq!(
                    module.function_pointer_alignment_with_layout(function, &layout),
                    Ok(expected)
                );
                module.set_target_data_layout(layout.clone());
                assert_eq!(module.function_pointer_alignment(function), Ok(expected));
                assert_eq!(module.data_layout().pointer_abi_alignment(0).unwrap(), 8);
                assert_eq!(
                    module
                        .data_layout()
                        .alloc_size(TypeTable::fixed(), &Type::Pointer { address_space: 0 })
                        .unwrap(),
                    8
                );
                assert_eq!(module.function_alignment(function), Ok(explicit));
            }
        }
        module.clear_target_data_layout();
    }
    let group = module
        .define_attribute_group(0, vec![alignment(32)])
        .unwrap();
    module
        .add_function_attribute_group(function, group)
        .unwrap();
    layout
        .set_function_pointer_alignment(FunctionPointerAlignment {
            alignment: Some(4),
            kind: FunctionPointerAlignmentKind::MultipleOfFunctionAlignment,
        })
        .unwrap();
    module.set_target_data_layout(layout);
    assert_eq!(module.function_pointer_alignment(function), Ok(32));
    stable(&module);
}

#[test]
fn parsed_declarations_and_definitions_have_the_same_effective_alignment() {
    // Expected values independently confirmed by Nix Clang's IR reader.
    let source = "declare void @field() align 64\ndeclare void @group() #0 align 64\ndeclare void @ordered() #0 #1 align 64\ndeclare void @reversed() #1 #0 align 64\ndefine void @body() #1 align 64 { ret void }\nattributes #0 = { align = 16 }\nattributes #1 = { align = 8 }\n";
    let module = llvm_parse::parse_module(source).unwrap();
    for module in [&module, &stable(&module)] {
        for ((id, _), expected) in module.functions().zip([64, 16, 8, 16, 8]) {
            assert_eq!(module.function_alignment(id), Ok(Some(expected)));
        }
    }
}

#[cfg(debug_assertions)]
#[test]
fn invalid_handles_fail_without_changing_the_module() {
    let mut module = Module::new();
    let mut other = Module::new();
    let foreign = declaration(&mut other, "foreign");
    let stale = declaration(&mut module, "stale");
    module.erase_function_declaration(stale).unwrap();
    let before = format!("{module:?}");
    for (function, error) in [
        (foreign, IrError::ForeignHandle),
        (stale, IrError::InvalidHandle),
    ] {
        assert_eq!(module.function_alignment(function), Err(error));
        assert_eq!(module.function_pointer_alignment(function), Err(error));
        assert_eq!(
            module.function_pointer_alignment_with_layout(function, &DataLayout::default()),
            Err(error)
        );
    }
    assert_eq!(format!("{module:?}"), before);
}
