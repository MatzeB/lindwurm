use llparse::llvm_ir::{Attribute, AttributeKind, IrError, MAX_ALIGNMENT, Module};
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
fn numeric_attributes_use_bounded_native_payloads() {
    let mut module = llvm_parse::parse(include_str!(
        "../fixtures/value_graph_numeric_attributes.ll"
    ))
    .unwrap();
    let function = module.functions().next().unwrap().0;
    let f = module.function(function).unwrap();
    assert_eq!(
        f.return_attributes(),
        &[
            Attribute::Integer {
                kind: AttributeKind::Alignment,
                value: MAX_ALIGNMENT
            },
            Attribute::Integer {
                kind: AttributeKind::Dereferenceable,
                value: u64::MAX
            },
        ]
    );
    assert_eq!(
        f.attributes(),
        &[
            Attribute::AllocationSize {
                element_size_argument: 0,
                number_of_elements_argument: Some(1)
            },
            Attribute::Integer {
                kind: AttributeKind::StackAlignment,
                value: 256
            },
            Attribute::VScaleRange {
                minimum: 2,
                maximum: None
            },
        ]
    );
    assert_eq!(
        module.functions().nth(1).unwrap().1.attributes(),
        &[
            Attribute::AllocationSize {
                element_size_argument: 0,
                number_of_elements_argument: None
            },
            Attribute::VScaleRange {
                minimum: 4,
                maximum: Some(4)
            },
        ]
    );
    module
        .set_function_attributes(
            function,
            vec![
                Attribute::AllocationSize {
                    element_size_argument: 1,
                    number_of_elements_argument: Some(0),
                },
                Attribute::VScaleRange {
                    minimum: 2,
                    maximum: Some(8),
                },
            ],
        )
        .unwrap();
    let text = stable(&module);
    assert!(text.contains("allocsize(1, 0) vscale_range(2, 8)"));
    assert!(text.contains("allocsize(0) vscale_range(4)"));
}

#[test]
fn invalid_numeric_payloads_are_rejected_without_replacing_attributes() {
    let mut module = llvm_parse::parse("declare ptr @f(i64, i64) nounwind\n").unwrap();
    let function = module.functions().next().unwrap().0;
    let before = stable(&module);
    let mut invalid = Vec::new();
    for value in [0, 3, MAX_ALIGNMENT * 2, u64::MAX] {
        invalid.push(Attribute::Integer {
            kind: AttributeKind::Alignment,
            value,
        });
    }
    for value in [0, 3, 512, u64::MAX] {
        invalid.push(Attribute::Integer {
            kind: AttributeKind::StackAlignment,
            value,
        });
    }
    for kind in [
        AttributeKind::Dereferenceable,
        AttributeKind::DereferenceableOrNull,
    ] {
        invalid.push(Attribute::Integer { kind, value: 0 });
    }
    invalid.push(Attribute::AllocationSize {
        element_size_argument: 1,
        number_of_elements_argument: Some(1),
    });
    for (minimum, maximum) in [
        (0, None),
        (3, None),
        (4, Some(2)),
        (2, Some(3)),
        (2, Some(0)),
    ] {
        invalid.push(Attribute::VScaleRange { minimum, maximum });
    }
    for attribute in invalid {
        assert_eq!(
            module.set_function_attributes(function, vec![attribute.clone()]),
            Err(IrError::InvalidAttribute)
        );
        assert_eq!(
            module.define_attribute_group(99, vec![attribute]),
            Err(IrError::InvalidAttribute)
        );
        assert_eq!(stable(&module), before);
    }
}

#[test]
fn parser_rejects_negative_overflowing_and_invalid_numeric_arguments() {
    for attribute in [
        "align=0",
        "align=3",
        "align=8589934592",
        "align=-1",
        "align=+4",
        "alignstack(0)",
        "alignstack(3)",
        "alignstack(512)",
        "dereferenceable(0)",
        "dereferenceable(-1)",
        "dereferenceable(18446744073709551616)",
        "dereferenceable_or_null(0)",
        "allocsize(-1)",
        "allocsize(+1)",
        "allocsize(4294967296)",
        "allocsize(0, 4294967296)",
        "allocsize(1, 1)",
        "allocsize(0, 1, 2)",
        "vscale_range(0)",
        "vscale_range(3)",
        "vscale_range(4, 2)",
        "vscale_range(2, 3)",
        "vscale_range(2, -1)",
        "vscale_range(4294967296)",
    ] {
        let text = format!("attributes #0 = {{ {attribute} }}\n");
        assert!(llvm_parse::parse(&text).is_err(), "{text}");
    }
    // The leading attribute reader must report overflow, including huge decimal input.
    for position in [
        "declare align 18446744073709551616 ptr @f()\n",
        "declare void @f(ptr align 18446744073709551616)\n",
    ] {
        assert!(llvm_parse::parse(position).is_err());
    }
}

#[test]
fn fixed_bounded_and_unbounded_vscale_ranges_have_distinct_meanings() {
    let module = llvm_parse::parse(
        "declare void @fixed() vscale_range(4)\n\
         declare void @equal() vscale_range(4, 4)\n\
         declare void @unbounded() vscale_range(4, 0)\n\
         declare void @bounded() vscale_range(2, 8)\n",
    )
    .unwrap();
    let attrs: Vec<_> = module
        .functions()
        .map(|(_, f)| f.attributes()[0].clone())
        .collect();
    assert_eq!(attrs[0], attrs[1]);
    assert_ne!(attrs[0], attrs[2]);
    assert_ne!(attrs[2], attrs[3]);
    let text = stable(&module);
    assert!(text.contains("@equal() vscale_range(4)"));
    assert!(text.contains("@unbounded() vscale_range(4, 0)"));
}
