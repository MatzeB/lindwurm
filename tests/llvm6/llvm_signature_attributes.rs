use llparse::llvm_ir::{Attribute, AttributeKind, IrError, Module, Type};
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
fn signature_constraints_reject_duplicate_misplaced_and_incompatible_attributes() {
    for source in [
        "declare i32 @f(i32 returned, i32 returned)\n",
        "declare void @f(ptr nest, ptr nest)\n",
        "declare void @f(ptr swiftself, ptr swiftself)\n",
        "declare void @f(ptr swifterror, ptr swifterror)\n",
        "declare void @f(ptr swiftasync, ptr swiftasync)\n",
        "declare void @f(ptr sret(i32), ptr sret(i32))\n",
        "declare void @f(i64, i64, ptr sret(i32))\n",
        "declare i32 @f(ptr sret(i32))\n",
        "declare void @f(ptr inalloca(i32), i64)\n",
    ] {
        assert!(llvm_parse::parse(source).is_err(), "{source}");
        let module = llvm_parse::parse_module_unverified(source).unwrap();
        assert_eq!(module.verify(), Err(IrError::InvalidAttribute), "{source}");
    }
    stable(
        &llvm_parse::parse(include_str!(
            "../fixtures/value_graph_signature_attributes.ll"
        ))
        .unwrap(),
    );
}

#[test]
fn returned_uses_lossless_type_compatibility_and_nominal_identity() {
    for (result, argument, valid) in [
        ("i32", "i32", true),
        ("float", "float", true),
        ("float", "i32", false),
        ("i64", "i32", false),
        ("ptr", "ptr", true),
        ("ptr", "ptr addrspace(1)", false),
        ("<4 x i16>", "<2 x float>", true),
        ("<4 x i16>", "<2 x i16>", false),
        ("<vscale x 4 x i16>", "<vscale x 2 x float>", true),
        ("<vscale x 4 x i16>", "<4 x i16>", false),
        ("x86_mmx", "<2 x float>", true),
        ("<2 x float>", "x86_mmx", true),
        ("x86_amx", "<128 x i64>", true),
        ("x86_amx", "<vscale x 128 x i64>", false),
        ("{ i32 }", "{ i32 }", true),
    ] {
        // AMX function signatures require the reserved intrinsic namespace.
        let name = if result == "x86_amx" {
            "llvm.test.returned"
        } else {
            "f"
        };
        let text = format!("declare {result} @{name}({argument} returned)\n");
        assert_eq!(llvm_parse::parse(&text).is_ok(), valid, "{text}");
    }
    let mut module =
        llvm_parse::parse("%S = type { i32 }\n%T = type { i32 }\ndeclare %S @f(%S returned, %T)\n")
            .unwrap();
    let id = module.functions().next().unwrap().0;
    module.set_argument_attributes(id, 0, vec![]).unwrap();
    let before = stable(&module);
    assert_eq!(
        module.set_argument_attributes(id, 1, vec![Attribute::Flag(AttributeKind::Returned)]),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(stable(&module), before);
    module
        .set_argument_attributes(id, 0, vec![Attribute::Flag(AttributeKind::Returned)])
        .unwrap();
    let s = module.named_type_id("S").unwrap();
    module.rename_named_type(s, "Renamed").unwrap();
    assert!(stable(&module).contains("@f(%Renamed returned"));
}

#[test]
fn rejected_native_edits_do_not_allocate_arguments_or_change_existing_attributes() {
    let mut module = llvm_parse::parse(
        "declare i32 @returned(i32 returned, i32)\ndeclare void @abi(ptr inalloca(i32))\n",
    )
    .unwrap();
    let functions: Vec<_> = module.functions().map(|(id, _)| id).collect();
    let before = stable(&module);
    assert_eq!(
        module.set_argument_attributes(
            functions[0],
            1,
            vec![Attribute::Flag(AttributeKind::Returned)]
        ),
        Err(IrError::InvalidAttribute)
    );
    let arguments = module.function(functions[1]).unwrap().arguments().to_vec();
    assert_eq!(
        module.add_argument(functions[1], Type::Integer(64), Some("extra".into())),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(
        module.function(functions[1]).unwrap().arguments(),
        arguments
    );
    assert_eq!(stable(&module), before);
    // Native construction can remove inalloca, append, and install it on the new last parameter.
    module
        .set_argument_attributes(functions[1], 0, vec![])
        .unwrap();
    module
        .add_argument(
            functions[1],
            Type::Pointer { address_space: 0 },
            Some("last".into()),
        )
        .unwrap();
    module
        .set_argument_attributes(
            functions[1],
            1,
            vec![Attribute::Type {
                kind: AttributeKind::InAlloca,
                ty: Type::Integer(32),
            }],
        )
        .unwrap();
    stable(&module);
}

#[test]
fn calls_check_returned_uniqueness_across_fixed_and_variadic_operands() {
    let mut module = llvm_parse::parse(
        "declare i32 @callee(i32, ...)\ndefine i32 @f(i32 %a, i32 %b) {\nentry:\n  %r = call i32 (i32, ...) @callee(i32 returned %a, i32 %b)\n  ret i32 %r\n}\n",
    ).unwrap();
    let function = module.functions().nth(1).unwrap().1;
    let call = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let original = module
        .instruction(call)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    let before = stable(&module);
    let mut properties = original.clone();
    properties.argument_attributes[1] = vec![Attribute::Flag(AttributeKind::Returned)];
    assert_eq!(
        module.set_call_properties(call, properties),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(stable(&module), before);
    let mut properties = original;
    properties.argument_attributes[0].clear();
    properties.argument_attributes[1] = vec![Attribute::Flag(AttributeKind::Returned)];
    module.set_call_properties(call, properties).unwrap();
    stable(&module);
}

#[test]
fn statepoint_vararg_sret_exception_is_checked_when_linking_or_replacing_the_callee() {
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
    assert_eq!(
        module.replace_all_uses(statepoint, ordinary),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(module.value(statepoint).unwrap().uses(), uses);
    assert_eq!(stable(&module), before);
    let invalid = include_str!("../fixtures/value_graph_signature_attributes.ll").replace(
        "@llvm.experimental.gc.statepoint.p0(i64 0",
        "@ordinary(i64 0",
    );
    assert!(llvm_parse::parse(&invalid).is_err());
}

#[test]
fn returned_aliases_are_checked_after_forward_definitions_resolve() {
    let valid = "declare %V @f(%W returned)\n%V = type <4 x i16>\n%W = type <2 x float>\n";
    stable(&llvm_parse::parse(valid).unwrap());
    let invalid = "declare float @f(%I returned)\n%I = type i32\n";
    assert!(llvm_parse::parse(invalid).is_err());
    assert_eq!(
        llvm_parse::parse_module_unverified(invalid)
            .unwrap()
            .verify(),
        Err(IrError::InvalidAttribute)
    );
}

#[test]
fn call_parameter_positions_distinguish_fixed_and_variadic_parts() {
    for (signature, arguments) in [
        ("void (ptr, ptr)", "ptr inalloca(i32) %p, ptr %q"),
        ("void (i32, ...)", "i32 0, ptr inalloca(i32) %p, ptr %q"),
        ("void (i32, ...)", "i32 0, ptr sret(i32) %p"),
        ("void (ptr, ptr)", "ptr nest %p, ptr nest %q"),
        ("void (ptr, ptr)", "ptr swiftself %p, ptr swiftself %q"),
        ("void (i32, i32, ptr)", "i32 0, i32 0, ptr sret(i32) %p"),
    ] {
        let source = format!(
            "declare void @callee(...)\ndefine void @f(ptr %p, ptr %q) {{\nentry:\n  call {signature} @callee({arguments})\n  ret void\n}}\n"
        );
        assert!(llvm_parse::parse(&source).is_err(), "{source}");
    }
    let valid = "declare void @callee(...)\ndefine void @f(ptr %p) {\nentry:\n  call void (i32, ...) @callee(i32 0, ptr inalloca(i32) %p)\n  ret void\n}\n";
    stable(&llvm_parse::parse(valid).unwrap());
}
