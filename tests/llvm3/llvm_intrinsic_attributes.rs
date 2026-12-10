use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::TypeTable;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn function(m: &Module, name: &str) -> FunctionId {
    match m
        .value(m.named_global(name.as_bytes()).unwrap())
        .unwrap()
        .kind
    {
        ValueKind::Function(id) => id,
        _ => panic!("expected function"),
    }
}
fn llvm_check(text: &str) {
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    use std::io::Write;
    use std::process::{Command, Stdio};
    let mut child = Command::new(opt)
        .args(["-passes=verify", "-disable-output", "-"])
        .stdin(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    child
        .stdin
        .take()
        .unwrap()
        .write_all(text.as_bytes())
        .unwrap();
    let output = child.wait_with_output().unwrap();
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
}
fn stable(m: &Module) -> String {
    m.verify().unwrap();
    let text = llvm_print::print_module(m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    llvm_check(&text);
    text
}

#[test]
fn generated_catalogue_has_complete_boundaries_and_consistent_immediate_positions() {
    assert_eq!(IntrinsicAttributes::all().len(), 15150);
    let mut previous = "";
    for schema in IntrinsicAttributes::all() {
        assert!(previous < schema.name());
        previous = schema.name();
        assert_eq!(IntrinsicAttributes::lookup(schema.name()), Some(schema));
        for attr in schema.function_attributes() {
            assert!(attr.is_well_formed());
            assert!(
                attr.kind()
                    .unwrap()
                    .supports_position(AttributePosition::Function)
            );
        }
        for attr in schema
            .return_attributes(TypeTable::fixed(), &Type::Integer(64))
            .unwrap()
        {
            assert!(attr.is_well_formed());
            assert!(
                attr.kind()
                    .unwrap()
                    .supports_position(AttributePosition::Return)
            );
        }
        for i in schema.parameter_attribute_indices() {
            for attr in schema
                .parameter_attributes(TypeTable::fixed(), i, &Type::Integer(64))
                .unwrap()
            {
                assert!(attr.is_well_formed());
                assert!(
                    attr.kind()
                        .unwrap()
                        .supports_position(AttributePosition::Parameter)
                );
                if attr.kind() == Some(AttributeKind::ImmArg) {
                    assert!(
                        IntrinsicImmediateParameters::lookup(schema.name())
                            .unwrap()
                            .requires_immediate(i)
                    );
                }
            }
        }
        assert!(
            schema
                .parameter_attributes(TypeTable::fixed(), usize::MAX, &Type::Integer(64))
                .unwrap()
                .is_empty()
        );
    }
    for imm in IntrinsicImmediateParameters::all() {
        let schema = IntrinsicAttributes::lookup(imm.name()).unwrap();
        for i in imm.indices() {
            assert!(
                schema
                    .parameter_attributes(TypeTable::fixed(), i, &Type::Integer(64))
                    .unwrap()
                    .contains(&Attribute::Flag(AttributeKind::ImmArg))
            );
        }
    }
    assert!(IntrinsicAttributes::lookup("llvm.aarch64.sve.ptrue.c8.extra").is_none());
    assert!(IntrinsicAttributes::lookup("llvm.x86.sse41.round.ps.extra").is_none());
    assert!(IntrinsicAttributes::lookup("llvm.not.an.intrinsic").is_none());
    assert!(IntrinsicAttributes::lookup("bswap.i32").is_none());
}

#[test]
fn native_defaults_drive_dce_but_side_effects_and_nonreturning_calls_survive() {
    let mut m = Module::new();
    let pure = m
        .add_function_signature("llvm.bswap.i32", Type::Integer(32), false, true)
        .unwrap();
    m.add_argument(pure, Type::Integer(32), None).unwrap();
    let mut declarations = vec![pure];
    for name in ["llvm.sideeffect", "llvm.amdgcn.s.barrier", "llvm.trap"] {
        declarations.push(
            m.add_function_signature(name, Type::Void, false, true)
                .unwrap(),
        );
    }
    let f = m
        .add_function_signature("f", Type::Void, false, false)
        .unwrap();
    let x = m
        .add_argument(f, Type::Integer(32), Some("x".into()))
        .unwrap();
    let entry = m.append_block(f, Some("entry".into())).unwrap();
    let mut calls = vec![];
    for (i, &callee) in declarations.iter().enumerate() {
        let (result, ty, types, mut inputs) = if i == 0 {
            (
                Some((TypeRef::I32, Some("unused".into()))),
                TypeRef::I32,
                vec![TypeRef::I32],
                vec![x],
            )
        } else {
            (None, TypeRef::VOID, vec![], vec![])
        };
        inputs.insert(0, m.function(callee).unwrap().value);
        calls.push(
            m.append_instruction_with_operands(
                entry,
                Opcode::Call,
                result,
                InstructionData::Call(Some(CallProperties::new(ty, types))),
                &inputs,
            )
            .unwrap(),
        );
    }
    m.append_instruction_with_operands(entry, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    assert_eq!(
        m.function_memory_effects(pure).unwrap(),
        MemoryEffects::none()
    );
    assert_eq!(
        m.call_behavior(calls[0]).unwrap(),
        CallBehavior {
            no_unwind: true,
            will_return: true,
            no_return: false
        }
    );
    assert!(!m.instruction_may_have_side_effects(calls[0]).unwrap());
    for &id in &calls[1..] {
        assert!(m.instruction_may_have_side_effects(id).unwrap());
    }
    assert_eq!(
        m.function_memory_effects(declarations[2]).unwrap(),
        MemoryEffects::unknown()
    );
    assert!(!m.call_behavior(calls[2]).unwrap().no_return);
    assert!(m.call_behavior(calls[3]).unwrap().no_return);
    assert!(!m.call_behavior(calls[3]).unwrap().will_return);
    stable(&m);
    // Defaults are explicit editable facts. Removing them loses guarantees;
    // analysis does not secretly recover promises from the intrinsic name.
    m.set_function_attributes(pure, vec![]).unwrap();
    assert!(m.instruction_may_have_side_effects(calls[0]).unwrap());
    assert_eq!(
        llparse::llvm_transform::eliminate_dead_code_in_module(&mut m),
        Ok(0)
    );
    assert_eq!(m.reset_intrinsic_attributes(pure), Ok(true));
    assert_eq!(m.reset_intrinsic_attributes(pure), Ok(false));
    assert_eq!(
        llparse::llvm_transform::eliminate_dead_code_in_module(&mut m),
        Ok(1)
    );
    assert!(m.instruction(calls[0]).is_err());
    for &id in &calls[1..] {
        assert!(m.instruction(id).is_ok());
    }
    stable(&m);
}

#[test]
fn reader_replaces_known_intrinsic_attributes_and_keeps_unknown_declarations_unchanged() {
    let source = "declare i32 @llvm.bswap.i32(i32 noundef) #0\ndeclare void @llvm.assume(i1)\ndeclare void @llvm.memcpy.p0.p0.i64(ptr,ptr,i64,i1)\ndeclare ptr @llvm.amdgcn.implicitarg.ptr()\ndeclare ptr @llvm.threadlocal.address.p0(ptr)\ndeclare void @llvm.future.unknown() #0\nattributes #0 = { noinline memory(write) }\n";
    for parse in [
        llvm_parse::parse_module,
        llvm_parse::parse_module_unverified,
    ] {
        let m = parse(source).unwrap();
        let pure = function(&m, "llvm.bswap.i32");
        assert!(
            m.function(pure)
                .unwrap()
                .argument_attributes(0)
                .unwrap()
                .is_empty()
        );
        assert!(m.function(pure).unwrap().attribute_groups().is_empty());
        assert_eq!(
            m.function_memory_effects(pure).unwrap(),
            MemoryEffects::none()
        );
        let assume = function(&m, "llvm.assume");
        assert_eq!(
            m.function(assume).unwrap().argument_attributes(0).unwrap(),
            &[Attribute::Flag(AttributeKind::NoUndef)]
        );
        let copy = m.function(function(&m, "llvm.memcpy.p0.p0.i64")).unwrap();
        assert!(
            copy.argument_attributes(0)
                .unwrap()
                .contains(&Attribute::Flag(AttributeKind::NoAlias))
        );
        assert!(
            copy.argument_attributes(1)
                .unwrap()
                .contains(&Attribute::Flag(AttributeKind::ReadOnly))
        );
        assert_eq!(
            m.function(function(&m, "llvm.amdgcn.implicitarg.ptr"))
                .unwrap()
                .return_attributes(),
            &[
                Attribute::Integer {
                    kind: AttributeKind::Alignment,
                    value: 4
                },
                Attribute::Flag(AttributeKind::NoUndef)
            ]
        );
        assert_eq!(
            m.function(function(&m, "llvm.threadlocal.address.p0"))
                .unwrap()
                .return_attributes(),
            &[Attribute::Flag(AttributeKind::NonNull)]
        );
        assert_eq!(
            m.function(function(&m, "llvm.future.unknown"))
                .unwrap()
                .attribute_groups()
                .len(),
            1
        );
        stable(&m);
    }
    // Omitted declarations use the same native construction defaults.
    let source =
        "define i32 @f(i32 %x) {\nentry:\n %r = call i32 @llvm.bswap.i32(i32 %x)\n ret i32 %r\n}\n";
    let m = llvm_parse::parse_module(source).unwrap();
    assert_eq!(
        m.function_memory_effects(function(&m, "llvm.bswap.i32"))
            .unwrap(),
        MemoryEffects::none()
    );
    stable(&m);
}

#[test]
fn resetting_attributes_detaches_only_one_group_user_and_rejects_incomplete_signatures() {
    let mut m = llvm_parse::parse_module("declare i32 @llvm.bswap.i32(i32)\ndeclare void @ordinary() #0\nattributes #0 = { noinline }\n").unwrap();
    let pure = function(&m, "llvm.bswap.i32");
    let ordinary = function(&m, "ordinary");
    let group = m.function(ordinary).unwrap().attribute_groups()[0];
    let argument = m.function(pure).unwrap().arguments()[0];
    m.add_function_attribute_group(pure, group).unwrap();
    assert!(m.reset_intrinsic_attributes(pure).unwrap());
    assert!(m.function(pure).unwrap().attribute_groups().is_empty());
    assert_eq!(m.function(ordinary).unwrap().attribute_groups(), &[group]);
    assert_eq!(
        m.attribute_group(group).unwrap().attributes.as_deref(),
        Some([Attribute::Flag(AttributeKind::NoInline)].as_slice())
    );
    assert_eq!(m.function(pure).unwrap().arguments(), &[argument]);
    assert!(!m.reset_intrinsic_attributes(ordinary).unwrap());
    stable(&m);
    let incomplete = m
        .add_function_signature("llvm.ctlz.i32", Type::Integer(32), false, true)
        .unwrap();
    m.add_argument(incomplete, Type::Integer(32), None).unwrap();
    m.set_function_attributes(incomplete, vec![Attribute::Flag(AttributeKind::NoInline)])
        .unwrap();
    let before = llvm_print::print_module_unverified(&m).unwrap();
    assert_eq!(
        m.reset_intrinsic_attributes(incomplete),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(llvm_print::print_module_unverified(&m).unwrap(), before);
}

#[test]
fn range_defaults_use_scalar_integer_width_for_scalar_and_vector_overloads() {
    for (result, parameter, name, width) in [
        ("i8", "i32", "llvm.scmp.i8.i32", 8),
        ("i129", "i32", "llvm.scmp.i129.i32", 129),
        ("<4 x i8>", "<4 x i32>", "llvm.scmp.v4i8.v4i32", 8),
        (
            "<vscale x 2 x i16>",
            "<vscale x 2 x i64>",
            "llvm.scmp.nxv2i16.nxv2i64",
            16,
        ),
    ] {
        let source = format!("declare {result} @{name}({parameter},{parameter})\n");
        llvm_check(&source);
        let m = llvm_parse::parse_module(&source).unwrap();
        let f = m.function(function(&m, name)).unwrap();
        assert_eq!(
            f.return_attributes(),
            &[Attribute::Range {
                bit_width: width,
                lower: (-1).into(),
                upper: 2.into(),
            }]
        );
        stable(&m);
    }
    let schema = IntrinsicAttributes::lookup("llvm.scmp").unwrap();
    assert_eq!(
        schema.return_attributes(TypeTable::fixed(), &Type::Integer(0)),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        schema.return_attributes(
            TypeTable::fixed(),
            &Type::Integer(Type::MAX_INTEGER_BITS + 1)
        ),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        schema.return_attributes(TypeTable::fixed(), &Type::Float),
        Err(IrError::InvalidType)
    );
}

#[test]
fn llvm21_inline_copy_accepts_dynamic_length_while_volatility_keeps_its_immediate_contract() {
    let source = "declare void @llvm.memcpy.inline.p0.p0.i64(ptr,ptr,i64,i1)\ndefine void @f(ptr %p,ptr %q,i64 %length) {\nentry:\n call void @llvm.memcpy.inline.p0.p0.i64(ptr %p,ptr %q,i64 %length,i1 false)\n ret void\n}\n";
    llvm_check(source);
    let m = llvm_parse::parse_module(source).unwrap();
    let copy = function(&m, "llvm.memcpy.inline.p0.p0.i64");
    assert!(
        m.function(copy)
            .unwrap()
            .argument_attributes(2)
            .unwrap()
            .is_empty()
    );
    assert_eq!(
        m.function(copy).unwrap().argument_attributes(3).unwrap(),
        &[Attribute::Flag(AttributeKind::ImmArg)]
    );
    stable(&m);
}
