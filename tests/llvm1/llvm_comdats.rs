// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::{ComdatSelectionKind as Kind, IrError, Module, ModuleItem, Type};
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
fn forward_memberships_resolve_by_identity_and_preserve_definition_order() {
    let module =
        llvm_parse::parse(include_str!("../fixtures/value_graph_forward_comdats.ll")).unwrap();
    let later = module.comdat_id("later").unwrap();
    let byte = module.comdat_id(vec![0xff]).unwrap();
    let implicit_global = module.comdat_id(vec![0x80]).unwrap();
    let implicit_function = module.comdat_id(vec![0x81]).unwrap();
    assert_eq!(
        module.named_comdat(later).unwrap().selection_kind,
        Some(Kind::Any)
    );
    assert_eq!(
        module.named_comdat(byte).unwrap().selection_kind,
        Some(Kind::Largest)
    );
    assert_eq!(
        module.globals().next().unwrap().1.properties().comdat,
        Some(later)
    );
    assert_eq!(
        module.functions().next().unwrap().1.properties().comdat,
        Some(later)
    );
    assert_eq!(
        module.globals().nth(1).unwrap().1.properties().comdat,
        Some(implicit_global)
    );
    assert_eq!(
        module.functions().nth(1).unwrap().1.properties().comdat,
        Some(implicit_function)
    );
    let definitions: Vec<_> = module
        .items()
        .iter()
        .filter_map(|item| match item {
            ModuleItem::Comdat(id) => Some(*id),
            _ => None,
        })
        .collect();
    assert_eq!(
        definitions,
        [byte, later, implicit_global, implicit_function]
    );
    let output = stable(&module);
    assert!(output.find("@a =").unwrap() < output.find("$later =").unwrap());
    assert!(output.find("@f()").unwrap() < output.find("$later =").unwrap());
}

#[test]
fn unresolved_groups_remain_explicit_in_staged_ir_without_invented_definitions() {
    let source = "@g = global i8 0, comdat($missing)\n";
    assert!(
        llvm_parse::parse(source)
            .unwrap_err()
            .message
            .contains("InvalidComdat")
    );
    let mut module = llvm_parse::parse_module_unverified(source).unwrap();
    let id = module.comdat_id("missing").unwrap();
    assert_eq!(module.named_comdat(id).unwrap().selection_kind, None);
    module.verify_links().unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidComdat));
    assert_eq!(
        llvm_print::print_module_unverified(&module).unwrap(),
        source
    );
    assert!(
        !module
            .items()
            .iter()
            .any(|item| matches!(item, ModuleItem::Comdat(_)))
    );
    assert_eq!(
        module.set_comdat_selection_kind(id, Kind::Any),
        Err(IrError::InvalidComdat)
    );
    assert_eq!(module.add_comdat("missing", Kind::ExactMatch), Ok(id));
    assert_eq!(
        stable(&module),
        "@g = global i8 0, comdat($missing)\n$missing = comdat exactmatch\n"
    );
    assert_eq!(
        module.define_comdat(id, Kind::Any),
        Err(IrError::DuplicateName)
    );
}

#[test]
fn native_forward_references_support_stable_renaming_and_policy_edits() {
    let mut module =
        llvm_parse::parse("define void @f() {\nentry:\n  ret void\n}\n@g = global i8 0\n").unwrap();
    let (function, f) = module.functions().next().unwrap();
    let function_value = f.value;
    let block = f.blocks()[0];
    let instructions = module.block(block).unwrap().instructions().to_vec();
    let (global, g) = module.globals().next().unwrap();
    let global_value = g.value;
    let initializer = g.initializer;
    let id = module.comdat_reference("f").unwrap();
    assert_eq!(module.comdat_reference("f"), Ok(id));
    let mut properties = module.function(function).unwrap().properties().clone();
    properties.comdat = Some(id);
    module
        .set_function_properties(function, properties)
        .unwrap();
    let mut properties = module.global(global).unwrap().properties().clone();
    properties.comdat = Some(id);
    module.set_global_properties(global, properties).unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidComdat));
    module.define_comdat(id, Kind::Any).unwrap();
    let items = module.items().to_vec();
    assert!(stable(&module).contains("void @f() comdat {"));
    module.rename_comdat(id, vec![0xff, b'g']).unwrap();
    module
        .set_comdat_selection_kind(id, Kind::SameSize)
        .unwrap();
    assert_eq!(module.comdat_id("f"), None);
    assert_eq!(module.comdat_id(vec![0xff, b'g']), Some(id));
    assert_eq!(module.items(), items);
    assert_eq!(module.function(function).unwrap().value, function_value);
    assert_eq!(module.global(global).unwrap().value, global_value);
    assert_eq!(module.global(global).unwrap().initializer, initializer);
    assert_eq!(module.block(block).unwrap().instructions(), instructions);
    assert_eq!(
        module.function(function).unwrap().properties().comdat,
        Some(id)
    );
    assert_eq!(module.global(global).unwrap().properties().comdat, Some(id));
    let output = stable(&module);
    assert!(output.contains(r#"void @f() comdat($"\FFg") {"#));
    assert!(output.contains(r#"@g = global i8 0, comdat($"\FFg")"#));
    assert!(output.contains(r#"$"\FFg" = comdat samesize"#));
    for index in 0..128 {
        module
            .add_comdat(format!("extra{index}"), Kind::Any)
            .unwrap();
    }
    assert_eq!(
        module.named_comdat(id).unwrap().selection_kind,
        Some(Kind::SameSize)
    );
    assert_eq!(module.global(global).unwrap().properties().comdat, Some(id));
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn foreign_handles_collisions_and_invalid_names_fail_without_edits() {
    let mut module =
        llvm_parse::parse(include_str!("../fixtures/value_graph_forward_comdats.ll")).unwrap();
    let local = module.comdat_id("later").unwrap();
    let mut other = Module::new();
    let foreign = other.add_comdat("later", Kind::Any).unwrap();
    assert_ne!(local, foreign);
    let (global, g) = module.globals().next().unwrap();
    let mut global_properties = g.properties().clone();
    global_properties.comdat = Some(foreign);
    let (function, f) = module.functions().next().unwrap();
    let mut function_properties = f.properties().clone();
    function_properties.comdat = Some(foreign);
    let before = stable(&module);
    assert_eq!(module.named_comdat(foreign), Err(IrError::ForeignHandle));
    assert_eq!(
        module.define_comdat(foreign, Kind::Any),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.set_comdat_selection_kind(foreign, Kind::Any),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.rename_comdat(foreign, "new"),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.set_function_properties(function, function_properties),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.set_global_properties(global, global_properties.clone()),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.add_global_with_properties("bad", Type::Integer(8), false, true, global_properties),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(module.comdat_reference(vec![0]), Err(IrError::InvalidName));
    assert_eq!(
        module.rename_comdat(local, vec![0]),
        Err(IrError::InvalidName)
    );
    assert_eq!(
        module.rename_comdat(local, vec![0xff]),
        Err(IrError::DuplicateName)
    );
    assert_eq!(
        module.add_comdat("later", Kind::Largest),
        Err(IrError::DuplicateName)
    );
    assert_eq!(stable(&module), before);
}

#[test]
fn duplicate_definitions_are_rejected_even_after_multiple_forward_references() {
    let source = "@a = global i8 0, comdat($c)\n@b = global i8 1, comdat($c)\n$c = comdat any\n$c = comdat largest\n";
    assert!(
        llvm_parse::parse(source)
            .unwrap_err()
            .message
            .contains("DuplicateName")
    );
    let mut module = Module::new();
    let id = module.comdat_reference("old").unwrap();
    module.rename_comdat(id, "new").unwrap();
    assert_eq!(module.comdat_id("old"), None);
    assert_eq!(module.comdat_reference("new"), Ok(id));
    module.define_comdat(id, Kind::NoDeduplicate).unwrap();
    assert_eq!(stable(&module), "$new = comdat nodeduplicate\n");
}

#[test]
fn explicit_membership_accepts_llvm_whitespace_around_parentheses() {
    for membership in [
        "comdat($c)",
        "comdat ($c)",
        "comdat( $c )",
        "comdat (\t$c\t)",
    ] {
        let source = format!(
            "@g = global i8 0, {membership}\ndefine void @f() {membership} {{ ret void }}\n$c = comdat any\n"
        );
        let module = llvm_parse::parse(&source).unwrap();
        let output = stable(&module);
        assert!(output.contains("@g = global i8 0, comdat($c)"));
        assert!(output.contains("void @f() comdat($c) {"));
    }
    assert!(llvm_parse::parse("@g = global i8 0, comdat($ c)\n$c = comdat any\n").is_err());
}
