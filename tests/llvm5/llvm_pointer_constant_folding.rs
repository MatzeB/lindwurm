use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn properties() -> GepProperties {
    GepProperties {
        source_element_type: TypeRef::I8,
        inbounds: false,
        nusw: false,
        nuw: false,
        inrange: None,
        ptr_add: false,
    }
}
fn base_module() -> (Module, ValueId) {
    let module = llvm_parse::parse_module(
        "@data = global i8 0\ndefine i32 @f(i32 %x) { %a = add i32 %x, %x\n ret i32 %a\n}\n",
    )
    .unwrap();
    let base = module.globals().next().unwrap().1.value;
    (module, base)
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
fn identity(module: &mut Module, root: ValueId, base: ValueId) {
    let before = format!("{module:?}");
    assert_eq!(
        module.fold_scalar_constant(root),
        Ok(ScalarConstantFold::Value(base))
    );
    assert_eq!(module.materialize_scalar_constant(root), Ok(base));
    assert_eq!(format!("{module:?}"), before);
}

#[test]
fn zero_undef_poison_and_folded_indices_preserve_values_uses_and_hints() {
    let (mut module, base) = base_module();
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let one = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let folded = module
        .add_binary_constant(
            Type::Integer(64),
            Opcode::Sub,
            IntegerFlags::default(),
            [one, one],
        )
        .unwrap();
    let undef = module
        .add_constant_value(Type::Integer(64), Constant::Undef)
        .unwrap();
    let poison = module
        .add_constant_value(Type::Integer(64), Constant::Poison)
        .unwrap();
    let mut roots = Vec::new();
    for inbounds in [false, true] {
        let mut properties = properties();
        properties.inbounds = inbounds;
        for index in [zero, folded, undef, poison] {
            let root = module
                .add_gep_constant(
                    Type::Pointer { address_space: 0 },
                    properties.clone(),
                    vec![base, index],
                )
                .unwrap();
            roots.push(root);
            assert!(matches!(
                module.value(root).unwrap().constant(),
                Some(Constant::GetElementPtr { .. })
            ));
        }
    }
    let mut properties = properties();
    properties.source_element_type = module.intern(Type::Array {
        count: 4,
        element: TypeRef::I8,
    });
    let root = module
        .add_gep_constant(
            Type::Pointer { address_space: 0 },
            properties,
            vec![base, zero, zero],
        )
        .unwrap();
    roots.push(root);
    for (index, &root) in roots.iter().enumerate() {
        let global = module
            .add_global_definition(
                format!("address{index}"),
                Type::Pointer { address_space: 0 },
                false,
            )
            .unwrap();
        module.set_global_initializer(global, Some(root)).unwrap();
    }
    let (function, data) = module.functions().next().unwrap();
    let parameter = data.arguments()[0];
    let hint = module
        .reserve_use_list_order(Some(function), vec![1, 0])
        .unwrap();
    module
        .set_use_list_target(hint, UseListTarget::Value(parameter))
        .unwrap();
    assert!(module.use_list_order_is_active(hint).unwrap());
    for root in roots {
        identity(&mut module, root, base);
    }
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert!(stable(&module).contains("@address0 = global ptr @data"));
}

#[test]
fn no_indices_are_identity_but_inrange_and_nonzero_paths_remain_structured() {
    let (mut module, base) = base_module();
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let one = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let symbolic = module
        .add_cast_constant(Type::Integer(64), Opcode::PtrToInt, base)
        .unwrap();
    for range in [
        None,
        Some(GepInRange::Range {
            start: 0.into(),
            end: 1.into(),
        }),
    ] {
        let mut properties = properties();
        properties.inrange = range;
        let root = module
            .add_gep_constant(Type::Pointer { address_space: 0 }, properties, vec![base])
            .unwrap();
        identity(&mut module, root, base);
    }
    for (index, range) in [
        (one, None),
        (symbolic, None),
        (zero, Some(GepInRange::Index(0))),
        (
            zero,
            Some(GepInRange::Range {
                start: 0.into(),
                end: 1.into(),
            }),
        ),
    ] {
        let mut properties = properties();
        properties.inrange = range;
        let root = module
            .add_gep_constant(
                Type::Pointer { address_space: 0 },
                properties,
                vec![base, index],
            )
            .unwrap();
        let before = format!("{module:?}");
        assert_eq!(
            module.fold_scalar_constant(root),
            Ok(ScalarConstantFold::Unevaluated)
        );
        assert_eq!(module.materialize_scalar_constant(root), Ok(root));
        assert_eq!(format!("{module:?}"), before);
    }
    stable(&module);
}

#[test]
fn inverse_address_space_casts_return_the_original_value_without_allocation() {
    let (mut module, global) = base_module();
    let function = module.functions().next().unwrap().1.value;
    for base in [global, function] {
        let intermediate = module
            .add_cast_constant(
                Type::Pointer { address_space: 1 },
                Opcode::AddrSpaceCast,
                base,
            )
            .unwrap();
        let root = module
            .add_cast_constant(
                Type::Pointer { address_space: 0 },
                Opcode::AddrSpaceCast,
                intermediate,
            )
            .unwrap();
        identity(&mut module, root, base);
        let other = module
            .add_cast_constant(
                Type::Pointer { address_space: 2 },
                Opcode::AddrSpaceCast,
                intermediate,
            )
            .unwrap();
        assert_eq!(
            module.fold_scalar_constant(intermediate),
            Ok(ScalarConstantFold::Unevaluated)
        );
        assert_eq!(
            module.fold_scalar_constant(other),
            Ok(ScalarConstantFold::Unevaluated)
        );
    }
    stable(&module);
}

#[test]
fn folded_callees_recover_native_return_contracts_and_intrinsic_protocols() {
    let module = llvm_parse::parse_module(include_str!(
        "../fixtures/pointer_constructor_identities.ll"
    ))
    .unwrap();
    let (function, data) = module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some("f"))
        .unwrap();
    let parameter = data.arguments()[0];
    let block = module.function(function).unwrap().blocks()[0];
    let result_call = module.block(block).unwrap().instructions()[0];
    assert!(module.called_function(result_call).unwrap().is_some());
    assert_eq!(
        module.call_returned_argument(result_call).unwrap(),
        Some(parameter)
    );
    assert_eq!(
        module
            .strip_pointer_casts(module.instruction(result_call).unwrap().result.unwrap())
            .unwrap(),
        parameter
    );
    for &id in module.block(block).unwrap().instructions() {
        if module.instruction(id).unwrap().opcode.is_call_like() {
            assert!(module.called_function(id).unwrap().is_some());
        }
    }
    let printed = stable(&module);
    assert!(printed.contains("@zero = global ptr @data"));
    assert!(printed.contains("@range = global ptr getelementptr inrange(0, 1)"));
    assert!(printed.contains("@offset = global ptr getelementptr (i8, ptr @data, i64 1)"));
}

#[test]
fn identity_folding_does_not_erase_invalid_gep_source_types() {
    for (definitions, source) in [
        ("%Opaque = type opaque\n%S = type { %Opaque }\n", "%S"),
        ("", "void ()"),
        ("", "void"),
    ] {
        let text = format!(
            "{definitions}@data = external global i8\n@address = global ptr getelementptr ({source}, ptr @data, i64 0)\n"
        );
        assert!(llvm_parse::parse_module(&text).is_err(), "{text}");
    }
    // A homogeneous scalable struct is sized. LLVM's constructor folds this
    // identity before its stricter rules for retained GEP operations apply.
    stable(&llvm_parse::parse_module("%S = type { <vscale x 4 x i32> }\n@data = external global i8\n@address = global ptr getelementptr (%S, ptr @data, i64 0)\n").unwrap());
    let (mut module, base) = base_module();
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let mut properties = properties();
    properties.source_element_type = TypeRef::VOID;
    let root = module
        .add_gep_constant(
            Type::Pointer { address_space: 0 },
            properties,
            vec![base, zero],
        )
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(module.fold_scalar_constant(root), Err(IrError::UnsizedType));
    assert_eq!(
        module.materialize_scalar_constant(root),
        Err(IrError::UnsizedType)
    );
    assert_eq!(format!("{module:?}"), before);
}
