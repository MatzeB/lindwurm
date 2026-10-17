use llparse::llvm_ir::{
    ComdatSelectionKind, Constant, GlobalProperties, IntegerFlags, IrError, Linkage, Module,
    Opcode, Type,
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

#[test]
fn source_common_and_appending_rules_reject_invalid_configurations() {
    for source in [
        "@g = common global i32 1\n",
        "@g = common constant i32 0\n",
        "@g = common global i32 undef\n",
        "@g = common global i32 poison\n",
        "@g = common global float -0.0\n",
        "@g = common global [2 x i32] [i32 0, i32 1]\n",
        "@g = appending global i32 0\n",
        "$C = comdat any\n@g = common global i32 0, comdat($C)\n",
        "$C = comdat any\n@g = external global i32, comdat($C)\n",
        "$C = comdat any\n@g = available_externally global i32 0, comdat($C)\n",
    ] {
        assert!(llvm_parse::parse_module(source).is_err(), "{source}");
    }
    for source in [
        "@g = common global i32 0\n",
        "@g = common global i1 false\n",
        "@g = common global float 0.0\n",
        "@g = common global ptr null\n",
        "@g = common global ptr inttoptr (i64 0 to ptr)\n",
        "@g = common global ptr getelementptr (i8, ptr null, i64 0)\n",
        "@g = common global float bitcast (i32 0 to float)\n",
        "@g = common global [2 x i8] c\"\\00\\00\"\n",
        "@g = common global { i32, [2 x ptr] } { i32 0, [2 x ptr] [ptr null, ptr null] }\n",
        "@g = common global i32 sub (i32 4, i32 4)\n",
        "@g = appending global [2 x i32] [i32 1, i32 2]\n",
    ] {
        stable(&llvm_parse::parse_module(source).unwrap());
    }
}

#[test]
fn native_shape_checks_reject_before_creating_objects_and_mutability_edits_are_checked() {
    let mut module = Module::new();
    let common = GlobalProperties {
        linkage: Linkage::Common,
        ..GlobalProperties::default()
    };
    let before = format!("{module:?}");
    assert_eq!(
        module.add_global_with_properties("bad", Type::Integer(32), true, true, common.clone()),
        Err(IrError::InvalidGlobalProperties)
    );
    assert_eq!(format!("{module:?}"), before);
    let appending = GlobalProperties {
        linkage: Linkage::Appending,
        ..GlobalProperties::default()
    };
    assert_eq!(
        module.add_global_with_properties("bad", Type::Integer(32), false, true, appending),
        Err(IrError::InvalidGlobalProperties)
    );
    assert_eq!(format!("{module:?}"), before);
    let g = module
        .add_global_with_properties("g", Type::Integer(32), false, true, common)
        .unwrap();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    module.set_global_initializer(g, Some(zero)).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_global_constant(g, true),
        Err(IrError::InvalidGlobalProperties)
    );
    assert_eq!(format!("{module:?}"), before);
    module.set_global_constant(g, false).unwrap();
    assert_eq!(format!("{module:?}"), before);
    module
        .set_global_properties(g, GlobalProperties::default())
        .unwrap();
    module.set_global_constant(g, true).unwrap();
    assert!(stable(&module).contains("@g = constant i32 0"));
    module.set_global_constant(g, false).unwrap();
    assert!(stable(&module).contains("@g = global i32 0"));
}

#[test]
fn changing_linkage_uses_the_final_initializer_and_retains_state_on_failure() {
    let mut module = Module::new();
    let g = module
        .add_global_definition("g", Type::Integer(32), false)
        .unwrap();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    module.set_global_initializer(g, Some(one)).unwrap();
    let common = GlobalProperties {
        linkage: Linkage::Common,
        ..GlobalProperties::default()
    };
    let before = format!("{module:?}");
    assert_eq!(
        module.set_global_properties(g, common.clone()),
        Err(IrError::InvalidGlobalProperties)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .set_global_properties_and_initializer(g, common, Some(zero))
        .unwrap();
    let before = format!("{module:?}");
    let slot = module.global(g).unwrap().initializer.unwrap();
    assert_eq!(
        module.set_operand(slot, one),
        Err(IrError::InvalidGlobalProperties)
    );
    assert_eq!(
        module.set_global_initializer(g, Some(one)),
        Err(IrError::InvalidGlobalProperties)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn dependent_constant_edits_check_common_globals_against_the_final_graph() {
    let mut module = Module::new();
    let g = module
        .add_global_with_properties(
            "g",
            Type::Integer(32),
            false,
            true,
            GlobalProperties {
                linkage: Linkage::Common,
                ..GlobalProperties::default()
            },
        )
        .unwrap();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let expression = module
        .add_binary_constant(
            Type::Integer(32),
            Opcode::Sub,
            IntegerFlags::default(),
            [zero, zero],
        )
        .unwrap();
    module.set_global_initializer(g, Some(expression)).unwrap();
    let slots = module
        .value(expression)
        .unwrap()
        .constant
        .as_ref()
        .unwrap()
        .operands()
        .to_vec();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(slots[0], one),
        Err(IrError::InvalidGlobalProperties)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .set_operands(&[(slots[0], one), (slots[1], one)])
        .unwrap();
    assert_eq!(module.constant_is_null_value(expression), Ok(Some(true)));
    module.verify().unwrap();
    // Native expression DAGs retain their identity; the reader folds their
    // spelling to a literal. Check the semantic result after that normalization.
    let printed = llvm_print::print_module(&module).unwrap();
    let reparsed = llvm_parse::parse_module(&printed).unwrap();
    let initializer = reparsed.globals().next().unwrap().1.initializer.unwrap();
    let normalized = reparsed.operand(initializer).unwrap().value.unwrap();
    assert_eq!(reparsed.constant_is_null_value(normalized), Ok(Some(true)));
    assert!(stable(&reparsed).contains("@g = common global i32 0"));
}

#[test]
fn common_and_declaration_comdat_checks_apply_to_installed_properties() {
    let mut module = Module::new();
    let group = module.add_comdat("C", ComdatSelectionKind::Any).unwrap();
    let g = module
        .add_global_definition("g", Type::Integer(32), false)
        .unwrap();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    module.set_global_initializer(g, Some(zero)).unwrap();
    for linkage in [Linkage::Common, Linkage::AvailableExternally] {
        let properties = GlobalProperties {
            linkage,
            comdat: Some(group),
            ..GlobalProperties::default()
        };
        let before = format!("{module:?}");
        assert_eq!(
            module.set_global_properties(g, properties),
            Err(IrError::InvalidGlobalProperties)
        );
        assert_eq!(format!("{module:?}"), before);
    }
    let properties = GlobalProperties {
        comdat: Some(group),
        ..GlobalProperties::default()
    };
    module.set_global_properties(g, properties).unwrap();
    assert_eq!(
        module.set_global_initializer(g, None),
        Err(IrError::InvalidGlobalProperties)
    );
    module
        .set_global_properties_and_initializer(g, GlobalProperties::default(), None)
        .unwrap();
    stable(&module);
}

#[test]
fn null_value_queries_are_native_nonmutating_and_distinguish_unknown_from_nonnull() {
    for (ty, source, expected) in [
        ("i32", "0", Some(true)),
        ("i32", "-1", Some(false)),
        ("float", "0.0", Some(true)),
        ("float", "-0.0", Some(false)),
        ("ptr", "null", Some(true)),
        ("ptr", "@address", Some(false)),
        ("i32", "undef", Some(false)),
        ("i32", "poison", Some(false)),
        ("[2 x i8]", "c\"\\00\\00\"", Some(true)),
        ("[2 x ptr]", "[ptr null, ptr null]", Some(true)),
        ("[2 x ptr]", "[ptr null, ptr @address]", Some(false)),
        ("ptr", "getelementptr (i8, ptr @address, i64 0)", None),
    ] {
        let module = llvm_parse::parse_module(&format!(
            "@address = external global i8\n@g = global {ty} {source}\n"
        ))
        .unwrap();
        let g = module.globals().nth(1).unwrap().1;
        let value = module
            .operand(g.initializer.unwrap())
            .unwrap()
            .value
            .unwrap();
        let before = format!("{module:?}");
        assert_eq!(
            module.constant_is_null_value(value),
            Ok(expected),
            "{ty} {source}"
        );
        assert_eq!(format!("{module:?}"), before);
    }
    let mut module = Module::new();
    let foreign = Module::new()
        .add_integer_constant(Type::Integer(32), 0)
        .unwrap();
    assert_eq!(
        module.constant_is_null_value(foreign),
        Err(IrError::ForeignHandle)
    );
    let zero = module
        .add_constant_value(Type::Integer(32), Constant::Integer(0.into()))
        .unwrap();
    module.erase_constant(zero).unwrap();
    assert_eq!(
        module.constant_is_null_value(zero),
        Err(IrError::InvalidHandle)
    );
}

#[test]
fn comparison_predicate_edits_preserve_dependent_common_initializers() {
    use llparse::llvm_ir::{ConstantPredicate as P, IcmpPredicate as I};
    let mut module = Module::new();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let comparison = module
        .add_compare_constant(P::Integer(I::Ne), [zero, zero])
        .unwrap();
    let array_type = Type::Array {
        count: 1,
        element: Box::new(Type::Integer(1)),
    };
    let aggregate = module
        .add_aggregate_constant(array_type.clone(), vec![comparison])
        .unwrap();
    let g = module
        .add_global_with_properties(
            "g",
            array_type,
            false,
            true,
            GlobalProperties {
                linkage: Linkage::Common,
                ..GlobalProperties::default()
            },
        )
        .unwrap();
    module.set_global_initializer(g, Some(aggregate)).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_constant_comparison_predicate(comparison, P::Integer(I::Eq)),
        Err(IrError::InvalidGlobalProperties)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .set_constant_comparison_predicate(comparison, P::Integer(I::Ugt))
        .unwrap();
    assert_eq!(module.constant_is_null_value(aggregate), Ok(Some(true)));
    module.verify().unwrap();
}
