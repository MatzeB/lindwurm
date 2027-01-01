use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{Attribute, AttributeKind, AttributePosition, IrError, Module};
use llparse::{llvm_parse, llvm_print};

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&text).unwrap()).unwrap(),
        text
    );
    text
}

#[test]
fn builtin_positions_distinguish_function_return_and_parameter_uses() {
    use AttributeKind::*;
    use AttributePosition::*;
    assert!(NoUnwind.supports_position(Function));
    assert!(!NoUnwind.supports_position(Return));
    assert!(!NoUnwind.supports_position(Parameter));
    assert!(NoUndef.supports_position(Return));
    assert!(NoUndef.supports_position(Parameter));
    assert!(!NoUndef.supports_position(Function));
    assert!(ByVal.supports_position(Parameter));
    assert!(!ByVal.supports_position(Function));
    assert!(Preallocated.supports_position(Function));
    assert!(Preallocated.supports_position(Parameter));
    for source in [
        "declare nounwind i32 @f()\n",
        "declare void @f(i32 nounwind)\n",
        "declare void @f() noundef\n",
        "declare void @f() byval(i32)\n",
        "declare captures(none) ptr @f()\n",
    ] {
        assert!(llvm_parse::parse(source).is_err(), "{source}");
    }
}

#[test]
fn value_attributes_check_scalar_vector_and_array_types_and_range_widths() {
    for source in [
        "declare nonnull i32 @f()\n",
        "declare signext ptr @f()\n",
        "declare void @f(i32 byval(i32))\n",
        "declare void @f(i32 captures(none))\n",
        "declare void @f(i32 initializes((0, 4)))\n",
        "declare void @f(i32 align 4)\n",
        "declare range(i16 0, 4) i32 @f()\n",
        "declare range(i32 0, 4) <2 x i16> @f()\n",
        "declare nofpclass(nan) i32 @f()\n",
        "declare noundef void @f()\n",
    ] {
        assert!(llvm_parse::parse(source).is_err(), "{source}");
    }
    let module = llvm_parse::parse(
        "declare align 4 <2 x ptr> @p()\n\
         declare range(i32 0, 4) <2 x i32> @v()\n\
         declare range(i32 0, 4) b32 @byte_bits()\n\
         declare nofpclass(nan) [2 x [3 x <4 x float>]] @fp()\n\
         declare void @f(ptr byval(i32), i32 signext)\n",
    )
    .unwrap();
    stable(&module);
}

#[test]
fn invalid_native_attribute_edits_preserve_function_call_and_graph_state() {
    let mut module = llvm_parse::parse(
        "declare ptr @callee(i64)\ndefine ptr @f(i64 %n, ptr %p) nounwind {\nentry:\n  %r = call ptr @callee(i64 %n)\n  ret ptr %r\n}\n",
    ).unwrap();
    let function = module.functions().nth(1).unwrap().0;
    let call = module
        .block(module.function(function).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let original = module
        .instruction(call)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    let before = stable(&module);
    assert_eq!(
        module.set_return_attributes(function, vec![Attribute::Flag(AttributeKind::NoUnwind)]),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(
        module.set_argument_attributes(function, 0, vec![Attribute::Flag(AttributeKind::NonNull)]),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(
        module.set_function_attributes(function, vec![Attribute::Flag(AttributeKind::NoUndef)]),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(
        module.set_argument_attributes(
            function,
            1,
            vec![
                Attribute::Type {
                    kind: AttributeKind::ByVal,
                    ty: TypeRef::I32
                },
                Attribute::Flag(AttributeKind::InReg)
            ]
        ),
        Err(IrError::InvalidAttribute)
    );
    for location in 0..3 {
        let mut properties = original.clone();
        match location {
            0 => properties.attributes = vec![Attribute::Flag(AttributeKind::NoAlias)],
            1 => properties.return_attributes = vec![Attribute::Flag(AttributeKind::SExt)],
            _ => properties.argument_attributes[0] = vec![Attribute::Flag(AttributeKind::NonNull)],
        }
        assert_eq!(
            module.set_call_properties(call, properties),
            Err(IrError::InvalidAttribute)
        );
        assert_eq!(stable(&module), before);
    }
}

#[test]
fn shared_group_definition_and_extension_validate_all_consumers_atomically() {
    let mut module =
        llvm_parse::parse("declare ptr @a(i64) alwaysinline\ndeclare ptr @b(ptr)\n").unwrap();
    let functions: Vec<_> = module.functions().map(|(id, _)| id).collect();
    let group = module.attribute_group_reference(7);
    for &function in &functions {
        module
            .add_function_attribute_group(function, group)
            .unwrap();
    }
    let before = llvm_print::print_module_unverified(&module).unwrap();
    // The first consumer has an integer parameter; the second does not.
    assert_eq!(
        module.define_attribute_group(
            7,
            vec![Attribute::AllocationSize {
                element_size_argument: 0,
                number_of_elements_argument: None
            }]
        ),
        Err(IrError::InvalidAttribute)
    );
    assert!(module.attribute_group(group).unwrap().attributes.is_none());
    assert_eq!(
        llvm_print::print_module_unverified(&module).unwrap(),
        before
    );
    module
        .define_attribute_group(7, vec![Attribute::Flag(AttributeKind::NoUnwind)])
        .unwrap();
    let before = stable(&module);
    assert_eq!(
        module.define_attribute_group(7, vec![Attribute::Flag(AttributeKind::NoInline)]),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(stable(&module), before);
    let return_group = module
        .define_attribute_group(8, vec![Attribute::Flag(AttributeKind::NoAlias)])
        .unwrap();
    let before = stable(&module);
    assert_eq!(
        module.add_function_attribute_group(functions[0], return_group),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(stable(&module), before);
}

#[test]
fn allocation_indices_use_each_calls_fixed_signature() {
    for source in [
        "declare ptr @f(i64) allocsize(1)\n",
        "declare ptr @f(ptr) allocsize(0)\n",
        "declare ptr @f(i64) #0\nattributes #0 = { allocsize(1) }\n",
        "declare ptr @f(i64, ptr)\ndefine void @g(ptr %q) {\n  %r = call ptr @f(i64 1, ptr %q) allocsize(2)\n  ret void\n}\n",
        "declare ptr @f(i64, ptr)\ndefine void @g(ptr %q) {\n  %r = call ptr @f(i64 1, ptr %q) #0\n  ret void\n}\nattributes #0 = { allocsize(0, 1) }\n",
    ] {
        assert!(llvm_parse::parse(source).is_err(), "{source}");
    }
    let mut module = llvm_parse::parse(
        "declare ptr @allocate(i64, ...)\ndefine ptr @f(i64 %n, i64 %m) {\nentry:\n  %r = call ptr (i64, ...) @allocate(i64 %n, i64 %m) allocsize(0)\n  ret ptr %r\n}\n",
    ).unwrap();
    let function = module.functions().nth(1).unwrap().1;
    let call = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let before = stable(&module);
    let mut properties = module
        .instruction(call)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    properties.attributes = vec![Attribute::AllocationSize {
        element_size_argument: 1,
        number_of_elements_argument: None,
    }];
    assert_eq!(
        module.set_call_properties(call, properties),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(stable(&module), before);
}

#[test]
fn parameter_conflicts_and_grouped_function_conflicts_are_rejected() {
    for source in [
        "declare void @f(i32 signext zeroext)\n",
        "declare void @f(ptr readonly writeonly)\n",
        "declare void @f(ptr byval(i32) sret(i32))\n",
        "declare void @f() alwaysinline #0\nattributes #0 = { noinline }\n",
    ] {
        assert!(llvm_parse::parse(source).is_err(), "{source}");
    }
    // Legacy function memory spellings and the sret/inreg combination remain valid.
    stable(&llvm_parse::parse("declare void @f(ptr sret(i32) inreg) readnone\n").unwrap());
}

#[test]
fn group_definition_validates_calls_and_global_placement_without_partial_edits() {
    let mut module = llvm_parse::parse(
        "@g = global i32 0\ndeclare ptr @callee()\ndefine ptr @f(i64 %n) {\nentry:\n  %r = call ptr @callee() #9\n  ret ptr %r\n}\nattributes #9 = { nounwind }\n",
    ).unwrap();
    let group = module.attribute_group_reference(9);
    assert_eq!(
        module
            .attribute_group(group)
            .unwrap()
            .attributes
            .as_ref()
            .unwrap()
            .len(),
        1
    );
    let before = stable(&module);
    assert_eq!(
        module.define_attribute_group(
            9,
            vec![Attribute::AllocationSize {
                element_size_argument: 0,
                number_of_elements_argument: None
            }]
        ),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(stable(&module), before);
    let global = module.globals().next().unwrap().0;
    assert_eq!(
        module.add_global_attribute(global, Attribute::Flag(AttributeKind::NoAlias)),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(stable(&module), before);
    let bad_group = module
        .define_attribute_group(10, vec![Attribute::Flag(AttributeKind::NoAlias)])
        .unwrap();
    let before = stable(&module);
    assert_eq!(
        module.add_global_attribute_group(global, bad_group),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(stable(&module), before);
}

#[test]
fn resolved_aliases_receive_the_same_checks_as_literal_types() {
    let valid = "declare range(i32 0, 4) %I @f()\n%I = type i32\n";
    stable(&llvm_parse::parse(valid).unwrap());
    let invalid = "declare range(i32 0, 4) %I @f()\n%I = type i16\n";
    assert!(llvm_parse::parse(invalid).is_err());
    let staged = llvm_parse::parse_module_unverified(invalid).unwrap();
    assert_eq!(staged.verify(), Err(IrError::InvalidAttribute));
    let valid = "declare nofpclass(nan) [2 x %F] @f()\n%F = type float\n";
    stable(&llvm_parse::parse(valid).unwrap());
}

#[test]
fn attribute_queries_include_groups_and_report_unresolved_references() {
    let mut module = llvm_parse::parse(include_str!(
        "../fixtures/value_graph_attribute_placement.ll"
    ))
    .unwrap();
    let function = module.functions().nth(1).unwrap().0;
    let call = module
        .block(module.function(function).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let global = module.globals().next().unwrap().0;
    let shared = Attribute::String {
        name: b"shared".to_vec(),
        value: Some(b"value".to_vec()),
    };
    assert_eq!(
        module.function_attributes(function).unwrap(),
        vec![&Attribute::Flag(AttributeKind::NoUnwind), &shared]
    );
    assert_eq!(
        module.call_attributes(call).unwrap(),
        vec![&Attribute::Flag(AttributeKind::NoFree), &shared]
    );
    assert_eq!(
        module.global_attributes(global).unwrap(),
        vec![
            &Attribute::String {
                name: b"global".to_vec(),
                value: None
            },
            &shared
        ]
    );
    module
        .define_attribute_group(
            0,
            vec![Attribute::String {
                name: b"extra".to_vec(),
                value: None,
            }],
        )
        .unwrap();
    assert_eq!(module.function_attributes(function).unwrap().len(), 3);
    assert_eq!(module.call_attributes(call).unwrap().len(), 3);
    assert_eq!(module.global_attributes(global).unwrap().len(), 3);
    stable(&module);
    let pending = module.attribute_group_reference(99);
    module
        .add_function_attribute_group(function, pending)
        .unwrap();
    assert_eq!(
        module.function_attributes(function),
        Err(IrError::InvalidAttribute)
    );
    module
        .define_attribute_group(99, vec![Attribute::Flag(AttributeKind::NoFree)])
        .unwrap();
    assert_eq!(module.function_attributes(function).unwrap().len(), 4);
    stable(&module);
}

#[test]
fn allocsize_errors_identify_the_parameter_role_and_group_user() {
    for (source, message) in [
        (
            "define void @f() allocsize(0) {\n ret void\n}\n",
            "@f: 'allocsize' element size argument is out of bounds",
        ),
        (
            "declare ptr @ok(i32, i64) #0\ndeclare ptr @short(i32) #0\nattributes #0 = { allocsize(0, 1) }\n",
            "@short: 'allocsize' number of elements argument is out of bounds",
        ),
        (
            "declare ptr @ok(i32, i64) #0\ndeclare ptr @pointer(i32, ptr) #0\nattributes #0 = { allocsize(0, 1) }\n",
            "@pointer: 'allocsize' number of elements argument must refer to an integer parameter",
        ),
    ] {
        assert_eq!(
            llvm_parse::parse_module(source).unwrap_err().to_string(),
            message
        );
    }
}
