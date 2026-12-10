use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{FunctionDataKind, IrError, Type};
use llparse::{llvm_parse, llvm_print};
use llvm_parse::parse_type;

#[test]
fn personality_data_accepts_typed_nonpointer_constants_and_tracks_uses() {
    let source = "declare void @callee()\ndefine void @f() personality i8 1 {\nentry:\n  invoke void @callee() to label %normal unwind label %exception\nnormal:\n  ret void\nexception:\n  %pad = landingpad i32 cleanup\n  resume i32 %pad\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("personality i8 1")
    );
    let (_, function) = module.functions().nth(1).unwrap();
    let data = &function.data()[0];
    assert_eq!(data.kind, FunctionDataKind::Personality);
    let slot = data.operand;
    let original = module.operand(slot).unwrap().value.unwrap();
    assert_eq!(module.value(original).unwrap().ty, TypeRef::I8);
    let replacement = module.add_integer_constant(Type::Integer(8), 0).unwrap();
    module.set_operand(slot, replacement).unwrap();
    let wrong = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    assert_eq!(module.set_operand(slot, wrong), Err(IrError::TypeMismatch));
    assert!(module.value(original).unwrap().uses().is_empty());
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("personality i8 0"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn personality_inputs_require_constants_even_when_the_value_has_pointer_type() {
    let source = "define void @f() personality ptr null {\nentry:\n  ret void\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let slot = module.functions().next().unwrap().1.data()[0].operand;
    let original = module.operand(slot).unwrap().value;
    let assembly = module
        .add_inline_asm(
            Type::Function {
                result: TypeRef::VOID,
                parameters: vec![],
                variadic: false,
            },
            0,
            Default::default(),
        )
        .unwrap();
    let value = module.inline_asm(assembly).unwrap().value;
    assert_eq!(
        module.set_operand(slot, value),
        Err(IrError::InvalidConstant)
    );
    assert_eq!(module.operand(slot).unwrap().value, original);
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
}

#[test]
fn mmx_and_amx_bitcasts_use_primitive_widths_without_pointer_conversions() {
    // LLVM 23 has no `x86_mmx`, and Python's reader does not take it.
    assert!(llvm_parse::parse("declare x86_mmx @f()\n").is_err());
    {
        let (register, vector) = ("x86_amx", "<256 x i32>");
        let source = format!(
            "define {vector} @f({vector} %x) {{\nentry:\n  %reg = bitcast {vector} %x to {register}\n  %back = bitcast {register} %reg to {vector}\n  ret {vector} %back\n}}\n"
        );
        let module = llvm_parse::parse(&source).unwrap();
        assert_eq!(llvm_print::print_module(&module).unwrap(), source);
        let invalid = source.replace(&format!("bitcast {vector} %x"), "bitcast i32 0");
        assert!(llvm_parse::parse(&invalid).is_err());
        let invalid = source.replace(&format!("bitcast {vector} %x"), "bitcast ptr null");
        assert!(llvm_parse::parse(&invalid).is_err());
    }
}

#[test]
fn target_extension_parameters_preserve_byte_names_and_unsigned_integers() {
    let spelling = r#"target("a\22\5C\FF\00", void, target("", i32, 0), 4294967295)"#;
    let (ty, consumed) = parse_type(spelling).unwrap();
    assert_eq!(consumed, spelling.len());
    let Type::TargetExt {
        name,
        type_parameters,
        int_parameters,
    } = ty.get()
    else {
        panic!("expected target extension type");
    };
    assert_eq!(name, b"a\"\\\xff\0");
    assert_eq!(int_parameters, &[u32::MAX]);
    assert_eq!(type_parameters.len(), 2);
    assert_eq!(ty.to_string(), spelling);
    assert_eq!(parse_type(ty.to_string()).unwrap().0, ty);

    let source = format!("declare {ty} @f({ty})\n");
    let module = llvm_parse::parse(&source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
}

#[test]
fn target_extension_names_with_distinct_bytes_print_distinctly() {
    // Python's test/llvm_parse/parser.target_names_bytes.t.
    let source = "%first = type { target(\"unknown\\FE\") }\n\
                  %second = type { target(\"unknown\\FF\") }\n\
                  \n\
                  declare void @f(ptr)\n";
    let module = llvm_parse::parse(source).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("%first = type { target(\"unknown\\FE\") }\n"));
    assert!(printed.contains("%second = type { target(\"unknown\\FF\") }\n"));
}

#[test]
fn target_extension_integer_parameters_reject_invalid_ranges_and_order() {
    for spelling in [
        r#"target("test", -1)"#,
        r#"target("test", 4294967296)"#,
        r#"target("test", 0, i32)"#,
        r#"target("test", i32, 1, float)"#,
    ] {
        assert!(parse_type(spelling).is_err(), "{spelling}");
    }
}

#[test]
fn linked_parser_normalizes_legacy_pointers_throughout_the_module() {
    let source = "%Pair = type { i8*, i32 addrspace(3)* }\n@g = global i8 0\n@h = addrspace(3) global i32 0\n@pair = global %Pair { i8* @g, i32 addrspace(3)* @h }\n@cast = global i8* bitcast (i32* @g to i8*)\n@vector = global <2 x i8*> zeroinitializer\ndeclare i8* @callee(i8*, ...)\ndefine i32* @f(i8* %base) personality i8* null {\nentry:\n  %p = getelementptr i8, i8* %base, i64 1\n  %q = call i32* (i32*, ...) @callee(i32* %p)\n  %r = load i32, i32* %q\n  ret i32* %q\n}\n!0 = !{i8* @g}\n";
    let module = llvm_parse::parse(source).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(!output.contains('*'), "{output}");
    assert!(output.contains("{ ptr, ptr addrspace(3) }"));
    assert!(output.contains("call ptr (ptr, ...) @callee(ptr %p)"));
    let opaque_source = source
        .replace("i32 addrspace(3)*", "ptr addrspace(3)")
        .replace("i32*", "ptr")
        .replace("i8*", "ptr");
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&opaque_source).unwrap()).unwrap(),
        output
    );
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
    // The standalone type reader still supports inspecting the old dialect.
    assert!(matches!(
        parse_type("i32*").unwrap().0.get(),
        Type::TypedPointer { .. }
    ));
}
