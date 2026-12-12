use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};
fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn stable(m: &Module) -> String {
    m.verify().unwrap();
    let text = llvm_print::print_module(m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
fn llvm_check(text: &str) {
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    let mut child = std::process::Command::new(opt)
        .args(["-passes=verify", "-disable-output", "-"])
        .stdin(std::process::Stdio::piped())
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped())
        .spawn()
        .unwrap();
    use std::io::Write;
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
#[test]
fn generated_families_match_generic_and_target_immediate_positions_without_prefix_leaks() {
    assert_eq!(IntrinsicImmediateParameters::all().count(), 3811);
    for (name, positions) in [
        ("llvm.abs.i32", vec![1]),
        ("llvm.memcpy.p0.p0.i64", vec![3]),
        ("llvm.memcpy.inline.p0.p0.i64", vec![3]),
        ("llvm.amdgcn.exp.f32", vec![0, 1, 6, 7]),
        ("llvm.amdgcn.exp.row.f32", vec![0, 1, 6]),
        ("llvm.x86.sse41.round.ps", vec![1]),
    ] {
        let facts = IntrinsicImmediateParameters::lookup(name).unwrap();
        assert_eq!(facts.indices().collect::<Vec<_>>(), positions, "{name}");
        assert!(!facts.requires_immediate(usize::MAX));
    }
    // A known descendant must not inherit its overloaded parent's immarg.
    assert!(
        IntrinsicImmediateParameters::lookup("llvm.aarch64.sve.ptrue.c8")
            .unwrap()
            .indices()
            .next()
            .is_none()
    );
    assert!(IntrinsicImmediateParameters::lookup("llvm.x86.sse41.round.ps.extra").is_none());
    assert!(IntrinsicImmediateParameters::lookup("llvm.future.unknown").is_none());
    let mut previous = "";
    for facts in IntrinsicImmediateParameters::all() {
        assert!(previous < facts.name());
        previous = facts.name();
        assert_eq!(
            IntrinsicImmediateParameters::lookup(facts.name()),
            Some(facts)
        );
        if facts.is_overloaded() {
            assert_eq!(
                IntrinsicImmediateParameters::lookup(&format!("{}.i32", facts.name())),
                Some(facts)
            );
        }
    }
}
const AMDGPU: &str = r#"
declare void @llvm.amdgcn.exp.f32(i32,i32,float,float,float,float,i1,i1)
define void @f() {
entry:
 call void @llvm.amdgcn.exp.f32(i32 immarg 0,i32 immarg 15,float 1.0,float 1.0,float 1.0,float 1.0,i1 immarg true,i1 immarg true)
 ret void
}
"#;
#[test]
fn missing_declaration_constraints_and_implicit_declarations_become_explicit_native_attributes() {
    for source in [
        AMDGPU.to_string(),
        AMDGPU
            .lines()
            .filter(|l| !l.starts_with("declare "))
            .collect::<Vec<_>>()
            .join("\n"),
    ] {
        let m = llvm_parse::parse_module(&source).unwrap();
        let intrinsic = function(&m, "llvm.amdgcn.exp.f32");
        let call = m
            .functions()
            .flat_map(|(_, f)| f.blocks())
            .flat_map(|&b| m.block(b).unwrap().instructions())
            .copied()
            .find(|&i| m.instruction(i).unwrap().opcode == Opcode::Call)
            .unwrap();
        for index in 0..8 {
            let expected = [0, 1, 6, 7].contains(&index);
            assert_eq!(
                m.function(intrinsic)
                    .unwrap()
                    .argument_attributes(index)
                    .unwrap()
                    .iter()
                    .any(|a| a.kind() == Some(AttributeKind::ImmArg)),
                expected
            );
            assert_eq!(
                m.call_argument_has_attribute(call, index, AttributeKind::ImmArg)
                    .unwrap(),
                expected
            );
        }
        llvm_check(&stable(&m));
    }
    let m = llvm_parse::parse_module("declare i32 @llvm.abs.i32(i32,i1 noundef)\n").unwrap();
    assert_eq!(
        m.function(function(&m, "llvm.abs.i32"))
            .unwrap()
            .argument_attributes(1)
            .unwrap(),
        &[Attribute::Flag(AttributeKind::ImmArg)]
    );
    llvm_check(&stable(&m));
}
#[test]
fn inherited_constraints_reject_dynamic_poison_and_undef_arguments() {
    for value in ["%dynamic", "poison", "undef"] {
        let source = format!(
            "declare i32 @llvm.abs.i32(i32,i1)\ndefine i32 @f(i32 %x,i1 %dynamic) {{\n %a=call i32 @llvm.abs.i32(i32 %x,i1 {value})\n ret i32 %a\n}}\n"
        );
        assert!(llvm_parse::parse_module(&source).is_err(), "{value}");
        assert_eq!(
            llvm_parse::parse_module_unverified(&source)
                .unwrap()
                .verify(),
            Err(IrError::InvalidCall)
        );
    }
}
#[test]
fn native_construction_installs_constraints_and_checked_edits_preserve_them() {
    let mut m = Module::new();
    let abs = m
        .add_function_signature("llvm.abs.i32", Type::Integer(32), false, true)
        .unwrap();
    m.add_argument(abs, Type::Integer(32), None).unwrap();
    m.add_argument(abs, Type::Integer(1), None).unwrap();
    assert_eq!(
        m.function(abs).unwrap().argument_attributes(1).unwrap(),
        &[Attribute::Flag(AttributeKind::ImmArg)]
    );
    let f = m
        .add_function_signature("f", Type::Integer(32), false, false)
        .unwrap();
    let x = m
        .add_argument(f, Type::Integer(32), Some("x".into()))
        .unwrap();
    let dynamic = m
        .add_argument(f, Type::Integer(1), Some("dynamic".into()))
        .unwrap();
    let entry = m.append_block(f, Some("entry".into())).unwrap();
    let flag = m
        .add_constant_value(Type::Integer(1), Constant::Bool(false))
        .unwrap();
    let call = m
        .append_instruction_with_operands(
            entry,
            Opcode::Call,
            Some((TypeRef::I32, Some("a".into()))),
            InstructionData::Call(Some(CallProperties::new(
                TypeRef::I32,
                vec![TypeRef::I32, TypeRef::I1],
            ))),
            &[m.function(abs).unwrap().value, x, flag],
        )
        .unwrap();
    m.append_instruction_with_operands(
        entry,
        Opcode::Ret,
        None,
        InstructionData::Plain,
        &[m.instruction(call).unwrap().result.unwrap()],
    )
    .unwrap();
    let before = stable(&m);
    assert_eq!(
        m.set_argument_attributes(abs, 1, vec![]),
        Err(IrError::InvalidAttribute)
    );
    let slot = m
        .instruction(call)
        .unwrap()
        .call_operands()
        .unwrap()
        .arguments[1];
    assert!(m.set_operands_and_verify(&[(slot, dynamic)]).is_err());
    assert_eq!(stable(&m), before);
    let other = m
        .add_function_signature("ordinary", Type::Integer(32), false, true)
        .unwrap();
    m.add_argument(other, Type::Integer(32), None).unwrap();
    m.add_argument(other, Type::Integer(1), None).unwrap();
    let value = m.function(other).unwrap().value;
    // A new intrinsic name cannot impose an unstored declaration contract.
    assert_eq!(
        m.set_value_name(value, Some("llvm.ctlz.i32".into())),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(m.name_str(value).unwrap(), Some("ordinary"));
    m.set_argument_attributes(other, 1, vec![Attribute::Flag(AttributeKind::ImmArg)])
        .unwrap();
    m.set_value_name(value, Some("llvm.ctlz.i32".into()))
        .unwrap();
    // Renaming preserves installed attributes. Explicitly restore the new
    // family's other defaults before testing reader normalization stability.
    assert_eq!(m.reset_intrinsic_attributes(other), Ok(true));
    assert_eq!(
        m.intrinsic_immediate_parameters(other)
            .unwrap()
            .unwrap()
            .indices()
            .collect::<Vec<_>>(),
        vec![1]
    );
    llvm_check(&stable(&m));
}

#[test]
fn native_parameter_edits_preserve_fixed_immediate_positions_and_valid_reorders() {
    let mut m = Module::new();
    let intrinsic = m
        .add_function_signature("llvm.amdgcn.exp.f32", Type::Void, false, true)
        .unwrap();
    let mut arguments = Vec::new();
    for ty in [
        Type::Integer(32),
        Type::Integer(32),
        Type::Float,
        Type::Float,
        Type::Float,
        Type::Float,
        Type::Integer(1),
        Type::Integer(1),
    ] {
        arguments.push(m.add_argument(intrinsic, ty, None).unwrap());
    }
    let reordered = [
        arguments[1],
        arguments[0],
        arguments[3],
        arguments[2],
        arguments[5],
        arguments[4],
        arguments[7],
        arguments[6],
    ];
    assert_eq!(
        m.set_function_parameters(intrinsic, &reordered, false)
            .unwrap(),
        [
            Some(1),
            Some(0),
            Some(3),
            Some(2),
            Some(5),
            Some(4),
            Some(7),
            Some(6)
        ]
    );
    for (index, &argument) in reordered.iter().enumerate() {
        assert_eq!(
            m.value(argument).unwrap().kind,
            ValueKind::Argument {
                function: intrinsic,
                index: index as u32
            }
        );
        assert_eq!(
            m.function(intrinsic)
                .unwrap()
                .argument_attributes(index)
                .unwrap()
                .iter()
                .any(|a| a.kind() == Some(AttributeKind::ImmArg)),
            [0, 1, 6, 7].contains(&index)
        );
    }
    let before = stable(&m);
    let mut bad = reordered;
    bad.swap(0, 2);
    for arguments in [&reordered[..7], &bad[..]] {
        assert_eq!(
            m.set_function_parameters(intrinsic, arguments, false),
            Err(IrError::InvalidAttribute)
        );
        assert_eq!(stable(&m), before);
    }
    llvm_check(&before);
}
