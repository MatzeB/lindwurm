use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn alias(module: &Module, name: &str) -> IndirectSymbolId {
    let ValueKind::IndirectSymbol(id) = module
        .value(module.named_global(name.as_bytes()).unwrap())
        .unwrap()
        .kind
    else {
        panic!()
    };
    id
}

fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}

#[test]
fn object_queries_follow_offsets_integer_arithmetic_and_ifunc_endpoints() {
    let module = llvm_parse::parse_module("@g = global [4 x i8] zeroinitializer\n@h = global i8 0\n@offset = alias i8, ptr getelementptr ([4 x i8], ptr @g, i64 0, i64 2)\n@chain = alias i8, ptr @offset\n@add = alias i8, ptr inttoptr (i64 add (i64 ptrtoint (ptr @g to i64), i64 7) to ptr)\n@sub = alias i8, ptr inttoptr (i64 sub (i64 ptrtoint (ptr @g to i64), i64 7) to ptr)\n@two = alias i8, ptr inttoptr (i64 add (i64 ptrtoint (ptr @g to i64), i64 ptrtoint (ptr @h to i64)) to ptr)\n@negative = alias i8, ptr inttoptr (i64 sub (i64 7, i64 ptrtoint (ptr @g to i64)) to ptr)\n@absolute = alias i8, ptr inttoptr (i64 42 to ptr)\n@as = alias i8, ptr addrspace(1) addrspacecast (ptr @g to ptr addrspace(1))\n@dynamic = ifunc void (), ptr @resolver\n@dynamic_alias = alias void (), ptr @dynamic\ndefine ptr @resolver() {\n ret ptr null\n}\n").unwrap();
    let before = format!("{module:?}");
    for name in ["offset", "chain", "add", "sub"] {
        assert_eq!(
            module.alias_aliasee_object(alias(&module, name)),
            Ok(module.named_global(b"g")),
            "{name}"
        );
    }
    for name in ["two", "negative", "absolute", "as"] {
        assert_eq!(
            module.alias_aliasee_object(alias(&module, name)),
            Ok(None),
            "{name}"
        );
    }
    assert_eq!(
        module.alias_aliasee_object(alias(&module, "dynamic_alias")),
        Ok(module.named_global(b"dynamic"))
    );
    assert_eq!(
        module.alias_aliasee_object(alias(&module, "dynamic")),
        Err(IrError::InvalidIndirectSymbol)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn invalid_alias_definitions_are_rejected_including_nested_declarations() {
    for source in [
        "@a = alias i8, ptr null\n",
        "@a = alias i8, ptr undef\n",
        "@g = external global i8\n@a = alias i8, ptr @g\n",
        "declare void @f()\n@a = alias void (), ptr @f\n",
        "@g = available_externally global i8 0\n@a = alias i8, ptr @g\n",
        "@g = global i8 0\n@a = available_externally alias i8, ptr @g\n",
        "@g = available_externally global i8 0\n@a = available_externally alias i8, ptr getelementptr (i8, ptr @g, i64 1)\n",
        "@g = external global i8\n@a = alias i8, ptr inttoptr (i64 add (i64 ptrtoint (ptr @g to i64), i64 7) to ptr)\n",
        "@a = alias i8, ptr @b\n@b = alias i8, ptr @a\n",
        "@g = global i8 0\n@a = weak alias i8, ptr @g\n@b = alias i8, ptr @a\n",
        "@a = alias i8, ptr getelementptr (i8, ptr @b, i64 1)\n@b = alias i8, ptr getelementptr (i8, ptr @a, i64 1)\n",
        "@g = global i8 0\n@a = alias i8, ptr @g\n@b = alias i8, ptr @a\n!llvm.module.flags = !{!0}\n!0 = !{i32 1, !\"SemanticInterposition\", i32 1}\n",
    ] {
        assert!(llvm_parse::parse_module(source).is_err(), "{source}");
    }
    let valid = llvm_parse::parse_module("@g = available_externally global i8 0\n@a = available_externally alias i8, ptr @g\n@b = available_externally alias i8, ptr @a\n").unwrap();
    stable(&valid);
}

#[cfg(debug_assertions)]
#[test]
fn native_forward_definitions_and_query_handle_checks() {
    let mut module = Module::new();
    let alias = module
        .add_indirect_symbol(
            "a",
            IndirectSymbolKind::Alias,
            Type::Integer(8),
            Type::Pointer { address_space: 0 },
            IndirectSymbolProperties::default(),
        )
        .unwrap();
    assert_eq!(module.alias_aliasee_object(alias), Err(IrError::BrokenLink));
    assert_eq!(
        Module::new().alias_aliasee_object(alias),
        Err(IrError::ForeignHandle)
    );
    let global = module
        .add_global_declaration("g", Type::Integer(8), false)
        .unwrap();
    let value = module.global(global).unwrap().value;
    let slot = module.indirect_symbol(alias).unwrap().target;
    module.set_operand(slot, value).unwrap();
    assert_eq!(module.alias_aliasee_object(alias), Ok(Some(value)));
    assert!(module.verify().is_err());
    let zero = module.add_integer_constant(Type::Integer(8), 0).unwrap();
    module.set_global_initializer(global, Some(zero)).unwrap();
    stable(&module);
    module.clear_operand(slot).unwrap();
    module.erase_indirect_symbol(alias).unwrap();
    assert_eq!(
        module.alias_aliasee_object(alias),
        Err(IrError::InvalidHandle)
    );
}

#[test]
fn subtraction_with_an_object_on_the_right_does_not_inspect_the_left() {
    let mut module = Module::new();
    let ptr = TypeRef::PTR;
    let pending = module
        .add_indirect_symbol(
            "pending",
            IndirectSymbolKind::Alias,
            Type::Integer(8),
            ptr,
            IndirectSymbolProperties::default(),
        )
        .unwrap();
    let pending_value = module.indirect_symbol(pending).unwrap().value;
    let global = module
        .add_global_definition("g", Type::Integer(8), false)
        .unwrap();
    let value = module.global(global).unwrap().value;
    let zero = module.add_integer_constant(Type::Integer(8), 0).unwrap();
    module.set_global_initializer(global, Some(zero)).unwrap();
    let left = module
        .add_cast_constant(Type::Integer(64), Opcode::PtrToInt, pending_value)
        .unwrap();
    let right = module
        .add_cast_constant(Type::Integer(64), Opcode::PtrToInt, value)
        .unwrap();
    let sub = module
        .add_binary_constant(
            Type::Integer(64),
            Opcode::Sub,
            IntegerFlags::default(),
            [left, right],
        )
        .unwrap();
    let target = module
        .add_cast_constant(ptr, Opcode::IntToPtr, sub)
        .unwrap();
    let alias = module
        .add_indirect_symbol(
            "a",
            IndirectSymbolKind::Alias,
            Type::Integer(8),
            ptr,
            IndirectSymbolProperties::default(),
        )
        .unwrap();
    module
        .set_operand(module.indirect_symbol(alias).unwrap().target, target)
        .unwrap();
    assert_eq!(module.alias_aliasee_object(alias), Ok(None));
    assert_eq!(
        module.alias_aliasee_object(pending),
        Err(IrError::BrokenLink)
    );
    module
        .set_operand(module.indirect_symbol(pending).unwrap().target, value)
        .unwrap();
    stable(&module);
}

#[test]
fn edits_preserve_alias_definition_and_interposability_constraints_atomically() {
    let mut module = llvm_parse::parse_module("@g = global i8 0\n@h = global i8 1\n@a = alias i8, ptr @g\n@b = alias i8, ptr @a\ndefine void @f() {\n ret void\n}\n@fa = alias void (), ptr @f\n").unwrap();
    let g = module.globals().next().unwrap().0;
    let a = alias(&module, "a");
    let b = alias(&module, "b");
    let before = format!("{module:?}");
    assert_eq!(
        module.set_global_initializer(g, None),
        Err(IrError::LiveUses)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut properties = module.global(g).unwrap().properties().clone();
    properties.linkage = Linkage::AvailableExternally;
    assert_eq!(
        module.set_global_properties(g, properties),
        Err(IrError::InvalidIndirectSymbol)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut properties = module.indirect_symbol(a).unwrap().properties.clone();
    properties.linkage = Linkage::Weak;
    assert_eq!(
        module.set_indirect_symbol_properties(a, properties),
        Err(IrError::InterposableAlias)
    );
    assert_eq!(format!("{module:?}"), before);
    let a_value = module.indirect_symbol(a).unwrap().value;
    let b_value = module.indirect_symbol(b).unwrap().value;
    assert_eq!(
        module.replace_all_uses(module.global(g).unwrap().value, b_value),
        Err(IrError::InvalidIndirectSymbol)
    );
    assert_eq!(format!("{module:?}"), before);
    let null = module
        .add_constant_value(Type::Pointer { address_space: 0 }, Constant::Null)
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(module.indirect_symbol(a).unwrap().target, null),
        Err(IrError::InvalidIndirectSymbol)
    );
    assert_eq!(format!("{module:?}"), before);
    let h = module.named_global(b"h").unwrap();
    module
        .set_operand(module.indirect_symbol(a).unwrap().target, h)
        .unwrap();
    module.set_global_initializer(g, None).unwrap();
    assert_eq!(module.alias_aliasee_object(a), Ok(Some(h)));
    assert_eq!(module.strip_pointer_casts(a_value), Ok(a_value));
    // Validate against the joint final graph, not the temporary A -> B -> A cycle.
    let a_slot = module.indirect_symbol(a).unwrap().target;
    let b_slot = module.indirect_symbol(b).unwrap().target;
    module
        .set_operands(&[(a_slot, b_value), (b_slot, h)])
        .unwrap();
    assert_eq!(module.alias_aliasee_object(a), Ok(Some(h)));
    stable(&module);
}

#[test]
fn available_externally_alias_property_edits_validate_final_targets_and_roll_back() {
    let mut module = llvm_parse::parse_module("@g = available_externally global i8 0\n@h = global i8 1\n@a = available_externally alias i8, ptr @g\n").unwrap();
    let a = alias(&module, "a");
    let g = module.globals().next().unwrap().0;
    let mut global_properties = module.global(g).unwrap().properties().clone();
    global_properties.linkage = Linkage::External;
    let before = format!("{module:?}");
    assert_eq!(
        module.set_global_properties(g, global_properties),
        Err(IrError::InvalidIndirectSymbol)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut properties = module.indirect_symbol(a).unwrap().properties.clone();
    properties.linkage = Linkage::External;
    assert_eq!(
        module.set_indirect_symbol_properties(a, properties.clone()),
        Err(IrError::InvalidIndirectSymbol)
    );
    assert_eq!(format!("{module:?}"), before);
    let slot = module.indirect_symbol(a).unwrap().target;
    module.clear_operand(slot).unwrap();
    module
        .set_indirect_symbol_properties(a, properties)
        .unwrap();
    module
        .set_operand(slot, module.named_global(b"h").unwrap())
        .unwrap();
    stable(&module);
}

#[test]
fn alias_chains_wait_for_module_flags() {
    let input = include_str!("../fixtures/alias_chain.ll");
    stable(&llvm_parse::parse_module(input).unwrap());
    let invalid =
        input.replace("!{!0}", "!{!0, !1}") + "!1 = !{i32 1, !\"SemanticInterposition\", i32 1}\n";
    for (source, name) in [
        (invalid.clone(), "c"),
        (
            invalid.replace("@c = alias i32, ptr @b", "@c = alias i32, ptr @a"),
            "h",
        ),
    ] {
        let error = llvm_parse::parse_module(source).unwrap_err();
        assert_eq!(
            error.message,
            format!("Alias cannot point to an interposable alias: @{name}")
        );
    }
}

#[test]
fn alias_chains_in_mir_data_resolve_flags_with_function_declarations() {
    let source = include_str!("../fixtures/alias_chain.mi");
    let options = llparse::driver::Options {
        selection: llparse::driver::Selection {
            start_after: Some("llvm2mir".into()),
            ..Default::default()
        },
        ..Default::default()
    };
    llparse::driver::run_mir(source, &options).unwrap();
    let invalid = source.replace("!{!0}", "!{!0, !1}").replace(
        "!0 = ",
        "!1 = !{i32 1, !\"SemanticInterposition\", i32 1}\n!0 = ",
    );
    let error = llparse::driver::run_mir(invalid, &options).unwrap_err();
    assert!(
        format!("{error:?}").contains("Alias cannot point to an interposable alias: @c"),
        "{error:?}"
    );
}

#[test]
fn direct_alias_targets_follow_linkage_and_semantic_interposition() {
    for (flag, linkage, rejected) in [
        ("SemanticInterposition", "", true),
        ("SemanticInterposition", "dso_local", false),
        ("SemanticInterposition", "hidden", false),
        ("PIC Level", "", false),
        ("PIC Level", "weak", true),
        ("PIC Level", "linkonce", true),
        ("PIC Level", "weak_odr", false),
    ] {
        let source = format!(
            r#"@a = global i32 5
@c = alias i32, ptr @b
@b = {linkage} alias i32, ptr @a
!llvm.module.flags = !{{!0}}
!0 = !{{i32 1, !"{flag}", i32 1}}
"#
        );
        let result = llvm_parse::parse_module(source);
        if rejected {
            assert_eq!(
                result.unwrap_err().to_string(),
                "Alias cannot point to an interposable alias: @c"
            );
        } else {
            result.unwrap();
        }
    }
}

#[test]
fn an_offset_from_an_interposable_alias_keeps_its_base() {
    let mut module=llvm_parse::parse_module("@x = global [2 x i32] zeroinitializer\n@a = weak alias i32, ptr @x\n@b = alias i32, getelementptr (i8, ptr @a, i64 4)\n").unwrap();
    stable(&module);
    let a = alias(&module, "a");
    let mut props = module.indirect_symbol(a).unwrap().properties.clone();
    props.linkage = Linkage::LinkOnce;
    module.set_indirect_symbol_properties(a, props).unwrap();
    stable(&module);
}
