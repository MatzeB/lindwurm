use llparse::{llvm_ir::*, llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/pointer_dereferenceability.ll");

fn named(module: &Module, name: &str) -> ValueId {
    module
        .values()
        .find(|(id, _)| module.name_str(*id).unwrap() == Some(name))
        .unwrap()
        .0
}

fn facts(bytes: u64, can_be_null: bool, can_be_freed: bool) -> PointerDereferenceability {
    PointerDereferenceability {
        bytes,
        can_be_null,
        can_be_freed,
    }
}

fn stable(module: &Module) -> Module {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    let reparsed = llvm_parse::parse_module(&text).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), text);
    reparsed
}

#[test]
fn producer_facts_preserve_byte_nullability_and_lifetime_distinctions() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let reparsed = stable(&module);
    for module in [&module, &reparsed] {
        let snapshot = format!("{module:?}");
        for (name, expected) in [
            ("defined", facts(3, false, false)),
            ("external", facts(3, false, false)),
            ("weak", facts(3, false, false)),
            ("optional", facts(0, false, false)),
            ("unknown", facts(0, false, false)),
            ("callee", facts(0, false, false)),
            ("sret", facts(3, false, false)),
            ("byval", facts(3, false, false)),
            ("byref", facts(3, false, false)),
            ("preallocated", facts(3, false, false)),
            ("inalloca", facts(3, false, false)),
            ("certain", facts(7, false, true)),
            ("optional_arg", facts(13, true, true)),
            ("plain", facts(0, true, true)),
            ("single", facts(3, false, false)),
            ("one", facts(3, false, false)),
            ("boolean", facts(3, false, false)),
            ("array", facts(0, false, true)),
            ("dynamic", facts(0, false, true)),
            ("scaled", facts(8, false, false)),
            ("inherited", facts(12, false, true)),
            ("smaller", facts(12, false, true)),
            ("larger", facts(17, false, true)),
            ("conditional", facts(12, false, true)),
            ("nullable_call", facts(24, true, true)),
            ("indirect", facts(6, true, true)),
            ("loaded", facts(9, false, true)),
            ("zero", facts(32, true, true)),
            ("unknown_load", facts(0, true, true)),
            ("cast", facts(32, true, true)),
            ("offset", facts(0, false, true)),
            ("protected_arg", facts(4, false, false)),
            ("read_only_arg", facts(4, false, false)),
            ("free_only_arg", facts(4, false, true)),
            ("sync_only_arg", facts(4, false, true)),
            ("entry_arg", facts(0, true, false)),
            ("fresh", facts(12, false, true)),
        ] {
            assert_eq!(
                module.pointer_dereferenceability(named(module, name)),
                Ok(expected),
                "{name}"
            );
        }
        assert_eq!(format!("{module:?}"), snapshot);
    }
}

#[test]
fn native_attribute_edits_and_layout_snapshots_update_facts() {
    let mut module = Module::new();
    let f = module
        .add_function_signature("f", Type::Void, false, true)
        .unwrap();
    let p = module
        .add_argument(f, Type::Pointer { address_space: 0 }, Some("p".into()))
        .unwrap();
    let i24 = module.intern(Type::Integer(24));
    module
        .set_argument_attributes(
            f,
            0,
            vec![Attribute::Type {
                kind: AttributeKind::ByRef,
                ty: i24,
            }],
        )
        .unwrap();
    assert_eq!(
        module.pointer_dereferenceability(p),
        Ok(facts(3, false, false))
    );
    let before = DataLayout::for_module(&module);
    let mut layout = DataLayout::default();
    layout
        .set_integer_alignment(
            24,
            Alignment {
                abi: 8,
                preferred: 16,
            },
        )
        .unwrap();
    module.set_target_data_layout(layout);
    // The store size is three even though the allocation stride becomes eight.
    assert_eq!(
        module.pointer_dereferenceability(p),
        Ok(facts(3, false, false))
    );
    assert_eq!(
        module.pointer_dereferenceability_with_layout(p, &before),
        Ok(facts(3, false, false))
    );
    module
        .set_argument_attributes(
            f,
            0,
            vec![Attribute::Integer {
                kind: AttributeKind::DereferenceableOrNull,
                value: u64::MAX,
            }],
        )
        .unwrap();
    assert_eq!(
        module.pointer_dereferenceability(p),
        Ok(facts(u64::MAX, true, true))
    );
    module
        .set_function_attributes(
            f,
            vec![
                Attribute::Flag(AttributeKind::NoFree),
                Attribute::Flag(AttributeKind::NoSync),
            ],
        )
        .unwrap();
    assert_eq!(
        module.pointer_dereferenceability(p),
        Ok(facts(u64::MAX, true, false))
    );
    stable(&module);
}

#[test]
fn gc_lifetime_queries_follow_module_statepoint_presence_and_address_space() {
    let mut module = llvm_parse::parse_module(
        "declare void @gc_f(ptr addrspace(1) %managed, ptr %ordinary) gc \"statepoint-example\"\n",
    )
    .unwrap();
    let managed = named(&module, "managed");
    assert_eq!(module.pointer_can_be_freed(managed), Ok(false));
    assert_eq!(
        module.pointer_can_be_freed(named(&module, "ordinary")),
        Ok(true)
    );
    let statepoint = module
        .add_function_signature(
            "llvm.experimental.gc.statepoint.p0",
            Type::Token,
            true,
            true,
        )
        .unwrap();
    for ty in [
        Type::Integer(64),
        Type::Integer(32),
        Type::Pointer { address_space: 0 },
        Type::Integer(32),
        Type::Integer(32),
    ] {
        module.add_argument(statepoint, ty, None).unwrap();
    }
    module.verify().unwrap();
    assert_eq!(module.pointer_can_be_freed(managed), Ok(true));
    module.erase_function_declaration(statepoint).unwrap();
    assert_eq!(module.pointer_can_be_freed(managed), Ok(false));
    let f = module.functions().next().unwrap().0;
    let mut properties = module.function(f).unwrap().properties().clone();
    properties.gc = Some(b"custom-collector".to_vec());
    module.set_function_properties(f, properties).unwrap();
    assert_eq!(module.pointer_can_be_freed(managed), Ok(true));
    stable(&module);
}

#[test]
fn constants_and_unknown_producers_do_not_inherit_storage_guarantees() {
    let mut module = Module::new();
    for kind in [Constant::Null, Constant::Undef, Constant::Poison] {
        let pointer = module
            .add_constant_value(Type::Pointer { address_space: 0 }, kind)
            .unwrap();
        assert_eq!(
            module.pointer_dereferenceability(pointer),
            Ok(facts(0, false, false))
        );
        assert_eq!(module.pointer_can_be_freed(pointer), Ok(false));
    }
    let text = llvm_parse::parse_module(SOURCE).unwrap();
    let single = named(&text, "single");
    // The raw lifetime query is conservative; the dereferenceability helper
    // separately recognizes a single-object alloca and protects that fact.
    assert_eq!(text.pointer_can_be_freed(single), Ok(true));
    assert_eq!(
        text.pointer_dereferenceability(single),
        Ok(facts(3, false, false))
    );
}

#[cfg(debug_assertions)]
#[test]
fn invalid_inputs_and_unresolved_contracts_fail_without_mutation() {
    let mut module = Module::new();
    let f = module
        .add_function_signature("f", Type::Void, false, true)
        .unwrap();
    let p = module
        .add_argument(f, Type::Pointer { address_space: 0 }, None)
        .unwrap();
    let group = module.attribute_group_reference(0);
    module.add_function_attribute_group(f, group).unwrap();
    let integer = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let mut other = Module::new();
    let foreign = other
        .add_constant_value(Type::Pointer { address_space: 0 }, Constant::Null)
        .unwrap();
    let before = format!("{module:?}");
    for (value, error) in [
        (integer, IrError::TypeMismatch),
        (p, IrError::InvalidAttribute),
        (foreign, IrError::ForeignHandle),
    ] {
        assert_eq!(
            module.pointer_dereferenceability(value),
            Err(PointerQueryError::Ir(error))
        );
    }
    assert_eq!(format!("{module:?}"), before);
    module
        .define_attribute_group(0, vec![Attribute::Flag(AttributeKind::NoSync)])
        .unwrap();
    assert_eq!(
        module.pointer_dereferenceability(p),
        Ok(facts(0, true, true))
    );
}
