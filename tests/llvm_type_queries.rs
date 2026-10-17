use llparse::llvm_ir::{
    DataLayout, Module, Type, TypeQueryError, TypeSizeKind, TypeValidationError,
};
use llparse::{llvm_parse, llvm_print};
use llvm_parse::parse_type;

fn ty(text: &str) -> Type {
    parse_type(text).unwrap().0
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
    assert_eq!(
        module.resolve_type(&ty("%Alias")).unwrap(),
        &Type::Integer(32)
    );
    assert_eq!(module.resolve_type(&ty("%Opaque")).unwrap(), &ty("%Opaque"));
    assert_eq!(
        module.validate_type(&ty("%Missing")),
        Err(TypeQueryError::UnknownName("Missing".into()))
    );
    assert!(matches!(
        module.validate_type(&ty("%A")),
        Err(TypeQueryError::AliasCycle(_))
    ));
    assert!(matches!(
        module.type_size_kind(&ty("%ArrayCycle")),
        Err(TypeQueryError::AliasCycle(_))
    ));
    assert_eq!(module.validate_type(&ty("<2 x %Alias>")), Ok(()));
    for (spelling, error) in [
        ("<2 x %Opaque>", TypeValidationError::VectorElement),
        ("[1 x %AMX]", TypeValidationError::ArrayElement),
        ("{ %V }", TypeValidationError::StructElement(0)),
        ("void (%V)", TypeValidationError::FunctionArgument(0)),
        ("%V*", TypeValidationError::PointerElement),
    ] {
        assert_eq!(
            module.validate_type(&ty(spelling)),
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
        assert_eq!(module.validate_type(&ty(spelling)), Ok(()), "{spelling}");
        assert_eq!(
            module.type_size_kind(&ty(spelling)),
            Ok(TypeSizeKind::Unsized),
            "{spelling}"
        );
    }
    for spelling in ["%Node", "%LegacyNode", "ptr", "%Opaque*", "[2 x %Node]"] {
        assert_eq!(
            module.type_size_kind(&ty(spelling)),
            Ok(TypeSizeKind::Fixed),
            "{spelling}"
        );
    }
    let huge = ty("[18446744073709551615 x i64]");
    assert_eq!(module.is_type_sized(&huge), Ok(true));
    assert!(
        DataLayout::for_module(&module)
            .unwrap()
            .alloc_size(&huge)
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
            module.type_size_kind(&ty(spelling)),
            Ok(TypeSizeKind::Scalable),
            "{spelling}"
        );
        assert_eq!(module.is_type_sized(&ty(spelling)), Ok(true));
        assert_eq!(module.contains_scalable_type(&ty(spelling)), Ok(true));
    }
    for spelling in ["{ %V, i32 }", "{ %S }", "{ %V, <vscale x 2 x i32> }"] {
        assert_eq!(
            module.type_size_kind(&ty(spelling)),
            Ok(TypeSizeKind::Unsized),
            "{spelling}"
        );
        assert_eq!(module.contains_scalable_type(&ty(spelling)), Ok(true));
    }
    assert_eq!(module.contains_scalable_type(&ty("%S*")), Ok(false));
    assert_eq!(
        module.type_size_kind(&ty("target(\"spirv.Image\", void)")),
        Ok(TypeSizeKind::Fixed)
    );
    assert_eq!(
        module.type_size_kind(&ty("target(\"unknown\")")),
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
