use llparse::llvm_ir::{IndirectSymbolKind, IndirectSymbolProperties, Module, Type, ValueName};
use llparse::{llvm_parse, llvm_print};

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let output = llvm_print::print_module(module).unwrap();
    assert_eq!(llvm_print::print_module(module).unwrap(), output);
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
    output
}

#[test]
fn global_symbols_share_a_unique_namespace_and_update_lookup_on_rename() {
    let mut module = Module::new();
    let global = module
        .add_global_definition("entity", Type::Integer(32), false)
        .unwrap();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    module.set_global_initializer(global, Some(zero)).unwrap();
    let global = module.global(global).unwrap().value;
    let function = module
        .add_function_signature("entity", Type::Void, false, true)
        .unwrap();
    let function = module.function(function).unwrap().value;
    let alias = module
        .add_indirect_symbol(
            "entity",
            IndirectSymbolKind::Alias,
            Type::Integer(32),
            Type::Pointer { address_space: 0 },
            IndirectSymbolProperties::default(),
        )
        .unwrap();
    let alias_value = module.indirect_symbol(alias).unwrap().value;
    module
        .set_operand(module.indirect_symbol(alias).unwrap().target, global)
        .unwrap();
    assert_eq!(module.named_global(b"entity"), Some(global));
    assert_eq!(module.named_global(b"entity.1"), Some(function));
    assert_eq!(module.named_global(b"entity.2"), Some(alias_value));
    module.set_name(global, Some("entity.1".into())).unwrap();
    assert_eq!(module.name_str(global).unwrap(), Some("entity.1.1"));
    assert_eq!(module.named_global(b"entity"), None);
    assert_eq!(module.named_global(b"entity.1.1"), Some(global));
    assert!(stable(&module).contains("@entity.2 = alias i32, ptr @entity.1.1"));
    module.set_name(function, None).unwrap();
    assert_eq!(module.named_global(b"entity.1"), None);
    module.set_name(global, Some("entity.1".into())).unwrap();
    assert_eq!(module.named_global(b"entity.1.1"), None);
    assert_eq!(module.named_global(b"entity.1"), Some(global));
    stable(&module);
}

#[test]
fn global_lookup_preserves_bytes_and_distinguishes_names_from_assembly_slots() {
    let source = "@0 = global i8 1\n@\"0\" = global i8 2\n@\"\\FF\" = global ptr @\"0\"\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let values: Vec<_> = module.globals().map(|(_, global)| global.value).collect();
    assert_eq!(module.named_global(b"0"), Some(values[1]));
    assert_eq!(module.named_global(&[0xff]), Some(values[2]));
    module
        .set_value_name(values[0], Some(ValueName::Named(vec![0xff])))
        .unwrap();
    assert_eq!(
        module.value_name(values[0]).unwrap().unwrap().as_bytes(),
        Some(&[0xff, b'.', b'1'][..])
    );
    assert_eq!(module.named_global(&[0xff, b'.', b'1']), Some(values[0]));
    module
        .set_value_name(values[0], Some(ValueName::Named(Vec::new())))
        .unwrap();
    assert_eq!(module.named_global(&[0xff, b'.', b'1']), None);
    assert_eq!(stable(&module), source);
}

#[test]
fn local_name_collisions_print_uniquely_without_changing_debug_names_or_uses() {
    let source = "define i32 @f(i32 %a, i32 %b, i32 %c) {\nentry:\n  %sum = add i32 %a, %b\n  %result = add i32 %sum, %c\n  ret i32 %result\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let args = function.arguments().to_vec();
    let block = function.blocks()[0];
    let block_value = module.block(block).unwrap().value;
    let results: Vec<_> = module
        .block(block)
        .unwrap()
        .instructions()
        .iter()
        .filter_map(|&id| module.instruction(id).unwrap().result)
        .collect();
    for value in [args[0], args[1], block_value, results[0], results[1]] {
        module.set_name(value, Some("x".into())).unwrap();
    }
    module.set_name(args[2], Some("x.1".into())).unwrap();
    let uses = module.value(args[0]).unwrap().uses().to_vec();
    let output = stable(&module);
    assert!(output.contains("define i32 @f(i32 %x, i32 %x.2, i32 %x.1)"));
    assert!(output.contains("x.3:\n  %x.4 = add i32 %x, %x.2\n  %x.5 = add i32 %x.4, %x.1"));
    for value in [args[0], args[1], block_value, results[0], results[1]] {
        assert_eq!(module.name_str(value).unwrap(), Some("x"));
    }
    assert_eq!(module.value(args[0]).unwrap().uses(), uses);
}

#[test]
fn each_function_has_its_own_local_printing_namespace() {
    let body = "(i32 %a, i32 %b) {\nentry:\n  %sum = add i32 %a, %b\n  ret i32 %sum\n}\n";
    let source = format!("define i32 @f{body}define i32 @g{body}");
    let mut module = llvm_parse::parse(&source).unwrap();
    let values: Vec<_> = module
        .functions()
        .flat_map(|(_, function)| function.arguments().iter().copied())
        .collect();
    let function = module.functions().next().unwrap().1.value;
    module.set_name(function, Some("v".into())).unwrap();
    for value in values {
        module.set_name(value, Some("v".into())).unwrap();
    }
    let output = stable(&module);
    assert!(output.contains("define i32 @v("));
    assert_eq!(output.matches("(i32 %v, i32 %v.1)").count(), 2);
    assert_eq!(module.named_global(b"v"), Some(function));
}

#[test]
fn duplicate_byte_and_numeric_debug_names_remain_separate_from_numeric_slots() {
    let source =
        "define i32 @f(i32 %a, i32 %b) {\nentry:\n  %sum = add i32 %a, %b\n  ret i32 %sum\n}\n";
    for prefix in [vec![0xff], b"0".to_vec()] {
        let mut module = llvm_parse::parse(source).unwrap();
        let (_, function) = module.functions().next().unwrap();
        let args = function.arguments().to_vec();
        let block = function.blocks()[0];
        let result = module
            .instruction(module.block(block).unwrap().instructions()[0])
            .unwrap()
            .result
            .unwrap();
        for value in args {
            module
                .set_value_name(value, Some(ValueName::Named(prefix.clone())))
                .unwrap();
        }
        let mut reserved = prefix.clone();
        reserved.extend_from_slice(b".1");
        module
            .set_value_name(result, Some(ValueName::Named(reserved.clone())))
            .unwrap();
        module
            .set_name(module.block(block).unwrap().value, None)
            .unwrap();
        let output = stable(&module);
        assert!(output.contains("\n0:\n"));
        assert!(output.contains(if prefix == b"0" {
            "%\"0.2\""
        } else {
            "%\"\\FF.2\""
        }));
        assert_eq!(
            module.value_name(result).unwrap().unwrap().as_bytes(),
            Some(reserved.as_slice())
        );
    }
}

#[test]
fn rejected_intrinsic_renames_preserve_symbol_lookup_names_and_call_uses() {
    use llparse::llvm_ir::IrError;
    let mut module = llvm_parse::parse(include_str!(
        "../fixtures/value_graph_signature_attributes.ll"
    ))
    .unwrap();
    let statepoint = module
        .named_global(b"llvm.experimental.gc.statepoint.p0")
        .unwrap();
    let ordinary = module.named_global(b"ordinary").unwrap();
    let before = stable(&module);
    let uses = module.value(statepoint).unwrap().uses().to_vec();
    for name in [None, Some("renamed".into()), Some("ordinary".into())] {
        assert_eq!(
            module.set_name(statepoint, name),
            Err(IrError::InvalidAttribute)
        );
        assert_eq!(
            module.named_global(b"llvm.experimental.gc.statepoint.p0"),
            Some(statepoint)
        );
        assert_eq!(module.named_global(b"ordinary"), Some(ordinary));
        assert_eq!(module.named_global(b"ordinary.1"), None);
        assert_eq!(module.named_global(b"renamed"), None);
        assert_eq!(module.value(statepoint).unwrap().uses(), uses);
        assert_eq!(stable(&module), before);
    }
    module
        .set_name(
            statepoint,
            Some("llvm.experimental.gc.statepoint.p0".into()),
        )
        .unwrap();
    assert_eq!(stable(&module), before);
}
