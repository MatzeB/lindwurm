use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn named(module: &Module, name: &str) -> ValueId {
    module
        .values()
        .find(|(id, _)| module.name_str(*id).unwrap() == Some(name))
        .unwrap()
        .0
}

fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    let reparsed = llvm_parse::parse_module(&text).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), text);
}

#[test]
fn global_guarantees_distinguish_preferred_storage_from_linker_guarantees() {
    let source = "target datalayout = \"e-i32:32:64\"\n@g = global i32 0\n@decl = external global i32\n@weak = weak global i32 0\n@available = available_externally global i32 0\n@small = global [16 x i8] zeroinitializer\n@large = global [17 x i8] zeroinitializer\n@weaklarge = weak global [17 x i8] zeroinitializer\n@explicit = global i32 0, align 2\n@section = global i32 0, section \"custom\", align 2\n@wide = global [17 x i8] zeroinitializer, align 1\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let before = format!("{module:?}");
    for (name, preferred, guaranteed) in [
        ("g", 8, 8),
        ("decl", 8, 4),
        ("weak", 8, 4),
        ("available", 8, 4),
        ("small", 1, 1),
        ("large", 16, 16),
        ("weaklarge", 16, 1),
        ("explicit", 4, 2),
        ("section", 2, 2),
        ("wide", 1, 1),
    ] {
        let value = named(&module, name);
        let ValueKind::Global(global) = module.value(value).unwrap().kind else {
            panic!()
        };
        assert_eq!(
            module.global_preferred_alignment(global),
            Ok(preferred),
            "{name}"
        );
        assert_eq!(module.pointer_alignment(value), Ok(guaranteed), "{name}");
    }
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn arguments_calls_loads_and_allocas_use_producer_facts() {
    let source = "target datalayout = \"e-i64:64:128-Fn32\"\n%S = type { i64 }\ndefine align 32 ptr @callee() { ret ptr null }\n@alias = alias ptr (), ptr @callee\ndefine void @f(ptr align 64 %explicit, ptr sret(%S) %sret, ptr byval(%S) %byval, ptr %p, ptr %callee_ptr) align 64 {\nentry:\n %default_alloca = alloca %S\n %explicit_alloca = alloca i64, align 2\n %inherited = call ptr @callee()\n %override = call align 8 ptr @callee()\n %indirect = call ptr %callee_ptr()\n %indirect_explicit = call align 16 ptr %callee_ptr()\n %aliased = call ptr @alias()\n %loaded = load ptr, ptr %p, align 64\n %promised = load ptr, ptr %p, align 2, !align !0\n %offset = getelementptr i8, ptr %explicit, i64 4\n ret void\n}\n!0 = !{i64 128}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    for (name, expected) in [
        ("f", 64),
        ("explicit", 64),
        ("sret", 8),
        ("byval", 1),
        ("p", 1),
        ("default_alloca", 8),
        ("explicit_alloca", 2),
        ("inherited", 32),
        ("override", 8),
        ("indirect", 1),
        ("indirect_explicit", 16),
        ("aliased", 1),
        ("loaded", 1),
        ("promised", 128),
        ("offset", 1),
    ] {
        assert_eq!(
            module.pointer_alignment(named(&module, name)),
            Ok(expected),
            "{name}"
        );
    }
    let text = llvm_print::print_module(&module).unwrap();
    let reparsed = llvm_parse::parse_module(&text).unwrap();
    assert!(matches!(
        module.pointer_alignment_with_layout(
            named(&module, "default_alloca"),
            &DataLayout::default()
        ),
        Err(AlignmentQueryError::Layout(_))
    ));
    for (id, value) in module.values() {
        if let Some(name) = module.name_str(id).unwrap()
            && matches!(value.ty, Type::Pointer { .. })
        {
            assert_eq!(
                module.pointer_alignment(id),
                reparsed.pointer_alignment(named(&reparsed, name))
            );
        }
    }
    stable(&module);
}

#[test]
fn native_edits_and_layout_snapshots_update_alignment_without_source_io() {
    let mut module = Module::new();
    let function = module.add_function("f");
    let block = module.append_block(function, Some("entry".into())).unwrap();
    let alloca = module
        .append_instruction_with_operands(
            block,
            Opcode::Alloca,
            Some((Type::Pointer { address_space: 0 }, Some("a".into()))),
            InstructionData::Alloca(Some(AllocaProperties {
                allocated_type: Type::Integer(32),
                inalloca: false,
                swifterror: false,
                alignment: None,
                address_space: 0,
            })),
            &[],
        )
        .unwrap();
    let value = module.instruction(alloca).unwrap().result.unwrap();
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    let before = DataLayout::for_module(&module);
    assert_eq!(module.pointer_alignment_with_layout(value, &before), Ok(4));
    let mut layout = DataLayout::default();
    layout
        .set_integer_alignment(
            32,
            Alignment {
                abi: 16,
                preferred: 32,
            },
        )
        .unwrap();
    module.set_target_data_layout(layout);
    assert_eq!(module.pointer_alignment(value), Ok(16));
    assert_eq!(module.pointer_alignment_with_layout(value, &before), Ok(4));
    let mut properties = module
        .instruction(alloca)
        .unwrap()
        .alloca_properties()
        .unwrap()
        .clone();
    properties.alignment = Some(2);
    module.set_alloca_properties(alloca, properties).unwrap();
    assert_eq!(module.pointer_alignment(value), Ok(2));
    let global = module
        .add_global_definition("g", Type::Integer(32), false)
        .unwrap();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    module
        .set_operand(module.global(global).unwrap().initializer.unwrap(), zero)
        .unwrap();
    let address = module.global(global).unwrap().value;
    assert_eq!(module.pointer_alignment(address), Ok(32));
    module.set_global_alignment(global, Some(2)).unwrap();
    assert_eq!(module.pointer_alignment(address), Ok(2));
    assert_eq!(module.global_preferred_alignment(global), Ok(16));
    stable(&module);
}

#[test]
fn numeric_constants_use_pointer_width_and_clamp_alignment() {
    let mut module = Module::new();
    module.set_target_data_layout(llvm_parse::parse_data_layout("e-p1:8:8").unwrap());
    for (bits, integer, space, expected) in [
        (64, 0, 0, MAX_ALIGNMENT),
        (64, 0, 1, 256),
        (64, 256, 1, 1),
        (64, 258, 1, 1),
        (64, -128, 0, 128),
        (64, -1, 0, 1),
        (128, 1_i128 << 80, 0, 1),
        (64, 1_i128 << 40, 0, MAX_ALIGNMENT),
        (8, -128, 0, 1),
        (8, -128, 1, 128),
    ] {
        let integer = module
            .add_integer_constant(Type::Integer(bits), integer)
            .unwrap();
        let pointer = module
            .add_cast_constant(
                Type::Pointer {
                    address_space: space,
                },
                Opcode::IntToPtr,
                integer,
            )
            .unwrap();
        let before = format!("{module:?}");
        assert_eq!(module.pointer_alignment(pointer), Ok(expected));
        assert_eq!(format!("{module:?}"), before);
    }
    for space in [0, 1] {
        let ty = Type::Pointer {
            address_space: space,
        };
        for kind in [Constant::Null, Constant::Poison, Constant::Undef] {
            let pointer = module.add_constant_value(ty.clone(), kind.clone()).unwrap();
            let expected = if kind == Constant::Null {
                if space == 0 { MAX_ALIGNMENT } else { 256 }
            } else {
                1
            };
            assert_eq!(module.pointer_alignment(pointer), Ok(expected));
        }
    }
    module.verify().unwrap();
}

#[test]
fn query_errors_preserve_native_state_and_unsized_declarations_are_conservative() {
    let mut module = Module::new();
    let integer = module.add_integer_constant(Type::Integer(32), 4).unwrap();
    let function = module.add_function("unfinished");
    let block = module.append_block(function, None).unwrap();
    let call = module
        .append_instruction(
            block,
            Opcode::Call,
            Some((Type::Pointer { address_space: 0 }, None)),
            1,
        )
        .unwrap();
    module
        .set_call_properties(
            call,
            CallProperties::new(Type::Pointer { address_space: 0 }, vec![]),
        )
        .unwrap();
    let pending = module.instruction(call).unwrap().result.unwrap();
    let mut foreign_module = Module::new();
    let foreign = foreign_module
        .add_constant_value(Type::Pointer { address_space: 0 }, Constant::Null)
        .unwrap();
    let snapshot = format!("{module:?}");
    for (value, error) in [
        (integer, IrError::TypeMismatch),
        (pending, IrError::BrokenLink),
        (foreign, IrError::ForeignHandle),
    ] {
        assert_eq!(
            module.pointer_alignment(value),
            Err(AlignmentQueryError::Ir(error))
        );
    }
    assert_eq!(format!("{module:?}"), snapshot);
    let unresolved = module
        .add_global_declaration("unresolved", Type::Named("Missing".into()), false)
        .unwrap();
    assert!(matches!(
        module.pointer_alignment(module.global(unresolved).unwrap().value),
        Err(AlignmentQueryError::Type(TypeQueryError::UnknownName(_)))
    ));
    let module =
        llvm_parse::parse_module("%opaque = type opaque\n@g = external global %opaque\n").unwrap();
    assert_eq!(module.pointer_alignment(named(&module, "g")), Ok(1));
    let ValueKind::Global(global) = module.value(named(&module, "g")).unwrap().kind else {
        panic!()
    };
    assert!(matches!(
        module.global_preferred_alignment(global),
        Err(AlignmentQueryError::Layout(_))
    ));
}
