use llparse::llvm_ir::{Attribute, AttributeKind, IntegerValue, IrError, Module, Type};
use llparse::{llvm_parse, llvm_print};
use std::collections::HashSet;

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    let reparsed = llvm_parse::parse(&text).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), text);
    text
}

#[test]
fn builtin_spellings_are_unique_and_distinct_from_string_attributes() {
    let mut names = HashSet::new();
    for &kind in AttributeKind::ALL {
        assert!(names.insert(kind.as_str()));
        assert_eq!(kind.as_str().parse(), Ok(kind));
        assert_eq!(kind.to_string(), kind.as_str());
    }
    assert!("extension_attribute".parse::<AttributeKind>().is_err());
    let module = llvm_parse::parse(
        "declare void @f() nounwind \"nounwind\" \"extension_attribute\"=\"\\FF\\00\"\n",
    )
    .unwrap();
    let attributes = module.functions().next().unwrap().1.attributes();
    assert_eq!(attributes[0].kind(), Some(AttributeKind::NoUnwind));
    assert_eq!(attributes[1].kind(), None);
    assert_eq!(attributes[2].kind(), None);
    assert_eq!(
        attributes[2],
        Attribute::String {
            name: b"extension_attribute".to_vec(),
            value: Some(vec![255, 0]),
        }
    );
    stable(&module);
    assert!(llvm_parse::parse("declare void @f() extension_attribute\n").is_err());
}

#[test]
fn rejected_payload_edits_preserve_existing_attributes_and_graph() {
    let mut module = llvm_parse::parse(
        "declare void @callee(ptr)\ndefine void @f(ptr %p) nounwind {\nentry:\n  call void @callee(ptr %p)\n  ret void\n}\nattributes #0 = { nounwind }\n",
    )
    .unwrap();
    let function = module.functions().nth(1).unwrap().0;
    let call = module
        .block(module.function(function).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let call_properties = module
        .instruction(call)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    let before = stable(&module);
    let invalid = [
        Attribute::Flag(AttributeKind::Alignment),
        Attribute::Flag(AttributeKind::Memory),
        Attribute::Type {
            kind: AttributeKind::NoUnwind,
            ty: Type::Integer(32),
        },
        Attribute::Integer {
            kind: AttributeKind::ByVal,
            value: IntegerValue::from_decimal("1").unwrap(),
        },
        Attribute::Integer {
            kind: AttributeKind::NoFPClass,
            value: IntegerValue::from_decimal("1").unwrap(),
        },
        Attribute::IntegerList {
            kind: AttributeKind::Alignment,
            values: vec![IntegerValue::from_decimal("8").unwrap()],
        },
        Attribute::IntegerList {
            kind: AttributeKind::AllocSize,
            values: vec![],
        },
        Attribute::IntegerList {
            kind: AttributeKind::VScaleRange,
            values: vec![
                IntegerValue::from_decimal("1").unwrap(),
                IntegerValue::from_decimal("2").unwrap(),
                IntegerValue::from_decimal("3").unwrap(),
            ],
        },
    ];
    for attribute in invalid {
        assert!(!attribute.is_well_formed());
        assert_eq!(
            module.set_function_attributes(function, vec![attribute.clone()]),
            Err(IrError::InvalidAttribute)
        );
        assert_eq!(
            module.set_return_attributes(function, vec![attribute.clone()]),
            Err(IrError::InvalidAttribute)
        );
        assert_eq!(
            module.set_argument_attributes(function, 0, vec![attribute.clone()]),
            Err(IrError::InvalidAttribute)
        );
        assert_eq!(
            module.define_attribute_group(0, vec![attribute.clone()]),
            Err(IrError::InvalidAttribute)
        );
        for location in 0..3 {
            let mut properties = call_properties.clone();
            match location {
                0 => properties.attributes = vec![attribute.clone()],
                1 => properties.return_attributes = vec![attribute.clone()],
                _ => properties.argument_attributes = vec![vec![attribute.clone()]],
            }
            assert_eq!(
                module.set_call_properties(call, properties),
                Err(IrError::InvalidAttribute)
            );
        }
        assert_eq!(
            module.define_attribute_group(99, vec![attribute]),
            Err(IrError::InvalidAttribute)
        );
        assert_eq!(stable(&module), before);
    }
}

#[test]
fn enum_edits_bind_type_payloads_and_survive_type_renaming() {
    let mut module = llvm_parse::parse("%S = type { i32 }\ndeclare void @f(ptr)\n").unwrap();
    let function = module.functions().next().unwrap().0;
    let structure = module.named_type_id("S").unwrap();
    module
        .set_argument_attributes(
            function,
            0,
            vec![
                Attribute::Type {
                    kind: AttributeKind::ByVal,
                    ty: Type::Named("S".into()),
                },
                Attribute::Integer {
                    kind: AttributeKind::Alignment,
                    value: IntegerValue::from_decimal("4").unwrap(),
                },
            ],
        )
        .unwrap();
    module
        .set_function_attributes(function, vec![Attribute::Flag(AttributeKind::NoUnwind)])
        .unwrap();
    assert_eq!(
        module
            .function(function)
            .unwrap()
            .argument_attributes(0)
            .unwrap()[0],
        Attribute::Type {
            kind: AttributeKind::ByVal,
            ty: Type::Identified(structure)
        }
    );
    module.rename_named_type(structure, "Renamed").unwrap();
    assert!(stable(&module).contains("ptr byval(%Renamed) align 4"));
}

#[test]
fn parser_rejects_builtin_payload_mismatches_but_keeps_legacy_abi_flags() {
    for attribute in [
        "nounwind(1)",
        "align(i32)",
        "byval(4)",
        "memory=1",
        "nofpclass=1",
        "allocsize(1, 2, 3)",
    ] {
        let text = format!("attributes #0 = {{ {attribute} }}\n");
        assert!(llvm_parse::parse(&text).is_err(), "{text}");
    }
    for kind in [
        AttributeKind::ByVal,
        AttributeKind::StructRet,
        AttributeKind::InAlloca,
    ] {
        let text = format!("declare void @f(ptr {kind})\n");
        let module = llvm_parse::parse(&text).unwrap();
        assert_eq!(
            module
                .functions()
                .next()
                .unwrap()
                .1
                .argument_attributes(0)
                .unwrap(),
            &[Attribute::Flag(kind)]
        );
        stable(&module);
    }
}

#[test]
fn specialized_and_legacy_attributes_expose_builtin_identity() {
    let module = llvm_parse::parse(
        "declare range(i32 0, 8) i32 @f(ptr captures(none) initializes((0, 4))) memory(read) allockind(\"alloc\") uwtable(sync)\n\
         declare nofpclass(nan) float @g()\n\
         declare void @legacy() argmemonly inaccessiblememonly inaccessiblemem_or_argmemonly\n",
    ).unwrap();
    let functions: Vec<_> = module.functions().map(|(_, f)| f).collect();
    assert_eq!(
        functions[0].return_attributes()[0].kind(),
        Some(AttributeKind::Range)
    );
    assert_eq!(
        functions[0]
            .attributes()
            .iter()
            .map(Attribute::kind)
            .collect::<Vec<_>>(),
        vec![
            Some(AttributeKind::Memory),
            Some(AttributeKind::AllocKind),
            Some(AttributeKind::UWTable)
        ]
    );
    assert_eq!(
        functions[0]
            .argument_attributes(0)
            .unwrap()
            .iter()
            .map(Attribute::kind)
            .collect::<Vec<_>>(),
        vec![
            Some(AttributeKind::Captures),
            Some(AttributeKind::Initializes)
        ]
    );
    assert_eq!(
        functions[1].return_attributes()[0].kind(),
        Some(AttributeKind::NoFPClass)
    );
    assert_eq!(
        functions[2]
            .attributes()
            .iter()
            .map(Attribute::kind)
            .collect::<Vec<_>>(),
        vec![
            Some(AttributeKind::ArgMemOnly),
            Some(AttributeKind::InaccessibleMemOnly),
            Some(AttributeKind::InaccessibleMemOrArgMemOnly)
        ]
    );
    stable(&module);
}
