use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    let reparsed =
        llvm_parse::parse_module(&text).unwrap_or_else(|error| panic!("{error:?}\n{text}"));
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), text);
    text
}

#[test]
fn ifunc_resolvers_must_be_pointer_returning_function_definitions() {
    for source in [
        "@bad = ifunc void (), ptr null\n",
        "@bad = ifunc void (), ptr @data\n@data = global i8 0\n",
        "@bad = ifunc void (), ptr @resolver\ndeclare ptr @resolver()\n",
        "@bad = ifunc void (), ptr @resolver\ndefine i32 @resolver() {\nentry:\n ret i32 0\n}\n",
        "@bad = ifunc void (), ptr @resolver\ndefine available_externally ptr @resolver() {\nentry:\n ret ptr null\n}\n",
        "@bad = available_externally ifunc void (), ptr @resolver\ndefine ptr @resolver() {\nentry:\n ret ptr null\n}\n",
        "@bad = ifunc void (), ptr getelementptr (i8, ptr @resolver, i64 1)\ndefine ptr @resolver() {\nentry:\n ret ptr null\n}\n",
        "@a = alias ptr (), ptr @b\n@b = alias ptr (), ptr @a\n@bad = ifunc void (), ptr @a\n",
    ] {
        assert!(llvm_parse::parse_module(source).is_err(), "{source}");
    }
}

fn symbol(module: &Module, name: &str) -> IndirectSymbolId {
    let ValueKind::IndirectSymbol(id) = module
        .value(module.named_global(name.as_bytes()).unwrap())
        .unwrap()
        .kind
    else {
        panic!("not an indirect symbol");
    };
    id
}

fn function(module: &Module, name: &str) -> FunctionId {
    let ValueKind::Function(id) = module
        .value(module.named_global(name.as_bytes()).unwrap())
        .unwrap()
        .kind
    else {
        panic!("not a function");
    };
    id
}

const SOURCE: &str = "@a = alias ptr (), ptr @resolver\n@b = alias ptr (), ptr @a\n@dynamic = ifunc void (), ptr getelementptr (i8, ptr @b, i64 0)\ndefine ptr @resolver() {\nentry:\n ret ptr null\n}\ndefine ptr @other() {\nentry:\n ret ptr null\n}\n@data = global i8 0\n";

#[test]
fn resolver_queries_follow_aliases_casts_and_zero_geps() {
    for target in [
        "@b",
        "bitcast (ptr @b to ptr)",
        "getelementptr (i8, ptr @b, i64 0)",
        "addrspacecast (ptr addrspace(1) addrspacecast (ptr @b to ptr addrspace(1)) to ptr)",
    ] {
        let module =
            llvm_parse::parse_module(&SOURCE.replace("getelementptr (i8, ptr @b, i64 0)", target))
                .unwrap();
        assert_eq!(
            module.ifunc_resolver_function(symbol(&module, "dynamic")),
            Ok(Some(function(&module, "resolver")))
        );
        assert_eq!(
            module.ifunc_resolver_function(symbol(&module, "a")),
            Err(IrError::InvalidIndirectSymbol)
        );
        stable(&module);
    }
    // Opaque-pointer resolver validation imposes no parameter or return-AS rule.
    let module = llvm_parse::parse_module("@dynamic = ifunc void (), ptr @resolver\ndefine ptr addrspace(1) @resolver(i32 %x, ...) {\nentry:\n ret ptr addrspace(1) null\n}\n").unwrap();
    stable(&module);
}

#[test]
fn alias_edits_validate_transitive_ifunc_users_and_roll_back() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let dynamic = symbol(&module, "dynamic");
    let a = symbol(&module, "a");
    let b = symbol(&module, "b");
    let slot = module.indirect_symbol(a).unwrap().target;
    let data = module.named_global(b"data").unwrap();
    let cycle = module.indirect_symbol(b).unwrap().value;
    let before = stable(&module);
    let before_graph = format!("{module:?}");
    for invalid in [data, cycle] {
        assert_eq!(
            module.set_operand(slot, invalid),
            Err(IrError::InvalidIndirectSymbol)
        );
        assert_eq!(format!("{module:?}"), before_graph);
        assert_eq!(stable(&module), before);
    }
    let other = function(&module, "other");
    let other_value = module.function(other).unwrap().value;
    module.set_operand(slot, other_value).unwrap();
    assert_eq!(module.ifunc_resolver_function(dynamic), Ok(Some(other)));
    stable(&module);
}

#[test]
fn gep_and_cast_edits_recheck_resolvers_and_final_batches() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let dynamic = symbol(&module, "dynamic");
    let target = module.indirect_symbol(dynamic).unwrap().target;
    let base_value = module.operand(target).unwrap().value.unwrap();
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let gep = module
        .add_gep_constant(
            Type::Pointer { address_space: 0 },
            GepProperties {
                source_element_type: Type::Integer(8),
                inbounds: false,
                nusw: false,
                nuw: false,
                inrange: None,
                ptr_add: false,
            },
            vec![base_value, zero],
        )
        .unwrap();
    module.set_operand(target, gep).unwrap();
    let Some(Constant::GetElementPtr { operands, .. }) =
        module.value(gep).unwrap().constant.as_ref()
    else {
        panic!()
    };
    let base = operands[0];
    let index = operands[1];
    let one = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(index, one),
        Err(IrError::InvalidIndirectSymbol)
    );
    assert_eq!(format!("{module:?}"), before);
    let other = function(&module, "other");
    let other_value = module.function(other).unwrap().value;
    // The final graph bypasses the changed GEP, so this joint edit is valid.
    module
        .set_operands(&[(index, one), (target, other_value)])
        .unwrap();
    assert_eq!(module.ifunc_resolver_function(dynamic), Ok(Some(other)));
    // Restore the original target jointly with its zero index.
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    module
        .set_operands(&[(target, gep), (index, zero)])
        .unwrap();
    let cast = module
        .add_cast_constant(
            Type::Pointer { address_space: 0 },
            Opcode::BitCast,
            other_value,
        )
        .unwrap();
    module.set_operand(base, cast).unwrap();
    let Some(Constant::Cast { operand, .. }) = module.value(cast).unwrap().constant.as_ref() else {
        panic!()
    };
    let cast_input = *operand;
    let data = module.named_global(b"data").unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(cast_input, data),
        Err(IrError::InvalidIndirectSymbol)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn function_linkage_edits_preserve_resolver_definitions() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let resolver = function(&module, "resolver");
    let mut properties = module.function(resolver).unwrap().properties().clone();
    properties.linkage = Linkage::AvailableExternally;
    let before = format!("{module:?}");
    assert_eq!(
        module.set_function_properties(resolver, properties.clone()),
        Err(IrError::InvalidIndirectSymbol)
    );
    assert_eq!(format!("{module:?}"), before);
    let dynamic = symbol(&module, "dynamic");
    let target = module.indirect_symbol(dynamic).unwrap().target;
    let other = function(&module, "other");
    let other_value = module.function(other).unwrap().value;
    module.set_operand(target, other_value).unwrap();
    // Retargeting the ifunc alone leaves ordinary aliases requiring a definition.
    assert_eq!(
        module.set_function_properties(resolver, properties.clone()),
        Err(IrError::InvalidIndirectSymbol)
    );
    let a = symbol(&module, "a");
    module
        .set_operand(module.indirect_symbol(a).unwrap().target, other_value)
        .unwrap();
    module
        .set_function_properties(resolver, properties)
        .unwrap();
    stable(&module);
}

#[test]
fn native_forward_construction_and_query_handle_checks() {
    let mut module = Module::new();
    let ptr = Type::Pointer { address_space: 0 };
    let signature = Type::Function {
        result: Box::new(Type::Void),
        parameters: vec![],
        variadic: false,
    };
    let dynamic = module
        .add_indirect_symbol(
            "dynamic",
            IndirectSymbolKind::IFunc,
            signature.clone(),
            ptr.clone(),
            IndirectSymbolProperties::default(),
        )
        .unwrap();
    let alias = module
        .add_indirect_symbol(
            "alias",
            IndirectSymbolKind::Alias,
            signature,
            ptr.clone(),
            IndirectSymbolProperties::default(),
        )
        .unwrap();
    let slot = module.indirect_symbol(dynamic).unwrap().target;
    let alias_value = module.indirect_symbol(alias).unwrap().value;
    module.set_operand(slot, alias_value).unwrap();
    assert_eq!(
        module.ifunc_resolver_function(dynamic),
        Err(IrError::BrokenLink)
    );
    assert!(module.verify().is_err());
    assert_eq!(
        Module::new().ifunc_resolver_function(dynamic),
        Err(IrError::ForeignHandle)
    );
    let resolver = module
        .add_function_with_type("resolver", ptr.clone())
        .unwrap();
    let resolver_value = module.function(resolver).unwrap().value;
    let alias_slot = module.indirect_symbol(alias).unwrap().target;
    module.set_operand(alias_slot, resolver_value).unwrap();
    assert_eq!(module.ifunc_resolver_function(dynamic), Ok(Some(resolver)));
    let block = module.append_block(resolver, Some("entry".into())).unwrap();
    let null = module.add_constant_value(ptr, Constant::Null).unwrap();
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[null])
        .unwrap();
    stable(&module);
    module.clear_operand(slot).unwrap();
    module.erase_indirect_symbol(dynamic).unwrap();
    assert_eq!(
        module.ifunc_resolver_function(dynamic),
        Err(IrError::InvalidHandle)
    );
}

#[test]
fn predicate_edits_and_rauw_preserve_resolver_paths_and_use_orders() {
    let source =
        SOURCE.to_owned() + "@keep = global ptr @resolver\nuselistorder ptr @resolver, { 1, 0 }\n";
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let dynamic = symbol(&module, "dynamic");
    let target = module.indirect_symbol(dynamic).unwrap().target;
    let one = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let compare = module
        .add_compare_constant(ConstantPredicate::Integer(IcmpPredicate::Ne), [one, one])
        .unwrap();
    // GEP indices accept i1 directly; true would be a nonzero offset.
    let base = module.named_global(b"b").unwrap();
    let replacement = module
        .add_gep_constant(
            Type::Pointer { address_space: 0 },
            GepProperties {
                source_element_type: Type::Integer(8),
                inbounds: false,
                nusw: false,
                nuw: false,
                inrange: None,
                ptr_add: false,
            },
            vec![base, compare],
        )
        .unwrap();
    module.set_operand(target, replacement).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_constant_comparison_predicate(
            compare,
            ConstantPredicate::Integer(IcmpPredicate::Eq)
        ),
        Err(IrError::InvalidIndirectSymbol)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);

    // Retain an explicit hint while testing rejection before hint invalidation.
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let resolver = module.named_global(b"resolver").unwrap();
    let data = module.named_global(b"data").unwrap();
    let before = format!("{module:?}");
    let text = stable(&module);
    assert!(text.contains("uselistorder"));
    assert_eq!(
        module.replace_all_uses(resolver, data),
        Err(IrError::InvalidIndirectSymbol)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(stable(&module), text);
}

#[test]
fn invalid_ifunc_linkage_edits_are_atomic() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let dynamic = symbol(&module, "dynamic");
    let mut properties = module.indirect_symbol(dynamic).unwrap().properties.clone();
    properties.linkage = Linkage::AvailableExternally;
    let before = format!("{module:?}");
    assert_eq!(
        module.set_indirect_symbol_properties(dynamic, properties),
        Err(IrError::InvalidIndirectSymbol)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}
