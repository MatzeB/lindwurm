// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::{CodeModel, IrError, Linkage, Module, ModuleItem, ThreadLocalMode};
use llparse::{llvm_parse, llvm_print};

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let output = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
    output
}

#[test]
fn module_and_symbol_properties_preserve_raw_string_bytes() {
    let source = include_str!("../fixtures/value_graph_byte_properties.ll");
    let module = llvm_parse::parse(source).unwrap();
    assert_eq!(module.source_filename(), Some(b"\xfffile\0\"\\".as_slice()));
    assert_eq!(module.target_triple(), Some(b"unknown-\x80-\0".as_slice()));
    assert_eq!(
        module.module_asm(),
        &[b"\x80asm\0\n".to_vec(), b"second\xff".to_vec()]
    );
    let global = module.globals().next().unwrap().1;
    assert_eq!(
        global.properties().section.as_deref(),
        Some(b"\x81section\0".as_slice())
    );
    assert_eq!(
        global.properties().partition.as_deref(),
        Some(b"\x82part\"\\".as_slice())
    );
    assert_eq!(global.properties().code_model, Some(CodeModel::Large));
    let alias = module.indirect_symbols().next().unwrap().1;
    assert_eq!(
        alias.properties.partition.as_deref(),
        Some(b"\x83alias\0".as_slice())
    );
    let dispatch = module.indirect_symbols().nth(1).unwrap().1;
    assert_eq!(
        dispatch.properties.partition.as_deref(),
        Some(b"\x84ifunc".as_slice())
    );
    let function = module.functions().nth(1).unwrap().1;
    assert_eq!(
        function.properties().section.as_deref(),
        Some(b"\x85section".as_slice())
    );
    assert_eq!(
        function.properties().partition.as_deref(),
        Some(b"\x86partition".as_slice())
    );
    assert_eq!(
        function.properties().gc.as_deref(),
        Some(b"\x87gc\0".as_slice())
    );
    assert_eq!(stable(&module), source);
}

#[test]
fn native_byte_edits_preserve_handles_and_existing_directive_positions() {
    let mut module =
        llvm_parse::parse(include_str!("../fixtures/value_graph_byte_properties.ll")).unwrap();
    let items = module.items().to_vec();
    let (function, f) = module.functions().nth(1).unwrap();
    let function_value = f.value;
    let block = f.blocks()[0];
    let instructions = module.block(block).unwrap().instructions().to_vec();
    let mut properties = f.properties().clone();
    properties.section = Some(vec![0xf0, 0]);
    properties.partition = Some(vec![0xf1, b'"']);
    properties.gc = Some(vec![0xf2, b'\\']);
    module
        .set_function_properties(function, properties)
        .unwrap();
    let (global, g) = module.globals().next().unwrap();
    let global_value = g.value;
    let initializer = g.initializer;
    let mut properties = g.properties().clone();
    properties.section = Some(vec![0xf3, 0]);
    properties.partition = Some(vec![0xf4]);
    properties.code_model = Some(CodeModel::Tiny);
    module.set_global_properties(global, properties).unwrap();
    let (alias, a) = module.indirect_symbols().next().unwrap();
    let alias_value = a.value;
    let alias_target = a.target;
    let mut properties = a.properties.clone();
    properties.partition = Some(vec![0xf8, 0]);
    module
        .set_indirect_symbol_properties(alias, properties)
        .unwrap();
    module.set_source_filename(vec![0xf5, 0]);
    module.set_target_triple(vec![0xf6, 0]);
    module.add_module_asm(vec![0xf7, 0]);
    assert_eq!(&module.items()[..items.len()], items);
    assert_eq!(module.items().len(), items.len() + 1);
    assert!(matches!(
        module.items().last(),
        Some(ModuleItem::ModuleAsm(2))
    ));
    assert_eq!(module.function(function).unwrap().value, function_value);
    assert_eq!(module.global(global).unwrap().value, global_value);
    assert_eq!(module.global(global).unwrap().initializer, initializer);
    assert_eq!(module.indirect_symbol(alias).unwrap().value, alias_value);
    assert_eq!(module.indirect_symbol(alias).unwrap().target, alias_target);
    assert_eq!(module.block(block).unwrap().instructions(), instructions);
    let output = stable(&module);
    assert!(output.contains(r#"source_filename = "\F5\00""#));
    assert!(output.contains(r#"target triple = "\F6\00""#));
    assert!(output.contains(r#"module asm "\F7\00""#));
    assert!(output.contains(r#"section "\F0\00" partition "\F1\22" gc "\F2\5C""#));
    assert!(output.contains(r#"section "\F3\00", partition "\F4", code_model "tiny""#));
    assert!(output.contains(r#"@alias = alias i32, ptr @g, partition "\F8\00""#));
}

#[test]
fn code_models_have_a_finite_native_representation_and_canonical_spelling() {
    for model in [
        CodeModel::Tiny,
        CodeModel::Small,
        CodeModel::Kernel,
        CodeModel::Medium,
        CodeModel::Large,
    ] {
        assert_eq!(model.as_str().parse::<CodeModel>(), Ok(model));
        let source = format!("@g = global i8 0, code_model \"{}\"\n", model.as_str());
        let mut module = llvm_parse::parse(&source).unwrap();
        let (global, g) = module.globals().next().unwrap();
        assert_eq!(g.properties().code_model, Some(model));
        assert_eq!(stable(&module), source);
        let mut properties = g.properties().clone();
        properties.code_model = None;
        module.set_global_properties(global, properties).unwrap();
        assert_eq!(stable(&module), "@g = global i8 0\n");
    }
    for spelling in ["default", "", "Large", r"large\00", r"\FF"] {
        let source = format!("@g = global i8 0, code_model \"{spelling}\"\n");
        assert!(llvm_parse::parse(&source).is_err(), "{source}");
    }
    let module = llvm_parse::parse(r#"@g = global i8 0, code_model "\6Carge""#).unwrap();
    assert!(stable(&module).contains("code_model \"large\""));
}

#[cfg(debug_assertions)]
#[test]
fn indirect_symbol_property_failures_preserve_properties_and_target_links() {
    let mut module =
        llvm_parse::parse(include_str!("../fixtures/value_graph_byte_properties.ll")).unwrap();
    let (alias, a) = module.indirect_symbols().next().unwrap();
    let original_alias = a.properties.clone();
    let (dispatch, d) = module.indirect_symbols().nth(1).unwrap();
    let original_dispatch = d.properties.clone();
    let before = stable(&module);
    let mut properties = original_alias.clone();
    properties.linkage = Linkage::Appending;
    assert_eq!(
        module.set_indirect_symbol_properties(alias, properties),
        Err(IrError::InvalidIndirectSymbol)
    );
    let mut properties = original_dispatch;
    properties.thread_local = Some(ThreadLocalMode::GeneralDynamic);
    assert_eq!(
        module.set_indirect_symbol_properties(dispatch, properties),
        Err(IrError::InvalidIndirectSymbol)
    );
    let other =
        llvm_parse::parse(include_str!("../fixtures/value_graph_byte_properties.ll")).unwrap();
    let foreign = other.indirect_symbols().next().unwrap().0;
    assert_eq!(
        module.set_indirect_symbol_properties(foreign, original_alias),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(stable(&module), before);
}
