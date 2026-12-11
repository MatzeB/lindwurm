use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}

const SOURCE: &str = "@slot = global ptr @callee\ndeclare i32 @callee(i32 returned %arg) #0\ndefine i32 @caller(i32 %x) {\nentry:\n %result = call i32 @callee(i32 %x)\n ret i32 %result\n}\nattributes #0 = { nounwind willreturn }\nuselistorder ptr @callee, { 1, 0 }\n";

#[test]
fn definition_preserves_symbol_parameters_callers_attributes_and_hints() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let callee = function(&module, "callee");
    let original = module.function(callee).unwrap();
    let value = original.value;
    let parameters = original.arguments().to_vec();
    let groups = original.attribute_groups().to_vec();
    let uses = module.value(value).unwrap().uses().to_vec();
    let items = module.items().to_vec();
    let caller = function(&module, "caller");
    let call = module
        .block(module.function(caller).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let before = stable(&module);
    assert!(before.contains("uselistorder"));
    let entry = module
        .begin_function_definition(callee, Some("entry".into()))
        .unwrap();
    assert!(!module.function(callee).unwrap().declaration);
    assert_eq!(module.function(callee).unwrap().value, value);
    assert_eq!(module.function(callee).unwrap().arguments(), parameters);
    assert_eq!(module.function(callee).unwrap().attribute_groups(), groups);
    assert_eq!(module.value(value).unwrap().uses(), uses);
    assert_eq!(module.items(), items);
    assert_eq!(module.called_function(call), Ok(Some(callee)));
    assert_eq!(
        module.call_returned_argument(call),
        Ok(Some(module.function(caller).unwrap().arguments()[0]))
    );
    assert!(
        llvm_print::print_module_unverified(&module)
            .unwrap()
            .contains("uselistorder")
    );
    // The entry is deliberately unfinished until its builder emits a terminator.
    assert!(module.verify().is_err());
    module
        .append_instruction_with_operands(
            entry,
            Opcode::Ret,
            None,
            InstructionData::Plain,
            &[parameters[0]],
        )
        .unwrap();
    let after = stable(&module);
    assert!(after.contains("define i32 @callee(i32 returned %arg) #0"));
    let snapshot = format!("{module:?}");
    assert_eq!(
        module.begin_function_definition(callee, Some("other".into())),
        Err(IrError::InvalidDeclaration)
    );
    assert_eq!(format!("{module:?}"), snapshot);
}

#[test]
fn declaration_only_properties_can_change_atomically_when_defining() {
    let mut module = llvm_parse::parse_module("declare extern_weak dllimport void @f()\n").unwrap();
    let f = function(&module, "f");
    let before = format!("{module:?}");
    assert_eq!(
        module.begin_function_definition(f, Some("entry".into())),
        Err(IrError::InvalidFunctionProperties)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut properties = module.function(f).unwrap().properties().clone();
    properties.linkage = Linkage::Internal;
    properties.dll_storage = DllStorage::Default;
    // Internal linkage cannot be installed on the declaration as a separate edit.
    assert_eq!(
        module.set_function_properties(f, properties.clone()),
        Err(IrError::InvalidFunctionProperties)
    );
    assert_eq!(format!("{module:?}"), before);
    let entry = module
        .begin_function_definition_with_properties(f, properties, None)
        .unwrap();
    module
        .append_instruction_with_operands(entry, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    assert!(stable(&module).contains("define internal void @f()"));
}

#[test]
fn native_definition_can_supply_an_ifunc_resolver_without_replacing_identity() {
    let mut module = Module::new();
    let ptr = TypeRef::PTR;
    let resolver = module
        .add_function_signature("resolver", ptr, false, true)
        .unwrap();
    let value = module.function(resolver).unwrap().value;
    let entry = module
        .begin_function_definition(resolver, Some("entry".into()))
        .unwrap();
    let dynamic = module
        .add_indirect_symbol(
            "dynamic",
            IndirectSymbolKind::IFunc,
            Type::Function {
                result: TypeRef::VOID,
                parameters: vec![],
                variadic: false,
            },
            ptr,
            IndirectSymbolProperties::default(),
        )
        .unwrap();
    let target = module.indirect_symbol(dynamic).unwrap().target;
    module.set_operand(target, value).unwrap();
    assert_eq!(module.ifunc_resolver_function(dynamic), Ok(Some(resolver)));
    let null = module.add_constant_value(ptr, Constant::Null).unwrap();
    module
        .append_instruction_with_operands(entry, Opcode::Ret, None, InstructionData::Plain, &[null])
        .unwrap();
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn final_property_failures_do_not_allocate_an_entry_or_change_names_links_or_hints() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&module, "callee");
    let original = module.function(f).unwrap().properties().clone();
    let mut cases = Vec::new();
    for linkage in [Linkage::Common, Linkage::Appending, Linkage::ExternWeak] {
        let mut properties = original.clone();
        properties.linkage = linkage;
        cases.push((properties, IrError::InvalidFunctionProperties));
    }
    let mut properties = original.clone();
    properties.alignment = Some(3);
    cases.push((properties, IrError::InvalidAlignment));
    let mut properties = original.clone();
    properties.address_space = 1;
    cases.push((properties, IrError::LiveUses));
    let mut other = Module::new();
    let foreign_comdat = other
        .add_comdat("foreign", ComdatSelectionKind::Any)
        .unwrap();
    let mut properties = original;
    properties.comdat = Some(foreign_comdat);
    cases.push((properties, IrError::ForeignHandle));
    for (properties, error) in cases {
        let before = format!("{module:?}");
        assert_eq!(
            module.begin_function_definition_with_properties(f, properties, Some("entry".into())),
            Err(error)
        );
        assert_eq!(format!("{module:?}"), before);
        stable(&module);
    }
    let foreign = other
        .add_function_signature("f", Type::Void, false, true)
        .unwrap();
    assert_eq!(
        module.begin_function_definition(foreign, None),
        Err(IrError::ForeignHandle)
    );
    let stale = module
        .add_function_signature("stale", Type::Void, false, true)
        .unwrap();
    module.erase_function_declaration(stale).unwrap();
    assert_eq!(
        module.begin_function_definition(stale, None),
        Err(IrError::InvalidHandle)
    );
}

#[test]
fn property_validation_rejects_invalid_function_states_at_the_reader_boundary() {
    for source in [
        "declare internal void @f()\n",
        "declare weak void @f()\n",
        "declare available_externally void @f()\n",
        "define common void @f() {\nentry:\n ret void\n}\n",
        "define appending void @f() {\nentry:\n ret void\n}\n",
        "define extern_weak void @f() {\nentry:\n ret void\n}\n",
        "$g = comdat any\ndeclare void @f() comdat($g)\n",
        "$g = comdat any\ndefine available_externally void @f() comdat($g) {\nentry:\n ret void\n}\n",
        "define dllimport void @f() {\nentry:\n ret void\n}\n",
        "declare hidden dllimport void @f()\n",
        "declare hidden dllexport void @f()\n",
    ] {
        assert!(llvm_parse::parse_module(source).is_err(), "{source}");
    }
    for linkage in [
        "",
        "private ",
        "internal ",
        "weak ",
        "weak_odr ",
        "linkonce ",
        "linkonce_odr ",
        "available_externally ",
    ] {
        let source = format!("define {linkage}void @f() {{\nentry:\n ret void\n}}\n");
        stable(&llvm_parse::parse_module(&source).unwrap());
    }
}

#[test]
fn joint_definition_properties_support_comdat_and_checked_address_spaces() {
    let mut module = Module::new();
    let f = module
        .add_function_signature("f", Type::Void, false, true)
        .unwrap();
    let value = module.function(f).unwrap().value;
    let group = module
        .add_comdat("group", ComdatSelectionKind::Any)
        .unwrap();
    let mut properties = module.function(f).unwrap().properties().clone();
    properties.comdat = Some(group);
    properties.linkage = Linkage::LinkOnceOdr;
    properties.address_space = 1;
    assert_eq!(
        module.set_function_properties(f, properties.clone()),
        Err(IrError::InvalidFunctionProperties)
    );
    let entry = module
        .begin_function_definition_with_properties(f, properties, None)
        .unwrap();
    assert_eq!(
        module.value(value).unwrap().ty,
        module
            .types()
            .lookup(&Type::Pointer { address_space: 1 })
            .unwrap()
    );
    assert_eq!(module.function(f).unwrap().properties().comdat, Some(group));
    module
        .append_instruction_with_operands(entry, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    stable(&module);
}

#[test]
fn dll_storage_and_declaration_rules_are_checked_before_property_edits() {
    let mut module = Module::new();
    let f = module
        .add_function_signature("f", Type::Void, false, true)
        .unwrap();
    let original = module.function(f).unwrap().properties().clone();
    for declaration in [true, false] {
        for storage in [DllStorage::Default, DllStorage::Import, DllStorage::Export] {
            for visibility in [
                Visibility::Default,
                Visibility::Hidden,
                Visibility::Protected,
            ] {
                let properties = FunctionProperties {
                    dll_storage: storage,
                    visibility,
                    ..original.clone()
                };
                let valid = match storage {
                    DllStorage::Default => true,
                    DllStorage::Import => declaration && visibility == Visibility::Default,
                    DllStorage::Export => visibility != Visibility::Hidden,
                };
                let before = format!("{module:?}");
                if declaration {
                    let outcome = module.set_function_properties(f, properties);
                    assert_eq!(outcome.is_ok(), valid);
                    if valid {
                        module.set_function_properties(f, original.clone()).unwrap();
                    }
                } else if !valid {
                    assert_eq!(
                        module.begin_function_definition_with_properties(f, properties, None),
                        Err(IrError::InvalidFunctionProperties)
                    );
                }
                assert_eq!(format!("{module:?}"), before);
            }
        }
    }
    // Available-externally definitions may retain dllimport, unlike emitted bodies.
    let properties = FunctionProperties {
        linkage: Linkage::AvailableExternally,
        dll_storage: DllStorage::Import,
        ..original
    };
    let entry = module
        .begin_function_definition_with_properties(f, properties, None)
        .unwrap();
    module
        .append_instruction_with_operands(entry, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    stable(&module);
}
