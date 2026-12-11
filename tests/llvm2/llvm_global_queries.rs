use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}

#[test]
fn linkage_matrix_and_native_initializer_guarantees() {
    // Expected columns: interposable, discardable, weak-for-linker,
    // definitive initializer, unique initializer, exact definition.
    let cases = [
        (Linkage::External, false, false, false, true, true, true),
        (Linkage::Private, false, true, false, true, true, true),
        (Linkage::Internal, false, true, false, true, true, true),
        (Linkage::Weak, true, false, true, false, false, false),
        (Linkage::WeakOdr, false, false, true, true, false, false),
        (Linkage::LinkOnce, true, true, true, false, false, false),
        (Linkage::LinkOnceOdr, false, true, true, true, false, false),
        (
            Linkage::AvailableExternally,
            false,
            true,
            false,
            true,
            false,
            false,
        ),
        (Linkage::Appending, false, false, false, true, true, true),
        (Linkage::Common, true, false, true, false, false, false),
    ];
    for (linkage, interposable, discardable, weak, definitive, unique, exact) in cases {
        let mut module = Module::new();
        let ty = if linkage == Linkage::Appending {
            Type::Array {
                count: 1,
                element: TypeRef::I32,
            }
        } else {
            Type::Integer(32)
        };
        let zero = module
            .add_constant_value(ty.clone(), Constant::ZeroInitializer)
            .unwrap();
        let global = module
            .add_global_with_properties(
                "g",
                ty,
                false,
                true,
                GlobalProperties {
                    linkage,
                    ..Default::default()
                },
            )
            .unwrap();
        module.set_global_initializer(global, Some(zero)).unwrap();
        let value = module.global(global).unwrap().value;
        let before = format!("{module:?}");
        assert_eq!(linkage.is_interposable(), interposable, "{linkage:?}");
        assert_eq!(linkage.is_discardable_if_unused(), discardable);
        assert_eq!(linkage.is_weak_for_linker(), weak);
        assert_eq!(module.global_value_linkage(value), Ok(linkage));
        assert_eq!(module.global_value_is_declaration(value), Ok(false));
        assert_eq!(module.global_value_is_interposable(value), Ok(interposable));
        assert_eq!(
            module.global_has_definitive_initializer(global),
            Ok(definitive)
        );
        assert_eq!(module.global_has_unique_initializer(global), Ok(unique));
        assert_eq!(module.global_value_has_exact_definition(value), Ok(exact));
        assert_eq!(
            module.global_value_is_declaration_for_linker(value),
            Ok(linkage == Linkage::AvailableExternally)
        );
        assert_eq!(
            module.global_value_is_strong_definition_for_linker(value),
            Ok(unique)
        );
        assert_eq!(format!("{module:?}"), before);
        stable(&module);
    }
    assert!(Linkage::ExternWeak.is_interposable());
    assert!(Linkage::ExternWeak.is_weak_for_linker());
    assert!(!Linkage::ExternWeak.is_discardable_if_unused());
}

#[test]
fn interposition_locality_visibility_and_runtime_initialization() {
    for (linkage, visibility, explicit_local, expected_local, expected_interposable) in [
        (Linkage::External, Visibility::Default, false, false, true),
        (Linkage::External, Visibility::Default, true, true, false),
        (Linkage::External, Visibility::Hidden, false, true, false),
        (Linkage::External, Visibility::Protected, false, true, false),
        (Linkage::Internal, Visibility::Default, false, true, false),
        (Linkage::Weak, Visibility::Hidden, true, true, true),
        (Linkage::WeakOdr, Visibility::Default, false, false, true),
        (Linkage::WeakOdr, Visibility::Hidden, false, true, false),
    ] {
        let mut module = Module::new();
        let global = module
            .add_global_with_properties(
                "g",
                Type::Integer(32),
                false,
                true,
                GlobalProperties {
                    linkage,
                    visibility,
                    dso_local: explicit_local,
                    ..Default::default()
                },
            )
            .unwrap();
        let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
        module.set_global_initializer(global, Some(zero)).unwrap();
        let value = module.global(global).unwrap().value;
        let flag_value = module.add_integer_constant(Type::Integer(32), 1).unwrap();
        let flag = module
            .add_module_flag(
                ModuleFlagBehavior::Error,
                b"SemanticInterposition".to_vec(),
                ModuleFlagValue::Value(flag_value),
            )
            .unwrap();
        assert_eq!(module.global_value_is_dso_local(value), Ok(expected_local));
        assert_eq!(
            module.global_value_is_interposable(value),
            Ok(expected_interposable)
        );
        assert_eq!(
            module.global_has_definitive_initializer(global),
            Ok(!expected_interposable)
        );
        // The linker query is independent of dynamic interposition.
        assert_eq!(
            module.global_has_unique_initializer(global),
            Ok(!linkage.is_weak_for_linker())
        );
        module
            .rewrite_module_flag(
                flag,
                ModuleFlagBehavior::Error,
                b"SemanticInterposition".to_vec(),
                ModuleFlagValue::Value(zero),
            )
            .unwrap();
        assert_eq!(
            module.global_value_is_interposable(value),
            Ok(linkage.is_interposable())
        );
        let mut properties = module.global(global).unwrap().properties().clone();
        properties.externally_initialized = true;
        module.set_global_properties(global, properties).unwrap();
        assert_eq!(module.global_has_definitive_initializer(global), Ok(false));
        assert_eq!(module.global_has_unique_initializer(global), Ok(false));
        stable(&module);
    }
}

#[test]
fn declarations_staged_initializers_and_identity_preserving_transitions() {
    let mut module = Module::new();
    let global = module
        .add_global_declaration("g", Type::Integer(32), false)
        .unwrap();
    let value = module.global(global).unwrap().value;
    assert_eq!(module.global_value_is_declaration(value), Ok(true));
    assert_eq!(module.global_value_is_definition_exact(value), Ok(true));
    assert_eq!(module.global_value_has_exact_definition(value), Ok(false));
    assert_eq!(module.global_has_definitive_initializer(global), Ok(false));
    assert_eq!(module.global_has_unique_initializer(global), Ok(false));
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    module.set_global_initializer(global, Some(one)).unwrap();
    assert_eq!(module.global_value_has_exact_definition(value), Ok(true));
    assert_eq!(module.global_has_unique_initializer(global), Ok(true));
    module.set_global_initializer(global, None).unwrap();
    assert_eq!(module.global_value_is_declaration(value), Ok(true));
    let pending = module
        .add_global_definition("pending", Type::Integer(32), false)
        .unwrap();
    assert_eq!(
        module.global_value_is_declaration(module.global(pending).unwrap().value),
        Ok(false)
    );
    assert_eq!(
        module.global_has_definitive_initializer(pending),
        Err(IrError::BrokenLink)
    );
    assert_eq!(
        module.global_has_unique_initializer(pending),
        Err(IrError::BrokenLink)
    );
    module.set_global_initializer(pending, Some(one)).unwrap();
    let weak = module
        .add_global_with_properties(
            "weak",
            Type::Integer(32),
            false,
            false,
            GlobalProperties {
                linkage: Linkage::ExternWeak,
                visibility: Visibility::Hidden,
                ..Default::default()
            },
        )
        .unwrap();
    assert_eq!(
        module.global_value_is_dso_local(module.global(weak).unwrap().value),
        Ok(false)
    );
    assert_eq!(
        module.global_value_has_exact_definition(module.global(weak).unwrap().value),
        Ok(false)
    );
    stable(&module);
}

#[test]
fn function_exactness_includes_group_attributes_and_symbol_kinds() {
    let module = llvm_parse::parse_module("@g = global i32 0\n@alias = alias i32, ptr @g\n@ifunc = ifunc i32 (), ptr @resolver\ndefine ptr @resolver() {\n ret ptr @plain\n}\ndefine i32 @plain() {\n ret i32 0\n}\ndefine i32 @inline() nobuiltin {\n ret i32 0\n}\ndefine i32 @group() #0 {\n ret i32 0\n}\ndeclare i32 @decl() nobuiltin\ndefine weak_odr i32 @odr() {\n ret i32 0\n}\nattributes #0 = { nobuiltin }\n").unwrap();
    for (id, function) in module.functions() {
        let name = module.name_str(function.value).unwrap().unwrap();
        let exact = matches!(name, "resolver" | "plain");
        assert_eq!(
            module.global_value_has_exact_definition(function.value),
            Ok(exact),
            "{name}"
        );
        assert_eq!(
            module.global_value_is_definition_exact(function.value),
            Ok(exact || function.declaration),
            "{name}"
        );
        assert_eq!(
            module.global_value_is_declaration(function.value),
            Ok(function.declaration)
        );
        assert_eq!(
            module.global_value_is_strong_definition_for_linker(function.value),
            Ok(!function.declaration && name != "odr")
        );
        assert_eq!(module.function(id).unwrap().value, function.value);
    }
    for (_, symbol) in module.indirect_symbols() {
        assert_eq!(module.global_value_is_declaration(symbol.value), Ok(false));
        assert_eq!(
            module.global_value_has_exact_definition(symbol.value),
            Ok(true)
        );
    }
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn invalid_and_retired_handles_are_not_classified_as_symbols() {
    let mut module = Module::new();
    let constant = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let mut other = Module::new();
    let foreign = other
        .add_global_declaration("foreign", Type::Integer(32), false)
        .unwrap();
    let foreign_value = other.global(foreign).unwrap().value;
    let global = module
        .add_global_declaration("gone", Type::Integer(32), false)
        .unwrap();
    let retired = module.global(global).unwrap().value;
    module.erase_global(global).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.global_value_linkage(constant),
        Err(IrError::InvalidGlobalValue)
    );
    assert_eq!(
        module.global_value_linkage(foreign_value),
        Err(IrError::ForeignHandle)
    );
    assert!(module.global_value_linkage(retired).is_err());
    let queries = [
        Module::global_value_is_dso_local,
        Module::global_value_is_declaration,
        Module::global_value_is_declaration_for_linker,
        Module::global_value_is_interposable,
        Module::global_value_is_definition_exact,
        Module::global_value_has_exact_definition,
        Module::global_value_is_strong_definition_for_linker,
    ];
    for query in queries {
        assert_eq!(query(&module, constant), Err(IrError::InvalidGlobalValue));
        assert_eq!(query(&module, foreign_value), Err(IrError::ForeignHandle));
        assert!(query(&module, retired).is_err());
    }
    assert_eq!(
        module.global_has_unique_initializer(foreign),
        Err(IrError::ForeignHandle)
    );
    assert!(module.global_has_definitive_initializer(global).is_err());
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn locality_is_uniform_for_functions_aliases_and_ifuncs() {
    let module = llvm_parse::parse_module("@g = global i32 0\n@a = hidden alias i32, ptr @g\n@w = weak hidden alias i32, ptr @g\n@i = protected ifunc i32 (), ptr @resolver\ndefine ptr @resolver() {\n ret ptr @f\n}\ndefine hidden i32 @f() {\n ret i32 0\n}\n!llvm.module.flags = !{!0}\n!0 = !{i32 1, !\"SemanticInterposition\", i32 1}\n").unwrap();
    for (_, function) in module.functions() {
        let local = module.name_str(function.value).unwrap() == Some("f");
        assert_eq!(module.global_value_is_dso_local(function.value), Ok(local));
        assert_eq!(
            module.global_value_is_interposable(function.value),
            Ok(!local)
        );
        assert_eq!(
            module.global_value_has_exact_definition(function.value),
            Ok(local)
        );
    }
    for (_, symbol) in module.indirect_symbols() {
        let weak = module.name_str(symbol.value).unwrap() == Some("w");
        assert_eq!(module.global_value_is_dso_local(symbol.value), Ok(true));
        assert_eq!(module.global_value_is_interposable(symbol.value), Ok(weak));
        assert_eq!(
            module.global_value_has_exact_definition(symbol.value),
            Ok(!weak)
        );
    }
    stable(&module);
}

#[test]
fn malformed_flags_are_errors_when_the_answer_depends_on_them() {
    let mut module = Module::new();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let flag = module
        .add_module_flag(
            ModuleFlagBehavior::Error,
            b"SemanticInterposition".to_vec(),
            ModuleFlagValue::Value(one),
        )
        .unwrap();
    let global = module
        .add_global_definition("g", Type::Integer(32), false)
        .unwrap();
    module.set_global_initializer(global, Some(one)).unwrap();
    module
        .set_metadata_data(flag, false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    let value = module.global(global).unwrap().value;
    let before = format!("{module:?}");
    assert_eq!(
        module.global_value_is_interposable(value),
        Err(IrError::InvalidModuleFlag)
    );
    assert_eq!(
        module.global_value_has_exact_definition(value),
        Err(IrError::InvalidModuleFlag)
    );
    assert_eq!(
        module.global_has_definitive_initializer(global),
        Err(IrError::InvalidModuleFlag)
    );
    assert_eq!(module.global_has_unique_initializer(global), Ok(true));
    assert_eq!(format!("{module:?}"), before);
    module
        .set_global_properties(
            global,
            GlobalProperties {
                linkage: Linkage::Internal,
                ..Default::default()
            },
        )
        .unwrap();
    assert_eq!(module.global_value_is_interposable(value), Ok(false));
    assert_eq!(module.global_has_definitive_initializer(global), Ok(true));
}
