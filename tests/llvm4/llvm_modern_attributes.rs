use llparse::{llvm_ir::*, llvm_parse, llvm_print};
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
fn modern_attribute_kinds_construct_natively_and_roundtrip_as_bounded_flags() {
    let mut module = Module::new();
    for (index, kind) in [
        AttributeKind::HybridPatchable,
        AttributeKind::NoDivergenceSource,
        AttributeKind::SanitizeType,
        AttributeKind::SanitizeNumericalStability,
        AttributeKind::SanitizeRealtime,
        AttributeKind::SanitizeRealtimeBlocking,
        AttributeKind::CoroElideSafe,
    ]
    .into_iter()
    .enumerate()
    {
        assert_eq!(kind.as_str().parse(), Ok(kind));
        assert_eq!(kind.form(), AttributeForm::Flag);
        assert!(!kind.is_integer_encoded());
        let f = module
            .add_function_signature(format!("f{index}"), Type::Void, false, true)
            .unwrap();
        module
            .set_function_attributes(f, vec![Attribute::Flag(kind)])
            .unwrap();
        let before = format!("{module:?}");
        assert_eq!(
            module.set_return_attributes(f, vec![Attribute::Flag(kind)]),
            Err(IrError::InvalidAttribute)
        );
        assert_eq!(format!("{module:?}"), before);
    }
    stable(&module);
    stable(&llvm_parse::parse_module(include_str!("../fixtures/modern_attributes.ll")).unwrap());
}
#[test]
fn noext_is_not_an_integer_only_extension_promise_and_dead_on_return_requires_a_pointer() {
    for ty in ["i8", "float", "ptr", "{i32}", "void"] {
        stable(&llvm_parse::parse_module(format!("declare noext {ty} @f()\n")).unwrap());
        if ty != "void" {
            stable(&llvm_parse::parse_module(format!("declare void @f({ty} noext)\n")).unwrap());
        }
    }
    stable(&llvm_parse::parse_module("declare noext zeroext i8 @f(i8 noext signext)\n").unwrap());
    let mut module = llvm_parse::parse_module("declare i32 @f(ptr, i32)\n").unwrap();
    let f = module.functions().next().unwrap().0;
    module
        .set_argument_attributes(f, 0, vec![Attribute::Flag(AttributeKind::DeadOnReturn)])
        .unwrap();
    module
        .set_return_attributes(
            f,
            vec![Attribute::Integer {
                kind: AttributeKind::StackAlignment,
                value: 8,
            }],
        )
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_argument_attributes(f, 1, vec![Attribute::Flag(AttributeKind::DeadOnReturn)]),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(
        module.set_return_attributes(f, vec![Attribute::Flag(AttributeKind::DeadOnReturn)]),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(
        module.set_function_attributes(f, vec![Attribute::Flag(AttributeKind::NoExt)]),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
    assert!(llvm_parse::parse_module("declare void @f(<2 x ptr> dead_on_return)\n").is_err());
}
#[test]
fn realtime_contract_conflicts_check_inline_groups_calls_and_rejected_group_completion() {
    let mut module=llvm_parse::parse_module("declare void @callee()\ndefine void @f() sanitize_realtime #0 { call void @callee() sanitize_realtime\n ret void }\nattributes #0 = { nounwind }\n").unwrap();
    let f = module
        .functions()
        .find(|(_, f)| !f.blocks().is_empty())
        .unwrap()
        .0;
    let call = module
        .block(module.function(f).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let group = module.function(f).unwrap().attribute_groups()[0];
    let mut properties = module
        .instruction(call)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    properties
        .attributes
        .push(Attribute::Flag(AttributeKind::SanitizeRealtimeBlocking));
    let before = format!("{module:?}");
    assert_eq!(
        module.set_call_properties(call, properties),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(
        module.set_function_attributes(
            f,
            vec![
                Attribute::Flag(AttributeKind::SanitizeRealtime),
                Attribute::Flag(AttributeKind::SanitizeRealtimeBlocking)
            ]
        ),
        Err(IrError::InvalidAttribute)
    );
    // Updating a shared/installed group checks the inline attributes at its users.
    let number = module.attribute_group(group).unwrap().number;
    assert_eq!(
        module.define_attribute_group(
            number,
            vec![Attribute::Flag(AttributeKind::SanitizeRealtimeBlocking)]
        ),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(format!("{module:?}"), before);
    let pending = module.attribute_group_reference(42);
    module.add_function_attribute_group(f, pending).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.define_attribute_group(
            42,
            vec![Attribute::Flag(AttributeKind::SanitizeRealtimeBlocking)]
        ),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .define_attribute_group(42, vec![Attribute::Flag(AttributeKind::NoSync)])
        .unwrap();
    stable(&module);
}
#[test]
fn integer_payload_classification_is_distinct_from_structured_attribute_syntax() {
    for kind in [
        AttributeKind::Alignment,
        AttributeKind::AllocKind,
        AttributeKind::AllocSize,
        AttributeKind::Memory,
        AttributeKind::NoFPClass,
        AttributeKind::Dereferenceable,
        AttributeKind::DereferenceableOrNull,
        AttributeKind::StackAlignment,
        AttributeKind::UWTable,
        AttributeKind::VScaleRange,
        AttributeKind::Captures,
    ] {
        assert!(kind.is_integer_encoded(), "{kind:?}");
    }
    for kind in [
        AttributeKind::Range,
        AttributeKind::Initializes,
        AttributeKind::ByVal,
        AttributeKind::NoExt,
        AttributeKind::DeadOnReturn,
    ] {
        assert!(!kind.is_integer_encoded(), "{kind:?}");
    }
    assert_eq!(AttributeKind::Memory.form(), AttributeForm::Memory);
    assert_eq!(AttributeKind::Captures.form(), AttributeForm::Captures);
    assert_eq!(AttributeKind::Range.form(), AttributeForm::Range);
}

#[test]
fn dead_on_return_takes_an_optional_byte_count_on_pointers() {
    // `dead_on_return(N)`: the first N bytes the callee may not rely on being kept.
    let module = llvm_parse::parse_module(
        "declare void @g(ptr dead_on_return(12) dereferenceable(12))\n\
         define void @f(ptr nofree noundef nonnull align 4 captures(none) dead_on_return(12) dereferenceable(12) %0) {\n  \
           call void @g(ptr dead_on_return(12) dereferenceable(12) %0)\n  ret void\n}\n\
         define void @h(ptr dead_on_return %0) {\n  ret void\n}\n",
    )
    .unwrap();
    let printed = stable(&module);
    assert!(printed.contains("dead_on_return(12)"), "{printed}");
    assert!(llvm_parse::parse_module("declare void @f(ptr dead_on_return(0))\n").is_err());
    assert!(llvm_parse::parse_module("declare void @f(i32 dead_on_return(4))\n").is_err());
    assert!(
        llvm_parse::parse_module(
            "declare void @f(ptr dereferenceable_or_null(4) dead_on_return(x))\n"
        )
        .is_err()
    );
}

#[test]
fn immarg_may_only_be_combined_with_range() {
    // `llvm.prefetch` has `immarg range(...)` parameters; LLVM's verifier allows no other
    // attribute beside `immarg`.
    stable(
        &llvm_parse::parse_module(
            "declare void @llvm.prefetch.p0(ptr readonly captures(none), i32 immarg range(i32 0, 2), \
             i32 immarg range(i32 0, 4), i32 immarg range(i32 0, 2))\n",
        )
        .unwrap(),
    );
    stable(&llvm_parse::parse_module("declare void @f(i32 immarg)\n").unwrap());
    assert!(llvm_parse::parse_module("declare void @f(i32 immarg noundef)\n").is_err());
    assert!(
        llvm_parse::parse_module("declare void @f(i32 immarg range(i32 0, 2) noundef)\n").is_err()
    );
}

#[test]
fn block_comments_are_skipped_where_llvm_prints_them() {
    // LLVM annotates `is.fpclass` masks: `i32 64 /* (pzero) */`; Python's scanner skips block comments.
    let text = "declare i1 @llvm.is.fpclass.f32(float, i32 immarg)\n\
         define i1 @f(float %x) {\n  %r = tail call i1 @llvm.is.fpclass.f32(float %x, /* (pzero) */ i32 64)\n  ret i1 %r\n}\n\
         define i1 @g(float %x) { ; a comment with /* inside\n  %r = call i1 @llvm.is.fpclass.f32(float %x, i32 /* spanning\n  lines */ 3)\n  ret i1 %r\n}\n\
         @s = constant [7 x i8] c\"/* x */\"\n";
    let module = llvm_parse::parse_module(text).unwrap();
    let printed = stable(&module);
    assert!(printed.contains("/* x */"), "{printed}");
    assert!(!printed.contains("pzero"), "{printed}");
    assert!(
        llvm_parse::parse_module("define void @f() {\n  ret void /* unterminated\n}\n").is_err()
    );
}

#[test]
fn group_completion_checks_each_kind_of_user_before_reading_the_next_item() {
    for user in [
        "@g = global i8 0 #1 #2",
        "declare void @f() #1 #2",
        "declare void @c()\ndefine void @f() { call void @c() #1 #2\n ret void }",
    ] {
        let text = format!(
            "attributes #1 = {{ sanitize_realtime }}\n{user}\nattributes #2 = {{ sanitize_realtime_blocking }}\nbad!\n"
        );
        let error = llvm_parse::parse_module(text).unwrap_err();
        assert_eq!(error.line, user.lines().count() + 2);
        assert_eq!(error.message, "InvalidAttribute");
    }
    let module = llvm_parse::parse_module(
        "declare void @f() #8 #8\nattributes #8 = { nounwind }\nattributes #8 = { nosync }\n",
    )
    .unwrap();
    let groups = module.functions().next().unwrap().1.attribute_groups();
    assert_eq!(groups.len(), 2);
    assert_eq!(groups[0], groups[1]);
}
