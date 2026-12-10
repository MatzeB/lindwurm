use llparse::llvm_ir::{
    DataLayout, Module, Type, TypeQueryError, TypeSizeKind, TypeValidationError,
};
use llparse::{llvm_parse, llvm_print};
use llvm_parse::parse_type;

fn ty(text: &str) -> llparse::llvm_ir::OwnedType {
    parse_type(text).unwrap().0
}

/// `text` as a type of `module`.
fn ty_in(module: &mut Module, text: &str) -> llparse::llvm_ir::TypeRef {
    module.intern(ty(text))
}

#[test]
fn named_resolution_reports_unknowns_alias_cycles_and_invalid_contained_aliases() {
    let mut module = Module::new();
    for (name, body) in [
        ("Opaque", None),
        ("I", Some("i32")),
        ("Alias", Some("%I")),
        ("V", Some("void")),
        ("AMX", Some("x86_amx")),
        ("A", Some("%B")),
        ("B", Some("%A")),
        ("ArrayCycle", Some("[1 x %ArrayCycle]")),
    ] {
        module.add_type_definition(name, body.map(ty)).unwrap();
    }
    let alias = ty_in(&mut module, "%Alias");
    assert_eq!(module.resolve_type(&alias).unwrap(), &Type::Integer(32));
    let opaque = ty_in(&mut module, "%Opaque");
    assert_eq!(module.resolve_type(&opaque).unwrap(), module.ty(opaque));
    assert_eq!(
        {
            let t = ty_in(&mut module, "%Missing");
            module.validate_type(&t)
        },
        Err(TypeQueryError::UnknownName("Missing".into()))
    );
    assert!(matches!(
        {
            let t = ty_in(&mut module, "%A");
            module.validate_type(&t)
        },
        Err(TypeQueryError::AliasCycle(_))
    ));
    assert!(matches!(
        {
            let t = ty_in(&mut module, "%ArrayCycle");
            module.type_size_kind(&t)
        },
        Err(TypeQueryError::AliasCycle(_))
    ));
    assert_eq!(
        {
            let t = ty_in(&mut module, "<2 x %Alias>");
            module.validate_type(&t)
        },
        Ok(())
    );
    for (spelling, error) in [
        ("<2 x %Opaque>", TypeValidationError::VectorElement),
        ("[1 x %AMX]", TypeValidationError::ArrayElement),
        ("{ %V }", TypeValidationError::StructElement(0)),
        ("void (%V)", TypeValidationError::FunctionArgument(0)),
        ("%V*", TypeValidationError::PointerElement),
    ] {
        assert_eq!(
            {
                let t = ty_in(&mut module, spelling);
                module.validate_type(&t)
            },
            Err(TypeQueryError::InvalidType(error)),
            "{spelling}"
        );
    }
}

#[test]
fn opaque_and_recursive_structures_are_valid_but_may_be_unsized() {
    let mut module = Module::new();
    for (name, body) in [
        ("Opaque", None),
        ("Node", Some("{ ptr, i32 }")),
        ("Loop", Some("{ %Loop }")),
        ("Left", Some("{ %Right }")),
        ("Right", Some("{ %Left }")),
        ("A", Some("[1 x %B]")),
        ("B", Some("{ %A }")),
        ("LegacyNode", Some("{ %LegacyNode* }")),
    ] {
        module.add_type_definition(name, body.map(ty)).unwrap();
    }
    for spelling in ["%Opaque", "%Loop", "%Left", "%A", "[0 x %Opaque]"] {
        assert_eq!(
            {
                let t = ty_in(&mut module, spelling);
                module.validate_type(&t)
            },
            Ok(()),
            "{spelling}"
        );
        assert_eq!(
            {
                let t = ty_in(&mut module, spelling);
                module.type_size_kind(&t)
            },
            Ok(TypeSizeKind::Unsized),
            "{spelling}"
        );
    }
    for spelling in ["%Node", "%LegacyNode", "ptr", "%Opaque*", "[2 x %Node]"] {
        assert_eq!(
            {
                let t = ty_in(&mut module, spelling);
                module.type_size_kind(&t)
            },
            Ok(TypeSizeKind::Fixed),
            "{spelling}"
        );
    }
    let huge = ty_in(&mut module, "[18446744073709551615 x i64]");
    assert_eq!(module.is_type_sized(&huge), Ok(true));
    assert!(
        DataLayout::for_module(&module)
            .alloc_size(module.types(), &huge)
            .is_err()
    );
}

#[test]
fn scalable_storage_distinguishes_vectors_homogeneous_structs_and_mixed_structs() {
    let mut module = Module::new();
    module.add_type_definition("I", Some(ty("i32"))).unwrap();
    module
        .add_type_definition("V", Some(ty("<vscale x 4 x %I>")))
        .unwrap();
    module
        .add_type_definition("S", Some(ty("{ %V, <vscale x 4 x i32> }")))
        .unwrap();
    for spelling in ["%V", "%S", "[2 x %S]", "target(\"aarch64.svcount\")"] {
        assert_eq!(
            {
                let t = ty_in(&mut module, spelling);
                module.type_size_kind(&t)
            },
            Ok(TypeSizeKind::Scalable),
            "{spelling}"
        );
        assert_eq!(
            {
                let t = ty_in(&mut module, spelling);
                module.is_type_sized(&t)
            },
            Ok(true)
        );
        assert_eq!(
            {
                let t = ty_in(&mut module, spelling);
                module.contains_scalable_type(&t)
            },
            Ok(true)
        );
    }
    for spelling in ["{ %V, i32 }", "{ %S }", "{ %V, <vscale x 2 x i32> }"] {
        assert_eq!(
            {
                let t = ty_in(&mut module, spelling);
                module.type_size_kind(&t)
            },
            Ok(TypeSizeKind::Unsized),
            "{spelling}"
        );
        assert_eq!(
            {
                let t = ty_in(&mut module, spelling);
                module.contains_scalable_type(&t)
            },
            Ok(true)
        );
    }
    assert_eq!(
        {
            let t = ty_in(&mut module, "%S*");
            module.contains_scalable_type(&t)
        },
        Ok(false)
    );
    assert_eq!(
        {
            let t = ty_in(&mut module, "target(\"spirv.Image\", void)");
            module.type_size_kind(&t)
        },
        Ok(TypeSizeKind::Fixed)
    );
    assert_eq!(
        {
            let t = ty_in(&mut module, "target(\"unknown\")");
            module.type_size_kind(&t)
        },
        Ok(TypeSizeKind::Unsized)
    );
}

#[test]
fn verifier_rejects_unsized_memory_uses_and_scalable_globals() {
    for instruction in [
        "%v = alloca %O",
        "%v = load %O, ptr %p",
        "store %O undef, ptr %p",
    ] {
        let source = format!(
            "%O = type opaque\ndefine void @f(ptr %p) {{\nentry:\n  {instruction}\n  ret void\n}}\n"
        );
        assert!(llvm_parse::parse(&source).is_err(), "{source}");
    }
    for source in [
        "%S = type { %S }\ndefine void @f(ptr %p) {\nentry:\n  %g = getelementptr %S, ptr %p, i64 0\n  ret void\n}\n",
        "%S = type { <vscale x 4 x i32>, <vscale x 4 x i32> }\ndefine void @f(ptr %p) {\nentry:\n  %g = getelementptr %S, ptr %p, i64 0\n  ret void\n}\n",
        "@g = external global [2 x <vscale x 4 x i32>]\n",
        "declare void @f(%Missing)\n",
        "%O = type opaque\n@g = external global <2 x %O>\n",
        "declare void @f(ptr byval(%Missing))\n",
        "%O = type opaque\ndeclare void @f(ptr byval(%O))\n",
    ] {
        assert!(llvm_parse::parse(source).is_err(), "{source}");
    }
}

#[test]
fn verifier_allows_opaque_declarations_and_sized_scalable_memory() {
    let source = "%O = type opaque\n%S = type { <vscale x 4 x i32>, <vscale x 4 x i32> }\n@g = external global %O\ndeclare %O @decl()\ndefine void @f(ptr %p) {\nentry:\n  %a = alloca %S\n  %v = load %S, ptr %p\n  store %S %v, ptr %a\n  ret void\n}\n";
    let module = llvm_parse::parse(source).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(output, source);
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}
