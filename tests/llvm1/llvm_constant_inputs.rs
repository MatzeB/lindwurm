use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    Constant, ConstantPredicate, GepProperties, IcmpPredicate, InlineAsmProperties, IrError,
    Module, Opcode, Type, ValueId,
};
use llparse::{llvm_parse, llvm_print};

fn assembly(module: &mut Module) -> ValueId {
    let id = module
        .add_inline_asm(
            Type::Function {
                result: TypeRef::VOID,
                parameters: vec![],
                variadic: false,
            },
            0,
            InlineAsmProperties::default(),
        )
        .unwrap();
    module.inline_asm(id).unwrap().value
}
fn gep() -> GepProperties {
    GepProperties {
        source_element_type: TypeRef::I8,
        inbounds: false,
        nusw: false,
        nuw: false,
        inrange: None,
        ptr_add: false,
    }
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

#[test]
fn inline_assembly_is_not_a_constant_cast_operand() {
    let mut module = Module::new();
    let asm = assembly(&mut module);
    assert!(!module.value(asm).unwrap().is_constant());
    let before = format!("{module:?}");
    assert_eq!(
        module.add_cast_constant(Type::Pointer { address_space: 0 }, Opcode::BitCast, asm),
        Err(IrError::InvalidConstant)
    );
    assert_eq!(format!("{module:?}"), before);
}

#[test]
fn all_pointer_constant_builders_reject_nonconstants_before_allocating() {
    let mut module = Module::new();
    let asm = assembly(&mut module);
    let ptr = TypeRef::PTR;
    let null = module.add_constant_value(ptr, Constant::Null).unwrap();
    let index = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let vector_ty = Type::Vector {
        count: 2,
        scalable: false,
        element: ptr,
    };
    let vector = module
        .add_aggregate_constant(vector_ty.clone(), vec![null, null])
        .unwrap();
    // Interning a type is no mutation of the IR; intern before the snapshot.
    module.intern(Type::Array {
        count: 2,
        element: ptr,
    });
    module.intern(Type::Vector {
        count: 2,
        scalable: true,
        element: ptr,
    });
    let before = format!("{module:?}");
    for operation in 0..7 {
        let result = match operation {
            0 => module.add_aggregate_constant(
                Type::Array {
                    count: 2,
                    element: ptr,
                },
                vec![null, asm],
            ),
            1 => module.add_splat_constant(
                Type::Vector {
                    count: 2,
                    scalable: true,
                    element: ptr,
                },
                asm,
            ),
            2 => module.add_splat_constant(vector_ty.clone(), asm),
            3 => module.add_gep_constant(ptr, gep(), vec![asm, index]),
            4 => module
                .add_compare_constant(ConstantPredicate::Integer(IcmpPredicate::Eq), [null, asm]),
            5 => module.add_vector_operation_constant(
                vector_ty.clone(),
                Opcode::InsertElement,
                vec![vector, asm, index],
            ),
            6 => module.add_ptrauth_constant(vec![asm, index]),
            _ => unreachable!(),
        };
        assert_eq!(
            result,
            Err(IrError::InvalidConstant),
            "operation {operation}"
        );
        assert_eq!(format!("{module:?}"), before, "operation {operation}");
    }
}

#[test]
fn constant_operand_edits_and_batches_reject_assembly_without_changing_links_or_hints() {
    let mut module = Module::new();
    let asm = assembly(&mut module);
    let ptr = TypeRef::PTR;
    let null = module.add_constant_value(ptr, Constant::Null).unwrap();
    let other = module
        .add_global_declaration("other", Type::Integer(8), false)
        .unwrap();
    let other_value = module.global(other).unwrap().value;
    let aggregate = module
        .add_aggregate_constant(
            Type::Array {
                count: 2,
                element: ptr,
            },
            vec![null, null],
        )
        .unwrap();
    let slots = module
        .value(aggregate)
        .unwrap()
        .constant
        .as_ref()
        .unwrap()
        .operands()
        .to_vec();
    let hint = module.reserve_use_list_order(None, vec![1, 0]).unwrap();
    module
        .set_use_list_target(hint, llparse::llvm_ir::UseListTarget::Value(null))
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(slots[1], asm),
        Err(IrError::InvalidConstant)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.set_operands(&[(slots[0], other_value), (slots[1], asm)]),
        Err(IrError::InvalidConstant)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.replace_all_uses(null, asm),
        Err(IrError::InvalidConstant)
    );
    assert_eq!(format!("{module:?}"), before);
}

#[test]
fn alias_and_ifunc_targets_require_constants_too() {
    use llparse::llvm_ir::{IndirectSymbolKind as K, IndirectSymbolProperties};
    let mut module = Module::new();
    let asm = assembly(&mut module);
    for kind in [K::Alias, K::IFunc] {
        let ty = if kind == K::Alias {
            Type::Integer(8)
        } else {
            Type::Function {
                result: TypeRef::VOID,
                parameters: vec![],
                variadic: false,
            }
        };
        let symbol = module
            .add_indirect_symbol(
                format!("symbol{kind:?}"),
                kind,
                ty,
                Type::Pointer { address_space: 0 },
                IndirectSymbolProperties::default(),
            )
            .unwrap();
        let target = module.indirect_symbol(symbol).unwrap().target;
        let before = format!("{module:?}");
        assert_eq!(
            module.set_operand(target, asm),
            Err(IrError::InvalidConstant)
        );
        assert_eq!(format!("{module:?}"), before);
    }
}

#[test]
fn addresses_and_blockaddress_labels_keep_their_constant_roles() {
    let source = "@data = global i8 0\n@alias = alias i8, ptr @data\n@dynamic = ifunc void (), ptr @resolve\n@addresses = global [4 x ptr] [ptr @data, ptr @alias, ptr @dynamic, ptr @target]\n@saved = global ptr blockaddress(@target, %dest)\ndefine ptr @resolve() {\nentry:\n ret ptr @target\n}\ndefine void @target() {\nentry:\n br label %dest\ndest:\n ret void\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    for name in [b"data".as_slice(), b"alias", b"dynamic", b"target"] {
        let value = module.value(module.named_global(name).unwrap()).unwrap();
        assert!(value.is_constant());
        assert!(value.constant.is_none());
    }
    let (_, block) = module
        .values()
        .find(|(_, value)| matches!(value.kind, llparse::llvm_ir::ValueKind::Block(_)))
        .unwrap();
    assert!(!block.is_constant());
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn foreign_stale_and_function_local_inputs_retain_checked_handle_and_scope_errors() {
    let mut module = Module::new();
    let mut foreign = Module::new();
    let asm = assembly(&mut foreign);
    let ptr = TypeRef::PTR;
    let before = format!("{module:?}");
    assert_eq!(
        module.add_cast_constant(ptr, Opcode::BitCast, asm),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(format!("{module:?}"), before);
    let f = module.add_function_with_type("f", Type::Void).unwrap();
    let local = module.add_argument(f, ptr, None).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.add_cast_constant(ptr, Opcode::BitCast, local),
        Err(IrError::CrossFunction)
    );
    assert_eq!(format!("{module:?}"), before);
    let stale = module.add_constant_value(ptr, Constant::Null).unwrap();
    module.erase_constant(stale).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.add_cast_constant(ptr, Opcode::BitCast, stale),
        Err(IrError::InvalidHandle)
    );
    assert_eq!(format!("{module:?}"), before);
}
