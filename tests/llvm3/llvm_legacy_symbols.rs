use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{CallingConvention, Constant, IndirectSymbolKind, Type, ValueKind};
use llparse::{llvm_parse, llvm_print};

fn stable(module: &llparse::llvm_ir::Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}

#[test]
fn legacy_calling_conventions_share_numeric_identity_on_functions_and_calls() {
    for (keyword, number) in [("hhvmcc", 81), ("hhvm_ccc", 82)] {
        let convention = llvm_parse::parse_calling_convention(keyword).unwrap();
        assert_eq!(convention, CallingConvention::from_number(number).unwrap());
        assert_eq!(llvm_print::format_calling_convention(convention), keyword);
        let source = format!(
            "declare cc{number} i32 @g(i32)\ndefine {keyword} i32 @f(i32 %x) {{\nentry:\n%r = musttail call cc {number} i32 @g(i32 %x)\nret i32 %r\n}}\n"
        );
        let module = llvm_parse::parse_module(&source).unwrap();
        for (_, function) in module.functions() {
            assert_eq!(function.calling_convention, convention);
        }
        let f = module.functions().find(|(_, f)| !f.declaration).unwrap().1;
        let call = module.block(f.blocks()[0]).unwrap().instructions()[0];
        assert_eq!(
            module
                .instruction(call)
                .unwrap()
                .call_properties()
                .unwrap()
                .calling_convention,
            convention
        );
        assert!(stable(&module).contains(&format!("musttail call {keyword}")));
        for bad in [format!("{keyword}_extra"), format!("{keyword}123")] {
            assert!(llvm_parse::parse_module(format!("declare {bad} void @bad()\n")).is_err());
        }
    }
}

#[test]
fn old_aliases_preserve_value_types_address_spaces_and_forward_target_links() {
    let mut module = llvm_parse::parse_module(
        "\
        @old = internal alias i32 addrspace(3)* @target\n\
        @function = alias i32 (i32)* @f\n\
        @pointer = alias i32** @p\n\
        @target = addrspace(3) global i32 7\n\
        @replacement = addrspace(3) global i32 9\n\
        @p = global i32* null\n\
        define i32 @f(i32 %x) {\nentry:\nret i32 %x\n}\n",
    )
    .unwrap();
    let aliases: Vec<_> = module.indirect_symbols().map(|(id, _)| id).collect();
    let old = module.indirect_symbol(aliases[0]).unwrap();
    assert_eq!(old.kind, IndirectSymbolKind::Alias);
    assert_eq!(old.value_type, TypeRef::I32);
    assert_eq!(
        module.value(old.value).unwrap().ty,
        module
            .types()
            .lookup(&Type::Pointer { address_space: 3 })
            .unwrap()
    );
    let slot = old.target;
    let original = module.operand(slot).unwrap().value.unwrap();
    assert!(matches!(
        module.value(original).unwrap().kind,
        ValueKind::Global(_)
    ));
    assert_eq!(
        module.indirect_symbol(aliases[1]).unwrap().value_type,
        module
            .types()
            .lookup(&Type::Function {
                result: TypeRef::I32,
                parameters: vec![TypeRef::I32],
                variadic: false,
            })
            .unwrap()
    );
    assert_eq!(
        module.indirect_symbol(aliases[2]).unwrap().value_type,
        TypeRef::PTR
    );
    let replacement = module.named_global(b"replacement").unwrap();
    module.replace_all_uses(original, replacement).unwrap();
    assert_eq!(module.indirect_symbol(aliases[0]).unwrap().target, slot);
    assert_eq!(module.operand(slot).unwrap().value, Some(replacement));
    assert!(module.value(original).unwrap().uses().is_empty());
    let text = stable(&module);
    assert!(text.contains("@old = internal alias i32, ptr addrspace(3) @replacement"));
    assert!(text.contains("@function = alias i32 (i32), ptr @f"));
    assert!(text.contains("@pointer = alias ptr, ptr @p"));
}

#[test]
fn legacy_alias_constant_expressions_and_trailing_properties_become_graph_data() {
    let module = llvm_parse::parse_module(
        "\
        @g = global i32 0\n\
        @cast = alias i8* bitcast (i32* @g to i8*), partition \"part\"\n\
        @offset = alias i32* getelementptr (i32, i32* @g, i64 1)\n\
        @modern = alias i32*, i32** @storage\n\
        @storage = global i32* null\n",
    )
    .unwrap();
    let aliases: Vec<_> = module.indirect_symbols().map(|(_, a)| a).collect();
    assert_eq!(aliases[0].value_type, TypeRef::I8);
    assert_eq!(
        aliases[0].properties.partition.as_deref(),
        Some(b"part".as_slice())
    );
    let target = module.operand(aliases[0].target).unwrap().value.unwrap();
    // Both old pointer spellings normalize to the same opaque pointer type.
    // LLVM's constructor therefore returns the target directly.
    assert_eq!(Some(target), module.named_global(b"g"));
    let target = module.operand(aliases[1].target).unwrap().value.unwrap();
    assert!(matches!(
        module.value(target).unwrap().constant,
        Some(Constant::GetElementPtr { .. })
    ));
    assert_eq!(aliases[2].value_type, TypeRef::PTR);
    assert!(stable(&module).contains("@cast = alias i8, ptr @g, partition \"part\""));
}

#[test]
fn malformed_old_aliases_and_untyped_missing_commas_are_rejected() {
    for spelling in [
        "alias i32*",
        "alias i32 @g",
        "alias ptr @g",
        "alias i32, @g",
        "alias <2 x i32*> zeroinitializer",
        "ifunc i32 ()* @g",
        "alias i32* @g, nonsense",
        "alias i32 addrspace(1)* @g",
    ] {
        let source = format!("@g = global i32 0\n@a = {spelling}\n");
        assert!(llvm_parse::parse_module(&source).is_err(), "{source}");
    }
}
