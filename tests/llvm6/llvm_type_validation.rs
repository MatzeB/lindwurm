use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::TypeTable;
use llparse::llvm_ir::{
    AllocaProperties, Attribute, AttributeKind, FunctionProperties, GepProperties, IrError,
    MetadataNodeData, MetadataValue, Module, Opcode, Type, TypeValidationError,
};
use llparse::{llvm_parse, llvm_print};
use llvm_parse::parse_type;

#[test]
fn structural_validation_accepts_legal_boundaries_and_unsized_types() {
    for spelling in [
        "i8388608",
        "ptr addrspace(16777215)",
        "<4294967295 x i1>",
        "[18446744073709551615 x i8]",
        "[0 x i8]",
        "[2 x x86_mmx]",
        "{ x86_amx }",
        "<vscale x 3 x double>",
        "token (metadata, label, token)",
        "target(\"test\", void, 4294967295)",
        "%Opaque",
        "<2 x %LegacyAlias>",
    ] {
        let (ty, consumed) = parse_type(spelling).unwrap();
        assert_eq!(consumed, spelling.len());
        assert_eq!(ty.validate(), Ok(()), "{spelling}");
    }
    assert!(Type::Token.is_first_class());
    assert!(Type::Label.is_first_class());
    assert!(!Type::Void.is_first_class());
    assert!(Type::Void.is_valid_return_type());
    assert!(!Type::Metadata.is_valid_return_type());
}

#[test]
fn parser_rejects_invalid_type_shapes_before_pointer_upgrade() {
    for spelling in [
        "i8388609",
        "ptr addrspace(16777216)",
        "<0 x i8>",
        "<4294967296 x i1>",
        "<2 x { i32 }>",
        "<2 x x86_mmx>",
        "<2 x x86_amx>",
        "[0 x void]",
        "[1 x x86_amx]",
        "{ token }",
        "{ label }",
        "{ metadata }",
        "{ void }",
        "void*",
        "token*",
        "x86_amx*",
        "label ()",
        "metadata ()",
        "void (void)",
        "target(\"test\", [0 x void])",
    ] {
        assert!(parse_type(spelling).is_err(), "{spelling}");
    }
    assert!(llvm_parse::parse("declare void @f(void*)\n").is_err());
    assert_eq!(
        Type::Integer(0).validate(TypeTable::fixed()),
        Err(TypeValidationError::IntegerWidth(0))
    );
    assert_eq!(
        Type::Byte(0).validate(TypeTable::fixed()),
        Err(TypeValidationError::ByteWidth(0))
    );
    let mut types = TypeTable::new();
    let element = types.intern(Type::Integer(0));
    assert_eq!(
        Type::Vector {
            count: 1,
            scalable: false,
            element,
        }
        .validate(&types),
        Err(TypeValidationError::IntegerWidth(0))
    );
}

#[test]
fn invalid_builder_types_fail_without_allocating_symbols_values_or_slots() {
    let source = "define void @f(ptr %base) {\nentry:\n  %p = alloca i32\n  %g = getelementptr i32, ptr %base, i64 0\n  ret void\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (function, f) = module.functions().next().unwrap();
    let block = f.blocks()[0];
    let instructions = module.block(block).unwrap().instructions().to_vec();
    let alloca = module
        .instruction(instructions[0])
        .unwrap()
        .alloca_properties()
        .unwrap()
        .clone();
    let gep = module
        .instruction(instructions[1])
        .unwrap()
        .gep_properties()
        .unwrap()
        .clone();
    let invalid = Type::Vector {
        count: 0,
        scalable: false,
        element: TypeRef::I8,
    };
    let invalid_ref = module.intern(invalid.clone());
    let before = llvm_print::print_module(&module).unwrap();
    let item_count = module.items().len();
    assert_eq!(
        module.add_type_definition("Bad", Some(invalid.clone())),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        module.add_function_with_type("bad", invalid.clone()),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        module.add_function_signature("bad", Type::Label, false, true),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        module.add_global_declaration("bad", invalid.clone(), false),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        module.add_argument(function, invalid.clone(), Some("bad".into())),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        module.add_constant(invalid.clone()),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        module.add_integer_constant(Type::Integer(u32::MAX), 1),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        module.add_constant(Type::Void),
        Err(IrError::InvalidConstant)
    );
    assert_eq!(
        module.append_instruction(
            block,
            Opcode::Freeze,
            Some((invalid_ref, Some("bad".into()))),
            1
        ),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        module.set_alloca_properties(
            instructions[0],
            AllocaProperties {
                allocated_type: invalid_ref,
                ..alloca
            }
        ),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        module.set_gep_properties(
            instructions[1],
            GepProperties {
                source_element_type: invalid_ref,
                ..gep
            }
        ),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        module.set_function_properties(
            function,
            FunctionProperties {
                address_space: Type::MAX_ADDRESS_SPACE + 1,
                ..Default::default()
            }
        ),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        module.set_function_attributes(
            function,
            vec![Attribute::Type {
                kind: AttributeKind::ByVal,
                ty: invalid_ref
            }]
        ),
        Err(IrError::InvalidAttribute)
    );
    let metadata = MetadataNodeData::Tuple {
        operands: vec![MetadataValue::TypedValue {
            ty: invalid_ref,
            operand: module.instruction(instructions[1]).unwrap().operands()[0],
        }],
    };
    assert_eq!(
        module.define_metadata(99, false, metadata.clone()),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        module.add_inline_metadata(false, metadata.clone()),
        Err(IrError::InvalidType)
    );
    let reserved = module.reserve_inline_metadata(false);
    assert_eq!(
        module.set_metadata_data(reserved, true, metadata),
        Err(IrError::InvalidType)
    );
    assert!(module.metadata_node(reserved).unwrap().data.is_none());
    module
        .set_metadata_data(
            reserved,
            false,
            MetadataNodeData::Tuple { operands: vec![] },
        )
        .unwrap();
    assert!(module.named_global(b"bad").is_none());
    assert!(module.type_definition("Bad").is_none());
    assert_eq!(module.items().len(), item_count);
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    assert_eq!(module.verify(), Ok(()));
}

#[test]
fn typed_function_builders_and_global_helpers_return_checked_results() {
    let mut module = Module::new();
    assert_eq!(
        module.add_global_definition("bad", Type::Void, false),
        Err(IrError::InvalidType)
    );
    let function = module
        .add_function_signature("f", Type::Integer(32), false, true)
        .unwrap();
    module
        .add_argument(function, Type::Integer(32), None)
        .unwrap();
    assert_eq!(module.verify(), Ok(()));
}
